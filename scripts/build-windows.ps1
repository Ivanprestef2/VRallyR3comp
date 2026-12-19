# Build Windows x64. Uso:
#   .\scripts\build-windows.ps1 [-Rom C:\ruta\a\tu\copia.gba]
# Requiere: Git, Python 3.11+ y MSYS2 (C:\msys64) con el toolchain
# MinGW-w64. OJO: GBARecomp exige MinGW GCC/G++ + Ninja en Windows
# ("Windows player builds use MinGW GCC/G++ and Ninja"); Visual Studio
# / MSVC NO sirve para el ejecutable del juego. Este script instala con
# pacman los paquetes MinGW que falten (toolchain, cmake, ninja, SDL2).
# El codigo recompilado se genera localmente en build\ desde TU copia.
param([string]$Rom = $env:VRALLY_ROM)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$ExpectedSha1 = 'edc0dce8388b92e89bbe34cdeefc1320f4c392a1'
if (-not $Rom) { $Rom = Read-Host 'Ruta a tu copia legal de V-Rally 3 (GBA, Europa)' }
# Quitar comillas de arrastrar/pegar. Ojo: -LiteralPath en todo, porque
# nombres como 'V-Rally 3 [E].gba' llevan corchetes que PowerShell
# interpretaria como comodines y diria que el archivo no existe.
$Rom = $Rom.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $Rom)) { throw "No existe: $Rom" }
$Actual = (Get-FileHash -Algorithm SHA1 -LiteralPath $Rom).Hash.ToLower()
if ($Actual -ne $ExpectedSha1) {
    throw "SHA-1 no coincide: $Actual (esperado $ExpectedSha1, Europa AVRP)"
}
$Rom = (Resolve-Path -LiteralPath $Rom).Path

# --- MSYS2 / MinGW-w64 ---
$MsysRoot = if ($env:MSYS2_ROOT) { $env:MSYS2_ROOT } else { 'C:\msys64' }
$MingwBin = Join-Path $MsysRoot 'mingw64\bin'
$MsysBash = Join-Path $MsysRoot 'usr\bin\bash.exe'
if (-not (Test-Path -LiteralPath $MsysBash)) {
    throw "No se encontro MSYS2 en $MsysRoot. Instalalo con: winget install --id MSYS2.MSYS2 -e  (o desde https://www.msys2.org) y vuelve a intentarlo."
}
# OJO: NO anteponer mingw64\bin al PATH. Con MSYS2 delante, el git de
# Windows resuelve sh/git-submodule contra binarios de MSYS2 y muere
# con "'submodule' parece ser un comando de git, pero no hemos podido
# ejecutarlo" (visto en el PC de Ivan, v3.1). CMake/compiladores/ninja
# se invocan por ruta absoluta mas abajo; no necesitan PATH.
$env:MSYSTEM = 'MINGW64'
$env:CHERE_INVOKING = '1'

function Invoke-Native([string]$Exe, [string[]]$NativeArgs, [string]$What) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Exe @NativeArgs
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) { throw "Fallo $What (codigo $code)" }
}

# Si el toolchain MinGW ya esta completo (caso tipico si ya compilaste
# la v1.0.1), NO se toca pacman: un -Syu parcial puede dejar MSYS2 a
# medias (el upgrade del core cierra la shell y el resto queda sin
# actualizar, rompiendo dependencias fijadas tipo cc-libs/libgcc).
$MingwReady = (Test-Path -LiteralPath "$MingwBin\gcc.exe") -and
    (Test-Path -LiteralPath "$MingwBin\g++.exe") -and
    (Test-Path -LiteralPath "$MingwBin\cmake.exe") -and
    (Test-Path -LiteralPath "$MingwBin\ninja.exe") -and
    (Test-Path -LiteralPath "$MsysRoot\mingw64\include\SDL2\SDL.h") -and
    (Test-Path -LiteralPath "$MsysRoot\mingw64\lib\libSDL2.dll.a")
