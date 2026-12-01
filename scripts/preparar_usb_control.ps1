$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $projectRoot 'prosthesis-code'
$sketchPath = Join-Path $projectRoot 'build\Handi_USB_Control'
New-Item -ItemType Directory -Path $sketchPath -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $sourcePath 'Handi_USB_Control\Handi_USB_Control.ino') -Destination $sketchPath
foreach ($driver in @('ESP32Encoder.h','ESP32Encoder.cpp','InterruptEncoder.h','InterruptEncoder.cpp')) {
    Copy-Item -LiteralPath (Join-Path $sourcePath $driver) -Destination $sketchPath
}
$encoderSource = Join-Path $sketchPath 'ESP32Encoder.cpp'
$content = [IO.File]::ReadAllText($encoderSource).Replace('#include <ESP32Encoder.h>', '#include "ESP32Encoder.h"')
[IO.File]::WriteAllText($encoderSource, $content)
Write-Host "Sketch preparado, NO cargado: $sketchPath"
