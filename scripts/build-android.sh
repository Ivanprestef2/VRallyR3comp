#!/usr/bin/env bash
# Build Android (arm64-v8a, minSdk 28).
# Uso: ./scripts/build-android.sh [/ruta/a/tu/copia.gba]
# Requiere: JDK 17, Android SDK 35 + NDK 27 (JAVA_HOME, ANDROID_HOME),
# git, python3.11+, cmake 3.24+ y compilador host C++17 (para gba_recompile).
# Tu copia solo alimenta la generación local; NO se empaqueta en el APK.
# Firma: clave debug de Gradle salvo que crees tu propio
# title/android/signing.local.properties (ver el .example; nunca lo subas).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXPECTED_SHA1=edc0dce8388b92e89bbe34cdeefc1320f4c392a1
ROM="${1:-${VRALLY_ROM:-}}"
if [ -z "$ROM" ]; then
  read -r -p "Ruta a tu copia legal de V-Rally 3 (GBA, Europa): " ROM
fi
[ -f "$ROM" ] || { echo "No existe: $ROM" >&2; exit 1; }
ACTUAL="$(sha1sum "$ROM" | awk '{print $1}')"
[ "$ACTUAL" = "$EXPECTED_SHA1" ] || {
  echo "SHA-1 no coincide: $ACTUAL (esperado $EXPECTED_SHA1, Europa AVRP)" >&2; exit 1; }
ROM="$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM")"
: "${JAVA_HOME:?Define JAVA_HOME (JDK 17)}"
: "${ANDROID_HOME:=${ANDROID_SDK_ROOT:?Define ANDROID_HOME (SDK 35 + NDK 27)}}"
export ANDROID_HOME

"$ROOT/scripts/fetch-deps.sh"
# Herramienta host de recompilación (la build Android es cruzada).
cmake -S "$ROOT/title/gbarecomp" -B "$ROOT/build/host-tools" \
  -DCMAKE_BUILD_TYPE=Release -DGBARECOMP_BUILD_ORACLE=OFF
cmake --build "$ROOT/build/host-tools" --target gba_recompile --parallel

cd "$ROOT/title/android"
./gradlew assembleRelease -PgbaRom="$ROM" \
  -PgbaRecompiler="$ROOT/build/host-tools/gba_recompile"
echo "APK en: $ROOT/title/android/app/build/outputs/apk/release/"
