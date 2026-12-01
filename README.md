# ProyectoTitulacion

Agente MATLAB para clasificar apertura, cierre y reposo mediante señales sEMG
del Myo. Incluye simulador HTTP/3D, clasificador Python/PyTorch, tool calling
con LM Studio/Ollama y transporte USB para el firmware original Handi EPN V3.

## Contenido de esta distribución

- `agent-matlab/`: interfaz, adquisición, inferencia y control con feedback.
- `simulator-prosthesis/`: simulador, servidor HTTP y Docker.
- `prosthesis-code/`: fuentes de firmware de referencia.
- `scripts/`: herramientas, monitor USB y pruebas.
- `vendor/MyoMex/`: código de terceros con su licencia original.

Se excluyeron entornos virtuales, capturas de participantes, checkpoints,
registros de ejecución, cachés y el SDK de Myo. **El clasificador necesita
recursos externos antes de iniciar el agente**; esta carpeta no incluye pesos
entrenados. El simulador se puede ejecutar independientemente.

## Simulador

Desde `simulator-prosthesis`, con Docker instalado:

```powershell
docker compose up --build -d
```

Abrir http://127.0.0.1:8000.

## Preparar MATLAB

Validado en Windows con MATLAB R2023b y Python 3.10. Signal Processing Toolbox
se utiliza en el procesamiento de señales y Parallel Computing Toolbox en el
planificador remoto asíncrono. Para Myo se requieren Myo Connect y el SDK local.

```powershell
py -3.10 -m venv .venv-matlab
.\.venv-matlab\Scripts\python.exe -m pip install -r requirements-matlab310-lock.txt
```

Restaurar los recursos según [RECURSOS_LOCALES.md](RECURSOS_LOCALES.md).
Después abrir MATLAB en la raíz y ejecutar `iniciar_proyecto`.

## LLM y prótesis real

LM Studio se administra por separado. El modelo predeterminado es
`mistralai/ministral-3-3b`. Ver [latencia del LLM](agent-matlab/docs/LLM_LATENCIA.md).
El servidor y los pesos del LLM remoto no están incluidos.

La integración USB vigente mantiene el firmware original:
[guía USB](agent-matlab/docs/USB_AGENTE_ORIGINAL.md).
La salida física está deshabilitada por defecto. Las propuestas de firmware
alternativo son referencias históricas; no se necesitan para esta integración.
La selección de dedos se filtra en el PC; no equivale a deshabilitación eléctrica.
El firmware original no confirma comandos ni aporta watchdog de comunicación.

## Verificación

En MATLAB, con los recursos necesarios restaurados:

```matlab
addpath('scripts');
verificar_llm_rapido;
verificar_control_usb;
```

Estas pruebas usan respuestas y transporte simulados, sin abrir la prótesis.
El diagnóstico de conexión intermitente sigue pendiente de una reproducción
física: las pruebas simuladas no certifican la estabilidad del hardware.

## Publicar

Esta carpeta está preparada para un repositorio nuevo. No contiene historial Git
ni un remoto configurado. Desde ella:

```powershell
git init
git add .
git status
git commit -m "Importar proyecto"
```

Crear el repositorio en GitHub y configurar su remoto antes de hacer `push`.
No agregar capturas o pesos ignorados con `git add -f`.
Las licencias existentes se conservan; esta exportación no añade una licencia
global ni cambia las condiciones del código de terceros.
