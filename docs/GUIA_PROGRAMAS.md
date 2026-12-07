# Guía de programas del proyecto

Esta guía describe el código propio del repositorio. `vendor/MyoMex` y `simulator-prosthesis/static/vendor/three` son dependencias de terceros: se conservan completos con sus licencias, pero no se atribuyen al proyecto. Los archivos `.md`, imágenes, CSS, HTML, manifiestos y listas de dependencias se describen por carpeta; no son programas ejecutables.

## Ciclo principal

1. `iniciar_captura.m` abre la captura independiente. `dataset_gui.m` obtiene ocho canales del Myo y guarda tomas revisadas.
2. `train_time_llm.py` aprende intención de abrir, cerrar o reposar a partir de parches temporales y características. Es el clasificador Time-LLM del proyecto; el checkpoint privado no se distribuye.
3. `iniciar_proyecto.m` abre el agente. `agent_control_session.m` o su GUI reciben ventanas sEMG, llaman a la inferencia y proponen una herramienta.
4. `agent_validate_tool.m` limita la orden. `agent_send_frame.m` la envía al simulador o al transporte configurado. `agent_read_state.m` recupera feedback.

## Entradas y configuración MATLAB

| Programa | Qué hace |
| --- | --- |
| `iniciar_proyecto.m` | Añade rutas, comprueba el entorno Python y abre la GUI de control. |
| `iniciar_captura.m` | Añade solo rutas de adquisición y abre la GUI de captura, sin Python ni Docker. |
| `agent-matlab/time_llm_config.m` | Define fuente, checkpoint, modelo LLM, límites y destino. Contiene rutas relativas al proyecto para la sesión de ejemplo. |
| `agent-matlab/project_python.m` | Devuelve el ejecutable Python detectado por project_paths. |
| `agent-matlab/project_paths.m` | Detecta una vez Python (torch, transformers) y la caché de DistilGPT-2, guarda las rutas en config_local.json y las reutiliza en cada sesión. |
| `agent-matlab/start_integrated_gui.m` | Construye las pestañas de control, servidor, señales e historial; coordina inicio, detención y visualización. |
| `agent-matlab/run_time_llm.m` | Ejecuta el agente desde consola para una configuración dada. |

## Adquisición independiente

| Programa | Qué hace |
| --- | --- |
| `agent-matlab/start_dataset_capture.m` | Abre la ventana de adquisición. |
| `agent-matlab/acquisition/dataset_config.m` | Configura participante, brazo, conjunto, frecuencia nominal, repeticiones y carpeta de salida. |
| `agent-matlab/acquisition/build_capture_protocol.m` | Ordena reposo inicial, abrir, cerrar e inversiones de dirección con sus duraciones. |
| `agent-matlab/acquisition/setup_myo_mex.m` | Comprueba y añade al path la instalación local de MyoMex. |
| `agent-matlab/acquisition/connect_myo_mex.m` | Crea la conexión MyoMex con el brazalete. |
| `agent-matlab/acquisition/dataset_gui.m` | Presenta las ocho señales, consignas y tiempo; permite iniciar, detener, repetir y guardar manualmente. |
| `agent-matlab/acquisition/format_myo_trial.m` | Convierte muestras y tiempos a tabla y calcula indicadores básicos de calidad. |
| `agent-matlab/acquisition/save_manual_trial.m` | Escribe CSV, MAT y JSON de la toma aceptada; devuelve la fila del manifiesto. |
| `agent-matlab/acquisition/participant_form.m` | Ficha del participante antes de conectar: código sugerido, colocación del Myo, datos no identificativos y consentimiento obligatorio. |
| `agent-matlab/acquisition/trial_activation.m` | Relación de activación de una toma (RMS del gesto / RMS del reposo) para detectar gestos débiles. |
| `agent-matlab/assets/gestos/generar_gifs_gestos.py` | Genera las animaciones GIF de cada gesto (vista lateral, codo a 90°, Myo en la cara externa) que muestra la GUI de captura; duraciones iguales a dataset_config.m. |

El CSV guarda señales y etiquetas de **consigna**, no flexión medida. `session_info.json` y `manifest.csv` guardan el código del participante y el conjunto. Nombre, contacto, autorización firmada y relación código-persona deben permanecer fuera de Git.

