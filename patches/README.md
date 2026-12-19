# Parches del framework

Los cambios locales sobre el framework se distribuyen como parche contra
upstream, no como copia del árbol. `scripts/fetch-deps.sh` /
`scripts/fetch-deps.ps1` clonan los commits exactos y aplican los parches.

## Upstream fijado

| Pieza | Upstream | Commit | Licencia |
|---|---|---|---|
| GBARecomp | https://github.com/mstan/gbarecomp.git | `14eec36d7a32592a546dc8f24e1a681c8642f9be` | PolyForm Noncommercial 1.0.0 |
| recomp-ui | https://github.com/mstan/recomp-ui.git | `2dc0eb0e7388704eaebe33053d0077c9254ff921` | MIT |
| SDL2 (submódulo de GBARecomp, `platform/android/third_party/SDL`) | https://github.com/mstan/SDL.git | `8c76fb643339144a3a84d5ba8f5defe6250dcd26` (2.32.10) | zlib |

Los demás submódulos de GBARecomp (arm-recomp-core, rbengine, recomp-net y
los shared-cores) se inicializan recursivamente en los commits que fija el
propio GBARecomp en el commit de arriba.

## Cambios

- `gbarecomp-vrally3.patch` — contra el commit de GBARecomp indicado
  (20 archivos, +1512/−166). Incluye, entre otros:
  - variantes `code_copy` que comparten dirección RAM (IRQ de menús/carrera,
    mixer) coexistiendo verificadas por bytes (`ram_templates.cpp`);
  - puente intérprete: continuación IRQ y retorno de interrupción sin fugar
    pila, mensajes fatales con contexto (`runtime_arm_default_aborts.cpp`);
  - editor de controles táctiles arrastrable (incluido el botón Menu),
    tamaño/opacidad persistentes (`host_window.cpp`, `touch_*`);
  - supersampling de presentación con tope y seam de alta resolución para la
    capa host del z-buffer (`runtime.*`, `gba_high_resolution.*`, `gba_ppu.*`);
  - crash log Android siempre visible con ver/exportar
    (`GbaSetupActivity.java`);
  - perfil de build release (`GbaBuildProfile.cmake`) y contratos de test
    táctil/PPU actualizados;
  - frame rate de presentación 30/45/60/75/90/120/144 (Display,
    persistente en `[Display] frame_rate_cap`, clamp al refresco real de
    la pantalla; el guest nunca cambia de velocidad: <60 salta presents,
    >60 re-presenta dentro de la espera del pacer) en `runtime.cpp` +
    `host_window.*`;
  - presentación de escritorio v1.0.1: ventana redimensionable, destino
    centrado con aspecto desde el tamaño vivo (sin logical size en
    escritorio), menú Display usable a 480p, marcador de sesión en
    `crash.log` junto al ejecutable y seam del launcher (sin Mods, Logs).
- `recomp-ui-vrally3.patch` — contra el commit de recomp-ui indicado
  (6 archivos, +141/−6): launcher PC con las mismas secciones que Android
  (sin Mods por título, botón Logs con ver/exportar crash log), escala de
  menú de escritorio hasta 0.55 para 480p y reintento video-only si
  SDL_Init completo falla.
- SDL2: **sin cambios** respecto a su commit de submódulo.

Aplicación manual equivalente:

```sh
git clone https://github.com/mstan/gbarecomp.git title/gbarecomp
git -C title/gbarecomp checkout 14eec36d7a32592a546dc8f24e1a681c8642f9be
git -C title/gbarecomp submodule update --init --recursive
git -C title/gbarecomp apply ../../patches/gbarecomp-vrally3.patch
git clone https://github.com/mstan/recomp-ui.git title/recomp-ui
git -C title/recomp-ui checkout 2dc0eb0e7388704eaebe33053d0077c9254ff921
git -C title/recomp-ui apply ../../patches/recomp-ui-vrally3.patch
```
