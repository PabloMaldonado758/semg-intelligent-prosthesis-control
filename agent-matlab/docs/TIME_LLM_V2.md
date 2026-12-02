# Adaptacion Time-LLM v2 para direccion de mano

El modelo conserva parches temporales de sEMG, reprogramacion por atencion a prototipos de texto, un prompt de estadisticas y las dos primeras capas congeladas de DistilGPT-2. Para esta tarea de clasificacion se agrego una rama pequena con cinco caracteristicas por canal (MAV, RMS, longitud de onda, cruces por cero y cambios de pendiente). Los logits de esa rama se suman a los del adaptador Time-LLM. Es una **adaptacion para clasificacion**, no el modelo de pronostico original del articulo [Time-LLM](https://arxiv.org/abs/2310.01728).

## Evaluacion

- Sesion: `dataset/P001/20261028_125439`.
- Repeticiones 1-3: seleccion de epocas; repeticion 4: validacion; repeticiones 1-4: entrenamiento final; repeticion 5: prueba reservada.
- En la prueba, 33/34 ventanas de movimiento correctas (97,1 %) y 79/80 ventanas totales correctas (98,8 %).
- Modelo Time-LLM anterior: 19/34 movimientos (55,9 %). Linea base: 32/34 (94,1 %) bajo la misma particion de prueba.
- Con confianza minima 0,5, 32/34 ventanas de movimiento superaron el umbral; la regla de tres votos autorizo 20 ordenes en las ventanas de prueba validas. El resto se retuvo por seguridad o por ser una transicion corta.

La prueba incluye la segunda mitad del ensayo inicial de reposo, mientras la primera mitad se uso para entrenar; por ello la exactitud de reposo no mide generalizacion entre sesiones. Todos los datos son de un participante y una sesion. Falta evaluar con sesiones nuevas y Myo en vivo antes de considerar la protesis fisica.

## Archivos y reproduccion

- Entrenamiento: `python/train_time_llm_v2.py`.
- Checkpoint: `dataset/P001/20261028_125439/analysis/time_llm_direction_v2.pt`.
- Metricas y predicciones: `time_llm_v2_metrics.json` y `time_llm_v2_predictions.csv` en la misma carpeta.
- Evaluacion de confianza y votos: `python/evaluate_v2_policy.py`.
- El modelo en ejecución se denomina **ATIM-v2** (Adaptador Time-LLM para Intención Mioeléctrica, versión 2). Las cifras comparativas anteriores se conservan como resultado histórico de la evaluación, pero los otros dos modelos no se ofrecen en el agente.

Desde la carpeta del proyecto, con el entorno Python local y `HF_HOME` apuntando a `models/hf_cache`, se puede repetir el entrenamiento pasando la carpeta de sesion como unico argumento al script.
