"""Compara las muestras/pesos y componentes copiados con su origen."""
import hashlib
import json
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]).resolve()
checks = []

def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

for directory in ("simulator-prosthesis", "prosthesis-code", "models", "vendor"):
    count = 0
    for copied in (root / directory).rglob("*"):
        if not copied.is_file() or "__pycache__" in copied.parts:
            continue
        relative = copied.relative_to(root)
        # SDK incluido desde Downloads: no estaba en la raíz del origen.
        if relative.parts[:2] == ("vendor", "myo-sdk-win-0.9.0"):
            continue
        original = source / relative
        if not original.is_file() or sha256(original) != sha256(copied):
            raise SystemExit(f"Diferencia inesperada: {relative}")
        count += 1
    checks.append({"component": directory, "identical_files": count})

count = 0
for copied in (root / "agent-matlab" / "dataset").rglob("*"):
    if not copied.is_file() or copied.name == "manifest.csv":
        continue
    relative = copied.relative_to(root / "agent-matlab" / "dataset")
    if relative.parts[0] == "historico":
        relative = Path(*relative.parts[1:])
    original = source / "agent-matlab" / "dataset" / relative
    if not original.is_file() or sha256(original) != sha256(copied):
        raise SystemExit(f"Muestra/peso modificado: {relative}")
    count += 1
checks.append({"component": "dataset except relocated manifests", "identical_files": count})
output = root / "resultados" / "validacion"
output.mkdir(parents=True, exist_ok=True)
(output / "integridad.json").write_text(json.dumps(checks, indent=2), encoding="utf-8")
print(json.dumps(checks, indent=2))
