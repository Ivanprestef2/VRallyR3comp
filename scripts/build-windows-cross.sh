#!/usr/bin/env bash
# Build Windows x64 por cross-compile desde Linux (MinGW-w64).
# Uso: ./scripts/build-windows-cross.sh [/ruta/a/tu/copia.gba]
# Instala con apt gcc/g++-mingw-w64-x86-64 + ninja si faltan, compila
# SDL2 2.32.10 estatico para MinGW una sola vez en
# ~/.cache/vrally3recomp/sdl2-mingw-prefix y genera el .exe con enlace
# estatico (sin DLLs sueltas) en build/windows-cross/.
# El codigo recompilado se genera localmente desde TU copia.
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
export PATH="$HOME/.local/cmake-3.31.6-linux-x86_64/bin:$HOME/.local/bin:$PATH"

if ! command -v x86_64-w64-mingw32-g++ >/dev/null || ! command -v ninja >/dev/null; then
  echo "== Instalando MinGW-w64 + Ninja (sudo) =="
  sudo apt-get update
  sudo apt-get install -y gcc-mingw-w64-x86-64 g++-mingw-w64-x86-64 ninja-build curl
fi

CACHE="$HOME/.cache/vrally3recomp"
PREFIX="$CACHE/sdl2-mingw-prefix"
mkdir -p "$CACHE"
TOOLCHAIN="$CACHE/mingw-toolchain.cmake"
cat > "$TOOLCHAIN" <<EOF
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER x86_64-w64-mingw32-gcc)
set(CMAKE_CXX_COMPILER x86_64-w64-mingw32-g++)
set(CMAKE_RC_COMPILER x86_64-w64-mingw32-windres)
set(CMAKE_FIND_ROOT_PATH /usr/x86_64-w64-mingw32 $PREFIX)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF

if [ ! -f "$PREFIX/lib/libSDL2.a" ]; then
  echo "== Compilando SDL2 2.32.10 estatico para MinGW (una sola vez) =="
  cd "$CACHE"
  [ -f SDL2-2.32.10.tar.gz ] || curl -fL -o SDL2-2.32.10.tar.gz \
    https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz
  rm -rf SDL2-2.32.10 sdl2-mingw-build
  tar xzf SDL2-2.32.10.tar.gz
  cmake -S SDL2-2.32.10 -B sdl2-mingw-build -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF
  cmake --build sdl2-mingw-build --parallel 4
  cmake --install sdl2-mingw-build
  cd "$ROOT"
fi

if [ ! -f "$PREFIX/lib/libz.a" ]; then
  echo "== Compilando zlib estatico para MinGW (una sola vez) =="
  cd "$CACHE"
  [ -f zlib-1.3.1.tar.gz ] || curl -fL -o zlib-1.3.1.tar.gz \
    https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz
  rm -rf zlib-1.3.1 zlib-mingw-build
  tar xzf zlib-1.3.1.tar.gz
  cmake -S zlib-1.3.1 -B zlib-mingw-build -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX"
  cmake --build zlib-mingw-build --parallel 4
  cmake --install zlib-mingw-build
  cd "$ROOT"
fi

"$ROOT/scripts/fetch-deps.sh"
# Cross-compile: el generador de codigo (gba_recompile) tiene que ser un
# ejecutable del host Linux, no de Windows. Si la build Linux ya lo dejo
# en build/linux/host-tools se reutiliza; si no, se compila suelto.
RECOMPILER="$ROOT/build/linux/host-tools/gba_recompile"
if [ ! -x "$RECOMPILER" ]; then
  echo "== Compilando gba_recompile para el host =="
  cmake -S "$ROOT/title/gbarecomp" -B "$ROOT/build/host-tools" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DGBARECOMP_BUILD_ORACLE=OFF
  cmake --build "$ROOT/build/host-tools" --target gba_recompile --parallel 4
  RECOMPILER="$ROOT/build/host-tools/gba_recompile"
fi
[ -x "$RECOMPILER" ] || { echo "No se pudo compilar gba_recompile host" >&2; exit 1; }
BUILD="$ROOT/build/windows-cross"
if [ -f "$BUILD/CMakeCache.txt" ] && \
   ! grep -qs "^CMAKE_HOME_DIRECTORY:INTERNAL=$ROOT/title\$" "$BUILD/CMakeCache.txt"; then
  echo "Borrando build/windows-cross anterior (otra ruta)..."
  rm -rf "$BUILD"
fi
PY_ARGS=()
if [ -n "${VRALLY_PYTHON:-}" ] && [ -x "${VRALLY_PYTHON:-}" ]; then
  PY_ARGS=(-DPython3_EXECUTABLE="$VRALLY_PYTHON")
fi
cmake -S "$ROOT/title" -B "$BUILD" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
  -DCMAKE_BUILD_TYPE=Release \
  -DGBARECOMP_BUILD_PROFILE=release -DGBARECOMP_PICTURE_BACKEND=android-legacy -DGBARECOMP_ALLOW_DESKTOP_LEGACY_PICTURE=ON \
  -DCMAKE_PREFIX_PATH="$PREFIX" \
  -DGBARECOMP_ROM="$ROM" \
  -DGBARECOMP_RECOMPILER="$RECOMPILER" \
  -DGBARECOMP_STATIC_RELEASE=ON \
  "-DCMAKE_EXE_LINKER_FLAGS=-static -static-libgcc -static-libstdc++" \
  -DGBARECOMP_MINGW_PREFIX_UNIX="$PREFIX" \
  "${PY_ARGS[@]}"
cmake --build "$BUILD" --parallel 4
[ -f "$BUILD/VRally3Recomp.exe" ] || { echo "Falta VRally3Recomp.exe" >&2; exit 1; }
[ -f "$BUILD/game.toml" ] || { echo "Falta game.toml junto al exe" >&2; exit 1; }
[ -d "$BUILD/assets" ] || { echo "Falta assets/ junto al exe" >&2; exit 1; }
x86_64-w64-mingw32-strip "$BUILD/VRally3Recomp.exe" 2>/dev/null || true
echo "Listo: $BUILD/VRally3Recomp.exe (+ game.toml + assets/)"
