# Control USB selectivo y feedback completo

ESTADO HISTORICO: esta propuesta requiere cambiar firmware y NO se usa en la
prueba actual. Por instruccion del usuario se conserva el firmware original.
La integracion vigente es [USB_AGENTE_ORIGINAL.md](USB_AGENTE_ORIGINAL.md).

## Comportamiento implementado

La seleccion afecta a la actuacion, no a las lecturas. MATLAB conserva todos los
encoders y manda una trama A..F completa. El firmware USB aplica una mascara:
solo energiza los motores seleccionados; los demas reciben PWM cero y RELEASE,
aunque la trama incluya objetivos para ellos. RELEASE no bloquea mecanicamente
un dedo: fuerzas externas pueden moverlo y eso debe seguir apareciendo en el
feedback. Los objetivos de los ejes deshabilitados se ignoran en el ESP32.

Ejemplo conceptual: seleccion A y C (mascara 5), trama
`A300,B275,C300,D275,E65,F200`. Solo A y C pueden recibir accion de motor.
Se siguen leyendo A, B, C, D y F. E permanece sin PWM: no existe medicion
independiente del servo. En el protocolo nuevo E=0 es un valor inactivo para
compatibilidad, NO una medicion fisica ni una afirmacion de que el servo este a 0.

El simulador conserva sus endpoints, parser, perfiles y calculo de incrementos.
Los selectores fisicos no cambian la simulacion. Se verifico la misma trama de
simulacion con los selectores apagados. La exclusion electrica de ejes solo se
ofrece con el firmware USB nuevo; el modo HTTP antiguo no admite seleccion parcial.

## Firmware requerido

`prosthesis-code/Handi_USB_Control/Handi_USB_Control.ino` es independiente de los
firmware originales, que no se modificaron. Preparar el sketch autocontenido con:

```powershell
& '.\scripts\preparar_usb_control.ps1'
```

Si PowerShell bloquea scripts, se puede copiar manualmente el `.ino` y los cuatro
archivos ESP32Encoder/InterruptEncoder a una carpeta llamada Handi_USB_Control.
El sketch ya generado esta en `build/Handi_USB_Control`.

Compilacion de referencia: ESP32 clasico, core 2.0.17, Adafruit Motor Shield V2
Library 1.1.4 y BusIO 1.17.4. Revisar modelo real, I2C, correspondencia de motores
y polaridades. El manual y los firmware originales presentan diferencias de
conexion: no asumir que la compilacion valida el cableado de esta mano.

No se cargo firmware ni se abrio COM13 durante la implementacion. Cargar solo
en banco, con potencia de actuadores aislada y corte fisico disponible. Abrir
USB puede reiniciar la placa. El firmware anterior puede actuar antes de que
se cargue el nuevo. No usar puesta en una persona.

## Limites y protecciones

- Limites Tabla 5: A=600, B=550, C=600, D=550, E=130, F=400; minimos cero.
  Son referencias documentales, no certificacion del recorrido fisico.
- Arranque con mascara cero, motores sin habilitar y referencia sin confirmar.
- Referencia ZERO solo deshabilitado y mascara cero. No realiza homing ni abre
  dedos; el operador debe haber establecido fisicamente la referencia abierta.
- ARM requiere referencia, ejes seleccionados, shields detectadas, posiciones
  activas en rango y ausencia de fallo. No hay rearme ni reconexion automatica.
- PWM maximo 40/255, tolerancia 3 cuentas y actualizacion 20 ms en firmware.
  Son valores iniciales de banco que necesitan ajuste; no equivalen a un limite
  medido de velocidad, fuerza ni corriente. Un PWM bajo puede no vencer friccion.
- Si no recibe MOVE o S valido durante 700 ms, deshabilita y enclava un fallo.
  STATUS no renueva ese plazo. Un ordenador bloqueado no mantiene una orden.
