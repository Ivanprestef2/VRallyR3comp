#!/usr/bin/env bash
# Clona GBARecomp + recomp-ui en los commits fijados y aplica el parche.
# Ver patches/README.md. Idempotente.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GBA_COMMIT=14eec36d7a32592a546dc8f24e1a681c8642f9be
UI_COMMIT=2dc0eb0e7388704eaebe33053d0077c9254ff921

if [ ! -d "$ROOT/title/gbarecomp/.git" ]; then
  git clone https://github.com/mstan/gbarecomp.git "$ROOT/title/gbarecomp"
fi
git -C "$ROOT/title/gbarecomp" checkout -q "$GBA_COMMIT"
git -C "$ROOT/title/gbarecomp" submodule update --init --recursive

if git -C "$ROOT/title/gbarecomp" apply --reverse --check "$ROOT/patches/gbarecomp-vrally3.patch" 2>/dev/null; then
  echo "Parche gbarecomp ya aplicado."
else
  git -C "$ROOT/title/gbarecomp" apply "$ROOT/patches/gbarecomp-vrally3.patch"
  echo "Parche gbarecomp aplicado."
fi

if [ ! -d "$ROOT/title/recomp-ui/.git" ]; then
  git clone https://github.com/mstan/recomp-ui.git "$ROOT/title/recomp-ui"
fi
git -C "$ROOT/title/recomp-ui" checkout -q "$UI_COMMIT"
if git -C "$ROOT/title/recomp-ui" apply --reverse --check "$ROOT/patches/recomp-ui-vrally3.patch" 2>/dev/null; then
  echo "Parche recomp-ui ya aplicado."
else
  git -C "$ROOT/title/recomp-ui" apply "$ROOT/patches/recomp-ui-vrally3.patch"
  echo "Parche recomp-ui aplicado."
fi
echo "Dependencias listas."
