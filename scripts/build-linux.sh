#!/usr/bin/env bash
# Build Linux. Uso: ./scripts/build-linux.sh [/ruta/a/tu/copia.gba]
# Requiere: git, python3.11+, cmake 3.24+, compilador C++17, SDL2 dev
# (con OpenGL/GLX: libsdl2-dev de Ubuntu lo trae; un SDL sin GLX deja
# el launcher sin abrir). scripts/install-tools.sh lo deja todo listo.
# El código recompilado se genera localmente en build/ desde TU copia.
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

# Python: install-tools puede haber dejado un 3.12 concreto.
PY_ARGS=()
if [ -n "${VRALLY_PYTHON:-}" ] && [ -x "${VRALLY_PYTHON:-}" ]; then
  PY_ARGS=(-DPython3_EXECUTABLE="$VRALLY_PYTHON")
fi
# CMake de ~/.local si install-tools lo puso ahi.
export PATH="$HOME/.local/cmake-3.31.6-linux-x86_64/bin:$HOME/.local/bin:$PATH"

"$ROOT/scripts/fetch-deps.sh"

BUILD="$ROOT/build/linux"
# Cache de otra ruta/generador (arbol copiado, build anterior distinto):
# CMake se niega a reconfigurar; se borra solo esta carpeta de build.
if [ -f "$BUILD/CMakeCache.txt" ]; then
  if ! grep -qs "^CMAKE_HOME_DIRECTORY:INTERNAL=$ROOT/title\$" "$BUILD/CMakeCache.txt"; then
    echo "Borrando build/linux anterior (cache de otra ruta)..."
    rm -rf "$BUILD"
  fi
fi
cmake -S "$ROOT/title" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=Release -DGBARECOMP_BUILD_PROFILE=release -DGBARECOMP_PICTURE_BACKEND=android-legacy -DGBARECOMP_ALLOW_DESKTOP_LEGACY_PICTURE=ON -DGBARECOMP_ROM="$ROM" "${PY_ARGS[@]}"
cmake --build "$BUILD" --parallel 4

# El ejecutable solo no basta: necesita game.toml y assets/ al lado.
for f in "$BUILD/VRally3Recomp" "$BUILD/game.toml"; do
  [ -s "$f" ] || { echo "[ERROR] Falta $f tras compilar." >&2; exit 1; }
done
[ -d "$BUILD/assets" ] || { echo "[ERROR] Falta $BUILD/assets tras compilar." >&2; exit 1; }
strip "$BUILD/VRally3Recomp" 2>/dev/null || true
echo "Listo: $BUILD/VRally3Recomp (+ game.toml + assets/)"
echo "Nota: al ejecutarlo necesita SDL2/GL del sistema (libsdl2-2.0-0, libgl1)."
