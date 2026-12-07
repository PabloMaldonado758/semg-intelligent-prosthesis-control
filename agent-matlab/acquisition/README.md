# Captura MyoMex para control continuo

La primera etapa registra solo sEMG con [MyoMex](https://github.com/mark-toma/MyoMex). Myo Connect debe estar abierto con un brazalete conectado. El MEX debe estar compilado para la instalación de MATLAB usada.

## Protocolo

- `relax`: 5 s al inicio para calibrar el reposo muscular.
- `open`: 2 s de reposo, luego 3 s abriendo y manteniendo la mano abierta.
- `close`: 2 s de reposo, luego 3 s cerrando y manteniendo la mano cerrada.
- `close_then_open`: 2 s de reposo, 2 s para cerrar y 2 s para abrir.
- `open_then_close`: 2 s de reposo, 2 s para abrir y 2 s para cerrar.

Los gestos duran 3 s (antes 2 s) para registrar contracciones sostenidas como las del uso en vivo. Las duraciones están en `dataset_config.m` y la interfaz las muestra en cada consigna. P001 (28-10-2026) se capturó con 2 s y 1,5 s.

## Interfaz

La ventana se organiza en tarjetas: **1 Sesión y participante** (datos y conexión), **2 Consigna del ensayo** (instrucción, chip de fase, barra de tiempo y botones), **Gesto a realizar** (animación), **3 Señales sEMG en vivo** (8 canales) y **4 Progreso de la sesión** (tomas guardadas, OK, débiles, minutos restantes y lista de últimas tomas). El encabezado muestra si el Myo está conectado.

## Captura con varios participantes

1. **Antes de la primera persona:** consentimiento informado firmado y archivado fuera del repositorio; tabla código ↔ nombre también fuera. Consulte si la institución exige aval de un comité de ética.
2. **Colocación igual para todos:** parte más gruesa del antebrazo, logo/LED en la cara externa (dorsal) alineado con el dedo medio, piel limpia y seca, 2–5 min de calentamiento con el brazalete puesto. Postura: brazo junto al cuerpo, codo a 90°, pulgar hacia arriba y reposo con los dedos ligeramente flexionados.
3. Al pulsar **Conectar Myo** se abre la **ficha del participante**: código (se sugiere el siguiente `P###` libre), brazo, mano dominante, rango de edad, sexo, perímetro del antebrazo, distancia del codo al Myo, calentamiento, fatiga inicial y notas sin datos personales. La colocación del Myo (cara externa, logo alineado con el dedo medio) y la postura (brazo junto al cuerpo, codo a 90°, pulgar hacia arriba) son fijas: la ficha las muestra y se guardan igual para todos. Para continuar hay que marcar el consentimiento y la verificación de colocación y postura. La ficha se guarda en `session_info.json` y en el índice `dataset/participantes.csv`.
4. Al revisar cada toma la interfaz muestra la **relación de activación** (RMS del gesto / RMS del reposo previo, sin los primeros 0,3 s de reacción). Por debajo de `min_activation_ratio` (1,5×) avisa **GESTO DÉBIL** y recomienda repetir. El valor queda en el JSON (`qc.activation_ratio`, `qc.weak_gesture`) y en el manifiesto (`activation_ratio`, `weak_gesture`); la tabla de tomas muestra `OK`, `Debil` o `Revisar`.
5. **Animación del gesto:** la tarjeta *Gesto a realizar* muestra un GIF de la postura de captura: vista lateral, brazo junto al cuerpo, codo a 90°, dorso de la mano visible y Myo con el logo hacia afuera, alineado con el dedo medio. El GIF indica la fase y el tiempo restante. Se reinicia al comenzar la grabación y dura lo mismo que la toma. Los GIF y su generador están en `agent-matlab/assets/gestos/`.
6. Entre bloques de repetición la consigna pide un **descanso de ~30 s** (`block_rest_s`). La barra de estado estima los minutos restantes (unos 15–20 min por persona). Al terminar se muestra un resumen de tomas OK, débiles y a revisar.
7. **División para entrenar:** use el conjunto `train` en la captura y decida la división por **participante** al entrenar (por ejemplo P001–P007 entrenamiento, P008 validación, P009–P010 prueba). Así la evaluación mide el desempeño con personas que el modelo no vio.

Hay 5 repeticiones de cada tipo de movimiento y una captura inicial `relax`: **21 ensayos** por sesión. Se puede cambiar el número de repeticiones antes de conectar el Myo. La GUI permite descansar el tiempo necesario antes de pulsar Iniciar.

## Interfaz gráfica

Abra Myo Connect y conecte y coloque el Myo. En MATLAB, desde la raíz del proyecto:

```matlab
iniciar_captura
```

Esta ventana es independiente de `iniciar_proyecto`. Conserva los logos y muestra
el participante, brazo, conjunto de sesión, repeticiones, ensayo siguiente y
número de tomas guardadas. Seleccione `train`, `validation` o `test` **antes** de
conectar. El nombre de la sesión empieza con ese conjunto y cada CSV de ensayo
tiene esas columnas en el manifiesto. También se escribe `session_info.json`.
Los archivos se guardan en `agent-matlab/dataset/<participante>/<conjunto>_<fecha>/`,
de modo que los cargadores existentes siguen encontrando `manifest.csv` dentro
de cada sesión. El conjunto es una etiqueta de organización: el entrenamiento
actual aún selecciona ventanas por repetición dentro de una sesión y **no**
implementa por sí solo una evaluación entre sujetos o sesiones.

La interfaz primero muestra la consigna. Pulse **Conectar Myo** una vez y luego **Iniciar ensayo** cuando esté listo. Aparece una cuenta regresiva visual de 3 segundos con un tono breve cada segundo; la grabación empieza después. La barra muestra segundos transcurridos sobre segundos totales: azul para reposo, verde para el primer gesto y naranja para el gesto contrario. Otro tono breve marca el inicio de grabación y cada cambio de gesto. El audio es complementario: las instrucciones visuales siguen disponibles si el equipo no reproduce sonido. Cada uno de los ocho canales tiene su propia gráfica, con tiempo de MyoMex en segundos y amplitud sEMG normalizada en [-1,1]. Al terminar, el dato queda en memoria para revisar. **Guardar y seguir** escribe CSV, MAT, JSON y el manifiesto; **Repetir ensayo** descarta la toma y mantiene la misma consigna. **Detener y descartar** corta la cuenta o grabación inmediatamente y no guarda ni avanza. Cerrar la ventana libera MyoMex. Puede abrir esta misma interfaz desde `agent-matlab` con `start_dataset_capture`.

Para evaluar generalización, capture sesiones separadas de entrenamiento, validación y prueba. Si desea medir transferencia entre personas, reserve participantes completos para la prueba; no mezcle sus tomas con entrenamiento. Registre los cambios de día, colocación del brazalete y fatiga en una bitácora. No examine la sesión de prueba final para elegir umbrales o épocas. Mantenga el brazo y la postura documentados.

Cada ensayo produce CSV, MAT y JSON en `dataset/<subject_id>/<session_id>/`. El CSV incluye sEMG cruda, tiempo de MyoMex, `pattern`, `direction` (+1 cerrar, -1 abrir, 0 relax), `label_valid` y repetición. Los primeros 2 s de cada toma de movimiento se etiquetan como `relax`; el JSON guarda los índices de muestra al mostrar el aviso de gesto y, cuando corresponde, de inversión. Se excluyen de entrenamiento 0.3 s alrededor de cada cambio de consigna, por posible tiempo de reacción. Son **etiquetas de instrucción**, no mediciones de movimiento realizado. La duración de cada fase es una guía; la persona puede terminar el gesto antes y mantener la posición hasta el siguiente aviso.

Los porcentajes intermedios no se etiquetan a ojo. El estado físico y la posición real se medirán con encóderes cuando Myo y prótesis funcionen juntos. `encoder_available=false` deja esto explícito. El reloj de MyoMex es nominal de 200 Hz y no está sincronizado físicamente con el ESP32. La marca `usable` requiere al menos 90 % de las muestras esperadas y menos de 5 % de saturación; revise cada ensayo antes de entrenar.
