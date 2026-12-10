# Agente integrado de apertura y cierre

La entrada recomendada es `iniciar_proyecto` desde la raíz del repositorio. `start_integrated_gui` crea la GUI y `agent_control_session` ejecuta ciclos incrementales con un temporizador. `run_time_llm(c)` ofrece la ruta de consola; la consulta LLM asíncrona está implementada en la sesión de la GUI. La captura se abre por separado con `iniciar_captura`.

## Datos e inferencia

La fuente puede ser un CSV, una carpeta de sesión o Myo en vivo mediante MyoMex. Se usan ventanas recientes de 40 × 8 muestras a 200 Hz. El modelo de intención es el clasificador Time-LLM, cuyo checkpoint es `time_llm_direction.pt`. En MATLAB R2023b se carga una vez mediante el entorno local Python 3.10 y PyTorch. La señal usa la representación normalizada de entrenamiento; añadir filtros nuevos exige evaluación o reentrenamiento.

La predicción es −1 abrir, 0 reposo o +1 cerrar y una probabilidad softmax. MATLAB exige confianza y votos consecutivos. Esta probabilidad no está calibrada como garantía de acierto.

## Planificadores y herramientas

- **Validado (reglas):** MATLAB convierte la intención autorizada en `move_hand` o `hold_position`. Cierra siempre hasta el tope configurado; no adapta el grado a la tarea. Sirve como línea base.
- **LLM con herramientas (agente propuesto):** LM Studio, Ollama o una API compatible reciben la intención (abrir o cerrar), su confianza, los **niveles permitidos** escritos en el contexto de la GUI (por defecto: abierta 0 %, media 50 %, cerrada 100 %) y el porcentaje de cierre de cada dedo junto con su media. El LLM elige el siguiente nivel en la dirección de la intención y llama exactamente a una herramienta:
  - `cierre()`: ir al nivel cerrado (100 %).
  - `apertura()`: ir al nivel abierto (0 %).
  - `flexion(grado)`: ir a un nivel intermedio, por ejemplo 50 %.
  - `mantener_posicion()`: retener.
  - `leer_codificadores()`: solo se ofrece con `llm_state_in_prompt=false`. MATLAB responde con el porcentaje de cierre leído y repite la consulta una vez (`llm_max_tool_rounds=2`).

El LLM decide **hasta qué nivel** cerrar o abrir; la **dirección** la fija siempre el clasificador sEMG.

**Un objetivo por gesto** (`llm_latch_per_gesture=true`, archivo `agent_gesture_latch.m`): el LLM se consulta al iniciar cada gesto. Mientras la intención se mantiene, se reutiliza ese objetivo sin nuevas consultas, de modo que la mano se detiene en el nivel elegido aunque la contracción continúe. El objetivo se libera al confirmar reposo (tantos votos de reposo como `required_votes`), al invertir la dirección o, si la contracción se mantiene con el nivel ya alcanzado durante `level_dwell_cycles` ciclos (5, ~1 s), para pedir el siguiente nivel: una contracción corta se detiene en el nivel siguiente y una sostenida sigue avanzando, con una pausa en cada nivel.

Con Myo en vivo, cuando llega la respuesta del LLM se vuelve a clasificar la ventana más reciente. La orden se cancela solo si el clasificador lee **con confianza** (≥ `min_confidence`) otra intención; una lectura contraria con confianza baja se trata como ruido. Ese descarte no activa la pausa de reintento, reservada para fallos del LLM. Ejemplo con los niveles por defecto: cerrar (0 → 50 %), relajar, cerrar (50 → 100 %), abrir (100 → 50 %), relajar, abrir (50 → 0 %). Esto también reduce la latencia, porque el LLM se consulta una vez por gesto y no en cada ciclo. Los niveles se cambian escribiendo otros en el contexto, por ejemplo `abierta 0 %, 25 %, 50 %, 75 %, cerrada 100 %`. Una herramienta contraria a la intención, un grado fuera de 0–100, varias herramientas o una herramienta desconocida producen retención. El modelo no recibe comandos de firmware ni sEMG cruda. En la GUI la petición usa `parfeval(backgroundPool,...)`.

Solo existe una solicitud remota pendiente. Al responder, si la fuente es Myo, se exige una ventana nueva y se reclasifica la intención reciente. Si cambió o perdió confianza, se mantiene posición. Al detener se cancela la solicitud pendiente y se envía `S`.

