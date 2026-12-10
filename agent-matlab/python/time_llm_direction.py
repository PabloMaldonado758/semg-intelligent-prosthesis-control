"""Clasificador Time-LLM para intencion de mano a partir de sEMG del Myo.

Usa parches temporales, atencion cruzada a prototipos de palabras de GPT-2,
un prompt de estadisticas y las dos primeras capas congeladas de DistilGPT-2.
Una rama pequena con caracteristicas sEMG (MAV, RMS, WL, ZC, SSC) suma sus
logits a los del adaptador. Clasifica abrir, reposo o cerrar.
El entrenamiento esta en train_time_llm.py.
"""
from __future__ import annotations

import csv
from pathlib import Path

import numpy as np
import torch
from torch import nn
from transformers import GPT2Config, GPT2Model, GPT2Tokenizer


CLASS_VALUES = (-1, 0, 1)
BACKBONE = "distilgpt2"


def _from_hub(loader, name, **kwargs):
    """Carga desde la caché local; si faltan archivos (p. ej. en un
    computador nuevo), los descarga una sola vez de Hugging Face."""
    try:
        return loader(name, local_files_only=True, **kwargs)
    except (OSError, ValueError):
        print(f"[time_llm] '{name}' no está completo en la caché local; descargando pesos de PyTorch...", flush=True)
        return loader(name, **kwargs)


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


class TimeLLMAdapter(nn.Module):
    def __init__(self, backbone=BACKBONE, layers=2, load_pretrained=True):
        super().__init__()
        self.backbone_id = backbone
        self.layers = layers
        self.tokenizer = _from_hub(GPT2Tokenizer.from_pretrained, backbone)
        self.tokenizer.pad_token = self.tokenizer.eos_token
        config = _from_hub(GPT2Config.from_pretrained, backbone)
        config.n_layer = layers
        self.backbone = (
            _from_hub(GPT2Model.from_pretrained, backbone, config=config)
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


class DirectionTimeLLM(TimeLLMAdapter):
    """Clasificador Time-LLM: adaptador Time-LLM + rama de caracteristicas sEMG."""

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


def load_for_matlab(checkpoint_path: str):
    """Load a local trusted checkpoint and its frozen pretrained backbone."""
    torch.set_num_threads(4)
    saved = torch.load(checkpoint_path, map_location="cpu", weights_only=False)
    # El checkpoint incluye todos los pesos del backbone. Construir desde la
    # configuracion evita depender de otra copia de los pesos en la cache HF.
    model = DirectionTimeLLM(saved["backbone"], saved["layers"], load_pretrained=False)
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
