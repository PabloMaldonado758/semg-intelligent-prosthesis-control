# Análisis e inferencia

La sesión activa es `dataset/P001/20261028_125439`. La adaptación actual se documenta en `docs/TIME_LLM_V2.md`. Las capturas anteriores están en `dataset/historico/P001`; su revisión se conserva en `../../resultados/historico/REVISION_SESION_ANTERIOR.md`.

Desde `agent-matlab`:

```matlab
addpath('analysis');
session = fullfile('dataset','P001','20261028_125439');
quality = audit_dataset(session);
```

- `audit_dataset`: revisa canales, saturación, etiquetas y calidad; escribe una figura y `quality.csv` en la sesión.
- `evaluate_direction_baseline`: entrena/evalúa la línea base de características. Sobrescribe sus resultados y `baseline_model.mat` en esa sesión.
- `evaluate_temporal_policy`: evalúa una política de votos sin accionar motores.
- `predict_direction_baseline`: inferencia de la línea base usada por la GUI.
- `predict_direction_time_llm`: puente MATLAB–Python para checkpoints v1/v2 usado por la GUI.
- `plan_continuous_step` y `run_continuous_simulator`: reproducción exploratoria de la línea base. Para el flujo principal use la GUI integrada o `run_time_llm`.

Los manifiestos contienen nombres relativos y se resuelven desde la carpeta de sesión. La evaluación actual corresponde a un participante y una sesión; las etiquetas son consignas humanas y los resultados no demuestran generalización a sesiones nuevas.
