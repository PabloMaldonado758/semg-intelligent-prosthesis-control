"""Busqueda de sesiones de captura (sin torch, para la GUI y el entrenamiento).

Una sesion es una carpeta dataset/<participante>/<sesion>/ con manifest.csv.
Se omite si: la carpeta del participante empieza por "_" o es "secuencias";
fue excluida; es del protocolo anterior (sin "protocol" en session_info.json)
y no se pidio incluirlo; o tiene menos tomas de gesto utilizables que el minimo.
"""
from __future__ import annotations

import csv
import json
from pathlib import Path


def read_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return {}


def _number(text):
    try:
        value = float(text)
    except (TypeError, ValueError):
        return None
    return value if value == value else None


def describe_session(folder):
    """Datos de una sesion: tomas, calidad, postura y protocolo."""
    folder = Path(folder)
    info = read_json(folder / "session_info.json")
    with (folder / "manifest.csv").open(newline="", encoding="utf-8-sig") as stream:
        rows = list(csv.DictReader(stream))
    usable = [r for r in rows if r.get("usable") in ("1", "true", "True")]
    gestures = [r for r in usable if r.get("pattern") != "relax"]
    weak = [r for r in gestures if r.get("weak_gesture") in ("1", "true", "True")]
    ratios = [v for v in (_number(r.get("activation_ratio")) for r in gestures) if v is not None]
    participant = info.get("participant", {}) if isinstance(info.get("participant"), dict) else {}
    return {
        "subject": folder.parent.name,
        "session": folder.name,
        "key": f"{folder.parent.name}/{folder.name}",
        "path": folder,
        "trials": len(rows),
        "gesture_trials": len(gestures),
        "unusable": len(rows) - len(usable),
        "weak": len(weak),
        "activation_median": sorted(ratios)[len(ratios) // 2] if ratios else None,
        "posture": participant.get("posture", ""),
        "protocol": "protocol" in info,
        "date": folder.name.split("_")[1] if folder.name.count("_") >= 2 else folder.name[:8],
    }


def discover_sessions(dataset, exclude=(), include_legacy=False, min_trials=8, only=None):
    """Devuelve (usadas, omitidas). omitidas es una lista de (sesion, motivo)."""
    dataset = Path(dataset)
    exclude = set(exclude)
    only = set(only) if only else None
    used, skipped = [], []
    for manifest in sorted(dataset.glob("*/*/manifest.csv")):
        folder = manifest.parent
        subject = folder.parent.name
        if subject.startswith(("_", ".")) or subject.lower() == "secuencias":
            continue
        try:
            item = describe_session(folder)
        except (OSError, csv.Error) as error:
            skipped.append(({"key": f"{subject}/{folder.name}", "path": folder},
                            f"no se pudo leer: {error}"))
            continue
        if only is not None and item["key"] not in only and folder.name not in only:
            skipped.append((item, "no seleccionada"))
        elif folder.name in exclude or subject in exclude or item["key"] in exclude:
            skipped.append((item, "excluida"))
        elif not item["protocol"] and not include_legacy:
            skipped.append((item, "protocolo anterior (gestos de 2 s, otra postura)"))
        elif item["gesture_trials"] < min_trials:
            skipped.append((item, f"solo {item['gesture_trials']} tomas de gesto (minimo {min_trials})"))
        else:
            used.append(item)
    return used, skipped