- S libera las salidas y cancela el movimiento hasta otro MOVE; ARM por si solo
  no acciona motores. No hay retencion activa de posicion tras S.
- Falta de progreso durante 1500 ms, recorrido activo fuera de rango o cambio
  de encoder en sentido contrario producen parada y fallo. No sustituyen
  protecciones electricas ni detectan todas las averias o ruido de sensores.
- MASK deshabilita todos los motores antes de cambiar la seleccion. E no se
  puede seleccionar. Cambiar dedos en la GUI requiere Detener, seleccionar e
  Iniciar otra sesion: no cambia silenciosamente la mascara en movimiento.
- Tramas incompletas/malformadas y objetivos fuera de rango se rechazan.
  Tras un fallo, revisar la causa y reconocerlo explicitamente. CLEAR no cambia
  los encoders; ZERO no debe usarse para esconder un fallo de seguimiento.

La parada por timeout depende de que el ESP32 ejecute su bucle y pueda controlar
las shields. No es un paro de emergencia certificado ni protege contra una etapa
de potencia averiada. Mantener un corte fisico independiente de la alimentacion.

## Uso desde MATLAB

1. Cerrar el monitor Python y Serial Monitor para liberar COM13.
2. Con el firmware nuevo cargado y las condiciones de banco verificadas,
   abrir `iniciar_proyecto` en MATLAB.
3. En conexiones, seleccionar USB serial y escribir COM13 en el campo de
   direccion/puerto. Pulsar Leer USB / conectar. El cliente escucha primero
   la firma HANDI_USB_CONTROL_V1; no sondea al firmware antiguo con comandos.
   El formato de texto del monitor anterior no es suficiente para habilitar.
4. Con la mano en referencia abierta verificada y sin potencia de actuadores,
   pulsar Referencia abierta USB y leer la confirmacion. Solo redefine el cero.
5. Seleccionar los motores requeridos. Dejar E bloqueado. Para el primer ensayo
   elegir un solo eje, un tope reducido y verificar fisicamente el sentido y el
   corte antes de integrar todos los dedos. No alimentar motores unicamente
   porque las lecturas o la compilacion sean correctas.
6. Seleccionar destino Protesis fisica, origen Myo en vivo y planificador Validado.
   La reproduccion CSV y el planificador LLM remoto se bloquean para esta primera
   version USB. No se incluyen latencias remotas dentro del plazo de actuacion.
7. La casilla Habilitar salida fisica autoriza que Iniciar solicite ARM. La carga
   inicial del modelo se realiza antes de habilitar. La seleccion queda fija
   durante la sesion. Las lecturas, incluidos los ejes deshabilitados, permanecen
   en el monitor del agente y en los JSON de posiciones de sus registros.
8. Detener envia retencion/deshabilitacion y cierra el COM. Una nueva apertura
   puede reiniciar la placa y perder la referencia. Nunca se rearma sola.

El periodo nominal MATLAB sigue siendo 0.2 s. Es control ciclico supervisado,
no una garantia de tiempo real duro. Si una inferencia o transmision excede el
plazo, se retiene/deshabilita; ajustar periodos requiere medir la maquina real.
Antes de ARM se calienta el modelo y se comprueba una inferencia adicional contra
un presupuesto con margen para comunicacion. Si no cabe, el inicio se rechaza;
usar linea base o revisar rendimiento. La primera inferencia medida durante la
regresion fue mas lenta que el plazo y no debe confundirse con latencia sostenida.

El monitor Python anterior se conserva como herramienta pasiva para el firmware
original. No puede compartir COM13 con MATLAB y no envia ordenes de control.

## Comprobaciones sin hardware

`addpath('scripts'); verificar_control_usb` comprueba mascara y trama completa,
conservacion del feedback, invariancia del simulador, configuraciones invalidas,
firma de firmware y transporte simulado. El puerto simulado comprueba que la
conexion a firmware antiguo no produce escrituras. Las pruebas no certifican
la respuesta mecanica ni la desconexion fisica.
