$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) { $iverilog = @{ Source = $fallback } } else { throw "iverilog not found" }
}
if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) { $vvp = @{ Source = $fallback } } else { throw "vvp not found" }
}

$outDir = Join-Path $ipDir "reports\sim"
$vvpOut = Join-Path $outDir "tb_hb_prediv8_2rate_clkcascade_probe.vvp"
$log = Join-Path $outDir "tb_hb_prediv8_2rate_clkcascade_probe.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    & $iverilog.Source -g2012 -DSIM `
        -o $vvpOut `
        (Join-Path $repo "src\rtl\gowin_rpll_50m_to_400m.v") `
        (Join-Path $repo "src\rtl\gowin_rpll_50m_to_500m.v") `
        (Join-Path $repo "src\rtl\gowin_clkdiv4_local.v") `
        (Join-Path $repo "src\rtl\la_board_sdp36_dc.v") `
        (Join-Path $repo "src\rtl\la_async_fifo_small.v") `
        (Join-Path $ipDir "rtl\hb_group4_prediv8_majority_filter.v") `
        (Join-Path $ipDir "rtl\hb_prediv8_4x4_cdc_ring_probe.v") `
        (Join-Path $ipDir "rtl\hb_prediv8_2rate_clkcascade_probe.v") `
        (Join-Path $ipDir "sim\tb_hb_prediv8_2rate_clkcascade_probe.v")
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
