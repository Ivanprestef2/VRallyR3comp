#!/usr/bin/env bash
# VRally3Recomp - instala las herramientas de compilacion en Linux / WSL.
#
# Uso:
#   ./scripts/install-tools.sh            # Linux + Android
#   ./scripts/install-tools.sh --linux    # solo build Linux
#   ./scripts/install-tools.sh --android  # solo build Android (incluye base)
#   ./scripts/install-tools.sh --help
#
# Instala con apt: git, python3, cmake, build-essential, libsdl2-dev,
# curl, unzip, zip, rsync. Comprueba python3>=3.11 y cmake>=3.24 (las
# versiones viejas de Ubuntu no llegan): si no, instala python3.12
# (apt/deadsnakes) y CMake 3.31.6 (tarball de Kitware en ~/.local).
# Para Android ademas: OpenJDK 17 y, en ~/Android/Sdk, command-line
# tools + platform-tools + plataforma 35 + build-tools 35 +
# NDK 27.1.12297006 + CMake SDK 3.31.1. Idempotente.
# Te pedira tu contrasena de sudo para apt.
set -euo pipefail

MODE="${1:---all}"
case "$MODE" in
  --all|--linux|--android) ;;
  --help|-h)
    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
    exit 0 ;;
  *) echo "Uso: $0 [--all|--linux|--android|--help]" >&2; exit 1 ;;
esac

# version_ge ACTUAL MINIMA -> 0 si ACTUAL >= MINIMA
version_ge() {
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]
}
python_version() { "$1" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || echo "0.0"; }
cmake_version() { cmake --version 2>/dev/null | head -n1 | awk '{print $3}'; }

echo "== Herramientas base (apt) =="
sudo apt-get update
sudo apt-get install -y git python3 cmake build-essential libsdl2-dev \
  curl unzip zip rsync file ca-certificates

# --- Python >= 3.11 ---
PYBIN="$(command -v python3 || true)"
if [ -z "$PYBIN" ] || ! version_ge "$(python_version "$PYBIN")" "3.11"; then
  echo "python3 del sistema es $(python_version "${PYBIN:-python3}") (<3.11); busco 3.12..."
  if ! sudo apt-get install -y python3.12 python3.12-venv 2>/dev/null; then
    echo "Anadiendo PPA deadsnakes para python3.12..."
    sudo apt-get install -y software-properties-common
    sudo add-apt-repository -y ppa:deadsnakes/ppa
    sudo apt-get update
    sudo apt-get install -y python3.12 python3.12-venv
  fi
  PYBIN="$(command -v python3.12 || true)"
fi
if [ -z "$PYBIN" ] || ! version_ge "$(python_version "$PYBIN")" "3.11"; then
  echo "[ERROR] No se pudo conseguir Python >= 3.11." >&2
  echo "        Instala Python 3.12 a mano y exporta VRALLY_PYTHON=/ruta/python3.12" >&2
  exit 1
fi
echo "Python: $PYBIN ($(python_version "$PYBIN"))"
export VRALLY_PYTHON="$PYBIN"

# --- CMake >= 3.24 ---
if ! command -v cmake >/dev/null || ! version_ge "$(cmake_version)" "3.24"; then
  echo "cmake del sistema es $(cmake_version 2>/dev/null || echo ninguno) (<3.24); instalo 3.31.6 en ~/.local..."
  CMAKE_TGZ="$(mktemp /tmp/cmake-XXXXXX.tar.gz)"
  curl -fL -o "$CMAKE_TGZ" \
    https://github.com/Kitware/CMake/releases/download/v3.31.6/cmake-3.31.6-linux-x86_64.tar.gz
  mkdir -p "$HOME/.local"
  tar -xzf "$CMAKE_TGZ" -C "$HOME/.local"
  rm -f "$CMAKE_TGZ"
  ln -sfn "$HOME/.local/cmake-3.31.6-linux-x86_64/bin/cmake" "$HOME/.local/bin/cmake" 2>/dev/null || {
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$HOME/.local/cmake-3.31.6-linux-x86_64/bin/cmake" "$HOME/.local/bin/cmake"
  }
  export PATH="$HOME/.local/cmake-3.31.6-linux-x86_64/bin:$HOME/.local/bin:$PATH"
  hash -r
