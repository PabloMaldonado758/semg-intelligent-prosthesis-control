# USB: primera etapa de puesta en marcha

ESTADO HISTORICO: no cargar este firmware para la prueba actual. El usuario
mantiene el firmware original. Consultar [USB_AGENTE_ORIGINAL.md](USB_AGENTE_ORIGINAL.md).

Esta etapa solo permite consultar encoders, detener y deshabilitar. No implementa
ARM, movimiento, control con Myo ni watchdog de movimiento. No modifica ni habilita
el firmware HTTP/Bluetooth anterior. No conectar el agente automatico a esta etapa.

## Antes de conectar o cargar firmware

1. Colocar la protesis en banco, sin llevarla puesta ni sujetar objetos.
2. Desconectar fisicamente la alimentacion de motores y servo. Revisar si el
   jumper de alimentacion de las shields permite que USB alimente actuadores.
   La separacion debe comprobarse en el cableado real, no suponerse.
3. Disponer de un corte fisico de alimentacion de actuadores, independiente de USB.
4. Verificar que la placa es ESP32 clasico y los pines coinciden con la PCB.
   El firmware hereda del proyecto los encoders: A=(27,14), B=(25,26),
   C=(16,17), D=(18,19), F=(5,23); I2C predeterminado del ESP32 y shields
   0x60/0x61. El servo usa GPIO13, mantenido LOW sin generar PWM.

Abrir un puerto USB puede reiniciar la placa. Un firmware antiguo puede actuar
durante ese reinicio: desconectar potencia ANTES de conectar USB o flashear.
La liberacion software no sustituye el corte fisico ni garantiza fuerza cero
en mecanismos con friccion, resortes o reduccion.

## Preparar y cargar

Desde PowerShell en la raiz:

```powershell
.\scripts\preparar_usb_diagnostico.ps1
```

Abrir `build/Handi_USB_Diagnostico/Handi_USB_Diagnostico.ino` en Arduino IDE.
La carpeta generada incluye un solo sketch y los drivers de encoder locales;
no compilar juntos los dos firmware antiguos de `prosthesis-code`.

Seleccionar la placa real y su puerto. Para ESP32 clasico, la compilacion de
referencia usa ESP32 Dev Module, core Espressif 2.0.17 y Adafruit Motor Shield
V2 Library 1.1.4. No usar el mismo pinout para ESP32-S3/C3 sin revisar el hardware.
Solo despues de comprobar potencia desconectada, cargar el sketch de diagnostico.

## Probar sin MATLAB

Monitor serial: 115200 baudios, terminador LF o CRLF. Enviar:

```text
STATUS 1
S 2
DISARM 3
```

Cada respuesta es JSON terminado en LF, con `protocol=HANDI_USB_DIAG_V1`, el mismo
`id`, `command`, `ok`, `enabled=false`, `calibrated=false`, `shields_ok`,
`uptime_ms` y `positions` con A/B/C/D/F. No se inventa una lectura de E: no hay
feedback independiente del servo. `shields_ok` solo confirma inicializacion I2C,
no prueba presencia, integridad ni calibracion de encoders.

`ARM 4`, gestos y posiciones son rechazados con `MOVEMENT_DISABLED`. Las tramas
malformadas, excesivas o parciales caducadas se descartan. No existe camino de
codigo para accionar los motores; se fija PWM cero y RELEASE. El servo no se
adjunta al generador PWM. S y DISARM confirman que se solicitaron esas salidas,
no certifican por sensores que la potencia fisica haya sido cortada.

Las cuentas se ponen a cero al arrancar: son relativas y NO equivalen a mano
abierta ni a una calibracion de recorrido. No forzar los mecanismos para
comprobarlas. La comprobacion de sentido y cambios debe hacerse en banco con
acceso adecuado al encoder y sin potencia de actuadores.

## Probar desde MATLAB

Cerrar el monitor serial de Arduino para liberar el COM. Desde la raiz:

```matlab
serialportlist("available")
addpath('scripts')
lecturas = probar_usb_diagnostico('COM5',20); % sustituir COM5 por el puerto real
```

La prueba confirma el firmware, envia DISARM y S, toma 20 lecturas, detecta un
reinicio durante el muestreo y guarda un CSV con fecha en resultados/validacion.
Rechaza estados habilitados, secuencias incorrectas, shields no detectadas y
lecturas incompletas o invalidas. Nunca envia posiciones ni ARM.

Pruebas sin hardware: `addpath('scripts'); verificar_usb_diagnostico`.

## Condiciones para la etapa de movimiento

No alimentar actuadores como consecuencia de que esta prueba responda bien.
Antes de la siguiente etapa hacen falta referencia/calibracion fisica, limites
por eje, limite PWM dentro del ESP32, comprobacion del sentido de control,
timeout de orden con deshabilitacion, fallo de seguimiento/encoder, rearme
explicito y pruebas del corte fisico. Sus umbrales deben determinarse en el banco;
los limites numericos del proyecto anterior no son una calibracion de esta mano.
