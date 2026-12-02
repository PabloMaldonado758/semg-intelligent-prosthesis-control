# Análisis e inferencia

La sesión activa es `dataset/P001/20261028_125439`. La adaptación actual se documenta en `docs/TIME_LLM_V2.md`. Las capturas anteriores están en `dataset/historico/P001`; su revisión se conserva en `../../resultados/historico/REVISION_SESION_ANTERIOR.md`.

Desde `agent-matlab`:

```matlab
addpath('analysis');
session = fullfile('dataset','P001','20261028_125439');
quality = audit_dataset(session);
```

- `audit_dataset`: revisa canales, saturación, etiquetas y calidad; escribe una figura y `quality.csv` en la sesión.
- `predict_direction_time_llm`: puente MATLAB–Python para el checkpoint ATIM-v2 usado por la GUI y la consola.
- `python/train_time_llm_v2.py`: entrenamiento del único modelo activo. Su checkpoint no se publica en Git.

Los manifiestos contienen nombres relativos y se resuelven desde la carpeta de sesión. La evaluación actual corresponde a un participante y una sesión; las etiquetas son consignas humanas y los resultados no demuestran generalización a sesiones nuevas.
