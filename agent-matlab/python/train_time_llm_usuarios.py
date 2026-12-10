"""Entrenamiento y evaluacion del clasificador Time-LLM con n usuarios.

Busca todas las sesiones en dataset/<participante>/<sesion>/manifest.csv y
evalua con datos que el modelo no vio:

  loso      deja fuera un participante completo por pliegue (por defecto con
            2 o mas participantes). Mide la generalizacion a personas nuevas.
  sesiones  deja fuera una sesion completa por pliegue (por defecto con un
            solo participante y 2 o mas sesiones). Mide el cambio entre dias.
  fijo      una sola division por participante: --prueba y, opcional,
            --validacion. Es la evaluacion final de la tesis.
  interna   una sola sesion: repeticiones 1-3 entrenan, 4 valida, 5 prueba.

En cada pliegue el numero de epocas se elige con datos de entrenamiento
(repeticion 4, o los participantes de --validacion en modo fijo) y se
conservan los pesos de la mejor epoca. La normalizacion se calcula solo con
los datos de entrenamiento. El participante o la sesion de prueba no se usa
para nada mas que la medicion.

Variantes (ablacion): combinado (Time-LLM + caracteristicas, el que usa la
GUI), solo_time_llm y solo_caracteristicas (MAV, RMS, WL, ZC, SSC).

Con --modelo-final se entrena el modelo combinado con todas las sesiones y se
guarda en la carpeta de resultados. No reemplaza el modelo de la GUI: para
usarlo, cambie c.model_file en time_llm_config.m.

Ejemplos:
  python train_time_llm_usuarios.py
  python train_time_llm_usuarios.py --modo fijo --validacion P008 --prueba P009,P010 --modelo-final
  python train_time_llm_usuarios.py --variantes combinado --excluir train_20261206_174040_913
"""
from __future__ import annotations

import argparse
import copy
import csv
import json
import random
import statistics
import sys
import time
from datetime import datetime
from pathlib import Path

import numpy as np
import torch
from torch import nn

sys.path.insert(0, str(Path(__file__).resolve().parent))
from dataset_sesiones import discover_sessions  # noqa: E402
from time_llm_direction import (  # noqa: E402
    BACKBONE, CLASS_VALUES, DirectionTimeLLM, TimeLLMAdapter, load_windows,
)

VARIANTS = ("combinado", "solo_time_llm", "solo_caracteristicas")
CLASS_NAMES = ("abrir", "reposo", "cerrar")
ROOT = Path(__file__).resolve().parents[1]           # agent-matlab
REPO = ROOT.parent


# ----------------------------------------------------------------- modelos
def semg_features(x):
    """Mismas caracteristicas que DirectionTimeLLM: 5 por canal, 40 en total."""
    centered = x - x.mean(dim=1, keepdim=True)
    difference = centered[:, 1:] - centered[:, :-1]
    mav = centered.abs().mean(dim=1)
    rms = centered.square().mean(dim=1).sqrt()
    wl = difference.abs().mean(dim=1)
    zc = ((centered[:, 1:] * centered[:, :-1]) < 0).float().mean(dim=1)
    ssc = ((difference[:, 1:] * difference[:, :-1]) < 0).float().mean(dim=1)
    return torch.stack((mav, rms, wl, zc, ssc), dim=2).reshape(x.shape[0], 40)


class FeatureOnly(nn.Module):
    """Rama de caracteristicas sola (linea base clasica, sin LLM)."""

    def __init__(self):
        super().__init__()
        self.feature_head = nn.Sequential(
            nn.LayerNorm(40), nn.Linear(40, 64), nn.GELU(),
            nn.Dropout(0.1), nn.Linear(64, 3),
        )

    def forward(self, x):
        return self.feature_head(semg_features(x))


def build_model(variant):
    if variant == "combinado":
        return DirectionTimeLLM()
    if variant == "solo_time_llm":
        return TimeLLMAdapter()
    return FeatureOnly()


