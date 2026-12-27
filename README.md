# VRally3Recomp v1.0.5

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

## Cambios en v1.0.5

Versión de empaquetado y verificación sobre v1.0.4, sin tocar el
renderizado de escena/sprites ni reintroducir FPS dinámicos (presentación
fija a 59,7275 Hz; widescreen solo en carrera, menús y pausa fieles 3:2):

- **Linux AppImage x86-64**: además del tar.gz, se publica
  `VRally3Recomp-v1.0.5-linux-x86_64.AppImage` (formato que pide
  RecompLauncher: se desempaqueta y se juega desde la carpeta extraída).
  Lleva SDL2 2.32.10 completo (video/OpenGL-GLX, audio, joystick) y las
  librerías de fuentes junto al ejecutable en `lib/`; el tar.gz lleva el
  mismo contenido.
- **`recomplauncher.json` en la raíz de los paquetes binarios** de Windows
  y Linux/AppImage, junto al ejecutable (antes solo constaba en el repo).
  Corregido el campo `repo` a `Ivanprestef2/VRallyR3comp`.
- **Verificación host completa de esta build** con la copia europea:
  idiomas, crear/cargar partida, opciones y subopciones, V-Rally Mode
  (especial, clasificación especial/rally/campeonato/final y siguiente
  campeonato), pausa/salir, garaje, licencias, turbos, pantallas link,
  Time Trial y V-Rally Cross hasta carrera, todo 100 % nativo sin misses
  del puente intérprete. Además el autopiloto host completó una vuelta
  entera de Time Trial conduciendo (cruce de meta y siguiente vuelta sin
  negro; 1 miss bridged x1 en la transición). El fin de V-Rally Cross
  conduciendo (llegó a LAP 2/3) y el link real siguen sin verificar.
- **Exportar e importar guardados**: tarjeta «Saved game» en el launcher
  Android (IMPORT SAVE… con selector de archivos del sistema y
  EXPORT SAVE… directo a `Download/VRally3Recomp/vrally3_eu.sav`) y
  sección «Saved game» en el
  launcher de PC (Choose Save / Export Save...). Solo se acepta el
  guardado EEPROM crudo de exactamente 512 B; otro tamaño se rechaza sin
  tocar la partida actual, e importar conserva la anterior como respaldo
  exportable (Android) / `.bak` (PC). Así la partida sobrevive a
  desinstalar, cambiar de teléfono o de plataforma.
- **Respaldo automático fechado** antes de importar un guardado
  (Android: `roms/backups/vrally3_eu-AAAAMMDD-HHMMSS.sav`, conserva 5 y
  se restaura con RESTORE LATEST BACKUP…; PC: `<guardado>.bak-AAAAMMDD-HHMMSS`
  junto al guardado, restaurable importándolo de nuevo).
- **Captura de pantalla PNG**: PrintScreen o F12 en PC, o «Take
  screenshot (PNG)» en el menú Display en juego (también Android); guarda
  en la carpeta `screenshots/` junto a los datos/config y avisa en pantalla.
- **Botón táctil de captura** (Android, activado por defecto): botón
  cámara en pantalla que guarda el PNG igual que «Take screenshot», con
  el mismo aviso y en la misma galería. Se activa/desactiva en el menú
  en juego, Input → «Screenshot touch button», se guarda en
  `config.ini [Touch]` y se puede arrastrar como los demás controles en
  «Edit touch layout» (ahí no captura; RESET lo devuelve a su sitio).
  Sigue el tamaño/opacidad de los controles táctiles y no aparece en la
  captura que toma.
- **Galería de capturas**: «Screenshots gallery» en el menú Display en
  juego (Android y PC, el mismo menú) lista las capturas tomadas, de la
  más nueva a la más antigua, con miniatura, nombre y fecha. Desde ahí se
  puede ver cada captura en grande, exportarla a Descargas (Android:
  `Download/VRally3Recomp/` vía MediaStore, sin permiso de almacenamiento;
  PC: tu carpeta Descargas, respetando la localizada en Linux) o borrarla
  con confirmación.
- **Contador FPS opcional** (apagado por defecto): menú Display en juego
  o tecla F; muestra FPS y la **resolución de renderizado del juego**
  (`render 240x160` nativo, `render 240x135` en widescreen, `render
  960x640` con z-buffer/supersampling 4x), nunca el tamaño de la ventana
  o pantalla, y se guarda en `config.ini`.
- **Trofeos locales** (sin servidor, en `config.ini`, visibles en el menú
  Trophies en juego, con aviso al desbloquear): primera carrera,
  terminar una carrera, 10 minutos conduciendo y foto/captura. Ganar
  rally/campeonato, licencias y victorias Time Trial/Cross no se pueden
  distinguir de forma fiable desde el host, así que no se reclaman.
