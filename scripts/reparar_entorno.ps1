param(
    [Parameter(Mandatory = $true)]
    [string]$PythonExe
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$environmentPath = Join-Path $projectRoot '.venv-time-llm'
$basePython = (Resolve-Path -LiteralPath $PythonExe).Path
$version = & $basePython -c 'import sys; print("%d.%d" % sys.version_info[:2])'
if ($LASTEXITCODE -ne 0 -or $version -ne '3.11') {
    throw 'Seleccione el python.exe de una instalacion base de Python 3.11.'
}
if ($basePython.StartsWith($environmentPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Seleccione Python base, fuera del entorno copiado.'
}
# Actualiza la referencia al Python base y conserva los paquetes copiados.
& $basePython -m venv --upgrade $environmentPath
if ($LASTEXITCODE -ne 0) { throw 'No se pudo actualizar el entorno.' }
$environmentPython = Join-Path $environmentPath 'Scripts\python.exe'
& $environmentPython (Join-Path $PSScriptRoot 'ajustar_entorno_copiado.py')
if ($LASTEXITCODE -ne 0) { throw 'No se pudieron regenerar los lanzadores.' }
& $environmentPython -m pip check
if ($LASTEXITCODE -ne 0) { throw 'Hay dependencias incompatibles en el entorno copiado.' }
Write-Host 'Entorno reparado. Reinicie MATLAB antes de iniciar el proyecto.'
