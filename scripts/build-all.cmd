@echo off
setlocal EnableExtensions EnableDelayedExpansion
title VRally3Recomp - Instalar herramientas y compilar todo
rem ============================================================
rem  VRally3Recomp v3 - todo-en-uno para Windows (CMD)
rem
rem  Doble clic en COMPILAR-TODO.cmd, o arrastra tu copia .gba
rem  encima de el. Este script:
rem    1. Verifica tu copia legal (SHA-1, Europa AVRP).
rem    2. Instala las herramientas que falten (con tu permiso):
rem       Windows: Git, Python y MSYS2/MinGW (winget + pacman)
rem       WSL:     Ubuntu + apt y, para Android, JDK 17 +
rem                SDK 35 + NDK 27.1.12297006 + CMake SDK 3.31.1
rem    3. Compila Windows (MinGW/Ninja), Linux y Android.
rem       Linux/Android compilan dentro de WSL en
rem       ~/VRally3Recomp-build (no sobre /mnt/c: lento y con
rem       problemas de permisos/CRLF); los ZIP vuelven a dist\.
rem    4. Genera y verifica los ZIP en dist\:
rem         VRally3Recomp-Windows.zip (exe+game.toml+assets)
rem         VRally3Recomp-Linux.zip   (binario+game.toml+assets)
rem         VRally3Recomp-Android.zip (APK)
rem
rem  Tu copia solo se usa localmente. Los ZIP llevan codigo
rem  generado desde tu copia: son para tus pruebas, no los
rem  subas a GitHub ni los repartas.
rem ============================================================

cd /d "%~dp0.."
set "ROOT=%CD%"
set "EXPECTED_SHA1=edc0dce8388b92e89bbe34cdeefc1320f4c392a1"
set "OVERALL=0"

echo.
echo  ============================================
echo   VRally3Recomp - Instalar y compilar
echo  ============================================
echo   Proyecto: %ROOT%
echo.

rem Ruta muy larga: CMake/MinGW/Gradle sufren con rutas >~80-100.
set "ROOTLEN=0"
for /l %%I in (0,1,300) do if not "!ROOT:~%%I,1!"=="" set /a ROOTLEN=%%I+1
if !ROOTLEN! GTR 80 (
    echo  [AVISO] La ruta del proyecto es larga ^(!ROOTLEN! caracteres^).
    echo          Si algo falla por rutas, mueve el proyecto a una
    echo          ruta corta, p. ej. C:\dev\VRally3Recomp, y reintenta.
    echo.
)
rem Espacio libre en C: herramientas+builds necesitan bastante.
set "FREEGB="
for /f "delims=" %%F in ('powershell -NoProfile -Command "[math]::Floor((Get-PSDrive C).Free/1GB)" 2^>nul') do set "FREEGB=%%F"
if defined FREEGB (
    if !FREEGB! LSS 25 (
        echo  [AVISO] Solo quedan !FREEGB! GB libres en C:. MSYS2, WSL,
        echo          SDK/NDK y las builds pueden necesitar 25 GB o mas.
        echo.
    )
)

rem ---------- 1. Tu copia ----------
set "ROM=%~1"
if not defined ROM set "ROM=%VRALLY_ROM%"
if not defined ROM (
    echo  Arrastra tu copia legal de V-Rally 3 ^(GBA, Europa^) a esta
    echo  ventana o escribe su ruta completa y pulsa Enter.
    echo.
    set /p "ROM=Ruta a tu copia .gba: "
)
set "ROM=%ROM:"=%"
if not defined ROM goto :sin_copia
if not exist "%ROM%" (
    echo.
    echo  [ERROR] No existe ese archivo: %ROM%
    goto :fin_error
)
for %%F in ("%ROM%") do set "ROM=%%~fF"
echo.
echo  Copia: %ROM%
set "HASH="
for /f "skip=1 delims=" %%H in ('certutil -hashfile "%ROM%" SHA1 2^>nul') do (
    if not defined HASH set "HASH=%%H"
)
set "HASH=%HASH: =%"
if "%HASH:~39,1%"=="" goto :hash_malo
if not "%HASH:~40,1%"=="" goto :hash_malo
if /i not "%HASH%"=="%EXPECTED_SHA1%" goto :hash_malo
echo  SHA-1 correcto: copia europea AVRP verificada.
goto :menu
:hash_malo
echo.
echo  [ERROR] SHA-1 no coincide o certutil fallo.
echo          Tu copia : %HASH%
echo          Esperado : %EXPECTED_SHA1%  ^(Europa, AVRP, 4 MiB^)
goto :fin_error

