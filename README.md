# VRally3Recomp v1.0.3

Puerto nativo (recompilación estática) de **V-Rally 3 (GBA, Europa, AVRP)**
para Android, Windows y Linux, mantenido por
[@Ivanprestef2](https://github.com/Ivanprestef2).

> **Este repositorio NO contiene el juego.** No hay ROM, BIOS, guardados ni
> código generado a partir de la ROM. Para compilar y jugar necesitas tu
> propia copia legal del cartucho europeo; la app la importa en el primer
> arranque y verifica su hash. Sin tu copia, esto no arranca el juego.

## Qué es

El código del cartucho se recompila localmente a código nativo con
[GBARecomp](https://github.com/mstan/gbarecomp) (framework de mstan) y el
launcher [recomp-ui](https://github.com/mstan/recomp-ui), sobre SDL2. No es
un emulador empaquetado ni una ROM modificada: el binario final se genera en
tu máquina a partir de tu copia y nunca se distribuye código derivado de ella
desde este repo.

Copia soportada (única verificada):

| Dato | Valor |
|---|---|
| Región / serial | Europa, `AVRP` |
| Tamaño | 4 MiB (4194304 bytes) |
| SHA-1 | `edc0dce8388b92e89bbe34cdeefc1320f4c392a1` |
| Guardado | EEPROM 4 Kbit (512 B) |
| BIOS | No requerida (HLE); opcional tu propia imagen |

Otras revisiones/regiones no están verificadas y probablemente fallen la
verificación de hash o la cobertura de funciones.

## Que paso con la 1.0.0 y 1.0.2?

Basicamente se descartaron debido a todos los errores ocasionados en esas versiones xd

## Cambios en v1.0.3

Reconstruida sobre la base limpia de v1.0.1 (cuyo renderizado de escena y
sprites se conserva tal cual), con solo mejoras de presentación,
resolución y compilación:

- **Ruta legacy en Linux, Windows y Android**: el backend native-gpu de
  escritorio ignoraba la capa HD del z-buffer (pixelado y lento); ahora las
  tres plataformas componen la capa HD igual que Android y v1.0.1.
- **Filtro Sharp por defecto** y visible en el launcher: sin el filtrado
  lineal que emborronaba la imagen al subir resolución.
- **Z-buffer completo 1x–8x** (nuevos 3x/5x/6x/7x) y funcionando también
  en **3:2**, no solo en 16:9.
- **Widescreen solo en carrera** (firma IO/OAM con histéresis): menús y
  pausa fieles en 3:2, HUD completo dentro de la banda 16:9 y flecha de
  dirección estable (se identifica por firma, su hueco OAM no es fijo).
- **Perfil release** (-O3, debug rings apagados) en las tres plataformas.
- **Compilador todo-en-uno para Linux Mint** (`COMPILAR-TODO.sh`): instala
  las herramientas que falten y genera Linux, Windows y Android en `dist/`
  desde tu copia, con log y resumen OK/FALLO por plataforma. Probado en
  Linux Mint.
- Android versionCode 16 / versionName 1.0.3.

Sin cambios respecto a v1.0.1 en: sistema de sprites/billboards de escena,
borde del coche, velocidad y cadencia de presentación del juego.

## Cambios en v1.0.1

- **Negro al terminar carreras/rally corregido**: cobertura AOT nueva
  (102 funciones extra, 705 en total) para clasificación de rally,
  campeonato (incluida la tabla final y el paso al siguiente
  campeonato/equipo), clasificación Cross, no clasificado/reintento,
  turbos ganados, licencias Cross y pantalla de conexión link. En host
  esas rutas corren 100 % nativas sin misses.
- **Presentación PC**: ventana redimensionable que ajusta la imagen al
  tamaño vivo (centrada, con aspecto), pantalla completa y menú Display
  completo y usable a 480p (antes se recortaba).
- **Launcher PC igual que Android**: sin sección Mods y con botón Logs
  (ver/exportar crash log a Descargas); `crash.log` con marcador de
  sesión junto al ejecutable.
- **Linux**: el paquete ahora se compila con SDL2 completo
  (video/OpenGL-GLX, audio, joystick) enlazado vía `CMAKE_PREFIX_PATH`;
  en v1.0 el binario Linux salió sin SDL de juego y el launcher no abría.
- Android instala encima de v1.0 (versionCode 14, misma clave),
  conservando copia importada y guardado.

## Características (v1.0.3)

- Juego completo recorrible en host: idiomas, crear/cargar partida, opciones,
  V-Rally Mode, Time Trial y V-Rally Cross hasta carrera, pausa, garaje,
  fin de especial → clasificación → siguiente especial. Cobertura AOT amplia
  (705 raíces extra + 15 copias de código a RAM verificadas por bytes en
  `title/game.toml`); en las rutas verificadas corre 100 % nativo.
- **Guardado EEPROM de 512 B** correcto, incluida la importación de saves de
  512 B desde el launcher y la migración de saves antiguos de 8192 B.
- **Editor de controles táctiles** (Android): arrastrar D-pad/A/B/L/R/
  SELECT/START y el botón Menu, tamaño (70–140 %) y opacidad (30–100 %)
  persistentes en `config.ini`.
- **Supersampling de presentación 1x–8x** (Display): presenta el bitmap
  240×160 a mayor resolución; no añade detalle 3D (etiquetado como tal en el
  menú). 5x–8x experimental.
- **Widescreen 16:9 experimental** (Display, apagado por defecto, solo en
  carrera): ensancha el campo de visión real del motor V3D (focal 128→108,
  clip ajustado) y recorta a 240×135 manteniendo HUD y coche sin deformar.
  Apagado = imagen fiel 240×160.
- **Resolución 3D con z-buffer experimental** (Display): Off/1x–8x, en
  3:2 y en 16:9. Recomendado 2x–4x con filtro Sharp y supersampling 1x.
  Re-renderiza los polígonos de la escena en el host con depth test real a
  esa escala, conservando HUD, cielo y billboards del juego. Off = idéntico
  a la presentación clásica.
- Crash log siempre visible en el launcher (ver/exportar a Descargas) para
  poder reportar fallos desde el teléfono.

## Límites honestos

- Widescreen y z-buffer son **experimentales**: en widescreen algunos
  elementos pueden traspasar (el pintor original no tiene depth) y el fondo
  puede desajustar en los bordes. Se dejan como están en v1.0.1.
- El coste en teléfono de z-buffer 4x/8x y supersampling 8x no está medido en
  todos los dispositivos: 2x es lo seguro, 4x probable, 8x experimental.
  En host (carrera, 1800 frames): Off 282.6 / 1x 275.2 / 2x 121.9 /
  4x 72.9 / 8x 29.6 guest FPS.
- No verificado conduciendo hasta el final: Time Trial y V-Rally Cross
  (sus pantallas de resultados/clasificación sí están cubiertas por barrido
  del guion de pantallas) y el multijugador con link cable real.
- Android: solo `arm64-v8a`, minSdk 28. Las tres plataformas usan la ruta
  legacy de presentación, que es la que compone la capa HD del z-buffer.
- Los sprites de escena (árboles, espectadores, carteles) son billboards
  del juego a 240×160: con el z-buffer alto el escenario gana detalle y
  ellos quedan pixelados nítidos con Sharp, como en v1.0.1. Quien prefiera
  el aspecto original exacto puede poner el z-buffer en Off.
- Solo la copia europea indicada arriba. Sin ROM no hay juego.

## Compilar

Requisitos comunes: Git, Python 3.11+, CMake 3.24+ y tu copia del juego.
Los scripts descargan las dependencias fijadas por commit, aplican
`patches/gbarecomp-vrally3.patch` y generan el código recompilado
**localmente** en `build/` (ignorado por Git, nunca se sube).

### Linux Mint: todo en uno (recomendado, probado)

```sh
chmod +x COMPILAR-TODO.sh scripts/*.sh
./COMPILAR-TODO.sh todo ./tu-copia.gba   # o linux | windows | android
# ZIPs de las tres plataformas en dist/, log en compilar.log
```

Instala las herramientas que falten (apt, JDK 17, SDK/NDK, MinGW) y compila
Linux nativo, Windows por cross-compile y el APK Android desde tu copia.
Los ZIP de `dist/` llevan código derivado de tu copia: son para tus
pruebas, no para subirlos a GitHub ni repartirlos.

### Linux (solo)

```sh
# además: compilador C++17 y SDL2 de desarrollo (libsdl2-dev o equivalente)
./scripts/build-linux.sh /ruta/a/tu/copia.gba
# binario en build/linux/VRally3Recomp
```

### Windows (PowerShell, MinGW GCC/G++ + Ninja)

El ejecutable Windows se compila con MinGW (lo exige GBARecomp), no con
Visual Studio/MSVC. Desde Mint lo genera el todo-en-uno de arriba.

```powershell
.\scripts\build-windows.ps1 -Rom C:\ruta\a\tu\copia.gba
```

### Android

Requiere JDK 17, Android SDK 35 y NDK 27 (variables `JAVA_HOME` y
`ANDROID_HOME`/`ANDROID_SDK_ROOT`).

```sh
./scripts/build-android.sh /ruta/a/tu/copia.gba
# APK en title/android/app/build/outputs/apk/release/
```

El APK se firma con tu propia clave: sin configurar nada usa la clave debug
de Gradle. Para una clave release propia, copia
`title/android/signing.local.properties.example` a
`title/android/signing.local.properties` (ignorado por Git) y rellénalo con
tu keystore. **Nunca subas tu keystore ni tus contraseñas.**

En los tres casos, si no pasas la ruta de la copia, el script te la pide.
El script verifica el SHA-1 antes de generar nada.

## RecompLauncher

La raíz del repo incluye `recomplauncher.json` (formato 1) para
[RecompLauncher](https://recomplauncher.com): Easy Setup pide tu copia
`.gba` europea (comprueba el código de cartucho `AVRP` y el dump conocido
de 4194304 bytes, CRC32 `02d20287`; el SHA-1 de arriba lo sigue verificando
el propio juego al arrancar, porque el esquema del launcher no admite
SHA-1) y Play arranca directo, sin pasar por el launcher propio:

```sh
VRally3Recomp.exe --rom <tu-copia.gba> --save <datos>/saves/vrally3_eu.sav
VRally3Recomp     --rom <tu-copia.gba> --save <datos>/saves/vrally3_eu.sav
```

- El guardado EEPROM (512 B) queda en `saves/vrally3_eu.sav` dentro de la
  carpeta de datos del launcher, declarado en `saves` para copias de
  seguridad; sin RecompLauncher, el guardado por defecto es `<tu-copia>.sav`
  junto a tu copia (o el que pases con `--save`).
- `config.ini` vive junto al ejecutable (`{install}/config.ini`) y está
  declarado en `config`; de momento no se exponen ajustes en la página del
  launcher, se cambian en el menú del propio juego.
- Para que sirva, el archivo tiene que viajar **en la raíz del zip de cada
  release binaria**, junto a `VRally3Recomp.exe` / `VRally3Recomp`; el que
  está solo en el repo no llega a los jugadores. Y aparecer listado en
  RecompLauncher requiere además publicar la release en GitHub y enviar el
  juego / reclamarlo con cuenta de desarrollador en recomplauncher.com:
  eso aún no está hecho, así que hoy el manifiesto está listo pero el juego
  no aparece en el catálogo.

## Estructura

```
recomplauncher.json  Manifiesto de RecompLauncher (ver sección anterior)
title/            Código del título: game.toml (cobertura), src/main.cpp
                  (widescreen, z-buffer, opciones), shell Android
patches/          Parche contra GBARecomp upstream (ver patches/README.md)
scripts/          Descarga de dependencias fijadas + build por plataforma
licenses/         Licencias de terceros (GBARecomp, recomp-ui, SDL, MPL-2.0)
```

Las dependencias se clonan en `title/gbarecomp/` y `title/recomp-ui/`
(ignoradas por Git) en los commits exactos documentados en
`patches/README.md`.

## Legal

- V-Rally 3 es propiedad de sus respectivos titulares. Este proyecto no está
  afiliado ni respaldado por ellos.
- No se distribuye ROM, BIOS, guardados, assets del juego ni código generado
  a partir de la ROM. Debes aportar tu propia copia legal.
- El framework GBARecomp se distribuye bajo PolyForm Noncommercial 1.0.0
  (ver `licenses/gbarecomp/LICENSE`); recomp-ui bajo MIT; SDL2 bajo zlib.
  El parche de `patches/` se ofrece bajo los mismos términos que el
  framework que modifica. Uso no comercial.

## Créditos y transparencia

- Mantenimiento y publicación: **Ivanprestef2**.
- Framework: GBARecomp y recomp-ui de mstan y contribuidores; SDL2 de Sam
  Lantinga y contribuidores (ver `licenses/` y
  `licenses/gbarecomp/THIRD_PARTY_ATTRIBUTION.md`).
- **Divulgación de IA:** gran parte del código del título, el parche del
  framework, la cobertura de `game.toml` y esta documentación fueron
  desarrollados con ayuda de **Muse** (asistente de IA de Meta), bajo
  dirección y pruebas de Ivanprestef2 en su teléfono. Se declara abiertamente
  para que quien revise el código lo tenga en cuenta.