## Inferencia, decisión y feedback MATLAB

| Programa | Qué hace |
| --- | --- |
| `agent-matlab/load_replay_trials.m` | Lee un CSV o una sesión y forma ventanas para reproducir tomas. |
| `agent-matlab/analysis/predict_direction_time_llm.m` | Pasa la ventana a Python/PyTorch y recibe dirección, confianza y latencia. |
| `agent-matlab/agent_control_session.m` | Mantiene estado del ciclo, ventanas, predicciones, órdenes y registro. |
| `agent-matlab/agent_confirm_live_intent.m` | Revalida la intención de Myo después de una respuesta LLM tardía. |
| `agent-matlab/agent_select_tool.m` | Aplica el planificador validado o consulta al LLM (apertura, cierre, flexion(grado), mantener_posicion, leer_codificadores) y traduce su respuesta a una herramienta interna. |
| `agent-matlab/agent_session_summary.m` | Resume una sesión (decisiones, consultas al LLM, latencias, objetivos alcanzados) y emite el veredicto; se guarda como *_resumen.json junto al CSV. |
| `agent-matlab/agent_llm_request.m` | Prepara la petición, el contexto de la tarea, el % de cierre de cada dedo y los esquemas de herramientas según la intención. |
| `agent-matlab/agent_lmstudio_prepare.m` | Configura LM Studio desde MATLAB (API REST v1): carga el modelo con contexto corto, Flash Attention y caché KV en GPU, y descarga los demás LLM. |
| `agent-matlab/agent_gesture_latch.m` | Mantiene un nivel objetivo por gesto en modo LLM; lo libera al confirmar reposo o al invertir la dirección. |
| `agent-matlab/agent_llm_probe.m` | Comprueba disponibilidad y respuesta del servidor LLM. |
| `agent-matlab/agent_list_llm_models.m` | Consulta los identificadores de modelos servidos. |
| `agent-matlab/agent_probe_endpoint.m` | Comprueba un endpoint de simulador o prótesis. |
| `agent-matlab/agent_validate_tool.m` | Rechaza argumentos inválidos y convierte move_hand y set_flexion en pasos acotados por velocidad, dirección, grado pedido y cierre máximo. |
| `agent-matlab/agent_actuator_enabled.m` | Consulta la habilitación de cada actuador físico. |
| `agent-matlab/agent_read_state.m` | Lee posiciones y antigüedad del feedback del destino. |
| `agent-matlab/agent_send_frame.m` | Envía una trama validada al simulador o al hardware. |
| `agent-matlab/agent_hardware_preflight.m` | Revisa condiciones de conexión y seguridad antes de habilitar salida física. |
| `agent-matlab/validate_myo_connection.m` | Comprueba la conexión Myo sin ejecutar control de movimiento. |

El LLM remoto elige una herramienta a partir de intención y estado; no sustituye al clasificador de sEMG ni a la validación final. En la ruta validada, las reglas MATLAB eligen `move_hand` o `hold_position` sin otro LLM.

## Transporte USB y diagnóstico de hardware

| Programa | Qué hace |
| --- | --- |
| `agent-matlab/agent_usb_transport.m` | Abre, consulta y cierra la comunicación serial USB. |
| `agent-matlab/agent_usb_parse_line.m` | Interpreta la telemetría textual recibida por serial. |
| `agent-matlab/agent_usb_decode.m` | Convierte una línea USB en datos estructurados. |
| `agent-matlab/agent_usb_filter_frame.m` | Quita o retiene comandos según actuadores habilitados. |
| `agent-matlab/hardware/usb_diagnostic_session.m` | Coordina consultas al firmware USB de diagnóstico. |
| `agent-matlab/hardware/decode_usb_diagnostic.m` | Valida y decodifica sus respuestas. |
| `scripts/usb_reader/monitor.py` | Monitor pasivo del puerto serie; no transmite órdenes. |
| `scripts/usb_reader/telemetry.py` | Analiza líneas de telemetría del firmware original. |
| `scripts/iniciar_lector_usb.ps1` | Lanza el monitor USB desde PowerShell. |
| `scripts/preparar_usb_control.ps1` | Copia el sketch y drivers a una carpeta de compilación local. |
| `scripts/preparar_usb_diagnostico.ps1` | Prepara el sketch de diagnóstico de banco. |
| `scripts/probar_usb_diagnostico.m` | Ejecuta una lectura de diagnóstico por puerto serial. |
| `scripts/verificar_usb_diagnostico.m` | Prueba el decodificador y archivos del diagnóstico. |
| `scripts/verificar_usb_original_gui.m` | Comprueba integración de telemetría USB original con la GUI. |
| `scripts/verificar_control_usb.m` | Prueba reglas de transporte y control con dobles de prueba. |