# ------------------------------------------------------------------- datos
def load_all(sessions):
    xs, ys, reps, trials, subjects, session_ids = [], [], [], [], [], []
    for item in sessions:
        x, y, rep, trial = load_windows(item["path"])
        xs.append(x); ys.append(y); reps.append(rep)
        trials.append(np.array([f"{item['session']}/{t}" for t in trial]))
        subjects.append(np.full(len(y), item["subject"]))
        session_ids.append(np.full(len(y), f"{item['subject']}/{item['session']}"))
        print(f"  {item['subject']}/{item['session']}: {len(y)} ventanas", flush=True)
    return (np.concatenate(xs), np.concatenate(ys), np.concatenate(reps),
            np.concatenate(trials), np.concatenate(subjects), np.concatenate(session_ids))


# ----------------------------------------------------------- entrenamiento
def seed_everything(seed):
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)


def batches(indices, size=16):
    return np.array_split(indices, max(1, (len(indices) + size - 1) // size))


def predict(model, x, indices):
    model.eval()
    with torch.no_grad():
        logits = torch.cat([model(torch.from_numpy(x[b].copy())) for b in batches(indices, 32)])
    return logits.argmax(dim=1).numpy()


def metrics(actual, predicted, segments):
    confusion = np.zeros((3, 3), dtype=int)
    for truth, guess in zip(actual, predicted):
        confusion[truth, guess] += 1
    recall = np.diag(confusion) / np.maximum(confusion.sum(axis=1), 1)
    movement = actual != 1
    # Acierto por segmento: voto mayoritario de las ventanas de cada tramo
    # (toma + direccion), parecido a los votos que usa la GUI en vivo.
    hits, total = 0, 0
    for key in sorted(set(segments)):
        sel = segments == key
        truth = actual[sel][0]
        if truth == 1:
            continue
        total += 1
        hits += int(np.bincount(predicted[sel], minlength=3).argmax() == truth)
    return {
        "macro_recall": float(recall.mean()),
        "recall_abrir": float(recall[0]), "recall_reposo": float(recall[1]),
        "recall_cerrar": float(recall[2]),
        "movement_accuracy": float((predicted[movement] == actual[movement]).mean())
        if movement.any() else float("nan"),
        "all_window_accuracy": float((predicted == actual).mean()),
        "segment_accuracy": hits / total if total else float("nan"),
        "confusion_open_relax_close": confusion.tolist(),
    }


def fit(variant, x, y, train_idx, val_idx, max_epochs, patience, seed, log):
    """Entrena con early stopping; devuelve el modelo con los pesos de la mejor epoca."""
    seed_everything(seed)
    model = build_model(variant)
    counts = np.bincount(y[train_idx], minlength=3)
    weights = torch.tensor(counts.sum() / (3 * np.maximum(counts, 1)), dtype=torch.float32)
    loss_fn = nn.CrossEntropyLoss(weight=weights)
    optimizer = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad],
                                  lr=3e-4 if variant != "solo_caracteristicas" else 1e-3,
                                  weight_decay=0.01)
    order = np.array(train_idx)
    best = (-1.0, 0, copy.deepcopy(model.state_dict()))
    stale = 0
    for epoch in range(1, max_epochs + 1):
        started = time.perf_counter()
        model.train()
        np.random.shuffle(order)
        losses = []
        for b in batches(order):
            optimizer.zero_grad(set_to_none=True)
            loss = loss_fn(model(torch.from_numpy(x[b].copy())), torch.from_numpy(y[b]).long())
            loss.backward()
            optimizer.step()
            losses.append(float(loss))
        if len(val_idx) == 0:
            best = (float("nan"), epoch, copy.deepcopy(model.state_dict()))
            log(f"      epoca {epoch}: perdida {np.mean(losses):.4f} ({time.perf_counter() - started:.0f} s)")
            continue
        guess = predict(model, x, val_idx)
        actual = y[val_idx]
        rec = [((guess == k) & (actual == k)).sum() / max((actual == k).sum(), 1) for k in range(3)]
        score = float(np.mean(rec))
        log(f"      epoca {epoch}: perdida {np.mean(losses):.4f} val_macro_recall {score:.3f} "
            f"({time.perf_counter() - started:.0f} s)")
        if score > best[0] + 1e-4:
            best, stale = (score, epoch, copy.deepcopy(model.state_dict())), 0
        else:
            stale += 1
            if stale >= patience:
                break
    model.load_state_dict(best[2])
    return model, best[1], best[0]


