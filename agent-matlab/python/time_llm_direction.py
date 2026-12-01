"""Small Time-LLM adaptation for directional Myo sEMG classification.

Uses temporal patches, cross-attention to frozen GPT-2 word prototypes,
a statistics prompt, and a frozen pretrained GPT-2 backbone. The trainable
modules are the patch projection, reprogramming attention, and class head.
This adapts the forecasting architecture to classify open/relax/close.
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
from transformers import GPT2Config, GPT2Model, GPT2Tokenizer


CLASS_VALUES = (-1, 0, 1)
BACKBONE = "distilgpt2"


def load_windows(session: Path):
    x_all, y_all, rep_all, trial_all = [], [], [], []
    with (session / "manifest.csv").open(newline="", encoding="utf-8-sig") as stream:
        manifest = list(csv.DictReader(stream))
    for item in manifest:
        if item["usable"] not in ("1", "true", "True"):
            continue
        # El manifiesto puede haber sido copiado desde otra ubicación.
        with (session / Path(item["csv"]).name).open(newline="", encoding="utf-8-sig") as stream:
            rows = list(csv.DictReader(stream))
        signal = np.array([[float(row[f"CH{i}"]) for i in range(8)] for row in rows], dtype=np.float32)
        labels = np.array([int(row["direction"]) for row in rows])
        valid = np.array([row["label_valid"] in ("1", "true", "True") for row in rows])
        for start in range(0, len(rows) - 39, 40):
            end = start + 40
            if not valid[start:end].all() or not (labels[start:end] == labels[start]).all():
                continue
            x_all.append(signal[start:end])
            y_all.append(CLASS_VALUES.index(labels[start]))
            rep_all.append(int(item["repetition"]))
            trial_all.append(item["trial_id"])
    return (np.stack(x_all), np.array(y_all), np.array(rep_all), np.array(trial_all))


def split_masks(y, rep):
    train = (rep >= 1) & (rep <= 4)
    test = rep == 5
    # Rest inside a movement trial stays with its repetition. Split only
    # the initial calibration trial (rep=0) by time.
    relax = np.flatnonzero((y == 1) & (rep == 0))
    mid = len(relax) // 2
    train[relax[:mid]] = True
    test[relax[mid:]] = True
    assert not np.any(train & test)
    return train, test


class DirectionTimeLLM(nn.Module):
    def __init__(self, backbone=BACKBONE, layers=2, load_pretrained=True):
        super().__init__()
        self.backbone_id = backbone
        self.layers = layers
        self.tokenizer = GPT2Tokenizer.from_pretrained(backbone, local_files_only=True)
        self.tokenizer.pad_token = self.tokenizer.eos_token
        config = GPT2Config.from_pretrained(backbone, local_files_only=True)
        config.n_layer = layers
        self.backbone = (
            GPT2Model.from_pretrained(backbone, config=config, local_files_only=True)
            if load_pretrained else GPT2Model(config)
        )
        for parameter in self.backbone.parameters():
            parameter.requires_grad = False
        width = config.n_embd
        self.patch_projection = nn.Linear(10 * 8, width)
        self.reprogramming = nn.MultiheadAttention(width, 4, batch_first=True)
        self.classifier = nn.Sequential(nn.LayerNorm(width), nn.Linear(width, 3))
        words = " muscle hand forearm open close relax movement reversal electromyography signal time series intent "
        ids = self.tokenizer.encode(words)[:32]
        self.register_buffer("prototype_ids", torch.tensor(ids, dtype=torch.long))

    def forward(self, x):
        # x: batch x 40 samples x 8 channels; seven overlapping patches.
        batch = x.shape[0]
        patches = x.unfold(1, 10, 5).reshape(batch, 7, 80)
        patch_embed = self.patch_projection(patches)
        prototypes = self.backbone.get_input_embeddings()(self.prototype_ids)
        prototypes = prototypes.unsqueeze(0).expand(batch, -1, -1)
        reprogrammed, _ = self.reprogramming(
            patch_embed, prototypes, prototypes, need_weights=False
        )
        stats = x.square().mean(dim=(1, 2)).sqrt().detach().cpu().tolist()
        prompts = [
            f"Myo eight-channel EMG. Infer open, relax or close intention. RMS {v:.3f}."
            for v in stats
        ]
        tokenized = self.tokenizer(prompts, padding=True, return_tensors="pt")
        prompt_ids = tokenized.input_ids.to(x.device)
        prompt_embed = self.backbone.get_input_embeddings()(prompt_ids).detach()
        embedded = torch.cat((prompt_embed, reprogrammed), dim=1)
        mask = torch.cat(
            (tokenized.attention_mask.to(x.device), torch.ones(batch, 7, device=x.device)),
            dim=1,
        )
        self.backbone.eval()
        hidden = self.backbone(inputs_embeds=embedded, attention_mask=mask).last_hidden_state
        pooled = hidden[:, -7:, :].mean(dim=1)
        return self.classifier(pooled)


class DirectionTimeLLMV2(DirectionTimeLLM):
    """Time-LLM adaptation with a small direct sEMG feature path."""

    def __init__(self, backbone=BACKBONE, layers=2, load_pretrained=True):
        super().__init__(backbone, layers, load_pretrained=load_pretrained)
        self.feature_head = nn.Sequential(
            nn.LayerNorm(40), nn.Linear(40, 64), nn.GELU(),
            nn.Dropout(0.1), nn.Linear(64, 3),
        )

    def forward(self, x):
        llm_logits = super().forward(x)
        centered = x - x.mean(dim=1, keepdim=True)
        difference = centered[:, 1:] - centered[:, :-1]
        mav = centered.abs().mean(dim=1)
        rms = centered.square().mean(dim=1).sqrt()
        wl = difference.abs().mean(dim=1)
        zc = ((centered[:, 1:] * centered[:, :-1]) < 0).float().mean(dim=1)
        ssc = ((difference[:, 1:] * difference[:, :-1]) < 0).float().mean(dim=1)
        features = torch.stack((mav, rms, wl, zc, ssc), dim=2).reshape(x.shape[0], 40)
        return llm_logits + self.feature_head(features)


def train_and_evaluate(session: Path, epochs: int = 4):
    random.seed(17)
    np.random.seed(17)
    torch.manual_seed(17)
    torch.set_num_threads(4)
    x, y, rep, trial = load_windows(session)
    train, test = split_masks(y, rep)
    mean = x[train].mean(axis=(0, 1), keepdims=True)
    scale = x[train].std(axis=(0, 1), keepdims=True).clip(min=1e-4)
    x = (x - mean) / scale
    model = DirectionTimeLLM()
    model.train()
    optimizer = torch.optim.AdamW(
        [parameter for parameter in model.parameters() if parameter.requires_grad],
        lr=4e-4, weight_decay=0.01,
    )
    counts = np.bincount(y[train], minlength=3)
    weights = torch.tensor(counts.sum() / (3 * counts), dtype=torch.float32)
    loss_fn = nn.CrossEntropyLoss(weight=weights)
    train_indices = np.flatnonzero(train)
    started = time.perf_counter()
    for epoch in range(epochs):
        np.random.shuffle(train_indices)
        losses = []
        for start in range(0, len(train_indices), 16):
            batch = train_indices[start:start + 16]
            features = torch.from_numpy(x[batch].copy())
            targets = torch.from_numpy(y[batch].copy()).long()
            optimizer.zero_grad(set_to_none=True)
            logits = model(features)
            loss = loss_fn(logits, targets)
            loss.backward()
            optimizer.step()
            losses.append(loss.item())
        print(f"epoch {epoch + 1}/{epochs}: loss {np.mean(losses):.4f}", flush=True)
    training_s = time.perf_counter() - started
    model.eval()
    test_indices = np.flatnonzero(test)
    with torch.no_grad():
        logits = torch.cat([
            model(torch.from_numpy(x[b].copy()))
            for b in np.array_split(test_indices, max(1, (len(test_indices) + 15) // 16))
        ])
    prediction = logits.argmax(dim=1).numpy()
    truth = y[test]
    confusion = np.zeros((3, 3), dtype=int)
    for actual, predicted in zip(truth, prediction):
        confusion[actual, predicted] += 1
    movement = truth != 1
    sample = torch.from_numpy(x[test_indices[:1]].copy())
    with torch.no_grad():
        for _ in range(3):
            model(sample)
        times = []
        for _ in range(10):
            start = time.perf_counter()
            model(sample)
            times.append((time.perf_counter() - start) * 1000)
    output = session / "analysis"
    output.mkdir(exist_ok=True)
    checkpoint = output / "time_llm_direction.pt"
    torch.save({"state_dict": model.state_dict(), "mean": mean, "scale": scale,
                "backbone": BACKBONE, "layers": model.layers}, checkpoint)
    metrics = {
        "architecture": "Time-LLM-inspired patch reprogramming + frozen first 2 DistilGPT-2 layers",
        "train_windows": int(train.sum()), "test_windows": int(test.sum()),
        "epochs": epochs, "training_s": training_s,
        "movement_accuracy": float((prediction[movement] == truth[movement]).mean()),
        "all_window_accuracy": float((prediction == truth).mean()),
        "inference_ms_median": float(np.median(times)),
        "inference_ms_p95": float(np.percentile(times, 95)),
        "confusion_open_relax_close": confusion.tolist(),
        "relax_test_same_trial": True,
        "test_split": "repetition 5 (including pre-gesture rest); latter half of initial relax trial",
    }
    (output / "time_llm_metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    with (output / "time_llm_predictions.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["trial_id", "repetition", "truth", "prediction"])
        for index, actual, predicted in zip(test_indices, truth, prediction):
            writer.writerow([trial[index], rep[index], CLASS_VALUES[actual], CLASS_VALUES[predicted]])
    print(json.dumps(metrics, indent=2), flush=True)
    return metrics


def load_for_matlab(checkpoint_path: str):
    """Load a local trusted checkpoint and its frozen pretrained backbone."""
    torch.set_num_threads(4)
    saved = torch.load(checkpoint_path, map_location="cpu", weights_only=False)
    architecture = saved.get("architecture_version", 1)
    model_class = DirectionTimeLLMV2 if architecture == 2 else DirectionTimeLLM
    # El checkpoint incluye todos los pesos del backbone. Construir desde la
    # configuracion evita depender de otra copia de los pesos en la cache HF.
    model = model_class(saved["backbone"], saved["layers"], load_pretrained=False)
    model.load_state_dict(saved["state_dict"])
    model.eval()
    return model, np.asarray(saved["mean"], dtype=np.float32), np.asarray(saved["scale"], dtype=np.float32)


def predict_for_matlab(loaded, samples):
    """Return [direction, probability] for one 40x8 MATLAB numeric array."""
    model, mean, scale = loaded
    values = np.asarray(samples, dtype=np.float32)
    if values.shape != (40, 8) or not np.isfinite(values).all():
        raise ValueError("Expected finite 40x8 sEMG samples")
    x = torch.from_numpy(((values[None] - mean) / scale).copy())
    with torch.no_grad():
        probability = torch.softmax(model(x), dim=1)[0]
    index = int(probability.argmax())
    return [float(CLASS_VALUES[index]), float(probability[index])]


if __name__ == "__main__":
    train_and_evaluate(Path(sys.argv[1]))
