# LLM remoto: configuración de baja latencia

> Registro histórico: estas mediciones se hicieron con un modo compacto (`move_hand`/`hold_position`) que ya no forma parte del agente. El agente actual usa `apertura()`, `cierre()`, `flexion(grado)` y `mantener_posicion()`, con un prompt estructurado y una consulta por gesto; su latencia se registra en cada sesión (`llm_ms` y `*_resumen.json`).

El agente usa por defecto `mistralai/ministral-3-3b`. En LM Studio se probó con
contexto de 1024 tokens, lote de evaluación de 256, Flash Attention y caché KV
en GPU. Estos parámetros pertenecen a la carga del modelo en LM Studio;
cambiar MATLAB no los activa automáticamente en otro servidor.

Antes de iniciar: abre la interfaz actualizada, entra en **Servidor y contexto**,
comprueba el modelo y pulsa **Medir / preparar LLM**. Esta prueba usa datos
sintéticos y no abre la prótesis ni el Myo. Espera el resultado antes de iniciar
el agente. Repite la preparación si LM Studio descarga el modelo por inactividad.
La preparación hace tres consultas y muestra la primera y la última por separado;
estas decisiones se descartan y nunca se utilizan para mover la prótesis.

La petición contiene la intención ya clasificada, confianza, posibilidad de
movimiento, selección de actuadores y velocidad. No repite todas las posiciones
y límites en el prompt. El modelo elige `move_hand({})` o `hold_position({})`;
MATLAB proporciona la dirección y velocidad autorizadas y vuelve a comprobar
la intención, el feedback y los límites antes de actuar. Sigue siendo tool calling.

Hay una consulta pendiente como máximo, un plazo de decisión de 2 segundos y
un timeout HTTP de 4 segundos. Las decisiones tardías se descartan. Un fallo
introduce una pausa entre reintentos para evitar acumular solicitudes. No se
reutilizan autorizaciones de movimiento anteriores ni se cambia al planificador
validado automáticamente. El feedback se sigue leyendo durante la espera.

La interfaz y el bucle USB consultan el futuro cada 20 ms en modo LLM, antes
cada 200 ms. El periodo de control `period_s` sigue en 200 ms: la sesión impide
iniciar otro ciclo hasta que transcurra ese intervalo después del anterior.
Esto reduce la espera para recoger una respuesta lista (aproximadamente
100 ms de media si termina en cualquier punto entre sondeos), sin multiplicar
los pasos ni cambiar la velocidad o el cierre máximo. Los temporizadores de
MATLAB pueden demorarse bajo carga; no son un reloj de tiempo real.

Las métricas añadidas al CSV son `llm_ms`, `llm_http_ms`, `llm_payload_bytes`,
`llm_prompt_tokens` y `llm_completion_tokens`.

## Mediciones del 4 de noviembre de 2026

- Llama 3.1 8B: la petición optimizada agotó el timeout de 4 s.
- Primera prueba MATLAB con 3B: respuesta válida, 2937 ms, 991 bytes,
  208 tokens de entrada y 6 de salida. Supera el plazo de decisión.
- Tres consultas HTTP sintéticas con el 3B cargado: 1254, 322 y 268 ms,
  todas con una llamada válida a `move_hand({})`.

Las consultas HTTP repetían el mismo contexto y pueden beneficiarse de la
caché del servidor. No representan el tiempo completo Myo → actuador ni
garantizan esa latencia al cambiar datos o bajo carga. Flash Attention ya estaba
activado en el 8B; la mejora no se puede atribuir únicamente a esa opción.
El firmware original no se modificó y estas pruebas no enviaron movimientos.

### Ajuste adicional

Se redujo el prompt predeterminado y el máximo de salida a 16 tokens; la llamada
válida observada ocupa 6. La comparación HTTP alternando dirección/confianza
dio medianas de 343 ms antes y 355 ms después (5 casos por variante, todos
válidos). No demuestra una aceleración en caliente por acortar el prompt.
El beneficio principal del ajuste adicional es recoger antes el futuro y
calentar el trabajador/modelo antes de iniciar el agente.

Desde MATLAB, la petición de 800 bytes y 173 tokens de entrada respondió
en 4126 ms en la primera consulta y 469 / 418 ms en las siguientes. La primera
supera el plazo del control y no debe autorizar un movimiento. Evidencia:
`resultados/validacion/llm_poll_optimizado.txt` y `llm_compact_ab.json`.

La regresión final `llm_poll_regresion_v2.txt` pasó: herramientas compactas,
futuro asíncrono con respuesta simulada, sondeo de 20 ms, intervalo mínimo de
200 ms entre ciclos y ausencia de ciclos adicionales ante llamadas rápidas a
`step`. Se utilizó un servidor HTTP falso local, sin simulador real ni COM.
Después se midió LM Studio desde MATLAB con tres consultas: 1013, 449 y
482 ms, todas válidas. Estos números son de inferencia/HTTP, no del recorrido
completo desde el gesto hasta el movimiento físico.

La prueba `verificar_llm_rapido` pasó con la petición compacta (registro
`llm_3b_probe.txt`), y el analizador de MATLAB no encontró errores de sintaxis
en la comunicación ni la interfaz. Un lote posterior para repetir la regresión
USB y las mediciones desde MATLAB quedó sin salida durante el arranque y se
cerró; esa repetición no se considera aprobada. Falta medir la sesión completa
desde la interfaz con señales reales.

Evidencia: `resultados/validacion/llm_3b_probe.txt` y
`resultados/validacion/llm_python_warm.json`. Para repetir desde MATLAB:
`addpath('scripts'); verificar_llm_rapido; medir_llm_remoto`.