La validación final (`agent_validate_tool`) traduce `move_hand` y `set_flexion` a una trama A–F. Cada ciclo avanza como máximo `velocidad × periodo × recorrido` por actuador, solo en la dirección autorizada, sin superar el cierre máximo ni el grado pedido. Si el grado ya se alcanzó, envía `S`. Los estados intermedios se obtienen al acumular estos pasos; no son clases de porcentaje entrenadas.

## Movimiento continuo y retroalimentación

La GUI usa solo el **modo continuo**: abierta 0 % y cerrada 100 % (o el tope de cierre configurado). El LLM elige `cierre()` o `apertura()` al empezar cada gesto y la mano avanza mientras dure la contracción, igual que el planificador validado; al relajar se detiene donde esté. Los niveles intermedios (paradas) se retiraron de la GUI. El servidor LLM puede ser local (LM Studio) o remoto (ver `LLM_REMOTO.md`).

Cada consulta incluye `previous`: el resultado **medido** de la última decisión del LLM que se ejecutó (`decision`, `target_pct`, `closure_pct` leído de los encóderes —o la posición calculada en el simulador— y `reached`). Así el LLM recibe en el prompt la retroalimentación de la mano (Figura 1 del plan). Las reglas no cambian: `previous` es contexto. La ruta de consola `run_time_llm` no envía `previous`.

## Métricas de cada sesión

Cada sesión (CSV o Myo en vivo) escribe `logs/integrated_<fecha>.csv` con una fila por ciclo: intención, confianza, votos, herramienta y llamada legible (`flexion(grado=50)`), motivo, cierre antes y después (%), nivel objetivo, si se reutilizó el objetivo del gesto, tiempo desde el inicio y la latencia de cada etapa (adquisición, inferencia, estado, planificación, LLM, validación, envío y feedback). El archivo se **guarda cada 25 ciclos** (`autosave_every_cycles`) y al terminar, también si la sesión termina con error; si está abierto en Excel, se avisa y se reintenta.

Al terminar se escribe además `integrated_<fecha>_resumen.json` (`agent_session_summary.m`) con:
- intenciones autorizadas, movimientos, retenciones y cambios de dirección;
- consultas al LLM: válidas, inválidas, tiempo agotado, no disponible y objetivos reutilizados;
- latencias: mediana y p95 del ciclo, inferencia y LLM, y carga del modelo;
- objetivos de nivel solicitados y alcanzados (±3 puntos);
- acierto frente a la consigna, solo al reproducir CSV;
- un **veredicto**: `FUNCIONA`, `FUNCIONA CON OBSERVACIONES` o `NO FUNCIONA`, con el motivo. Se considera que no funciona si el clasificador nunca autoriza, si la mano no se mueve habiendo intención, si más del 10 % de las consultas al LLM se agotan o si menos del 90 % de sus respuestas son válidas. Alcanzar menos del 80 % de los objetivos o un ciclo lento se reporta como observación.

La GUI muestra el veredicto en la barra de estado y en la pestaña Historial.

## Actuación y feedback

El simulador recibe `POST /api/command` y MATLAB consulta `GET /api/state`. Su feedback es una posición calculada. La prótesis HTTP usa `/cmd?c=...` y `/status`; A, B, C, D y F se apoyan en encóderes, mientras E se mantiene por carecer de encóder físico. No existe control de fuerza medido. El hardware está deshabilitado por defecto y sus límites requieren validación en el dispositivo.

La sesión registra predicción, confianza, motivo, herramienta, argumentos, trama, posiciones antes/después y tiempos de adquisición, carga del modelo, inferencia, estado, planificación, validación, envío, feedback y ciclo completo en `logs`. La GUI muestra estos tiempos en Rendimiento y el recorrido como `(posición − mínimo)/(máximo − mínimo) × 100`.

## Estado experimental

El clasificador Time-LLM se entrenó con datos de un participante y una sesión. Las etiquetas se basan en instrucciones visuales, no en mediciones de movimiento sincronizadas. Las métricas y limitaciones están en `TIME_LLM.md`. Las consultas remotas dependen de la velocidad del modelo servido y no garantizan seguimiento continuo de 200 ms. Los registros previos a la depuración están en `../../resultados/historico`.
