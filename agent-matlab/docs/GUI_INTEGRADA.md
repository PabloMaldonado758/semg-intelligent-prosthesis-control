# GUI integrada MATLAB R2023b

Desde la raíz de ProyectoTitulacion ejecute `iniciar_proyecto`. La cabecera utiliza el logo institucional local en `assets/logo-epn-alan-turing.png`.

## Pestañas

- **Control en vivo:** a la izquierda, una barra lateral con la fuente (CSV, sesión o MyoMex), la decisión (planificador, confianza, votos), la seguridad (cierre máximo, velocidad, destino) y las acciones (Iniciar, Detener y guardar, Validar Myo, Simulador al 50 %, Abrir simulador 3D). A la derecha, el panel en vivo:
  - indicadores de ciclos, movimientos, retenciones, consultas al LLM, ciclo mediano y acierto frente al CSV (o MAV con Myo en vivo);
  - tarjeta **Intención detectada**: abrir, reposo o cerrar, con barra de confianza, umbral y votos;
  - tarjeta **Nivel de la mano**: cierre medio actual, objetivo del gesto y estado (moviendo, retenida, objetivo alcanzado);
  - tarjeta **Llamada de herramienta**: `cierre()`, `apertura()`, `flexion(grado=…)` o `mantener_posicion()`, con su origen (LLM y latencia, objetivo reutilizado del gesto, reglas o seguridad local) y el motivo;
  - dedos con nombre, con la línea del tope y la del objetivo;
  - línea de tiempo de los últimos 80 ciclos con cierre, objetivo e intención autorizada;
  - registro de eventos que solo anota los cambios de decisión.
- **Servidor, niveles y prótesis:** tarjetas para el servidor LLM (proveedor, URL, modelo, tiempos y la medición), los niveles de la mano (texto del prompt y botones de 3, 4 o 5 niveles), el simulador y la prótesis física (HTTP/USB, dedos habilitados, lectura USB).
- **Señales sEMG:** los ocho canales apilados en una sola gráfica con ganancia automática; la activación RMS por canal en la última ventana; la envolvente media junto a la decisión del clasificador en cada ventana (el color indica la clase y el tamaño, la confianza); y los valores de la ventana actual. Todo esto es visualización: el modelo recibe la señal normalizada de entrenamiento.
- **Historial de la sesión:** resumen (ciclos, movimientos y retenciones, cambios de dirección, consultas al LLM, objetivos reutilizados, acierto frente a la consigna), la línea de tiempo completa, la matriz de confusión entre consigna y clasificador, las herramientas usadas y la lista de eventos. `Cargar ultimo CSV` y `Cargar otro CSV...` reconstruyen estas vistas a partir de un registro guardado. En registros cargados, el cierre se calcula con los límites de `time_llm_config`.
- **Rendimiento:** mediana y p95 del ciclo, inferencia mediana, latencia mediana del LLM, porcentaje de ciclos que superan el periodo y carga del modelo; además, barras apiladas por etapa (últimos 100 ciclos), mediana y p95 por etapa, duración total con los ciclos que consultaron al LLM marcados, e histograma de latencias del LLM. La mediana y el p95 por etapa excluyen el primer ciclo, que incluye el arranque.

## Planificación y seguridad

**Validado** son reglas MATLAB. Una intención distinta de reposo debe superar la confianza mínima y repetirse el número de votos configurado. Entonces se solicita `move_hand`; en otro caso se usa `hold_position`.

**LLM: apertura/cierre/flexión** recibe la intención autorizada, el cierre actual y los niveles candidatos, y elige la herramienta una vez por gesto; MATLAB conserva la validación de posiciones y límites. La GUI utiliza `parfeval(backgroundPool,...)`, con una sola solicitud pendiente. MATLAB conserva el control del temporizador mientras espera; cuando llega la respuesta vuelve a clasificar una ventana nueva del Myo y retiene si la intención cambió o la confianza cayó. Detener cancela la solicitud pendiente. La inferencia remota puede seguir tardando segundos.

La captura ya no se incrusta en esta GUI. Se abre por separado con `iniciar_captura` desde la raíz del proyecto. Desconecte el Myo de esa ventana antes de iniciar una sesión viva del agente.

En ambos modos, MATLAB aplica velocidad máxima, límites por actuador y cierre máximo. Un tope de 60 % permite recorrer desde abierta hasta el 60 % del recorrido calibrado. Si ya está más cerrada, se impide cerrar más y se permite abrir gradualmente. Una orden sin cambios efectivos se convierte en `S`.

## Indicadores

Los cuatro indicadores de cabecera muestran la última comprobación de LLM, simulador, prótesis y el estado de conexión Myo conocido por la aplicación. `Probar conexiones` consulta simulador y prótesis HTTP. Myo se actualiza al cambiar de pestaña e iniciar/finalizar ciclos. No constituyen un monitor continuo de latido de red.

## Datos y hardware

La reproducción de sesión usa `manifest.csv` y filtra `usable=1` e `interrupted=0`. No une ventanas de distintos ensayos: reinicia votos y envía `S` entre ellos. En Myo en vivo toma la ventana más reciente y espera al siguiente ciclo si todavía no hay 40 muestras nuevas.

El clasificador Time-LLM es el modelo de intención del control. La salida física está deshabilitada por defecto. E carece de encóder y se mantiene fijo en modo físico. Las etiquetas actuales describen consignas humanas; no son mediciones sincronizadas de posición.
