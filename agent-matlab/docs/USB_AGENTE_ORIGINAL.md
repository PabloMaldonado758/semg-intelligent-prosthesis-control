# Agente por USB con el firmware original intacto

La implementacion vigente NO requiere cargar ni modificar firmware. MATLAB abre
un unico puerto COM para recibir el texto existente y enviar comandos originales.
El monitor Python sigue siendo una herramienta pasiva independiente; no es el
agente y debe cerrarse para liberar COM13 antes de iniciar MATLAB.

## Flujo

Myo en vivo -> clasificador -> move_hand/hold_position -> validacion MATLAB ->
filtro de objetivos -> COM USB -> firmware existente. El feedback vuelve por el
mismo puerto y entra en `agent_read_state`, utilizado por `agent_control_session`.

`agent_usb_transport` recibe bytes sin bloquear esperando lineas parciales.
`agent_usb_parse_line` ensambla las dos lineas de posiciones originales. Se
conservan las cuentas crudas de A/B/C/D/F, incluidos negativos. E es la consigna
reportada por el firmware, NO una medicion independiente del servo.
No se convierten cuentas en grados ni se ocultan lecturas por la seleccion.

## Comandos y seleccion

Solo se transmiten S o posiciones numericas A..F con salto de linea a 115200.
No se envian ARM, MASK, ZERO, CLEAR, STATUS, X, gestos ni mensajes de protocolo.
El nombre interno de la operacion `arm` es autorizacion LOCAL, no un comando
del firmware. Requiere la casilla de salida fisica y un origen Myo en vivo.

Al comenzar la sesion se intenta S global para cancelar objetivos anteriores.
Despues, si el agente genera `A300,B275,C300,D275,E65,F200` y solo se seleccionan
A y C, al cable sale `A300,C300`. E permanece fuera de las ordenes automaticas.
Los registros del agente guardan la trama filtrada realmente solicitada al puerto.
La seleccion queda fija durante la sesion: detener antes de cambiar dedos.

Esto es un FILTRO DE OBJETIVOS NUEVOS. No es deshabilitacion electrica individual,
no comprueba PWM ni cancela objetivos enviados por otro controlador. S afecta a
todos los motores segun el firmware existente. No usar simultaneamente el movil
Bluetooth, otros terminales ni otros emisores de ordenes durante la prueba.

Los objetivos se validan con Tabla 5: A 0..600, B 0..550, C 0..600, D 0..550,
E 0..130, F 0..400. Un encoder seleccionado fuera de su rango bloquea el inicio o
la orden; no se recorta la lectura ni se envia X para esconder una referencia
incorrecta. Verificar referencia y recorrido fisicos antes de mover. Las cuentas
negativas pueden leerse, pero no se convierten automaticamente en objetivos.

El firmware incluido tiene zona muerta: A/B/C/D solo actuan con error absoluto
mayor que 20 cuentas, y F con diferencia mayor que 30. El objetivo se calcula
desde el feedback, por lo que repetir C12 mientras C=0 no acumula recorrido.
Por ejemplo, 10 %/s con periodo 0.2 s produce 12 cuentas para C: no supera
su zona muerta. El preflight rechaza ahora ese ajuste antes de transmitir.
Con 20 %/s el paso nominal de C es 24 cuentas, siempre limitado por cierre
maximo y rangos. Esto solo supera el umbral de activacion del codigo; no
garantiza movimiento, alimentacion, PWM suficiente ni exactitud mecanica.
No se incrementan objetivos automaticamente para vencer friccion o zona muerta.

## Feedback y limites de confirmacion

El formato original no trae ACK estructurado, secuencia ni tiempo de adquisicion.
Una escritura correcta en COM NO confirma recepcion, aceptacion o llegada al
objetivo. El estado indica `command_acknowledged=false`; el transporte devuelve
`acknowledged=false`. El movimiento se observa en las siguientes lecturas.
Sin identificadores no puede asociarse inequívocamente una lectura con una orden.

La telemetria original llega aproximadamente cada 500 ms. El PC admite una edad
de recepcion maxima de 1.25 s y espera hasta 0.8 s al pedir estado. La edad es
de recepcion/procesamiento en el PC, no de adquisicion en el dispositivo. Despues
de una pausa prolongada se descarta el buffer para esperar una muestra nueva.
Al transmitir movimiento no se espera feedback adicional fuera del plazo.

Ante feedback caducado, error USB, mensaje de reinicio reconocido o perdida de
Myo, el PC intenta S, cierra la conexion y requiere iniciar otra sesion. No todos
los reinicios pueden detectarse porque el formato no incorpora contador de
arranque. No existe reconexion ni rearme automaticos.