fi
if ! version_ge "$(cmake_version)" "3.24"; then
  echo "[ERROR] No se pudo conseguir CMake >= 3.24 (hay $(cmake_version))." >&2
  exit 1
fi
echo "CMake: $(command -v cmake) ($(cmake_version))"

# Dejar PATH/VRALLY_PYTHON fijos para futuras terminales (bashrc y profile:
# WSL puede arrancar login o no segun como se invoque).
write_exports() {
  local marker="# VRally3Recomp build tools"
  local f
  for f in "$HOME/.bashrc" "$HOME/.profile"; do
    touch "$f"
    if ! grep -qs "$marker" "$f"; then
      {
        echo ""
        echo "$marker"
        echo "export VRALLY_PYTHON=$VRALLY_PYTHON"
        echo 'export PATH="$HOME/.local/cmake-3.31.6-linux-x86_64/bin:$HOME/.local/bin:$PATH"'
        if [ -n "${JAVA_HOME:-}" ]; then echo "export JAVA_HOME=$JAVA_HOME"; fi
        if [ -n "${ANDROID_HOME:-}" ]; then
          echo "export ANDROID_HOME=$ANDROID_HOME"
          echo 'export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"'
        fi
      } >> "$f"
      echo "Variables anadidas a $f"
    fi
  done
}

if [ "$MODE" = "--linux" ]; then
  write_exports
  echo "Listo: herramientas Linux instaladas."
  git --version; "$VRALLY_PYTHON" --version; cmake --version | head -n1
  exit 0
fi

echo "== JDK 17 =="
sudo apt-get install -y openjdk-17-jdk
if [ -d /usr/lib/jvm/java-17-openjdk-amd64 ]; then
  export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
else
  export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")"
fi
"$JAVA_HOME/bin/java" -version

echo "== Android SDK 35 + build-tools 35 + NDK 27.1.12297006 + CMake 3.31.1 =="
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$SDKMANAGER" ]; then
  echo "Descargando Android command-line tools..."
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  TMP_ZIP="$(mktemp /tmp/cmdline-tools-XXXXXX.zip)"
  curl -fL -o "$TMP_ZIP" \
    https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
  rm -rf "$ANDROID_HOME/cmdline-tools/latest" /tmp/cmdline-tools-extract
  mkdir -p /tmp/cmdline-tools-extract
  unzip -q "$TMP_ZIP" -d /tmp/cmdline-tools-extract
  mv /tmp/cmdline-tools-extract/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
  rm -f "$TMP_ZIP"
fi
yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" --licenses >/dev/null || true
# cmake;3.31.1: AGP necesita un CMake del SDK si el del PATH no le vale;
# build-android.sh lo selecciona con -PgbaCmakeVersion=3.31.1.
"$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-35" "build-tools;35.0.0" \
  "ndk;27.1.12297006" "cmake;3.31.1"

write_exports

echo "== Comprobacion final (sdkmanager --list_installed) =="
"$SDKMANAGER" --sdk_root="$ANDROID_HOME" --list_installed 2>/dev/null \
  | grep -E 'platform-tools|platforms;android-35|build-tools;35|ndk;27|cmake;3' || true
for d in "platforms/android-35" "build-tools/35.0.0" \
         "ndk/27.1.12297006" "cmake/3.31.1"; do
  if [ ! -d "$ANDROID_HOME/$d" ]; then
    echo "[ERROR] Falta $ANDROID_HOME/$d tras sdkmanager." >&2
    exit 1
  fi
done

echo "Listo: herramientas Linux + Android instaladas."
echo "  JAVA_HOME=$JAVA_HOME"
echo "  ANDROID_HOME=$ANDROID_HOME"
echo "  VRALLY_PYTHON=$VRALLY_PYTHON"
ls "$ANDROID_HOME/ndk"
