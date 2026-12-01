# Lectura USB del firmware original, sin comandos

No requiere cargar firmware. Este lector es distinto de `USB_DIAGNOSTICO.md`:
recibe el texto que ya aparece en COM13 con el firmware original. No abre
ningun puerto al iniciar la ventana; solo lo abre cuando pulsa Conectar.
No transmite comandos y no puede detener el firmware ni sus motores.

## Antes de conectar

La protesis debe estar en banco. Aislar la alimentacion de actuadores y disponer
de un corte fisico accesible. Abrir USB puede reiniciar el ESP32: recibir sin
transmitir comandos NO garantiza que el firmware actual permanezca inmovil.
No se ha confirmado aun que la potencia de esta protesis pueda aislarse.
Cerrar Serial Monitor de VS Code, Arduino y cualquier otro lector de COM13.
No usar simultaneamente otra aplicacion Bluetooth que pueda enviar ordenes.

## Iniciar

Desde PowerShell en la raiz del proyecto:

```powershell
.\scripts\iniciar_lector_usb.ps1
```

En la ventana seleccionar el puerto USB-SERIAL CH340 correspondiente (en las
capturas, COM13). La lista se puede actualizar; COM13 no se abre automaticamente.
Revisar las condiciones indicadas antes de confirmar Conectar. Los baudios son
115200. Desconectar cierra el puerto y conserva los registros; no envia S.

El lector usa el Python local `.venv-matlab`, Tkinter y `pyserial==3.5`, instalado
en esta maquina. Para recrear su dependencia: `python -m pip install -r
requirements-usb.txt` usando ese mismo entorno. Funciona sin MATLAB.

## Que se muestra

El firmware original imprime:

```text
Posicion Actual del Motor 1: 0   Motor 2: -2   Motor 3: 0
Posicion Actual del Motor 4: 1   Motor 5: -4   Servomotor: 0
```

Se ensambla una muestra solo si ambas lineas son completas, ordenadas y llegan
con menos de 1.5 segundos de separacion. No se mezclan mitades malformadas,
caducadas ni mitades separadas por mensajes de reinicio reconocidos.

Segun los dos firmware incluidos, USB publica `encoderN.getCount()` directamente:
A/B/C/D/F son CUENTAS CRUDAS, admiten negativos y NO son grados ni porcentajes.
Bluetooth, en cambio, publica las variables convertidas con `map()`.
E se muestra separado como consigna `targetServoPos`, no como posicion medida.
No se reconstruyen cuentas desde grados ni se supone homing al encender.

La grafica muestra las ultimas 120 muestras recibidas, con eje horizontal por
orden de llegada, no tiempo uniforme. Si faltan muestras completas por mas de
2 segundos, se indica que las lecturas no son actuales. Que lleguen otras lineas
de sensores no se interpreta como feedback completo. Valores estables no prueban
que un encoder este conectado ni que un motor haya alcanzado un objetivo.

## Registros

`resultados/usb/usb_FECHA_HORA.csv` contiene hora de recepcion con zona -05:00,
tiempo transcurrido, A_counts/B_counts/C_counts/D_counts/F_counts y E_target_deg.
El TXT asociado conserva las lineas ASCII recibidas con su hora de recepcion;
tramas binarias o excesivas se descartan. Las fechas son de recepcion en el PC,
no de adquisicion en el ESP32. Los archivos se crean con nombres unicos y no se
sobrescriben. Cada muestra se vacia al archivo inmediatamente.

Para analizar el CSV posteriormente en MATLAB: `datos = readtable('ruta_al_csv');`.
La captura no conecta la protesis al controlador automatico.

Pruebas sin hardware:

```powershell
& '.\.venv-matlab\Scripts\python.exe' -m unittest discover -s scripts/usb_reader -p test_reader.py -v
```
