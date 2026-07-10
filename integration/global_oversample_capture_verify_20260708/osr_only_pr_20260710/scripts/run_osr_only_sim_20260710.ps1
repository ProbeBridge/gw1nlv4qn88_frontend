param()

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$outDir = Join-Path $root "reports\sim"
$out = Join-Path $outDir "tb_hb_osr8_only_probe_20260710.vvp"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$iverilog = "C:\iverilog\bin\iverilog.exe"
$vvp = "C:\iverilog\bin\vvp.exe"
if (-not (Test-Path $iverilog)) {
    $cmd = Get-Command iverilog.exe -ErrorAction SilentlyContinue
    if (-not $cmd) { throw "iverilog.exe not found" }
    $iverilog = $cmd.Source
}
if (-not (Test-Path $vvp)) {
    $cmd = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if (-not $cmd) { throw "vvp.exe not found" }
    $vvp = $cmd.Source
}

& $iverilog -g2012 -s tb_hb_osr8_only_probe_20260710 -o $out `
    (Join-Path $root "rtl\hb_osr8_only_probe_20260710.v") `
    (Join-Path $root "sim\tb_hb_osr8_only_probe_20260710.v")
if ($LASTEXITCODE -ne 0) {
    throw "iverilog failed with exit code $LASTEXITCODE"
}

& $vvp $out
if ($LASTEXITCODE -ne 0) {
    throw "vvp failed with exit code $LASTEXITCODE"
}