## Análisis, entrenamiento y evaluación

| Programa | Qué hace |
| --- | --- |
| `agent-matlab/analysis/audit_dataset.m` | Revisa calidad de señales, etiquetas y saturación de una sesión. |
| `agent-matlab/python/time_llm_direction.py` | Define el clasificador Time-LLM (adaptador, rama de características) y su carga para MATLAB. |
| `agent-matlab/python/train_time_llm.py` | Entrena el clasificador Time-LLM y guarda checkpoint, predicciones y métricas. |
| `agent-matlab/python/train_time_llm_usuarios.py` | Entrena y evalúa el clasificador Time-LLM con n participantes (dejando fuera un participante o una sesión, o con división fija), compara las tres variantes y guarda resultados en resultados/time_llm_usuarios/. |
| `agent-matlab/entrenar_time_llm_usuarios.m` | Lanza desde MATLAB el entrenamiento con n usuarios usando el Python y la caché de DistilGPT-2 del proyecto. |
| `agent-matlab/python/gui_entrenamiento.py` | GUI de Python (tkinter) para elegir sesiones y modo de evaluación, lanzar el entrenamiento con n usuarios, seguir el progreso y ver barras y matriz de confusión. |
| `agent-matlab/python/dataset_sesiones.py` | Busca y describe las sesiones de captura (tomas, gestos débiles, activación, protocolo) sin cargar torch; la usan la GUI y el entrenamiento. |
| `agent-matlab/abrir_entrenamiento_gui.m` | Abre desde MATLAB la GUI de entrenamiento con el Python y la caché del proyecto. |
| `agent-matlab/python/evaluate_policy.py` | Evalúa umbrales y votos a partir de las predicciones del clasificador. |
| `scripts/medir_llm_remoto.m` | Mide latencia del servidor LLM. |
| `scripts/probar_time_llm_csv.m` | Reproduce 25 ventanas CSV con el clasificador Time-LLM y el simulador; obliga salida física deshabilitada y genera un registro por etapa. |
| `scripts/verificar_llm_rapido.m` | Prueba rápida de la ruta LLM con respuestas simuladas: petición, métricas, retenciones, fallos y Ollama. |
| `scripts/verificar_herramientas_flexion.m` | Prueba con respuestas simuladas las herramientas contextuales, flexion(grado), leer_codificadores, los rechazos y la equivalencia de move_hand. |
| `scripts/crear_secuencia_niveles.m` | Crea una sesión de reproducción con cierres y aperturas seguidos (ensayos reales de la repetición 5) para probar todos los niveles de la mano. |
| `scripts/verificar_validacion_myo.m` | Prueba conexión y pérdida de Myo con objetos simulados. |
| `scripts/usb_reader/test_reader.py` | Prueba el decodificador del lector USB. |
| `scripts/testsupport/MyoValidationFake.m` | Simula el gestor Myo para probar la conexión y su desconexión. |
| `scripts/testsupport/MyoValidationFakeSensor.m` | Simula datos y estado de un sensor Myo. |
| `scripts/testsupport/UsbControlFake.m` | Simula respuestas del transporte USB durante pruebas de control. |
| `scripts/testsupport/UsbOriginalFake.m` | Simula telemetría del firmware USB original. |

## Simulador HTTP y visualización