rem ---------- 2. Menu ----------
:menu
echo.
echo  Que quieres compilar?
echo    [1] Solo Windows   ^(MSYS2/MinGW^)
echo    [2] Solo Linux     ^(via WSL^)
echo    [3] Solo Android   ^(via WSL^)
echo    [4] TODAS + ZIPs   ^(Windows + Linux + Android^)
echo    [0] Salir
echo.
set "CHOICE=4"
set /p "CHOICE=Elige una opcion [4]: "
set "CHOICE=%CHOICE: =%"
if "%CHOICE%"=="0" goto :fin_ok
set "DO_WIN=0" & set "DO_LINUX=0" & set "DO_ANDROID=0"
if "%CHOICE%"=="1" set "DO_WIN=1"
if "%CHOICE%"=="2" set "DO_LINUX=1"
if "%CHOICE%"=="3" set "DO_ANDROID=1"
if "%CHOICE%"=="4" (set "DO_WIN=1" & set "DO_LINUX=1" & set "DO_ANDROID=1")
if "%DO_WIN%%DO_LINUX%%DO_ANDROID%"=="000" (
    echo  [ERROR] Opcion no valida: %CHOICE%
    goto :fin_error
)

echo.
set "INSTALL=S"
set /p "INSTALL=Instalar automaticamente las herramientas que falten? [S/n]: "
set "INSTALL=%INSTALL: =%"
if /i "%INSTALL%"=="n" (set "INSTALL=0") else (set "INSTALL=1")

set "WIN_OK=-" & set "LINUX_OK=-" & set "ANDROID_OK=-"
set "WIN_BUILT=0" & set "LINUX_BUILT=0" & set "ANDROID_BUILT=0"
if not exist "%ROOT%\dist" mkdir "%ROOT%\dist"

rem ---------- 3. Windows ----------
if "%DO_WIN%"=="1" call :build_windows

rem ---------- 4. Linux / Android via WSL ----------
if "%DO_LINUX%"=="1" set "NEED_WSL=1"
if "%DO_ANDROID%"=="1" set "NEED_WSL=1"
if defined NEED_WSL call :prepare_wsl
if "%DO_LINUX%"=="1" call :build_wsl linux
if "%DO_ANDROID%"=="1" call :build_wsl android

rem ---------- 5. Resumen honesto ----------
echo.
echo  ============================================
echo   RESUMEN
echo  ============================================
if "%DO_WIN%"=="1" (
    echo   Windows : !WIN_OK!
    if "!WIN_BUILT!"=="0" set "OVERALL=1"
)
if "%DO_LINUX%"=="1" (
    echo   Linux   : !LINUX_OK!
    if "!LINUX_BUILT!"=="0" set "OVERALL=1"
)
if "%DO_ANDROID%"=="1" (
    echo   Android : !ANDROID_OK!
    if "!ANDROID_BUILT!"=="0" set "OVERALL=1"
)
echo.
echo   ZIPs en: %ROOT%\dist
echo   Son para tus pruebas: llevan codigo generado desde tu
echo   copia, no los subas a GitHub ni los repartas.
if "%OVERALL%"=="1" echo   Algo de lo elegido FALLO: revisa los errores de arriba.
echo.
endlocal & exit /b %OVERALL%

rem ============================================================
rem  Subrutinas
rem ============================================================

:check_tool
where %~1 >nul 2>nul
if errorlevel 1 (
    echo  [FALTA] %~1
    set "MISSING=1"
)
exit /b 0

rem Python real >=3.11, no el stub de Microsoft Store (WindowsApps).
:check_python
set "PY_OK=0"
set "PY_PATH="
for /f "delims=" %%P in ('where python 2^>nul') do if not defined PY_PATH set "PY_PATH=%%P"
if not defined PY_PATH exit /b 0
echo !PY_PATH! | findstr /i /c:"WindowsApps" >nul
if not errorlevel 1 (
    echo  [FALTA] python es el stub de Microsoft Store: !PY_PATH!
    exit /b 0
)
set "PY_VER="
for /f "tokens=2" %%V in ('python --version 2^>^&1') do set "PY_VER=%%V"
if not defined PY_VER exit /b 0
for /f "tokens=1,2 delims=." %%A in ("!PY_VER!") do (
    set "PY_MAJ=%%A"
    set "PY_MIN=%%B"
)
if !PY_MAJ! GTR 3 set "PY_OK=1"
if !PY_MAJ! EQU 3 if !PY_MIN! GEQ 11 set "PY_OK=1"
if "!PY_OK!"=="1" (echo  [OK] python !PY_VER! en !PY_PATH!) else (echo  [FALTA] python !PY_VER! es anterior a 3.11)
exit /b 0

