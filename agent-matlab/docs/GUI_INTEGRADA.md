# GUI integrada MATLAB R2023b

Desde la raíz de ProyectoTitulacion ejecute `iniciar_proyecto`. La cabecera utiliza el logo institucional local en `assets/logo-epn-alan-turing.png`.

## Pestañas

- **Control del agente:** selecciona CSV/sesión o MyoMex en vivo, planificador, destino y seguridad. ATIM-v2 se presenta como único modelo de intención. `CSV...` abre un ensayo; `Sesion...` utiliza los ensayos válidos de una carpeta. `Preparar simulador` lo coloca como máximo al 50 %, respetando el tope. `Iniciar agente` crea una sesión incremental; `Detener` envía `S`, libera Myo y guarda el registro. La X ejecuta el mismo cierre.
- **Servidor y contexto:** elige LM Studio, Ollama o una API compatible. La lista de modelos se consulta al abrir la GUI, al cambiar de servidor/URL y al pulsar `Actualizar modelos`. El campo contiguo permite un identificador manual. Use modelos de chat con herramientas; los modelos de embeddings no sirven para controlar. La URL de Ollama predeterminada es `http://127.0.0.1:11434/v1/chat/completions`.
- **Señales sEMG:** ocho canales y envolventes RMS de 100 ms, más el promedio de envolventes. Muestra hasta 5 s de datos disponibles; reduce puntos para dibujar y se refresca al recibir ciclos mientras la pestaña está visible. Las envolventes son visualización y no cambian la entrada del modelo.
- **Historial:** decisiones, motivos, herramientas, tramas y latencias. Muestra solo los 200 ciclos recientes para limitar la carga gráfica; el CSV conserva la sesión completa. `Cargar ultimo CSV` abre el último registro nuevo `integrated_*.csv` de `logs`; los registros previos se conservan en `../../resultados/historico`.
- **Rendimiento:** presenta los últimos 100 ciclos y tiempos en milisegundos por adquisición, carga del modelo, inferencia, estado, planificación, validación, envío, feedback y total. El CSV conserva todos los ciclos. La carga del modelo suele ocurrir solo en el primer ciclo; los tiempos de espera de red aparecen en planificación.

## Planificación y seguridad

**Validado** son reglas MATLAB. Una intención distinta de reposo debe superar la confianza mínima y repetirse el número de votos configurado. Entonces se solicita `move_hand`; en otro caso se usa `hold_position`.

**LLM remoto** recibe la intención autorizada y un contexto compacto para elegir la herramienta; MATLAB conserva la validación de posiciones y límites. La GUI utiliza `parfeval(backgroundPool,...)`, con una sola solicitud pendiente. MATLAB conserva el control del temporizador mientras espera; cuando llega la respuesta vuelve a clasificar una ventana nueva del Myo y retiene si la intención cambió o la confianza cayó. Detener cancela la solicitud pendiente. La inferencia remota puede seguir tardando segundos.

La captura ya no se incrusta en esta GUI. Se abre por separado con `iniciar_captura` desde la raíz del proyecto. Desconecte el Myo de esa ventana antes de iniciar una sesión viva del agente.

En ambos modos, MATLAB aplica velocidad máxima, límites por actuador y cierre máximo. Un tope de 60 % permite recorrer desde abierta hasta el 60 % del recorrido calibrado. Si ya está más cerrada, se impide cerrar más y se permite abrir gradualmente. Una orden sin cambios efectivos se convierte en `S`.

## Indicadores

Los cuatro indicadores de cabecera muestran la última comprobación de LLM, simulador, prótesis y el estado de conexión Myo conocido por la aplicación. `Probar conexiones` consulta simulador y prótesis HTTP. Myo se actualiza al cambiar de pestaña e iniciar/finalizar ciclos. No constituyen un monitor continuo de latido de red.

## Datos y hardware

La reproducción de sesión usa `manifest.csv` y filtra `usable=1` e `interrupted=0`. No une ventanas de distintos ensayos: reinicia votos y envía `S` entre ellos. En Myo en vivo toma la ventana más reciente y espera al siguiente ciclo si todavía no hay 40 muestras nuevas.

ATIM-v2 es el único modelo de intención disponible en el control. La salida física está deshabilitada por defecto. E carece de encóder y se mantiene fijo en modo físico. Las etiquetas actuales describen consignas humanas; no son mediciones sincronizadas de posición.
