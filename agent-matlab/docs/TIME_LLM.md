# Adaptacion Time-LLM para direccion de mano

El modelo conserva parches temporales de sEMG, reprogramacion por atencion a prototipos de texto, un prompt de estadisticas y las dos primeras capas congeladas de DistilGPT-2. Para esta tarea de clasificacion se agrego una rama pequena con cinco caracteristicas por canal (MAV, RMS, longitud de onda, cruces por cero y cambios de pendiente). Los logits de esa rama se suman a los del adaptador Time-LLM. Es una **adaptacion para clasificacion**, no el modelo de pronostico original del articulo [Time-LLM](https://arxiv.org/abs/2310.01728).

## Evaluacion

- Sesion: `dataset/P001/20261028_125439`.
- Repeticiones 1-3: seleccion de epocas; repeticion 4: validacion; repeticiones 1-4: entrenamiento final; repeticion 5: prueba reservada.
- En la prueba, 33/34 ventanas de movimiento correctas (97,1 %) y 79/80 ventanas totales correctas (98,8 %).
- Ablacion sin la rama de caracteristicas (solo adaptador Time-LLM): 19/34 movimientos (55,9 %). Linea base: 32/34 (94,1 %) bajo la misma particion de prueba.
- Con confianza minima 0,5, 32/34 ventanas de movimiento superaron el umbral; la regla de tres votos autorizo 20 ordenes en las ventanas de prueba validas. El resto se retuvo por seguridad o por ser una transicion corta.

La prueba incluye la segunda mitad del ensayo inicial de reposo, mientras la primera mitad se uso para entrenar; por ello la exactitud de reposo no mide generalizacion entre sesiones. Todos los datos son de un participante y una sesion. Falta evaluar con sesiones nuevas y Myo en vivo antes de considerar la protesis fisica.

## Archivos y reproduccion

- Entrenamiento: `python/train_time_llm.py`.
- Checkpoint: `dataset/P001/20261028_125439/analysis/time_llm_direction.pt`.
- Metricas y predicciones: `time_llm_metrics.json` y `time_llm_predictions.csv` en la misma carpeta.
- Evaluacion de confianza y votos: `python/evaluate_policy.py`.
- El modelo en ejecución se denomina **clasificador Time-LLM** y es el único modelo de intención del proyecto. La ablación y la línea base se conservan solo como referencia de evaluación; no se ofrecen en el agente.

Desde la carpeta del proyecto, con el entorno Python local y `HF_HOME` apuntando a `models/hf_cache`, se puede repetir el entrenamiento pasando la carpeta de sesion como unico argumento al script.

## Entrenamiento con n usuarios

`python/train_time_llm_usuarios.py` (o, desde MATLAB, `entrenar_time_llm_usuarios`) junta todas las sesiones de `dataset/<participante>/<sesion>/` y evalúa siempre con datos que el modelo no vio.

| Modo | Cuándo se elige solo | Qué mide |
|---|---|---|
| `loso` | 2 o más participantes | Deja fuera a un participante completo en cada pliegue: generalización a personas nuevas |
| `sesiones` | 1 participante con 2 o más sesiones | Deja fuera una sesión completa: cambio entre días o posturas |
| `fijo` | Con `--prueba` (y opcional `--validacion`) | División final por participante para la tesis |
| `interna` | Una sola sesión | Repeticiones 1–3 entrenan, 4 valida y 5 prueba, como `train_time_llm.py` |

- **Épocas:** se eligen con la repetición 4 de los datos de entrenamiento, o con los participantes de `--validacion` en modo fijo. Se conservan los pesos de la mejor época, con paciencia de 4.
- **Normalización:** se calcula solo con los datos de entrenamiento de cada pliegue.
- **Ablación:** se comparan tres variantes en los mismos pliegues: `combinado` (el modelo de la GUI), `solo_time_llm` y `solo_caracteristicas`.
- **Métricas:** recall macro por ventana de 200 ms, acierto en ventanas de movimiento y acierto por segmento. Este último es el voto mayoritario de las ventanas de cada gesto, parecido a los votos de la GUI.
- **Sesiones omitidas automáticamente:** las de protocolo anterior, sin `session_info.json`, salvo que se pida `--incluir-protocolo-anterior`; las de menos de 8 tomas de gesto; y las carpetas que empiezan por `_` (por ejemplo `dataset/_descartadas/`).
- **Resultados:** se guardan en `resultados/time_llm_usuarios/<fecha>/`: `resumen.md`, `resumen.json`, `pliegues.csv`, `predicciones.csv`, `configuracion.json` y `registro.txt`.
- **Modelo final:** con `--modelo-final` se guarda `time_llm_direction.pt`, entrenado con todas las sesiones y con el mismo formato que usa la GUI. **No reemplaza** el modelo en uso: para probarlo en vivo, cambie `c.model_file` en `time_llm_config.m`.

Ejemplos desde MATLAB:

```matlab
entrenar_time_llm_usuarios('IncluirProtocoloAnterior',true)   % hoy: sesion vieja vs nueva de P001
entrenar_time_llm_usuarios()                                    % con varios participantes: loso
entrenar_time_llm_usuarios('Modo','fijo','Validacion','P008','Prueba','P009,P010','ModeloFinal',true)
```

Cada pliegue del Time-LLM puede tardar varios minutos en CPU. Para una prueba rápida use `'Variantes','solo_caracteristicas'` o `'Variantes','combinado'`.

### GUI de entrenamiento

`python/gui_entrenamiento.py` es una ventana de Python (solo tkinter, sin dependencias nuevas) para no escribir comandos. Desde MATLAB se abre con `abrir_entrenamiento_gui`. También se puede abrir con el Python del proyecto: `python gui_entrenamiento.py`.

1. **Datos:** lista cada participante con sus sesiones, número de gestos, tomas débiles, activación mediana y estado: *Lista*, *Protocolo anterior* (sin marcar por defecto) o *Pocas tomas* (no se puede marcar).
2. **Evaluación:** modo (automático, dejar fuera una persona, dejar fuera una sesión, división fija o interna), las variantes a comparar, las épocas, la paciencia y el modelo final. En división fija se marcan los participantes de validación y de prueba. La ventana avisa si la combinación no es válida.
3. **Ejecución:** muestra el plan (rondas × variantes), Iniciar y Detener, la barra de progreso, la época actual y el registro. El entrenamiento corre en un proceso aparte con `train_time_llm_usuarios.py`, así que la ventana no se congela.
4. **Resultados:** al terminar dibuja barras con media ± desviación de recall macro, acierto en movimiento y acierto por gesto para cada variante, y la matriz de confusión de la variante elegida. Tiene botones para abrir la carpeta y el `resumen.md`. Con *Ver resultados anteriores…* se carga cualquier carpeta de `resultados/time_llm_usuarios/`.
