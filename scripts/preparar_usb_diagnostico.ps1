$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $projectRoot 'prosthesis-code'
$sketchPath = Join-Path $projectRoot 'build\Handi_USB_Diagnostico'
New-Item -ItemType Directory -Path $sketchPath -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $sourcePath 'Handi_USB_Diagnostico\Handi_USB_Diagnostico.ino') -Destination $sketchPath
foreach ($driver in @('ESP32Encoder.h','ESP32Encoder.cpp','InterruptEncoder.h','InterruptEncoder.cpp')) {
    Copy-Item -LiteralPath (Join-Path $sourcePath $driver) -Destination $sketchPath
}
# El driver original se distribuia como biblioteca. Dentro del sketch se
# resuelve su cabecera local con comillas, sin cambiar el original compartido.
$encoderSource = Join-Path $sketchPath 'ESP32Encoder.cpp'
$content = [IO.File]::ReadAllText($encoderSource).Replace('#include <ESP32Encoder.h>', '#include "ESP32Encoder.h"')
[IO.File]::WriteAllText($encoderSource, $content)
Write-Host "Sketch de diagnostico preparado: $sketchPath"
