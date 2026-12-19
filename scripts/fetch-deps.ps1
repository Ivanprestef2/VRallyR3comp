# Clona GBARecomp + recomp-ui en los commits fijados y aplica el parche.
# Ver patches/README.md. Idempotente.
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$GbaCommit = '14eec36d7a32592a546dc8f24e1a681c8642f9be'
$UiCommit = '2dc0eb0e7388704eaebe33053d0077c9254ff921'

# Ojo: con $ErrorActionPreference='Stop', PowerShell 5.1 convierte el
# stderr de un comando nativo que sale con error en excepcion terminante.
# El chequeo "apply --reverse --check" FALLA a proposito cuando el parche
# aun no esta aplicado, asi que hay que correrlo con 'Continue' y mirar
# $LASTEXITCODE a mano. Sin esto, fetch-deps moria antes de aplicar nada.
# Git de Windows, nunca el de MSYS2: con mingw64\bin delante en el PATH,
# git-submodule resuelve contra sh de MSYS2 y muere (codigo 128).
$GitExe = 'git'
foreach ($cand in @("$env:ProgramFiles\Git\cmd\git.exe", "${env:ProgramFiles(x86)}\Git\cmd\git.exe")) {
    if (Test-Path -LiteralPath $cand) { $GitExe = $cand; break }
}
function Invoke-GitRaw([string[]]$GitArgs) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $GitExe @GitArgs | Out-Host
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return [int]$code
}

function Invoke-Git([string[]]$GitArgs, [string]$What) {
    $code = Invoke-GitRaw $GitArgs
    if ($code -ne 0) { throw "Fallo git ($What), codigo $code" }
}

function Test-PatchApplied([string]$Repo, [string]$Patch) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $GitExe -C $Repo apply --reverse --check $Patch 2>$null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return ($code -eq 0)
}

# Clon parcial (carpeta sin .git): se aparta como .roto-<fecha> y se
# reclona limpio, sin borrar nada a ciegas.
function Ensure-Clone([string]$Url, [string]$Dir) {
    if (Test-Path -LiteralPath "$Dir\.git") { return }
    if (Test-Path -LiteralPath $Dir) {
        $roto = "$Dir.roto-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Write-Host "[AVISO] $Dir existe pero no es un clon git (parcial?)."
        Write-Host "        Lo aparto como $roto y reclono limpio."
        Move-Item -LiteralPath $Dir -Destination $roto
    }
    Invoke-Git @('clone', $Url, $Dir) "clone $Dir"
}

# Si el parche quedo a medias, ni reverse-check ni apply funcionan:
# se restaura el arbol (checkout -- .) y se reintenta una vez.
function Apply-Patch([string]$Dir, [string]$Patch, [string]$Nombre) {
    if (Test-PatchApplied $Dir $Patch) {
        Write-Host "Parche $Nombre ya aplicado."
        return
    }
    if ((Invoke-GitRaw @('-C', $Dir, 'apply', $Patch)) -eq 0) {
        Write-Host "Parche $Nombre aplicado."
        return
    }
    Write-Host "[AVISO] El parche $Nombre no aplica (a medias?). Restauro"
    Write-Host "        el arbol con 'git checkout -- .' y reintento."
    Invoke-Git @('-C', $Dir, 'checkout', '--', '.') "restaurar $Nombre"
    $null = Invoke-GitRaw @('-C', $Dir, 'clean', '-fd')
    if ((Invoke-GitRaw @('-C', $Dir, 'apply', $Patch)) -eq 0) {
        Write-Host "Parche $Nombre aplicado (tras restaurar el arbol)."
    } else {
        throw "No se pudo aplicar el parche $Nombre ni tras restaurar. Borra $Dir y reintenta."
    }
}

Ensure-Clone 'https://github.com/mstan/gbarecomp.git' "$Root\title\gbarecomp"
Invoke-Git @('-C', "$Root\title\gbarecomp", 'checkout', '-q', $GbaCommit) 'checkout gbarecomp'
Invoke-Git @('-C', "$Root\title\gbarecomp", 'submodule', 'update', '--init', '--recursive') 'submodulos gbarecomp'
Apply-Patch "$Root\title\gbarecomp" "$Root\patches\gbarecomp-vrally3.patch" 'gbarecomp'

Ensure-Clone 'https://github.com/mstan/recomp-ui.git' "$Root\title\recomp-ui"
Invoke-Git @('-C', "$Root\title\recomp-ui", 'checkout', '-q', $UiCommit) 'checkout recomp-ui'
Apply-Patch "$Root\title\recomp-ui" "$Root\patches\recomp-ui-vrally3.patch" 'recomp-ui'
Write-Host 'Dependencias listas.'
