# Captura MyoMex para control continuo

La primera etapa registra solo sEMG con [MyoMex](https://github.com/mark-toma/MyoMex). Myo Connect debe estar abierto con un brazalete conectado. El MEX ya se compiló para MATLAB R2023b en este equipo.

## Protocolo

- `relax`: 5 s al inicio para calibrar el reposo muscular.
- `open`: 2 s de reposo, luego 2 s para abrir.
- `close`: 2 s de reposo, luego 2 s para cerrar.
- `close_then_open`: 2 s de reposo, 1.5 s para cerrar y 1.5 s para abrir.
- `open_then_close`: 2 s de reposo, 1.5 s para abrir y 1.5 s para cerrar.

Hay 5 repeticiones de cada tipo de movimiento y una captura inicial `relax`: **21 ensayos** por sesión. Se puede cambiar el número de repeticiones antes de conectar el Myo. La GUI permite descansar el tiempo necesario antes de pulsar Iniciar.

## Interfaz gráfica

Abra Myo Connect y conecte y coloque el Myo. En MATLAB, desde `agent-matlab`:

```matlab
addpath('acquisition')
dataset_gui
```

La interfaz primero muestra la consigna. Pulse **Conectar Myo** una vez y luego **Iniciar ensayo** cuando esté listo. Aparece una cuenta regresiva visual de 3 segundos con un tono breve cada segundo; la grabación empieza después. La barra muestra segundos transcurridos sobre segundos totales: azul para reposo, verde para el primer gesto y naranja para el gesto contrario. Otro tono breve marca el inicio de grabación y cada cambio de gesto. El audio es complementario: las instrucciones visuales siguen disponibles si el equipo no reproduce sonido. Cada uno de los ocho canales tiene su propia gráfica, con tiempo de MyoMex en segundos y amplitud sEMG normalizada en [-1,1]. Al terminar, el dato queda en memoria para revisar. **Guardar y seguir** escribe CSV, MAT, JSON y el manifiesto; **Repetir ensayo** descarta la toma y mantiene la misma consigna. **Detener y descartar** corta la cuenta o grabación inmediatamente y no guarda ni avanza. Cerrar la ventana libera MyoMex. Puede abrir esta misma interfaz desde `agent-matlab` con `start_dataset_capture`.

Para ampliar el conjunto actual, grabe **dos sesiones nuevas** con el mismo participante. Cierre la GUI entre sesiones y retire y vuelva a colocar el Myo antes de la segunda; anote por separado cualquier cambio de colocación o fatiga. La sesión original puede usarse para entrenamiento, una nueva para ajuste y la última para prueba final. No inspeccione la última para elegir umbrales o épocas: eso sesgaría la evaluación. Mantenga el brazo y la postura documentados en ambas sesiones.

Cada ensayo produce CSV, MAT y JSON en `dataset/<subject_id>/<session_id>/`. El CSV incluye sEMG cruda, tiempo de MyoMex, `pattern`, `direction` (+1 cerrar, -1 abrir, 0 relax), `label_valid` y repetición. Los primeros 2 s de cada toma de movimiento se etiquetan como `relax`; el JSON guarda los índices de muestra al mostrar el aviso de gesto y, cuando corresponde, de inversión. Se excluyen de entrenamiento 0.3 s alrededor de cada cambio de consigna, por posible tiempo de reacción. Son **etiquetas de instrucción**, no mediciones de movimiento realizado. La duración de cada fase es una guía; la persona puede terminar el gesto antes y mantener la posición hasta el siguiente aviso.

Los porcentajes intermedios no se etiquetan a ojo. El estado físico y la posición real se medirán con encóderes cuando Myo y prótesis funcionen juntos. `encoder_available=false` deja esto explícito. El reloj de MyoMex es nominal de 200 Hz y no está sincronizado físicamente con el ESP32. La marca `usable` requiere al menos 90 % de las muestras esperadas y menos de 5 % de saturación; revise cada ensayo antes de entrenar.
