param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$outDir = Join-Path $root "reports\sim"
if ($Clean -and (Test-Path $outDir)) {
    Remove-Item -LiteralPath $outDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) {
        $iverilog = @{ Source = $fallback }
    } else {
        throw "iverilog not found"
    }
}

if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) {
        $vvp = @{ Source = $fallback }
    } else {
        throw "vvp not found"
    }
}

$vvpOut = Join-Path $outDir "tb_hb_global_oversample_stage_a_20260708.vvp"
$log = Join-Path $outDir "tb_hb_global_oversample_stage_a_20260708.log"

$sources = @(
    (Join-Path $root "src_rtl\la_async_fifo_small.v"),
    (Join-Path $root "src_rtl\la_board_sdp36_dc.v"),
    (Join-Path $root "rtl\hb_global_oversample_stage_a_20260708.v"),
    (Join-Path $root "sim\tb_hb_global_oversample_stage_a_20260708.v")
)

& $iverilog.Source -g2012 -DSIM -o $vvpOut @sources
if ($LASTEXITCODE -ne 0) {
    throw "iverilog failed with exit code $LASTEXITCODE"
}

& $vvp.Source $vvpOut | Tee-Object -FilePath $log
if ($LASTEXITCODE -ne 0) {
    throw "vvp failed with exit code $LASTEXITCODE"
}

if (-not (Select-String -Path $log -Pattern "PASS: Stage A global oversample capture simulation" -Quiet)) {
    throw "simulation did not report PASS"
}

Write-Host "Simulation log: $log"