- **Multijugador WiFi/LAN cruzado Android/Linux/Windows: descartado en
  v1.0.5.** El framework tiene netplay de cable (salas LAN/IP directa),
  pero este título no lo declara, el runner exige BIOS retail verificada
  (el port es sin BIOS), falta regenerar cobertura serial y los hooks
  widescreen/z-buffer rompen el determinismo que exige. Sin las tres
  plataformas cruzadas no se deja a medias; las pantallas link sin
  conectar sí están verificadas.
- Android versionCode 18 / versionName 1.0.5. **Ojo con la firma**: la
  v1.0.4 pública salió firmada con una clave debug y la v1.0.5 pasa a la
  clave de release persistida, así que **no instala encima de la
  v1.0.4**: hay que desinstalarla una vez (se pierde la copia importada y
  el guardado de esa instalación) e instalar la v1.0.5 limpia. Desde la
  v1.0.5 en adelante las actualizaciones instalan encima conservando
  copia y guardado, y el export/import protege la partida en adelante.

## Cambios en v1.0.4

Correcciones de widescreen sobre v1.0.3, sin tocar el renderizado de
escena/sprites de v1.0.1:

- **HUD identificado por firma, no por hueco OAM**: los huecos se
  multiplexan según la vista (en cockpit el HUD empieza un hueco antes,
  el vidrio roto cae en el hueco que antes se desplazaba y la flecha
  cambia de hueco y de fila). Ahora se reconocen las piezas del HUD
  superior por posición, forma y paleta.
- **Flecha de dirección fija y arriba al cambiar de vista**: en tercera
  persona se dibuja a y=32 y en primera a y=16; en widescreen se fija
  cerca de la línea superior del HUD, entre BEST TIME y el cronómetro,
  en la misma fila en ambas vistas y sin tapar la carretera.
- **Opción Direction arrows (Display, activada por defecto)**: apágala
  para ocultar solo la flecha de dirección, en widescreen y en 3:2,
  primera y tercera persona. El resto del HUD no cambia. Se guarda en
  `config.ini` (`[VRally3] direction_arrows`).
- **Optimización conservadora de la capa HD**: en widescreen ya no se
  rasteriza la banda superior recortada que nunca se presenta, la
  paleta se convierte una vez por frame y se reutilizan los buffers de
  ordenación. Misma imagen, menos trabajo por frame, sobre todo en
  tercera persona donde la capa cubre más pantalla.
- **Vidrio roto en su sitio**: ya no se arrastra 25 filas hacia abajo
  sobre el salpicadero en cockpit widescreen.
- **Fondo cielo/montañas recolocado en widescreen**: el fondo se baja
  8 filas para cerrar la banda pálida que quedaba en el centro entre
  la silueta de montañas y el terreno.
- **Cronómetro completo en cockpit**: la primera pieza del tiempo ya
  no queda recortada por la banda 16:9.
- **HUD completo también en resolución nativa widescreen**: las piezas
  recolocadas del HUD superior (BEST TIME, cronómetro, POS, daño) se
  prueban por fila en su posición recolocada, no en la original; antes
  se perdían a escala nativa aunque con z-buffer se veían.
- **Toda la configuración se guarda**: además de las opciones del
  título (widescreen, flechas, z-buffer, suavizado de texturas), el
  menú en juego persiste fullscreen, escala de ventana,
  supersampling, filtro lineal/Sharp, volumen, silencio, monitor de
  FPS, slot de estado, assist y velocidad de fast-forward en
  `config.ini [Launcher]`, las mismas claves que lee el launcher.
- **Opción Texture smoothing (Display, Off por defecto)**: suavizado
  de texturas estilo emulador para la capa 3D del z-buffer: Off
  (imagen exacta), Bilinear o Soft (núcleo más ancho). HUD, menús y
  texto nunca se suavizan. Necesita z-buffer por encima de Off y es
  exigente: cada usuario decide si le compensa.
- **Audio con más colchón**: las muestras de cada frame se entregan
  antes de presentar y el colchón del puente de audio sube de 60 a
  110 ms, para que un frenón de presentación no se oiga trabado.
- **60 fps fijos, sin sistema dinámico**: se probaron FPS dinámicos
  30–144 con interpolación y descarte adaptativo, pero parpadeaban y
  estrangulaban presentaciones; se retiraron. Presentación fija de un
  frame por frame del juego a 59,7275 Hz, resolución e interfaz
  fijas como las elijas.
- Android versionCode 17 / versionName 1.0.4.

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

## Características (v1.0.5)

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
- No verificado conduciendo hasta el final: V-Rally Cross (autopiloto
  host llegó a LAP 2/3, POS 4/4, sin misses; sus pantallas de
  clasificación/turbos/licencias sí están cubiertas por barrido del guion
  de pantallas) y el multijugador con link cable real. Time Trial sí se
  completó conduciendo en host en v1.0.5 (vuelta entera y siguiente).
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