:winget_install
where %~1 >nul 2>nul
if not errorlevel 1 (
    echo  [OK] %~1 ya instalado.
    exit /b 0
)
echo  Instalando %~2 con winget...
winget install --id %~2 -e --accept-package-agreements --accept-source-agreements
where %~1 >nul 2>nul
if errorlevel 1 echo  [AVISO] %~1 aun no se ve en PATH; puede hacer falta reabrir la ventana.
exit /b 0

:install_windows_tools
where winget >nul 2>nul
if errorlevel 1 (
    echo  [AVISO] winget no esta disponible ^(Windows 10/11 actualizado
    echo  lo trae^). Instala a mano Git, Python 3.11+ y MSYS2
    echo  ^(https://www.msys2.org^).
    exit /b 0
)
call :winget_install git Git.Git
call :check_python
if "!PY_OK!"=="0" (
    echo  Instalando Python 3.12 con winget...
    winget install --id Python.Python.3.12 -e --accept-package-agreements --accept-source-agreements
)
rem MSYS2: GBARecomp exige MinGW GCC/G++ + Ninja en Windows, no MSVC.
if exist "C:\msys64\usr\bin\bash.exe" (
    echo  [OK] MSYS2 ya instalado en C:\msys64.
) else (
    echo  Instalando MSYS2 con winget, tarda un rato...
    winget install --id MSYS2.MSYS2 -e --accept-package-agreements --accept-source-agreements
    if not exist "C:\msys64\usr\bin\bash.exe" echo  [AVISO] MSYS2 aun no aparece en C:\msys64; revisa winget.
)
exit /b 0

:build_windows
echo.
echo  --------------------------------------------
echo   Windows: herramientas + compilacion
echo  --------------------------------------------
rem Python real primero en PATH, antes que el stub de la Store.
set "PATH=%LocalAppData%\Programs\Python\Python312;%LocalAppData%\Programs\Python\Python311;%ProgramFiles%\Git\cmd;%PATH%"
if "%INSTALL%"=="1" call :install_windows_tools
set "MISSING="
call :check_tool git
call :check_python
if "!PY_OK!"=="0" set "MISSING=1"
if not exist "C:\msys64\usr\bin\bash.exe" (
    echo  [FALTA] MSYS2 en C:\msys64
    set "MISSING=1"
)
if defined MISSING (
    echo  [ERROR] Siguen faltando herramientas. Cierra esta ventana,
    echo  abre COMPILAR-TODO.cmd de nuevo ^(PATH nuevo^) y reintenta.
    echo  Windows necesita MSYS2/MinGW ^(GBARecomp no usa MSVC^):
    echo  winget install --id MSYS2.MSYS2 -e
    set "WIN_OK=FALLO ^(faltan herramientas^)"
    exit /b 0
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\scripts\build-windows.ps1" -Rom "%ROM%"
if errorlevel 1 (
    set "WIN_OK=FALLO ^(compilacion^)"
    exit /b 0
)
rem ZIP Windows: exe + game.toml + assets + recomplauncher.json
rem (+ DLLs MinGW si quedara alguna junto al exe).
set "WBUILD=%ROOT%\build\windows"
if not exist "%WBUILD%\VRally3Recomp.exe" goto :win_zip_fallo
if not exist "%WBUILD%\game.toml" goto :win_zip_fallo
if not exist "%WBUILD%\assets" goto :win_zip_fallo
set "ZIP_EXE=%WBUILD%\VRally3Recomp.exe"
set "ZIP_TOML=%WBUILD%\game.toml"
set "ZIP_ASSETS=%WBUILD%\assets"
set "ZIP_JSON=%ROOT%\recomplauncher.json"
set "ZIP_BUILDDIR=%WBUILD%"
set "ZIP_DEST=%ROOT%\dist\VRally3Recomp-Windows.zip"
powershell -NoProfile -Command "$items=@($env:ZIP_EXE,$env:ZIP_TOML,$env:ZIP_ASSETS,$env:ZIP_JSON); $dlls=Get-ChildItem -LiteralPath $env:ZIP_BUILDDIR -Filter '*.dll' -ErrorAction SilentlyContinue; if($dlls){$items+=$dlls.FullName}; Compress-Archive -Force -LiteralPath $items -DestinationPath $env:ZIP_DEST"
if errorlevel 1 goto :win_zip_fallo
call :check_zip "%ROOT%\dist\VRally3Recomp-Windows.zip"
if "!ZIP_OK!"=="0" goto :win_zip_fallo
echo   OK  dist\VRally3Recomp-Windows.zip ^(!ZIP_SIZE! bytes^)
set "WIN_OK=OK  -^> dist\VRally3Recomp-Windows.zip"
set "WIN_BUILT=1"
exit /b 0
:win_zip_fallo
echo   [FALLO] ZIP Windows ^(falta exe/game.toml/assets o Compress-Archive fallo^)
set "WIN_OK=FALLO ^(ZIP^)"
exit /b 0

:check_zip
set "ZIP_OK=0"
set "ZIP_SIZE=0"
if exist "%~1" for %%F in ("%~1") do set "ZIP_SIZE=%%~zF"
if !ZIP_SIZE! GTR 0 set "ZIP_OK=1"
exit /b 0

rem Prepara WSL una sola vez: distro Ubuntu real, herramientas y
rem copia del arbol a ~/VRally3Recomp-build dentro de WSL.
:prepare_wsl
set "WSL_READY=0"
echo.
echo  --------------------------------------------
echo   WSL: distro, herramientas y copia del arbol
echo  --------------------------------------------
where wsl >nul 2>nul
if errorlevel 1 goto :wsl_instalar
wsl -d Ubuntu -e true >nul 2>nul
if errorlevel 1 goto :wsl_instalar
goto :wsl_listo
:wsl_instalar
if "%INSTALL%"=="1" (
    echo  No hay distro Ubuntu util en WSL. Intentando instalarla...
    echo  ^(Puede pedir permisos de administrador y reiniciar.
    echo   Si reinicia, abre Ubuntu una vez y vuelve a ejecutar.^)
    wsl --install -d Ubuntu
) else (
    echo  [ERROR] No hay distro Ubuntu en WSL. En PowerShell como
    echo  administrador:  wsl --install -d Ubuntu
)
set "LINUX_OK=FALLO ^(WSL/Ubuntu recien instalado: reinicia, abre Ubuntu y reintenta^)"
set "ANDROID_OK=FALLO ^(WSL/Ubuntu recien instalado: reinicia, abre Ubuntu y reintenta^)"
exit /b 0
:wsl_listo
set "WSL_SRC="
set "WSL_ROM="
for /f "delims=" %%P in ('wsl -d Ubuntu wslpath -a "%ROOT%" 2^>nul') do set "WSL_SRC=%%P"
for /f "delims=" %%P in ('wsl -d Ubuntu wslpath -a "%ROM%" 2^>nul') do set "WSL_ROM=%%P"
rem wslpath debe devolver una ruta Unix (/mnt/c/...). Si devuelve
rem otra cosa (p. ej. el texto de error de WSL capturado por for /f,
rem visto como "Proyecto en WSL: N"), no hay distro Ubuntu util:
rem se intenta instalar y se para con instrucciones claras.
set "WSL_SRC_OK=0"
if defined WSL_SRC if "!WSL_SRC:~0,1!"=="/" set "WSL_SRC_OK=1"
if "!WSL_SRC_OK!"=="0" goto :wsl_instalar
echo  Proyecto en WSL: !WSL_SRC!
if "%INSTALL%"=="1" (
    set "TOOLS_MODE=--all"
    if "%DO_ANDROID%"=="0" set "TOOLS_MODE=--linux"
    if "%DO_LINUX%"=="0" set "TOOLS_MODE=--android"
    echo  Instalando herramientas en WSL !TOOLS_MODE! ^(te pedira sudo^)...
    wsl -d Ubuntu bash -lc "cd '!WSL_SRC!' && chmod +x scripts/*.sh && ./scripts/install-tools.sh !TOOLS_MODE!"
    if errorlevel 1 (
        echo  [ERROR] install-tools fallo en WSL; no sigo a ciegas.
        set "LINUX_OK=FALLO (herramientas WSL)"
        set "ANDROID_OK=FALLO (herramientas WSL)"
        exit /b 0
    )
)
rem Copiar a ~/VRally3Recomp-build: compilar sobre /mnt/c es lento y
rem da problemas de permisos/CRLF. Sin build/, dist/, ROM ni clones
rem de dependencias hechos en Windows (WSL reclona los suyos).
echo  Copiando el arbol a ~/VRally3Recomp-build dentro de WSL...
wsl -d Ubuntu bash -lc "set -e; mkdir -p \"$HOME/VRally3Recomp-build\" '!WSL_SRC!/dist'; rsync -a --delete --exclude 'build/' --exclude 'dist/' --exclude '*.gba' --exclude '*.sav' --exclude '.git/' --exclude 'title/gbarecomp/' --exclude 'title/recomp-ui/' --exclude 'title/android/app/build/' --exclude 'title/android/app/.cxx/' --exclude 'title/android/.gradle/' '!WSL_SRC!/' \"$HOME/VRally3Recomp-build/\"; git config --global --add safe.directory '*'; cd \"$HOME/VRally3Recomp-build\"; chmod +x scripts/*.sh title/android/gradlew"
if errorlevel 1 (
    echo  [ERROR] No se pudo copiar el arbol a WSL ^(falta rsync?^).
    echo          Ejecuta con instalacion automatica activada.
    set "LINUX_OK=FALLO ^(copia a WSL^)"
    set "ANDROID_OK=FALLO ^(copia a WSL^)"
    exit /b 0
)
set "WSL_READY=1"
exit /b 0

:build_wsl
set "TARGET=%~1"
if "!WSL_READY!"=="0" exit /b 0
echo.
echo  --------------------------------------------
echo   Compilando %TARGET% en WSL...
echo  --------------------------------------------
if "%TARGET%"=="linux" (
    wsl -d Ubuntu bash -lc "set -e; cd \"$HOME/VRally3Recomp-build\"; ./scripts/build-linux.sh '!WSL_ROM!'; mkdir -p dist; rm -f dist/VRally3Recomp-Linux.zip; cd build/linux; zip -qr ../../dist/VRally3Recomp-Linux.zip VRally3Recomp game.toml assets; cd ../..; zip -q dist/VRally3Recomp-Linux.zip recomplauncher.json; cp dist/VRally3Recomp-Linux.zip '!WSL_SRC!/dist/'"
    if errorlevel 1 (
        set "LINUX_OK=FALLO ^(revisa el error de arriba^)"
        exit /b 0
    )
    call :check_zip "%ROOT%\dist\VRally3Recomp-Linux.zip"
    if "!ZIP_OK!"=="0" (
        set "LINUX_OK=FALLO ^(ZIP Linux no llego a dist\^)"
        exit /b 0
    )
    echo   OK  dist\VRally3Recomp-Linux.zip ^(!ZIP_SIZE! bytes, bit ejecutable conservado^)
    echo   Nota: al ejecutarlo necesita SDL2/GL del sistema Linux.
    set "LINUX_OK=OK  -^> dist\VRally3Recomp-Linux.zip"
    set "LINUX_BUILT=1"
)
if "%TARGET%"=="android" (
    wsl -d Ubuntu bash -lc "set -e; export JAVA_HOME=${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}; export ANDROID_HOME=${ANDROID_HOME:-$HOME/Android/Sdk}; cd \"$HOME/VRally3Recomp-build\"; ./scripts/build-android.sh '!WSL_ROM!'; APK=$(ls -t title/android/app/build/outputs/apk/release/*.apk | head -n1); test -s \"$APK\"; mkdir -p dist; rm -f dist/VRally3Recomp-Android.zip; zip -qj dist/VRally3Recomp-Android.zip \"$APK\"; cp dist/VRally3Recomp-Android.zip '!WSL_SRC!/dist/'; echo APK empaquetado: $APK"
    if errorlevel 1 (
        set "ANDROID_OK=FALLO ^(revisa JDK 17 / SDK 35 / NDK 27 en WSL^)"
        exit /b 0
    )
    call :check_zip "%ROOT%\dist\VRally3Recomp-Android.zip"
    if "!ZIP_OK!"=="0" (
        set "ANDROID_OK=FALLO ^(ZIP Android no llego a dist\^)"
        exit /b 0
    )
    echo   OK  dist\VRally3Recomp-Android.zip ^(!ZIP_SIZE! bytes^)
    set "ANDROID_OK=OK  -^> dist\VRally3Recomp-Android.zip"
    set "ANDROID_BUILT=1"
)
exit /b 0

:sin_copia
echo.
echo  [ERROR] No me diste la ruta de tu copia.
goto :fin_error

:fin_error
echo.
endlocal & exit /b 1

:fin_ok
endlocal & exit /b 0