def normalize(raw, train_idx):
    mean = raw[train_idx].mean(axis=(0, 1), keepdims=True)
    scale = raw[train_idx].std(axis=(0, 1), keepdims=True).clip(min=1e-4)
    return ((raw - mean) / scale).astype(np.float32), mean, scale


# ------------------------------------------------------------------ pliegues
def make_folds(mode, data, args):
    _, _, reps, _, subjects, session_ids = data
    every = np.arange(len(reps))
    folds = []
    if mode == "interna":
        folds.append(("interna", every[reps <= 3], every[reps == 4], every[reps >= 5],
                      every[reps <= 4]))
        return folds
    if mode == "fijo":
        test = set(args.prueba)
        val = set(args.validacion)
        unknown = (test | val) - set(subjects)
        if unknown:
            raise SystemExit(f"Participantes no encontrados: {', '.join(sorted(unknown))}")
        in_test = np.isin(subjects, list(test))
        in_val = np.isin(subjects, list(val))
        train = every[~in_test & ~in_val]
        validation = every[in_val] if val else train[reps[train] == 4]
        fit_idx = train if val else train[reps[train] != 4]
        folds.append(("prueba=" + "+".join(sorted(test)), fit_idx, validation, every[in_test],
                      np.concatenate([train, every[in_val]])))
        return folds
    groups = subjects if mode == "loso" else session_ids
    for group in sorted(set(groups)):
        held = groups == group
        train = every[~held]
        folds.append((group, train[reps[train] != 4], train[reps[train] == 4], every[held], train))
    return folds


def choose_mode(args, sessions):
    if args.modo != "auto":
        return args.modo
    subjects = {s["subject"] for s in sessions}
    if len(subjects) >= 2:
        return "loso"
    if len(sessions) >= 2:
        return "sesiones"
    return "interna"


