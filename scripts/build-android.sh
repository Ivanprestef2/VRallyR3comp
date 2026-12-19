#!/usr/bin/env bash
# Build Android (arm64-v8a, minSdk 28).
# Uso: ./scripts/build-android.sh [/ruta/a/tu/copia.gba]
# Requiere: JDK 17, Android SDK 35 + NDK 27.1.12297006 + CMake SDK 3.31.1
# (JAVA_HOME, ANDROID_HOME), git, python3.11+, cmake 3.24+ y compilador
# host C++17 (para gba_recompile). scripts/install-tools.sh lo prepara.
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
ROM="${ROM%\"}"; ROM="${ROM#\"}"
[ -f "$ROM" ] || { echo "No existe: $ROM" >&2; exit 1; }
ACTUAL="$(sha1sum "$ROM" | awk '{print $1}')"
[ "$ACTUAL" = "$EXPECTED_SHA1" ] || {
  echo "SHA-1 no coincide: $ACTUAL (esperado $EXPECTED_SHA1, Europa AVRP)" >&2; exit 1; }
ROM="$(cd "$(dirname "$ROM")" && pwd)/$(basename "$ROM")"
: "${JAVA_HOME:?Define JAVA_HOME (JDK 17)}"
: "${ANDROID_HOME:=${ANDROID_SDK_ROOT:?Define ANDROID_HOME (SDK 35 + NDK 27)}}"
export ANDROID_HOME
export PATH="$HOME/.local/cmake-3.31.6-linux-x86_64/bin:$HOME/.local/bin:$PATH"

# JAVA_HOME debe ser un JDK 17 de verdad (Gradle/AGP no aceptan otro).
if [ ! -x "$JAVA_HOME/bin/java" ]; then
  echo "[ERROR] JAVA_HOME=$JAVA_HOME no contiene bin/java." >&2; exit 1
fi
JAVA_VER="$("$JAVA_HOME/bin/java" -version 2>&1 | head -n1)"
case "$JAVA_VER" in
  *'"17.'*|*'"17"'*) echo "JDK: $JAVA_VER" ;;
  *) echo "[ERROR] JAVA_HOME no es JDK 17: $JAVA_VER" >&2
     echo "        Ejecuta scripts/install-tools.sh --android." >&2; exit 1 ;;
esac
# NDK exacto fijado por el proyecto.
if [ ! -d "$ANDROID_HOME/ndk/27.1.12297006" ]; then
  echo "[ERROR] Falta el NDK 27.1.12297006 en $ANDROID_HOME/ndk." >&2
  echo "        Ejecuta scripts/install-tools.sh --android." >&2; exit 1
fi
if [ ! -d "$ANDROID_HOME/cmake/3.31.1" ]; then
  echo "[AVISO] Falta el CMake SDK 3.31.1; AGP usara el cmake del PATH." >&2
  echo "        scripts/install-tools.sh --android lo instala." >&2
fi

"$ROOT/scripts/fetch-deps.sh"

# Herramienta host de recompilación (la build Android es cruzada).
HOST_BUILD="$ROOT/build/host-tools"
if [ -f "$HOST_BUILD/CMakeCache.txt" ] && \
   ! grep -qs "^CMAKE_HOME_DIRECTORY:INTERNAL=$ROOT/title/gbarecomp\$" "$HOST_BUILD/CMakeCache.txt"; then
  echo "Borrando build/host-tools anterior (cache de otra ruta)..."
  rm -rf "$HOST_BUILD"
fi
PY_ARGS=()
if [ -n "${VRALLY_PYTHON:-}" ] && [ -x "${VRALLY_PYTHON:-}" ]; then
  PY_ARGS=(-DPython3_EXECUTABLE="$VRALLY_PYTHON")
fi
cmake -S "$ROOT/title/gbarecomp" -B "$HOST_BUILD" \
  -DCMAKE_BUILD_TYPE=Release -DGBARECOMP_BUILD_ORACLE=OFF "${PY_ARGS[@]}"
cmake --build "$HOST_BUILD" --target gba_recompile --parallel 4

chmod +x "$ROOT/title/android/gradlew"
cd "$ROOT/title/android"
# gbaCmakeVersion selecciona el CMake gestionado por el SDK (3.31.1):
# sin el, AGP depende del cmake del PATH y puede no encontrar ninguno.
./gradlew assembleRelease -PgbaRom="$ROM" \
  -PgbaRecompiler="$HOST_BUILD/gba_recompile" \
  -PgbaCmakeVersion=3.31.1

# APK mas nuevo, existente y con tamano > 0.
APK="$(ls -t "$ROOT/title/android/app/build/outputs/apk/release/"*.apk 2>/dev/null | head -n1 || true)"
if [ -z "$APK" ] || [ ! -s "$APK" ]; then
  echo "[ERROR] Gradle termino pero no hay APK valido en app/build/outputs/apk/release/." >&2
  exit 1
fi
echo "APK listo: $APK ($(stat -c%s "$APK") bytes)"
