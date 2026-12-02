# Prueba CSV integral de ATIM-v2

Fecha: 2026-12-02. Se restauraron en la carpeta privada ignorada por Git el checkpoint `time_llm_direction_v2.pt` y los CSV de la sesión P001. La prótesis física no se conectó ni se habilitó.

## Configuración

- MATLAB R2023b, Python 3.11.9 con PyTorch 2.2.2 CPU y Transformers 4.31.0.
- Ensayo `trial_021_open_then_close.csv`, 25 ventanas de 40 × 8 muestras.
- Simulador HTTP en `127.0.0.1:8000`, colocado inicialmente a 50 %.
- Planificador **Validado**, confianza mínima 0,5 y tres votos consecutivos. El LLM remoto no participó en esta prueba.
- La imagen Docker local existente se usó sin reconstrucción. La reconstrucción intentada falló al descargar paquetes por un error de certificado SSL de PyPI dentro del contenedor.

## Resultado observado

| Medida | Valor |
| --- | ---: |
| Ciclos registrados | 25 |
| `move_hand` / `hold_position` | 8 / 17 |
| Órdenes de apertura / cierre | 6 / 2 |
| Coincidencia con consigna en ventanas de movimiento | 10 / 15 |
| Carga inicial del modelo | 13 676 ms |
| Mediana de inferencia, sin primer ciclo | 43,7 ms |
| Mediana de ciclo, sin primer ciclo | 141,9 ms |

Las tramas redujeron el objetivo del actuador A desde 300 hasta 48 y después lo elevaron a 132. Se observaron cambios de posición en ambos sentidos mediante `/api/state`. El feedback leído inmediatamente tras cada envío puede mostrar una posición intermedia porque el simulador sigue interpolando la trayectoria; no debe confundirse con un encóder físico.

El CSV privado `agent-matlab/logs/atim_v2_csv_smoke.csv` contiene predicción, confianza, herramienta, trama, posiciones antes/después y tiempos de adquisición, carga, inferencia, estado, planificación, validación, envío, feedback y ciclo. La GUI cargó las 25 filas en la pestaña Rendimiento. La primera inferencia del ciclo duró más por la carga del checkpoint; se registra aparte en `model_load_ms`.

La coincidencia 10/15 **no es exactitud de movimiento físico**: la referencia del CSV es la consigna temporal al participante, no flexión medida. Este ensayo comprueba integración y trazabilidad; no establece generalización ni seguridad para control físico.

## Repetir la prueba

Con el checkpoint y el CSV restaurados en las rutas de `time_llm_config.m`, levante el simulador y configure un entorno Python local compatible. Si reutiliza otro entorno y caché, defina `ATIM_PYTHON` y `ATIM_HF_HOME` antes de abrir MATLAB. Desde la raíz del repositorio:

```matlab
addpath('scripts');
reporte = probar_atim_v2_csv;
```

La función obliga el destino `simulator`, utiliza el planificador validado y mantiene `enabled_hardware=false`. Escribe un CSV nuevo bajo `agent-matlab/logs/`, ignorado por Git. Para ensayar otro CSV, páselo como argumento.
