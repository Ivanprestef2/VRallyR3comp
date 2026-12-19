#!/usr/bin/env bash
# VRally3Recomp - instalar herramientas y compilar en Linux.
# Uso: ./COMPILAR-TODO.sh [linux|windows|android|todo] [/ruta/a/tu/copia.gba]
# Sin argumentos: todo (Linux + Windows cross + Android) y te pide tu copia.
# Genera en dist/ los ZIP de Linux, Windows y Android
# desde TU copia legal. Esos ZIP llevan codigo generado: son para tus
# pruebas, no los subas a GitHub ni los repartas.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
# Log completo para poder revisar/enviar errores aunque se cierre.
exec > >(tee -a "$ROOT/compilar.log") 2>&1
echo "== VRally3Recomp - $(date) =="
TARGET="${1:-}"
ROM="${2:-${VRALLY_ROM:-}}"
if [ -z "$TARGET" ]; then
  echo "Que quieres compilar?"
  echo "  [1] Solo Linux"
  echo "  [2] Solo Windows (cross-compile)"
  echo "  [3] Solo Android"
  echo "  [4] TODAS + ZIPs (Linux + Windows + Android)"
  read -r -p "Elige una opcion [4]: " OPCION
  case "${OPCION:-4}" in
    1) TARGET=linux ;; 2) TARGET=windows ;; 3) TARGET=android ;;
    *) TARGET=todo ;;
  esac
fi
# Si hay una copia .gba junto al script y no se paso ruta, usarla.
if [ -z "$ROM" ]; then
  for cand in "$ROOT"/*.gba; do [ -f "$cand" ] && ROM="$cand" && break; done
  [ -n "$ROM" ] && echo "Copia detectada: $ROM"
fi
case "$TARGET" in linux|windows|android|todo) ;; *)
  echo "Uso: $0 [linux|windows|android|todo] [/ruta/a/tu/copia.gba]" >&2; exit 1 ;;
esac
if [ -z "$ROM" ]; then
  read -r -p "Ruta a tu copia legal de V-Rally 3 (GBA, Europa): " ROM
fi
ROM="${ROM%\"}"; ROM="${ROM#\"}"
[ -f "$ROM" ] || { echo "No existe: $ROM" >&2; exit 1; }
ROM="$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM")"
chmod +x scripts/*.sh title/android/gradlew 2>/dev/null || true

echo "== 1. Herramientas (te pedira sudo) =="
MODE=--all
[ "$TARGET" = linux ] && MODE=--linux
[ "$TARGET" = android ] && MODE=--android
[ "$TARGET" = windows ] && MODE=--linux
./scripts/install-tools.sh "$MODE" || { echo "[FALLO] install-tools" >&2; exit 1; }
# install-tools deja JAVA_HOME/ANDROID_HOME en .profile/.bashrc; en esta
# misma sesion se fijan los valores por defecto si no vienen definidos.
export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
mkdir -p dist
LINUX_OK="-"; WINDOWS_OK="-"; ANDROID_OK="-"; OVERALL=0

if [ "$TARGET" = linux ] || [ "$TARGET" = todo ]; then
  echo "== 2. Linux =="
  if ./scripts/build-linux.sh "$ROM"; then
    rm -f dist/VRally3Recomp-Linux.zip
    (cd build/linux && zip -qr ../../dist/VRally3Recomp-Linux.zip VRally3Recomp game.toml assets) \
      && zip -q dist/VRally3Recomp-Linux.zip recomplauncher.json \
      && LINUX_OK="OK -> dist/VRally3Recomp-Linux.zip" || { LINUX_OK="FALLO (ZIP)"; OVERALL=1; }
  else LINUX_OK="FALLO (compilacion)"; OVERALL=1; fi
fi

if [ "$TARGET" = windows ] || [ "$TARGET" = todo ]; then
  echo "== 3. Windows (cross-compile MinGW) =="
  if ./scripts/build-windows-cross.sh "$ROM"; then
    rm -f dist/VRally3Recomp-Windows.zip
    (cd build/windows-cross && zip -qr ../../dist/VRally3Recomp-Windows.zip VRally3Recomp.exe game.toml assets) \
      && zip -q dist/VRally3Recomp-Windows.zip recomplauncher.json \
      && WINDOWS_OK="OK -> dist/VRally3Recomp-Windows.zip" || { WINDOWS_OK="FALLO (ZIP)"; OVERALL=1; }
  else WINDOWS_OK="FALLO (compilacion)"; OVERALL=1; fi
fi

if [ "$TARGET" = android ] || [ "$TARGET" = todo ]; then
  echo "== 4. Android =="
  if ./scripts/build-android.sh "$ROM"; then
    APK="$(ls -t title/android/app/build/outputs/apk/release/*.apk 2>/dev/null | head -n1)"
    if [ -n "$APK" ] && [ -s "$APK" ]; then
      rm -f dist/VRally3Recomp-Android.zip
      zip -qj dist/VRally3Recomp-Android.zip "$APK" \
        && ANDROID_OK="OK -> dist/VRally3Recomp-Android.zip ($APK)" || { ANDROID_OK="FALLO (ZIP)"; OVERALL=1; }
    else ANDROID_OK="FALLO (APK no encontrado)"; OVERALL=1; fi
  else ANDROID_OK="FALLO (compilacion)"; OVERALL=1; fi
fi

echo
echo "== RESUMEN =="
{ [ "$TARGET" = linux ] || [ "$TARGET" = todo ]; } && echo "  Linux   : $LINUX_OK"
{ [ "$TARGET" = windows ] || [ "$TARGET" = todo ]; } && echo "  Windows : $WINDOWS_OK"
{ [ "$TARGET" = android ] || [ "$TARGET" = todo ]; } && echo "  Android : $ANDROID_OK"
echo "  ZIPs en: $ROOT/dist (para tus pruebas; no subir a GitHub)"
echo "  Log completo: $ROOT/compilar.log"
if [ -t 0 ]; then read -r -p "Presiona Enter para cerrar..." _; fi
exit "$OVERALL"
