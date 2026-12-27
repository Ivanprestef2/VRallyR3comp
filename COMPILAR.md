# Compilar VRally3Recomp v1.0.5

El código fuente **no incluye el juego**: necesitas tu propia copia
europea de V-Rally 3 (GBA, AVRP, 4 MiB, SHA-1
`edc0dce8388b92e89bbe34cdeefc1320f4c392a1`). La copia solo alimenta la
generación local del código recompilado en `build/`; ningún paquete
lleva ROM, BIOS, guardados ni claves. Por eso **no hay workflow de
GitHub Actions que compile los binarios**: la copia no puede vivir en
el repo. Se compila en tu máquina con los scripts de abajo.

`scripts/fetch-deps.sh` clona GBARecomp y recomp-ui en los commits
fijados (ver `patches/README.md`) y les aplica los parches del repo.
Necesitas red la primera vez.

## Todo en uno (Linux)

```sh
./COMPILAR-TODO.sh todo /ruta/a/tu/copia.gba
```

Instala herramientas y genera Linux + Windows (cross) + Android en
`dist/`. Opciones: `linux`, `windows`, `android`, `todo`.

## Por plataforma

### Linux x86-64

Requiere git, Python 3.11+, CMake 3.24+, compilador C++17 y SDL2 dev
con OpenGL/GLX (`libsdl2-dev` en Ubuntu/Debian).

```sh
./scripts/build-linux.sh /ruta/a/tu/copia.gba
# binario en build/linux/VRally3Recomp (+ game.toml y assets/)
```

### Linux AppImage

Tras compilar Linux:

```sh
./scripts/build-appimage.sh
# dist/VRally3Recomp-v1.0.5-linux-x86_64.AppImage
```

Requiere `mksquashfs` y el runtime AppImage tipo 2
(`VRALLY_APPIMAGE_RUNTIME=/ruta/al/runtime`) o `appimagetool` en el
PATH, y un SDL2 completo accesible (`VRALLY_SDL_LIB` si no es el del
sistema). Es el formato que pide RecompLauncher: se desempaqueta y se
juega desde la carpeta extraída, con `recomplauncher.json` junto al
ejecutable. El tar.gz de la release lleva el mismo contenido que el
AppDir.

### Windows x64

Cross-compile desde Linux con MinGW-w64 (el script instala
`gcc/g++-mingw-w64-x86-64` y Ninja con apt si faltan, y compila SDL2
2.32.10 estático una vez en `~/.cache/vrally3recomp/`):

```sh
./scripts/build-windows-cross.sh /ruta/a/tu/copia.gba
# build/windows-cross/VRally3Recomp.exe (enlace estático, sin DLLs)
```

En Windows nativo: `scripts/build-windows.ps1` (ver su cabecera).

### Android arm64 (minSdk 28)

Requiere JDK 17, Android SDK 35 + NDK 27.1.12297006 + CMake SDK
3.31.1, con `JAVA_HOME` y `ANDROID_HOME` definidos, más git,
Python 3.11+, CMake 3.24+ y compilador host C++17.

```sh
./scripts/build-android.sh /ruta/a/tu/copia.gba
# title/android/app/build/outputs/apk/release/app-release.apk
```

**Firma Android, importante:** sin configuración firma con la clave
debug de Gradle. La release v1.0.5 va firmada con la clave de release
persistida del proyecto; un APK firmado con otra clave **no instala
encima** (hay que desinstalar y se pierde copia importada y guardado).
Para firmar con tu clave crea `title/android/signing.local.properties`
a partir de `signing.local.properties.example` y **nunca lo subas al
repo** ni compartas el keystore. Respalda esa clave: si se pierde,
nadie podrá actualizar encima nunca.

## Empaquetar una release

Cada paquete binario lleva en su raíz, junto al ejecutable:
`recomplauncher.json`, `game.toml`, `assets/` y `licenses/`. Linux
además lleva `lib/` con SDL2 completo y librerías de fuentes
(RUNPATH `$ORIGIN/lib`). Antes de publicar: verifica que ningún
paquete contenga `.gba`, BIOS, `.sav`, keystores ni código generado,
y publica `SHA256SUMS` de los archivos de la release.
