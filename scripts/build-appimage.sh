#!/usr/bin/env bash
# Empaqueta build/linux/ como AppImage x86-64 (formato RecompLauncher:
# se desempaqueta y se juega desde la carpeta extraida, con
# recomplauncher.json junto al ejecutable).
# Uso: ./scripts/build-appimage.sh [salida.AppImage]
# Requiere build/linux/VRally3Recomp (+game.toml+assets/) ya compilado
# con scripts/build-linux.sh, SDL2 completo accesible via
# VRALLY_SDL_LIB=/ruta/a/libSDL2-2.0.so.0 (o el del sistema) y
# mksquashfs + runtime AppImage tipo 2 (VRALLY_APPIMAGE_RUNTIME) o
# appimagetool en el PATH.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build/linux"
OUT="${1:-$ROOT/dist/VRally3Recomp-v1.0.5-linux-x86_64.AppImage}"
[ -x "$BUILD/VRally3Recomp" ] || { echo "Falta $BUILD/VRally3Recomp; compila antes con scripts/build-linux.sh" >&2; exit 1; }
[ -f "$BUILD/game.toml" ] && [ -d "$BUILD/assets" ] || { echo "Faltan game.toml/assets en $BUILD" >&2; exit 1; }

APPDIR="$(mktemp -d)/VRally3Recomp.AppDir"
mkdir -p "$APPDIR/lib" "$APPDIR/licenses" "$(dirname "$OUT")"
cp "$BUILD/VRally3Recomp" "$APPDIR/VRally3Recomp"
strip "$APPDIR/VRally3Recomp" 2>/dev/null || true
cp "$BUILD/game.toml" "$APPDIR/game.toml"
cp -r "$BUILD/assets" "$APPDIR/assets"
cp "$ROOT/recomplauncher.json" "$APPDIR/recomplauncher.json"
cp -r "$ROOT/licenses/." "$APPDIR/licenses/"

# SDL2 completo junto al ejecutable (RUNPATH $ORIGIN/lib). Sin SDL de
# juego el launcher no abre: no vale un SDL minimo sin GLX/audio.
SDL_LIB="${VRALLY_SDL_LIB:-}"
if [ -z "$SDL_LIB" ]; then
  SDL_LIB="$(ldd "$BUILD/VRally3Recomp" | awk '/libSDL2-2.0.so.0/ {print $3}')"
fi
[ -n "$SDL_LIB" ] && [ -f "$SDL_LIB" ] || { echo "No encuentro libSDL2-2.0.so.0 (define VRALLY_SDL_LIB)" >&2; exit 1; }
cp -L "$SDL_LIB" "$APPDIR/lib/libSDL2-2.0.so.0"
# Librerias de fuentes del launcher, si el binario las enlaza.
for lib in libfreetype.so.6 libharfbuzz.so.0 libpng16.so.16 libgraphite2.so.3 libbz2.so.1.0 libbrotlidec.so.1 libbrotlicommon.so.1; do
  p="$(ldd "$BUILD/VRally3Recomp" | awk -v l="$lib" '$1==l {print $3}')"
  [ -n "$p" ] && [ -f "$p" ] && cp -L "$p" "$APPDIR/lib/$lib" || true
done
if command -v patchelf >/dev/null; then
  patchelf --set-rpath '$ORIGIN/lib' "$APPDIR/VRally3Recomp"
fi

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
cd "$HERE"
exec "$HERE/VRally3Recomp" "$@"
EOF
chmod +x "$APPDIR/AppRun" "$APPDIR/VRally3Recomp"
cat > "$APPDIR/VRally3Recomp.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=VRally3Recomp
Exec=VRally3Recomp
Icon=VRally3Recomp
Categories=Game;
EOF
# Icono minimo 1x1 si el repo no trae uno (appimagetool lo exige).
python3 - "$APPDIR/VRally3Recomp.png" <<'PY'
import struct, sys, zlib
def chunk(t, d):
    c = struct.pack(">I", len(d)) + t + d
    return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)
idat = zlib.compress(b"\x00\x20\x40\x80")
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))
PY

if command -v appimagetool >/dev/null; then
  ARCH=x86_64 appimagetool "$APPDIR" "$OUT"
elif [ -n "${VRALLY_APPIMAGE_RUNTIME:-}" ] && command -v mksquashfs >/dev/null; then
  SQ="$(mktemp -u).squashfs"
  mksquashfs "$APPDIR" "$SQ" -root-owned -noappend -comp zstd -quiet
  cat "$VRALLY_APPIMAGE_RUNTIME" "$SQ" > "$OUT"
  rm -f "$SQ"
else
  echo "Instala appimagetool o define VRALLY_APPIMAGE_RUNTIME (runtime tipo 2) con mksquashfs" >&2
  exit 1
fi
chmod +x "$OUT"
echo "Listo: $OUT"
echo "Verifica: $OUT --appimage-extract y ejecuta squashfs-root/VRally3Recomp"
