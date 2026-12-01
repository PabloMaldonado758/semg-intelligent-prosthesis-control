"""Check classifier confidence and the current three-vote control policy."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import torch

from time_llm_direction import load_for_matlab, load_windows


def main(session: Path):
    raw, labels, repetitions, trial_ids = load_windows(session)
    checkpoint = session / "analysis" / "time_llm_direction_v2.pt"
    model, mean, scale = load_for_matlab(str(checkpoint))
    indices = np.flatnonzero(repetitions == 5)
    x = ((raw[indices] - mean) / scale).astype(np.float32)
    with torch.no_grad():
        probabilities = torch.cat([
            torch.softmax(model(torch.from_numpy(batch.copy())), dim=1)
            for batch in np.array_split(x, max(1, (len(x) + 15) // 16))
        ]).numpy()
    predicted = probabilities.argmax(axis=1)
    confidence = probabilities.max(axis=1)
    result = {
        "heldout_windows": len(indices),
        "movement_windows": int((labels[indices] != 1).sum()),
        "movement_correct": int(((predicted == labels[indices]) & (labels[indices] != 1)).sum()),
        "movement_confidence_ge_0_5": int(((labels[indices] != 1) & (confidence >= 0.5)).sum()),
        "movement_confidence_ge_0_65": int(((labels[indices] != 1) & (confidence >= 0.65)).sum()),
    }
    pending, votes, commands = 0, 0, 0
    previous_trial = None
    for row, guess, certainty in zip(indices, predicted, confidence):
        trial = trial_ids[row]
        if trial != previous_trial:
            pending, votes = 0, 0
            previous_trial = trial
        direction = (-1, 0, 1)[int(guess)] if certainty >= 0.5 else 0
        if direction == pending:
            votes += 1
        else:
            pending, votes = direction, 1
        if direction != 0 and votes >= 3:
            commands += 1
    result["movement_commands_after_filter"] = commands
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
