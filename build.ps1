# Build DarkDelve C65: generate data, assemble, and make the disk build\darkdelve65.d81.
# Usage:  .\build.ps1          (build)
#         .\build.ps1 -Run     (build and start in the emulator)
#         .\build.ps1 -Level 12 -Run  (to try a level: a new game starts there
#                              with a strong party; build\darkdelve65_level.d81)
#         .\build.ps1 -Test    (a build for tools\test.ps1)
# A rebuild makes a new disk, without the saved game of the old one.
# 64tass.exe and SixtyFive.exe are looked for in the PATH; or say where they are with
# -Tass C:\path\64tass.exe and -Emulator C:\path\SixtyFive.exe (or C:\path\xc65.exe)
param([switch]$Run, [switch]$Test, [ValidateRange(0, 12)][int]$Level = 0, [string]$Emulator = 'SixtyFive.exe', [string]$Tass = '64tass.exe')
$ErrorActionPreference = 'Stop'
$root   = $PSScriptRoot
$asm    = (Get-Command $Tass -ErrorAction SilentlyContinue).Source
if (-not $asm) { throw "64tass not found ($Tass): put it in the PATH or use -Tass C:\path\64tass.exe" }
if ($Run) {
    $found = (Get-Command $Emulator -ErrorAction SilentlyContinue).Source
    if (-not $found) { throw "emulator not found ($Emulator): put it in the PATH or use -Emulator C:\path\SixtyFive.exe" }
    $Emulator = $found
}
$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python -or $python -like '*WindowsApps*') {
    $python = Join-Path $env:LOCALAPPDATA 'Python\bin\python.exe'
}
function Invoke-Tool($name) {
    & $python (Join-Path $root "tools\$name") @args
    if ($LASTEXITCODE) { throw "$name failed" }
}
$gen = Join-Path $root 'gen'
$build = Join-Path $root 'build'
New-Item -ItemType Directory -Force $gen, $build | Out-Null
$env:DD_LEVEL = $Level
try { Invoke-Tool 'build_data.py' $gen } finally { $env:DD_LEVEL = $null }
Invoke-Tool 'build_font.py' $gen
Invoke-Tool 'split_geom.py'
Invoke-Tool 'build_splash65.py'
Invoke-Tool 'build65.py'
$def = if ($Test) { 1 } else { 0 }
& $asm -q -C -B -D "TEST=$def" -D "TRYLEVEL=$Level" --vice-labels -l (Join-Path $build 'ddc65.lbl') `
    -L (Join-Path $build 'ddc65.lst') -o (Join-Path $build 'ddc65.prg') (Join-Path $root 'src\main.asm')
if ($LASTEXITCODE) { throw 'assembly failed' }
if ($Test) { return }           # tools\test.ps1 makes the disk, with its keys
$name = if ($Level) { 'darkdelve65_level' } else { 'darkdelve65' }
$disk = Join-Path $build "$name.d81"
$before = $env:TASS64
$env:TASS64 = $asm
try { Invoke-Tool 'make_d81.py' $disk } finally { $env:TASS64 = $before }
if ($Run) {
    if ((Split-Path $Emulator -Leaf) -like 'SixtyFive*') { & $Emulator --autorun $disk }
    else { & $Emulator -besure -8 $disk -autoload }     # xc65
}
