$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$pythonPath = Join-Path $projectRoot '.venv-matlab\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $pythonPath)) { throw 'No se encontro el entorno Python local .venv-matlab.' }
& $pythonPath (Join-Path $PSScriptRoot 'usb_reader\monitor.py')
if ($LASTEXITCODE -ne 0) { throw 'No se pudo iniciar el lector USB.' }
