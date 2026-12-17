# Clona GBARecomp + recomp-ui en los commits fijados y aplica el parche.
# Ver patches/README.md. Idempotente.
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$GbaCommit = '14eec36d7a32592a546dc8f24e1a681c8642f9be'
$UiCommit = '2dc0eb0e7388704eaebe33053d0077c9254ff921'

if (-not (Test-Path "$Root\title\gbarecomp\.git")) {
    git clone https://github.com/mstan/gbarecomp.git "$Root\title\gbarecomp"
}
git -C "$Root\title\gbarecomp" checkout -q $GbaCommit
git -C "$Root\title\gbarecomp" submodule update --init --recursive

git -C "$Root\title\gbarecomp" apply --reverse --check "$Root\patches\gbarecomp-vrally3.patch" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host 'Parche gbarecomp ya aplicado.'
} else {
    git -C "$Root\title\gbarecomp" apply "$Root\patches\gbarecomp-vrally3.patch"
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo aplicar el parche' }
    Write-Host 'Parche gbarecomp aplicado.'
}

if (-not (Test-Path "$Root\title\recomp-ui\.git")) {
    git clone https://github.com/mstan/recomp-ui.git "$Root\title\recomp-ui"
}
git -C "$Root\title\recomp-ui" checkout -q $UiCommit
git -C "$Root\title\recomp-ui" apply --reverse --check "$Root\patches\recomp-ui-vrally3.patch" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host 'Parche recomp-ui ya aplicado.'
} else {
    git -C "$Root\title\recomp-ui" apply "$Root\patches\recomp-ui-vrally3.patch"
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo aplicar el parche recomp-ui' }
    Write-Host 'Parche recomp-ui aplicado.'
}
Write-Host 'Dependencias listas.'
