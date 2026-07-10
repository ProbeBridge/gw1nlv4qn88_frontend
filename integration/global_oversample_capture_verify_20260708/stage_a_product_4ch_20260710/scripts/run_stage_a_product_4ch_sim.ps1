param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$parent = Resolve-Path (Join-Path $root "..")
$repoRoot = Resolve-Path (Join-Path $root "..\..\..")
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

$vvpOut = Join-Path $outDir "tb_hb_stage_a_product_4ch_20260710.vvp"
$log = Join-Path $outDir "tb_hb_stage_a_product_4ch_20260710.log"

$sources = @(
    (Join-Path $parent "src_rtl\la_async_fifo_small.v"),
    (Join-Path $parent "src_rtl\la_board_sdp36_dc.v"),
    (Join-Path $parent "rtl\hb_global_oversample_stage_a_20260708.v"),
    (Join-Path $root "rtl\hb_stage_a_product_4ch_20260710.v"),
    (Join-Path $root "sim\tb_hb_stage_a_product_4ch_20260710.v")
)

& $iverilog.Source -g2012 -DSIM -s tb_hb_stage_a_product_4ch_20260710 -o $vvpOut @sources
if ($LASTEXITCODE -ne 0) {
    throw "iverilog failed with exit code $LASTEXITCODE"
}

& $vvp.Source $vvpOut | Tee-Object -FilePath $log
if ($LASTEXITCODE -ne 0) {
    throw "vvp failed with exit code $LASTEXITCODE"
}

if (-not (Select-String -Path $log -Pattern "PASS: Stage A product 4ch simulation" -Quiet)) {
    throw "simulation did not report PASS"
}

Write-Host "Simulation log: $log"