| Programa | Qué hace |
| --- | --- |
| `simulator-prosthesis/app/main.py` | Expone API HTTP, WebSocket y archivos de la página. |
| `simulator-prosthesis/app/spec.py` | Define límites, actuadores y tablas de protocolo. |
| `simulator-prosthesis/app/protocol.py` | Interpreta tramas como `A320,D180` y comandos de parada. |
| `simulator-prosthesis/app/motion.py` | Actualiza trayectorias y posiciones simuladas en memoria. |
| `simulator-prosthesis/app/__init__.py` | Marca el paquete Python. |
| `simulator-prosthesis/static/js/app.js` | Conecta la página con la API y actualiza la escena. |
| `simulator-prosthesis/static/js/anatomy.js` | Define geometría compartida de la mano. |
| `simulator-prosthesis/static/js/hand.js` | Construye la jerarquía de articulaciones y dedos. |
| `simulator-prosthesis/static/js/motion.js` | Interpola movimiento visual. |
| `simulator-prosthesis/static/js/sdf.js` | Genera superficies 3D mediante campos de distancia. |
| `simulator-prosthesis/static/js/style-human.js` | Renderiza el estilo de mano humana. |
| `simulator-prosthesis/static/js/style-robot.js` | Renderiza el estilo de prótesis robótica. |
| `simulator-prosthesis/examples/emitter.py` | Emite comandos de ejemplo desde Python. |
| `simulator-prosthesis/examples/emitter.ps1` | Emite comandos de ejemplo desde PowerShell. |
| `simulator-prosthesis/examples/curl.sh` | Prueba la API desde una terminal compatible. |
| `simulator-prosthesis/tests/test_api.py` | Prueba respuestas, estado y WebSocket de la API. |
| `simulator-prosthesis/tests/test_protocol.py` | Prueba gramática y exclusión de comandos. |

`/api/state` entrega posiciones **simuladas**; no son lecturas de los encóderes físicos.

## Firmware de referencia y utilidades

| Programa | Qué hace |
| --- | --- |
| `prosthesis-code/Handi_EPN_V3_Bluetooth.ino` | Firmware original de referencia de la mano. |
| `prosthesis-code/Handi_EPN_V3_Web.ino` | Variante histórica con interfaz web; no se carga para usar el simulador. |
| `prosthesis-code/Handi_USB_Control/Handi_USB_Control.ino` | Prototipo de control USB para pruebas de banco. |
| `prosthesis-code/Handi_USB_Diagnostico/Handi_USB_Diagnostico.ino` | Firmware de diagnóstico USB sin control de movimiento. |
| `prosthesis-code/ESP32Encoder.h` | Declara el lector de encóderes usado por los sketches. |
| `prosthesis-code/ESP32Encoder.cpp` | Implementa ese lector para ESP32. |
| `prosthesis-code/InterruptEncoder.h` | Declara el lector alternativo por interrupciones. |
| `prosthesis-code/InterruptEncoder.cpp` | Implementa la lectura alternativa por interrupciones. |
| `scripts/reparar_entorno.ps1` | Repara o prepara el entorno Python local. |
| `scripts/restaurar_recursos_locales.ps1` | Copia datos, modelos y SDK privados desde una copia local. |
| `agent-matlab/docs/generate_architecture.py` | Regenera el diagrama de arquitectura SVG/PNG. |

Los sketches alternativos y utilidades USB son material de banco, no requisitos del simulador. No se debe inferir validación eléctrica o mecánica a partir de pruebas de software.

## Archivos retirados en esta depuración

| Archivo | Motivo |
| --- | --- |
| `agent-matlab/acquisition/read_encoder_state.m` | No tenía llamadas y esperaba campos de configuración que la captura actual no define. El agente usa `agent_read_state.m`. |
| `scripts/auditar_integridad.py` | Auditaba una exportación anterior contra una carpeta de origen externa; no verificaba el funcionamiento de este repositorio. |
| `analysis/evaluate_direction_baseline.m`, `predict_direction_baseline.m`, `evaluate_temporal_policy.m`, `plan_continuous_step.m`, `run_continuous_simulator.m` y `emg_features.m` | Pertenecían a la línea base clásica retirada del agente. Las cifras de comparación publicadas permanecen como registro histórico. |
| `tests/test_confirm_live_intent.m`, `tests/MockMyo.m` y `scripts/verificar_llm_poll.m` | Dependían del checkpoint de la línea base y no probaban el modelo activo. |

Las dependencias vendorizadas, pruebas y firmware histórico permanecen porque tienen licencia propia, referencias o uso de diagnóstico. El README principal señala el flujo vigente y evita confundirlos con el arranque normal.
