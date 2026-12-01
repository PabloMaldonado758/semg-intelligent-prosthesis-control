param([Parameter(Mandatory=$true)][string]$Origen)
$ErrorActionPreference = 'Stop'
$sourceRoot = (Resolve-Path -LiteralPath $Origen).Path
$destinationRoot = Split-Path -Parent $PSScriptRoot
if ($sourceRoot -eq $destinationRoot) { throw 'Seleccione otra copia como origen.' }
foreach ($relative in @('agent-matlab\dataset','models','vendor')) {
    $source = Join-Path $sourceRoot $relative
    $destination = Join-Path $destinationRoot $relative
    if (Test-Path -LiteralPath $source) {
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        Get-ChildItem -LiteralPath $source -Force | Copy-Item -Destination $destination -Recurse -Force
        Write-Host "Restaurado: $relative"
    } else { Write-Warning "No se encontro: $relative" }
}
Write-Host 'Reinicie MATLAB antes de iniciar el agente. Los recursos locales estan ignorados por Git.'
