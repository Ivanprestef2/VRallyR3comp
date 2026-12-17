# Build Windows x64. Uso:
#   .\scripts\build-windows.ps1 [-Rom C:\ruta\a\tu\copia.gba]
# Requiere: Git, Python 3.11+, CMake 3.24+, Visual Studio 2022 (C++).
# El codigo recompilado se genera localmente en build\ desde TU copia.
param([string]$Rom = $env:VRALLY_ROM)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$ExpectedSha1 = 'edc0dce8388b92e89bbe34cdeefc1320f4c392a1'
if (-not $Rom) { $Rom = Read-Host 'Ruta a tu copia legal de V-Rally 3 (GBA, Europa)' }
if (-not (Test-Path $Rom)) { throw "No existe: $Rom" }
$Actual = (Get-FileHash -Algorithm SHA1 $Rom).Hash.ToLower()
if ($Actual -ne $ExpectedSha1) {
    throw "SHA-1 no coincide: $Actual (esperado $ExpectedSha1, Europa AVRP)"
}
$Rom = (Resolve-Path $Rom).Path

& "$Root\scripts\fetch-deps.ps1"
cmake -S "$Root\title" -B "$Root\build\windows" -G 'Visual Studio 17 2022' -A x64 `
    -DGBARECOMP_ROM="$Rom"
if ($LASTEXITCODE -ne 0) { throw 'Fallo la configuracion CMake' }
cmake --build "$Root\build\windows" --config Release --parallel
if ($LASTEXITCODE -ne 0) { throw 'Fallo la compilacion' }
Write-Host "Listo: $Root\build\windows\Release\VRally3Recomp.exe"
