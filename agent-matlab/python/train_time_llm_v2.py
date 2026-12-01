"""Train a feature-augmented Time-LLM with repetition 4 for validation.

Repetition 5 is evaluated once after the epoch count has been chosen.
The existing checkpoint remains untouched.
"""
from __future__ import annotations

import csv
import json
import random
import sys
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn

from time_llm_direction import (
    BACKBONE, CLASS_VALUES, DirectionTimeLLMV2, load_windows,
)


def seed_everything(seed=17):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    torch.set_num_threads(4)


def normalize(x, train_mask):
    mean = x[train_mask].mean(axis=(0, 1), keepdims=True)
    scale = x[train_mask].std(axis=(0, 1), keepdims=True).clip(min=1e-4)
    return (x - mean) / scale, mean, scale


def scores(model, x, y, indices):
    model.eval()
    with torch.no_grad():
        logits = torch.cat([
            model(torch.from_numpy(x[batch].copy()))
            for batch in np.array_split(indices, max(1, (len(indices) + 15) // 16))
        ])
    predicted = logits.argmax(dim=1).numpy()
    actual = y[indices]
    confusion = np.zeros((3, 3), dtype=int)
    for truth, guess in zip(actual, predicted):
        confusion[truth, guess] += 1
    recall = np.diag(confusion) / np.maximum(confusion.sum(axis=1), 1)
    movement = actual != 1
    return {
        "macro_recall": float(recall.mean()),
        "movement_accuracy": float((predicted[movement] == actual[movement]).mean()),
        "all_window_accuracy": float((predicted == actual).mean()),
        "confusion_open_relax_close": confusion.tolist(),
    }, predicted


def train_epochs(model, x, y, mask, epochs, validation=None, patience=4):
    counts = np.bincount(y[mask], minlength=3)
    weights = torch.tensor(counts.sum() / (3 * np.maximum(counts, 1)), dtype=torch.float32)
    loss_fn = nn.CrossEntropyLoss(weight=weights)
    optimizer = torch.optim.AdamW(
        [p for p in model.parameters() if p.requires_grad],
        lr=3e-4, weight_decay=0.01,
    )
    indices = np.flatnonzero(mask)
    best_epoch, best_score, no_gain = 1, -1.0, 0
    for epoch in range(epochs):
        model.train()
        np.random.shuffle(indices)
        losses = []
        for batch in np.array_split(indices, max(1, (len(indices) + 15) // 16)):
            features = torch.from_numpy(x[batch].copy())
            targets = torch.from_numpy(y[batch].copy()).long()
            optimizer.zero_grad(set_to_none=True)
            loss = loss_fn(model(features), targets)
            loss.backward()
            optimizer.step()
            losses.append(float(loss.item()))
        if validation is None:
            print(f"epoch {epoch+1}/{epochs}: loss={np.mean(losses):.4f}", flush=True)
            continue
        val_metrics, _ = scores(model, x, y, validation)
        score = val_metrics["macro_recall"]
        print(f"epoch {epoch+1}/{epochs}: loss={np.mean(losses):.4f} "
              f"val_macro_recall={score:.3f} "
              f"val_movement={val_metrics['movement_accuracy']:.3f}", flush=True)
        if score > best_score + 1e-4:
            best_score, best_epoch, no_gain = score, epoch + 1, 0
        else:
            no_gain += 1
        if no_gain >= patience:
            break
    return best_epoch, best_score


def main(session: Path):
    seed_everything()
    raw, labels, repetitions, trial_ids = load_windows(session)
    calibration = np.flatnonzero(repetitions == 0)
    midpoint = len(calibration) // 2
    train_select = ((repetitions >= 1) & (repetitions <= 3))
    train_select[calibration[:midpoint]] = True
    validation = np.flatnonzero(repetitions == 4)
    standardized, _, _ = normalize(raw, train_select)
    started = time.perf_counter()
    model = DirectionTimeLLMV2()
    best_epoch, val_score = train_epochs(
        model, standardized, labels, train_select, 16, validation,
    )
    print(f"selected_epochs={best_epoch} validation_macro_recall={val_score:.3f}", flush=True)

    # Reinitialize and train on repetitions 1-4. The test repetition is untouched.
    seed_everything()
    train_final = ((repetitions >= 1) & (repetitions <= 4))
    train_final[calibration[:midpoint]] = True
    standardized, mean, scale = normalize(raw, train_final)
    final = DirectionTimeLLMV2()
    train_epochs(final, standardized, labels, train_final, best_epoch)
    test_select = ((repetitions == 5))
    test_select[calibration[midpoint:]] = True
    test_indices = np.flatnonzero(test_select)
    metrics, predicted = scores(final, standardized, labels, test_indices)
    metrics.update({
        "architecture": "Time-LLM frozen DistilGPT-2 + direct sEMG feature branch",
        "architecture_version": 2,
        "train_windows": int(train_final.sum()),
        "validation_windows": len(validation),
        "test_windows": len(test_indices),
        "selected_epochs": best_epoch,
        "validation_macro_recall": val_score,
        "training_s": time.perf_counter() - started,
        "test_split": "repetition 5, chosen using repetition 4 validation",
    })
    out = session / "analysis"
    out.mkdir(exist_ok=True)
    checkpoint = out / "time_llm_direction_v2.pt"
    torch.save({
        "state_dict": final.state_dict(), "mean": mean, "scale": scale,
        "backbone": BACKBONE, "layers": final.layers,
        "architecture_version": 2,
    }, checkpoint)
    (out / "time_llm_v2_metrics.json").write_text(
        json.dumps(metrics, indent=2), encoding="utf-8",
    )
    with (out / "time_llm_v2_predictions.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["trial_id", "repetition", "truth", "prediction"])
        for index, guess in zip(test_indices, predicted):
            writer.writerow([trial_ids[index], repetitions[index],
                             CLASS_VALUES[labels[index]], CLASS_VALUES[guess]])
    print(json.dumps(metrics, indent=2), flush=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