if ($MingwReady) {
    Write-Host '[OK] Toolchain MinGW ya completo (gcc, cmake, ninja, SDL2); no se toca pacman.'
} else {
    # MSYS2 recien instalado o incompleto: keyring + actualizacion
    # COMPLETA. -Syu puede cerrar la shell al actualizar el core y
    # devolver codigo 0 dejando el sistema a medias, asi que se
    # repite hasta 3 veces; la ultima pasada debe terminar bien.
    Write-Host 'Preparando MSYS2 (keyring + actualizacion completa)...'
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & $MsysBash -lc 'pacman-key --init >/dev/null 2>&1; pacman-key --populate msys2 >/dev/null 2>&1; pacman -Syu --noconfirm'
    for ($i = 2; $i -le 3; $i++) {
        Write-Host "Actualizacion MSYS2, pasada $i de 3..."
        & $MsysBash -lc 'pacman -Syu --noconfirm'
    }
    $syuCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($syuCode -ne 0) { throw "Fallo la actualizacion completa de MSYS2 (codigo $syuCode). Abre la shell MSYS2, ejecuta pacman -Syu hasta que diga que no hay nada que hacer, y reintenta." }
    # Paquetes MinGW necesarios, explicitos (el grupo toolchain pide
    # seleccion interactiva). --needed salta lo ya instalado.
    Write-Host 'Comprobando paquetes MinGW (gcc, cmake, ninja, SDL2)...'
    Invoke-Native $MsysBash @('-lc', 'pacman -S --needed --noconfirm mingw-w64-x86_64-gcc mingw-w64-x86_64-cmake mingw-w64-x86_64-ninja mingw-w64-x86_64-SDL2') 'pacman (paquetes MinGW)'
}

& "$Root\scripts\fetch-deps.ps1"

# Si una configuracion anterior uso Visual Studio, su cache envenena
# esta: CMake se niega a cambiar de generador/compilador en el mismo
# directorio. Se borra solo la carpeta de build de Windows.
$BuildDir = Join-Path $Root 'build\windows'
$Cache = Join-Path $BuildDir 'CMakeCache.txt'
if (Test-Path -LiteralPath $Cache) {
    $cacheText = Get-Content -LiteralPath $Cache -Raw
    if ($cacheText -match 'Visual Studio' -or $cacheText -notmatch 'CMAKE_GENERATOR:INTERNAL=Ninja') {
        Write-Host 'Borrando build\windows anterior (generador distinto de Ninja)...'
        Remove-Item -LiteralPath $BuildDir -Recurse -Force
    }
}

# Desde aqui mandan los comandos nativos (cmake): con 'Stop', PowerShell
# 5.1 puede convertir avisos por stderr en excepcion. Se comprueba
# $LASTEXITCODE a mano tras cada paso (Invoke-Native).
$ErrorActionPreference = 'Continue'
# GBARECOMP_MINGW_PREFIX_UNIX va en forma Unix (/c/msys64/mingw64),
# no C:/msys64/mingw64: lo consume codigo que espera rutas POSIX.
$drive = $MsysRoot.Substring(0, 1).ToLower()
$rest = ($MsysRoot.Substring(2) -replace '\\', '/')
$MingwPrefix = "/$drive$rest/mingw64"
Invoke-Native "$MingwBin\cmake.exe" @(
    '-S', "$Root\title", '-B', $BuildDir, '-G', 'Ninja',
    '-DCMAKE_BUILD_TYPE=Release',
    '-DGBARECOMP_BUILD_PROFILE=release',
    '-DGBARECOMP_PICTURE_BACKEND=android-legacy',
    '-DGBARECOMP_ALLOW_DESKTOP_LEGACY_PICTURE=ON',
    "-DCMAKE_C_COMPILER=$MingwBin/gcc.exe",
    "-DCMAKE_CXX_COMPILER=$MingwBin/g++.exe",
    "-DCMAKE_MAKE_PROGRAM=$MingwBin/ninja.exe",
    "-DGBARECOMP_ROM=$Rom",
    '-DGBARECOMP_STATIC_RELEASE=ON',
    '-DCMAKE_EXE_LINKER_FLAGS=-static -static-libgcc -static-libstdc++',
    "-DGBARECOMP_MINGW_PREFIX_UNIX=$MingwPrefix"
) 'la configuracion CMake'
Invoke-Native "$MingwBin\cmake.exe" @('--build', $BuildDir, '--parallel', '4') 'la compilacion'
$Exe = Join-Path $BuildDir 'VRally3Recomp.exe'
if (-not (Test-Path -LiteralPath $Exe)) { throw "La compilacion termino pero no aparece $Exe" }
# El exe solo no basta: necesita game.toml y assets\ al lado.
foreach ($extra in @('game.toml')) {
    if (-not (Test-Path -LiteralPath (Join-Path $BuildDir $extra))) {
        throw "La compilacion termino pero falta $extra junto al exe"
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $BuildDir 'assets'))) {
    throw 'La compilacion termino pero falta assets\ junto al exe'
}
# Enlace estatico: no deberian hacer falta DLLs MinGW sueltas. Si
# apareciera alguna en build\windows, el empaquetado la incluye.
$dlls = Get-ChildItem -LiteralPath $BuildDir -Filter '*.dll' -ErrorAction SilentlyContinue
if ($dlls) {
    Write-Host "Aviso: DLLs junto al exe (iran en el ZIP): $($dlls.Name -join ', ')"
}
Write-Host "Listo: $Exe (+ game.toml + assets\)"
