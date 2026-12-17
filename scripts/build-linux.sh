#!/usr/bin/env bash
# Build Linux. Uso: ./scripts/build-linux.sh [/ruta/a/tu/copia.gba]
# Requiere: git, python3.11+, cmake 3.24+, compilador C++17, SDL2 dev.
# El código recompilado se genera localmente en build/ desde TU copia.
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

"$ROOT/scripts/fetch-deps.sh"
cmake -S "$ROOT/title" -B "$ROOT/build/linux" \
  -DCMAKE_BUILD_TYPE=Release -DGBARECOMP_ROM="$ROM"
cmake --build "$ROOT/build/linux" --parallel
echo "Listo: $ROOT/build/linux/VRally3Recomp"
