# Control de prótesis de mano con sEMG

Proyecto MATLAB R2023b para estudiar la apertura, el cierre y el reposo de una mano protésica a partir de ocho canales sEMG del Myo. Un **clasificador Time-LLM** (adaptación de Time-LLM para intención mioeléctrica) estima la intención; un planificador validado o un LLM servido por LM Studio/Ollama propone la herramienta, y MATLAB comprueba límites antes de enviar comandos. El simulador 3D permite ensayar el flujo sin hardware.

## Qué contiene el repositorio

| Carpeta | Función |
| --- | --- |
| `agent-matlab/` | GUI de control, adquisición independiente, inferencia, validación y transporte. |
| `simulator-prosthesis/` | API HTTP y visualización 3D. |
| `prosthesis-code/` | Firmware de referencia y prototipos USB para la prótesis Handi. |
| `scripts/` | Verificaciones, diagnóstico USB y preparación local. |
| `vendor/MyoMex/` | Wrapper MyoMex de terceros, con su licencia y ejemplos. |

El inventario por archivo y la función de cada programa están en [la guía de módulos](docs/GUIA_PROGRAMAS.md). Las pruebas y los prototipos se conservan en sus carpetas; no forman parte del arranque normal.

## Preparar otra máquina

1. Instale MATLAB R2023b, Python 3.10, Docker Desktop y, para captura, Myo Connect con el SDK y MEX compatible. Consulte [recursos locales](RECURSOS_LOCALES.md). Signal Processing Toolbox se usa para sEMG; Parallel Computing Toolbox, para peticiones LLM asíncronas.
2. Desde la raíz del repositorio, cree el entorno que espera `project_python.m`:

   ```powershell
   py -3.10 -m venv .venv-matlab
   .\.venv-matlab\Scripts\python.exe -m pip install -r requirements-matlab310-lock.txt
   ```

3. Restaure los checkpoints, datos de ejemplo y archivos de DistilGPT-2 desde su copia privada. No se incluyen en Git. Ajuste `agent-matlab/time_llm_config.m` si la sesión o los modelos están en otra ruta relativa a `agent-matlab`.
   No hace falta configurar variables de entorno. La primera vez que se ejecuta `iniciar_proyecto`, `project_paths` busca un Python que importe `torch` y `transformers` y una caché que contenga `models--distilgpt2`. Busca en los entornos `.venv*` del repositorio y de las carpetas cercanas, en el último Python usado por MATLAB y en el lanzador `py`. Guarda las rutas en `config_local.json` (ignorado por Git) y en las sesiones siguientes solo lo lee. Si no encuentra algo, pide seleccionarlo una vez. Para volver a detectar: `project_paths('reset')`. Las variables `TIME_LLM_PYTHON` y `TIME_LLM_HF_HOME` siguen siendo opcionales y tienen prioridad.
4. Para levantar el simulador, en `simulator-prosthesis` ejecute `docker compose up --build -d`; después abra <http://127.0.0.1:8000/>.

## Ejecutar

En MATLAB, cambie la carpeta actual a la raíz del proyecto:

```matlab
f = iniciar_proyecto;  % Agente y simulador/LLM
```

Para capturar sEMG de forma independiente, con Myo Connect abierto:

```matlab
f = iniciar_captura;
```

La captura no necesita Python ni Docker. Elija un código de participante y un conjunto (`train`, `validation` o `test`) antes de conectar. Cada toma se inicia manualmente y se guarda solo después de revisarla. Cierre o desconecte esa GUI antes de usar el Myo en vivo desde el agente. Consulte [protocolo de adquisición](agent-matlab/acquisition/README.md).

## Datos y privacidad

Las tomas quedan en `agent-matlab/dataset/<participante>/<conjunto>_<fecha>/`. CSV, MAT, JSON, `manifest.csv` y `session_info.json` registran señales, instrucciones y calidad. Las etiquetas son la consigna dada a la persona; no son medición directa de flexión. El código `P001` seudonimiza, pero no convierte el dataset en anónimo. Guarde consentimientos, nombres, tabla de correspondencia y videos identificables fuera del repositorio y con acceso restringido. No publique datos ni checkpoints con `git add -f`.

## Alcance y evaluación

El clasificador Time-LLM usa parches temporales y DistilGPT-2 congelado; devuelve intención de abrir, cerrar o reposar. Es el único clasificador activo. El LLM remoto, cuando se selecciona, planifica sobre esa intención y el estado, no recibe sEMG cruda ni sustituye la validación local. Los estados intermedios de la mano surgen al integrar pasos de control. La salida física permanece deshabilitada por defecto. Cada ciclo registra tiempos por etapa en CSV; la pestaña Rendimiento los muestra durante la sesión.

Las métricas documentadas en [clasificador Time-LLM](agent-matlab/docs/TIME_LLM.md) provienen de una persona y una sesión. La etiqueta `train`/`validation`/`test` de captura organiza nuevas sesiones, pero el script de entrenamiento actual todavía divide ventanas dentro de una sesión. Una evaluación entre participantes requiere reservar personas completas y modificar el entrenamiento; no debe inferirse generalización de las métricas actuales.

## Verificación y documentos

```matlab
addpath('scripts');
verificar_llm_rapido;
verificar_herramientas_flexion;
verificar_control_usb;
```

Estas pruebas usan respuestas o transportes simulados. Para la API del simulador: `docker compose --profile test run --rm tests` desde `simulator-prosthesis`. Consulte [agente integrado](agent-matlab/docs/AGENTE_INTEGRADO.md), [GUI](agent-matlab/docs/GUI_INTEGRADA.md) y [simulador](simulator-prosthesis/README.md).

Para repetir la prueba integral del clasificador Time-LLM con el checkpoint privado, un CSV y el simulador, ejecute `addpath('scripts'); reporte = probar_time_llm_csv;`. La función fuerza destino simulado y salida física deshabilitada. Consulte el [registro de esta prueba](docs/PRUEBA_CSV_TIME_LLM.md).

MyoMex conserva su licencia de terceros. Este repositorio no añade una licencia global a los componentes propios.