# --------------------------------------------------------------------- main
def parse_args(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dataset", type=Path, default=ROOT / "dataset")
    p.add_argument("--modo", choices=("auto", "loso", "sesiones", "fijo", "interna"), default="auto")
    p.add_argument("--prueba", default="", help="participantes de prueba en modo fijo (P009,P010)")
    p.add_argument("--validacion", default="", help="participantes de validacion en modo fijo")
    p.add_argument("--variantes", default=",".join(VARIANTS))
    p.add_argument("--excluir", default="", help="participantes o sesiones a excluir, separados por coma")
    p.add_argument("--sesiones", default="",
                   help="usar solo estas sesiones (participante/sesion), separadas por coma")
    p.add_argument("--incluir-protocolo-anterior", action="store_true",
                   help="incluir sesiones sin session_info.json (protocolo de 2 s)")
    p.add_argument("--min-tomas", type=int, default=8, help="tomas de gesto minimas por sesion")
    p.add_argument("--epocas", type=int, default=16)
    p.add_argument("--paciencia", type=int, default=4)
    p.add_argument("--semilla", type=int, default=17)
    p.add_argument("--hilos", type=int, default=4)
    p.add_argument("--modelo-final", action="store_true",
                   help="entrenar el modelo combinado con todas las sesiones y guardarlo")
    p.add_argument("--salida", type=Path, default=None)
    args = p.parse_args(argv)
    split = lambda text: [t.strip() for t in text.split(",") if t.strip()]  # noqa: E731
    args.prueba, args.validacion = split(args.prueba), split(args.validacion)
    args.excluir = set(split(args.excluir))
    args.sesiones = split(args.sesiones)
    args.variantes = split(args.variantes)
    bad = set(args.variantes) - set(VARIANTS)
    if bad:
        p.error(f"variantes desconocidas: {', '.join(sorted(bad))}")
    if args.modo == "fijo" and not args.prueba:
        p.error("el modo fijo necesita --prueba")
    return args


def summarize(rows, variants):
    summary = {}
    keys = ("macro_recall", "movement_accuracy", "segment_accuracy", "all_window_accuracy",
            "recall_abrir", "recall_reposo", "recall_cerrar")
    for variant in variants:
        mine = [r for r in rows if r["variante"] == variant]
        if not mine:
            continue
        entry = {"pliegues": len(mine)}
        for k in keys:
            values = [r[k] for r in mine if not np.isnan(r[k])]
            entry[k] = {"media": float(np.mean(values)) if values else float("nan"),
                        "desv": float(np.std(values, ddof=1)) if len(values) > 1 else 0.0}
        entry["confusion_total"] = np.sum([r["confusion"] for r in mine], axis=0).tolist()
        entry["epocas_mediana"] = int(statistics.median(r["epocas"] for r in mine))
        summary[variant] = entry
    return summary


def write_report(out, mode, sessions, skipped, rows, summary):
    lines = [f"# Entrenamiento Time-LLM con {len({s['subject'] for s in sessions})} participantes",
             "", f"Fecha: {datetime.now():%Y-%m-%d %H:%M} · Modo: **{mode}**", "",
             "## Sesiones usadas", ""]
    lines += [f"- {s['subject']}/{s['session']} ({s['trials']} tomas)" for s in sessions]
    if skipped:
        lines += ["", "## Sesiones no usadas", ""]
        lines += [f"- {item['key']}: {why}" for item, why in skipped]
    lines += ["", "## Resultado por variante (media ± desviación entre pliegues)", "",
              "| Variante | Pliegues | Recall macro | Acierto en movimiento | Acierto por segmento |",
              "|---|---|---|---|---|"]
    for variant, e in summary.items():
        f = lambda k: f"{e[k]['media']:.3f} ± {e[k]['desv']:.3f}"  # noqa: E731
        lines.append(f"| {variant} | {e['pliegues']} | {f('macro_recall')} | "
                     f"{f('movement_accuracy')} | {f('segment_accuracy')} |")
    lines += ["", "## Detalle por pliegue", "",
              "| Pliegue (no visto) | Variante | Recall macro | Movimiento | Segmento | Épocas |",
              "|---|---|---|---|---|---|"]
    for r in rows:
        lines.append(f"| {r['pliegue']} | {r['variante']} | {r['macro_recall']:.3f} | "
                     f"{r['movement_accuracy']:.3f} | {r['segment_accuracy']:.3f} | {r['epocas']} |")
    lines += ["", "Matriz de confusión total (filas: real abrir/reposo/cerrar; columnas: predicción):", ""]
    for variant, e in summary.items():
        lines.append(f"- {variant}: {e['confusion_total']}")
    lines += ["", "Recall macro: promedio del acierto de abrir, reposo y cerrar por ventana de 200 ms. "
              "Acierto por segmento: voto mayoritario de las ventanas de cada gesto, parecido a los "
              "votos de la GUI en vivo."]
    (out / "resumen.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def main(argv=None):
    args = parse_args(argv)
    torch.set_num_threads(args.hilos)
    print(f"Buscando sesiones en {args.dataset}", flush=True)
    sessions, skipped = discover_sessions(args.dataset, args.excluir,
                                          args.incluir_protocolo_anterior, args.min_tomas,
                                          args.sesiones or None)
    for item, why in skipped:
        print(f"  omitida {item['key']}: {why}", flush=True)
    if not sessions:
        raise SystemExit("No hay sesiones utilizables.")
    mode = choose_mode(args, sessions)
    print(f"{len(sessions)} sesiones de {len({s['subject'] for s in sessions})} participantes. "
          f"Modo: {mode}", flush=True)
    data = load_all(sessions)
    raw, y, reps, trials, subjects, session_ids = data
    folds = make_folds(mode, data, args)
    out = args.salida or REPO / "resultados" / "time_llm_usuarios" / datetime.now().strftime("%Y%m%d_%H%M%S")
    out.mkdir(parents=True, exist_ok=True)
    log_file = (out / "registro.txt").open("w", encoding="utf-8")

    def log(text):
        print(text, flush=True)
        log_file.write(text + "\n")
        log_file.flush()

    config = {"modo": mode, "variantes": args.variantes, "epocas_max": args.epocas,
              "paciencia": args.paciencia, "semilla": args.semilla, "backbone": BACKBONE,
              "sesiones": [{k: (str(v) if isinstance(v, Path) else v) for k, v in s.items()}
                           for s in sessions],
              "omitidas": [{"sesion": item["key"], "motivo": why} for item, why in skipped],
              "pliegues": [{"prueba": name, "ventanas_ajuste": len(a), "ventanas_validacion": len(b),
                            "ventanas_prueba": len(c)} for name, a, b, c, _ in folds]}
    (out / "configuracion.json").write_text(json.dumps(config, indent=2, ensure_ascii=False),
                                            encoding="utf-8")
    segments = np.array([f"{t}|{c}" for t, c in zip(trials, y)])
    rows, prediction_rows = [], []
    total = len(folds) * len(args.variantes)
    step = 0
    for name, fit_idx, val_idx, test_idx, train_all in folds:
        if len(test_idx) == 0 or len(fit_idx) == 0:
            log(f"Pliegue {name}: sin datos suficientes, se omite.")
            continue
        x, _, _ = normalize(raw, train_all)
        for variant in args.variantes:
            step += 1
            log(f"[{step}/{total}] prueba {name} · {variant} · ajuste {len(fit_idx)} "
                f"/ validacion {len(val_idx)} / prueba {len(test_idx)} ventanas")
            started = time.perf_counter()
            model, epochs, val_score = fit(variant, x, y, fit_idx, val_idx, args.epocas,
                                           args.paciencia, args.semilla, log)
            guess = predict(model, x, test_idx)
            m = metrics(y[test_idx], guess, segments[test_idx])
            row = {"pliegue": name, "variante": variant, "epocas": epochs,
                   "val_macro_recall": val_score, "ventanas_prueba": len(test_idx),
                   "segundos": round(time.perf_counter() - started, 1),
                   **{k: v for k, v in m.items() if k != "confusion_open_relax_close"},
                   "confusion": m["confusion_open_relax_close"]}
            rows.append(row)
            log(f"    -> recall macro {m['macro_recall']:.3f} · movimiento "
                f"{m['movement_accuracy']:.3f} · segmento {m['segment_accuracy']:.3f}")
            for i, g in zip(test_idx, guess):
                prediction_rows.append([name, variant, subjects[i], session_ids[i], trials[i],
                                        reps[i], CLASS_VALUES[y[i]], CLASS_VALUES[g]])
    fields = ["pliegue", "variante", "macro_recall", "movement_accuracy", "segment_accuracy",
              "all_window_accuracy", "recall_abrir", "recall_reposo", "recall_cerrar", "epocas",
              "val_macro_recall", "ventanas_prueba", "segundos", "confusion"]
    with (out / "pliegues.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        for r in rows:
            writer.writerow({k: (json.dumps(r[k]) if k == "confusion" else r[k]) for k in fields})
    with (out / "predicciones.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["pliegue", "variante", "participante", "sesion", "toma", "repeticion",
                         "real", "prediccion"])
        writer.writerows(prediction_rows)
    summary = summarize(rows, args.variantes)
    (out / "resumen.json").write_text(json.dumps({"modo": mode, "variantes": summary}, indent=2,
                                                 ensure_ascii=False), encoding="utf-8")
    write_report(out, mode, sessions, skipped, rows, summary)

    if args.modelo_final:
        epochs = summary.get("combinado", {}).get("epocas_mediana", args.epocas)
        every = np.arange(len(y))
        held_out = set(args.prueba) if mode == "fijo" else set()
        if held_out:
            # En division fija, los participantes de prueba quedan fuera tambien del
            # modelo final: asi la prueba en vivo con ellos es con un usuario no visto.
            every = every[~np.isin(subjects, list(held_out))]
            log(f"Modelo final: combinado sin {', '.join(sorted(held_out))} "
                f"(participantes de prueba), {epochs} epocas")
        else:
            log(f"Modelo final: combinado con todas las sesiones, {epochs} epocas")
        x, mean, scale = normalize(raw, every)
        model, _, _ = fit("combinado", x, y, every, np.array([], dtype=int), epochs,
                          args.paciencia, args.semilla, log)
        torch.save({"state_dict": model.state_dict(), "mean": mean, "scale": scale,
                    "backbone": BACKBONE, "layers": model.layers,
                    "participantes": sorted(set(subjects[every])),
                    "sesiones": sorted(set(session_ids[every])),
                    "epocas": epochs}, out / "time_llm_direction.pt")
        log(f"Guardado {out / 'time_llm_direction.pt'} (no reemplaza el modelo de la GUI)")
    log(f"Resultados en {out}")
    log_file.close()
    print((out / "resumen.md").read_text(encoding="utf-8"), flush=True)
    return out


if __name__ == "__main__":
    main()
