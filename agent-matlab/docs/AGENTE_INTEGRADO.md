# Agente integrado de apertura y cierre

La entrada recomendada es `iniciar_proyecto` desde la raíz del repositorio. `start_integrated_gui` crea la GUI y `agent_control_session` ejecuta ciclos incrementales con un temporizador. `run_time_llm(c)` ofrece la ruta de consola; la consulta LLM asíncrona está implementada en la sesión de la GUI. La captura se abre por separado con `iniciar_captura`.

## Datos e inferencia

La fuente puede ser un CSV, una carpeta de sesión o Myo en vivo mediante MyoMex. Se usan ventanas recientes de 40 × 8 muestras a 200 Hz. El único modelo activo es ATIM-v2, cuyo checkpoint es `time_llm_direction_v2.pt`. En MATLAB R2023b se carga una vez mediante el entorno local Python 3.10 y PyTorch. La señal usa la representación normalizada de entrenamiento; añadir filtros nuevos exige evaluación o reentrenamiento.

La predicción es −1 abrir, 0 reposo o +1 cerrar y una probabilidad softmax. MATLAB exige confianza y votos consecutivos. Esta probabilidad no está calibrada como garantía de acierto.

## Planificadores y herramientas

- **Validado:** reglas MATLAB convierten la intención autorizada en `move_hand` o `hold_position`.
- **LLM remoto:** LM Studio, Ollama o una API compatible reciben intención, posición, límites y esquemas de herramientas. El modelo no recibe comandos de firmware y no reclasifica directamente sEMG. En la GUI la petición usa `parfeval(backgroundPool,...)`.

Solo existe una solicitud remota pendiente. Al responder, si la fuente es Myo, se exige una ventana nueva y se reclasifica la intención reciente. Si cambió o perdió confianza, se mantiene posición. Al detener se cancela la solicitud pendiente y se envía `S`.

La validación final calcula pasos desde la posición actual, limita velocidad y cierre máximo por actuador y rechaza herramientas, direcciones o valores inválidos. Los estados intermedios surgen al integrar estos pasos; no son clases de porcentaje entrenadas.

## Actuación y feedback

El simulador recibe `POST /api/command` y MATLAB consulta `GET /api/state`. Su feedback es una posición calculada. La prótesis HTTP usa `/cmd?c=...` y `/status`; A, B, C, D y F se apoyan en encóderes, mientras E se mantiene por carecer de encóder físico. No existe control de fuerza medido. El hardware está deshabilitado por defecto y sus límites requieren validación en el dispositivo.

La sesión registra predicción, confianza, motivo, herramienta, argumentos, trama, posiciones antes/después y tiempos de adquisición, carga del modelo, inferencia, estado, planificación, validación, envío, feedback y ciclo completo en `logs`. La GUI muestra estos tiempos en Rendimiento y el recorrido como `(posición − mínimo)/(máximo − mínimo) × 100`.

## Estado experimental

El modelo v2 se entrenó con datos de un participante y una sesión. Las etiquetas se basan en instrucciones visuales, no en mediciones de movimiento sincronizadas. Las métricas y limitaciones están en `TIME_LLM_V2.md`. Las consultas remotas dependen de la velocidad del modelo servido y no garantizan seguimiento continuo de 200 ms. Los registros previos a la depuración están en `../../resultados/historico`.