NO hay watchdog remoto añadido: si el PC se bloquea, se desconecta el cable o S
no llega, el firmware puede conservar un objetivo. El software tampoco añade
limites PWM, corriente o fuerza dentro del ESP32. La prueba requiere banco y
corte fisico de potencia accesible. Abrir COM puede reiniciar la placa y provocar
acciones de su firmware; ninguna lectura pasiva impide ese comportamiento.

## Tool calling

Validado selecciona directamente move_hand/hold_position. LLM conserva el tool
calling con LM Studio/Ollama y requiere Parallel Computing Toolbox para la GUI.
Antes de esperar una respuesta remota se intenta S y se sigue leyendo feedback.
Al terminar se revalida la intencion Myo mas reciente y el estado antes de mover.
El LLM no obtiene acceso al puerto ni decide que dedos estan habilitados.

## Primera conexion desde MATLAB

En Control del agente, el boton **Validar Myo** comprueba el brazalete sin abrir
el puerto de la protesis ni iniciar clasificacion o movimiento. Requiere ocho
canales y al menos 40 muestras nuevas, con progreso observado en mas de una
lectura. La sesion temporal se libera al finalizar, tambien si hay error. El
indicador muestra la validacion y su hora, no simula una conexion permanente;
Iniciar agente abre su propia sesion. Si Captura ya ocupa el Myo, desconectarlo
en esa pestana antes de realizar esta prueba independiente.

1. No cargar ningun sketch. Cerrar el monitor Python, VS Code Serial Monitor,
   Arduino Serial Monitor y emisores Bluetooth para evitar competencia.
2. Abrir MATLAB en la raiz del proyecto y ejecutar `iniciar_proyecto`.
3. En Servidor y contexto, elegir USB serial y escribir COM13 en el campo de
   direccion/puerto. Confirmar las condiciones de banco antes de abrir el COM.
4. Pulsar Leer USB / conectar. La conexion es pasiva y no envia S ni posiciones.
   Ver feedback original actualiza la lectura sin enviar consultas al firmware.
   Se debe ver el mismo A/B/C/D/F y E objetivo que en el monitor anterior.
   El progreso, resultado o error aparece al pie de la MISMA pestana Servidor y
   contexto, ademas del estado de Control del agente. Mientras espera datos los
   botones USB quedan temporalmente deshabilitados; vuelven al terminar.
5. Para control, elegir Protesis fisica, Myo en vivo y el planificador deseado.
   Seleccionar inicialmente un solo eje con referencia/rango verificados y
   configurar recorrido reducido. Todos los selectores y la salida fisica
   empiezan desactivados. E no puede seleccionarse.
6. Habilitar salida fisica y pulsar Iniciar agente solo cuando este preparado
   para el movimiento. Esta accion autoriza el intento S inicial y los comandos
   de posicion posteriores. Detener intenta S y cierra el COM; no acredita una
   parada fisica ni corta la potencia.

El simulador y sus endpoints no se cambiaron. Los filtros de dedos se aplican
solo al destino fisico. CSV no se permite como origen de una sesion fisica USB.

## Pruebas sin hardware

`addpath('scripts'); verificar_control_usb` usa un puerto simulado con texto
original. Comprueba parser, filtro parcial, feedback de ejes no seleccionados,
comandos permitidos, ausencia de ACK ficticio, perdida de datos y regresion del
simulador. No abre ningun puerto real. La prueba fisica sigue pendiente.
# Diagnóstico de una interrupción USB

En un fallo, el transporte intenta `S`, cierra el puerto y guarda un archivo
`usb_error_FECHA_HORA.json` junto al CSV de sesión (normalmente `agent-matlab/logs`).
La interfaz muestra la ruta y marca la sesión física como interrumpida.
El diagnóstico conserva el error original, última trama escrita, número de
muestras completas, edad del último feedback y las últimas 60 líneas recibidas.
Un error al liberar un dispositivo retirado por Windows ya no oculta la causa
original. Los diagnósticos de pruebas identifican `simulated_transport=true`.

`HandiUSB:Restart` significa que se recibió una línea de arranque del ESP32;
`HandiUSB:FeedbackTimeout` indica ausencia de dos líneas de encoders recientes.
Un timeout por sí solo no demuestra que se desconectara el cable. Las líneas
`PC: lectura retrasada` y `PC: exceso de datos pendientes` distinguen descartes
locales del buffer. Otros errores del controlador serial conservan su mensaje.

No hay reconexión ni reanudación de movimientos automáticas. Tras una falla,
detener la prueba y revisar el diagnóstico antes de reconectar explícitamente.
El intento de `S` no garantiza una parada física si el enlace se perdió; el
firmware original no proporciona ACK ni watchdog de comunicación.

