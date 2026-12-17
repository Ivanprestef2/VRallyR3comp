# Avisos de terceros

Este repositorio contiene código del título (`title/`) y un parche
(`patches/`) escritos para este proyecto. El resto se descarga en tiempo de
build desde upstream, en los commits fijados en `patches/README.md`, y no se
redistribuye aquí salvo las licencias:

| Pieza | Autoría | Licencia | Texto |
|---|---|---|---|
| GBARecomp | mstan y contribuidores | PolyForm Noncommercial 1.0.0 | `licenses/gbarecomp/LICENSE` |
| recomp-ui | Matthew Stanley (mstan) | MIT | `licenses/recomp-ui/LICENSE` |
| SDL2 2.32.10 | Sam Lantinga y contribuidores | zlib | `licenses/SDL/LICENSE.txt` |
| Partes portadas dentro de GBARecomp (p. ej. BIOS HLE desde mGBA, MPL-2.0) | ver atribución | ver atribución | `licenses/gbarecomp/THIRD_PARTY_ATTRIBUTION.md`, `licenses/gbarecomp/MPL-2.0.txt` |
| Gradle Wrapper (`title/android/gradle/wrapper/`, `gradlew*`) | Gradle, Inc. | Apache-2.0 | https://www.apache.org/licenses/LICENSE-2.0 |

El parche `patches/gbarecomp-vrally3.patch` modifica GBARecomp y se ofrece
bajo los mismos términos PolyForm Noncommercial 1.0.0 que el framework.

Ningún asset, ROM, BIOS ni código generado del juego forma parte de este
repositorio. V-Rally 3 pertenece a sus respectivos titulares; sin afiliación.
