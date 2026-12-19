#!/usr/bin/env bash
# Clona GBARecomp + recomp-ui en los commits fijados y aplica el parche.
# Ver patches/README.md. Idempotente.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GBA_COMMIT=14eec36d7a32592a546dc8f24e1a681c8642f9be
UI_COMMIT=2dc0eb0e7388704eaebe33053d0077c9254ff921

# En WSL el arbol puede venir de /mnt/c (otro dueno): sin esto git se
# niega con "detected dubious ownership".
git config --global --add safe.directory '*' 2>/dev/null || true

# Clon parcial (carpeta sin .git, p. ej. descarga interrumpida): no se
# puede reutilizar ni aplicar parches encima. Se aparta con aviso y se
# reclona limpio, sin borrar nada a ciegas.
ensure_clone() {
  local url="$1" dir="$2"
  if [ -d "$dir/.git" ]; then return 0; fi
  if [ -e "$dir" ]; then
    local roto="$dir.roto-$(date +%Y%m%d-%H%M%S)"
    echo "[AVISO] $dir existe pero no es un clon git (parcial?)." >&2
    echo "        Lo aparto como $roto y reclono limpio." >&2
    mv "$dir" "$roto"
  fi
  git clone "$url" "$dir"
}

# Aplica el parche; si quedo a medias (apply interrumpido), el arbol
# queda sucio y ni reverse-check ni apply funcionan. Recuperacion:
# checkout -- . (descarta el medio parche) y reintentar una vez.
apply_patch() {
  local dir="$1" patch="$2" nombre="$3"
  if git -C "$dir" apply --reverse --check "$patch" 2>/dev/null; then
    echo "Parche $nombre ya aplicado."
    return 0
  fi
  if git -C "$dir" apply "$patch" 2>/dev/null; then
    echo "Parche $nombre aplicado."
    return 0
  fi
  echo "[AVISO] El parche $nombre no aplica (a medias?). Restauro el" >&2
  echo "        arbol con 'git checkout -- .' y reintento una vez." >&2
  git -C "$dir" checkout -- .
  git -C "$dir" clean -fd >/dev/null 2>&1 || true
  if git -C "$dir" apply "$patch"; then
    echo "Parche $nombre aplicado (tras restaurar el arbol)."
  else
    echo "[ERROR] No se pudo aplicar el parche $nombre ni tras restaurar." >&2
    echo "        Borra $dir y vuelve a ejecutar este script." >&2
    return 1
  fi
}

ensure_clone https://github.com/mstan/gbarecomp.git "$ROOT/title/gbarecomp"
git -C "$ROOT/title/gbarecomp" checkout -q "$GBA_COMMIT"
git -C "$ROOT/title/gbarecomp" submodule update --init --recursive
apply_patch "$ROOT/title/gbarecomp" "$ROOT/patches/gbarecomp-vrally3.patch" gbarecomp

ensure_clone https://github.com/mstan/recomp-ui.git "$ROOT/title/recomp-ui"
git -C "$ROOT/title/recomp-ui" checkout -q "$UI_COMMIT"
apply_patch "$ROOT/title/recomp-ui" "$ROOT/patches/recomp-ui-vrally3.patch" recomp-ui
echo "Dependencias listas."
