param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir "..")).Path
$outDir = Join-Path $root "reports\modelsim_checker"

$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
foreach ($tool in @($vlib, $vmap, $vlog, $vsim)) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "ModelSim tool not found: $tool"
    }
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$sources = @(
    (Join-Path $root "..\product_stage_a_osr8_only_20260711\rtl\pb_spi_reg_bridge_20260711.v"),
    (Join-Path $root "..\p4_dsi_rx_probe_20260721\rtl\pb_dsi_rx_lp_hs_ctrl_20260721.v"),
    (Join-Path $root "rtl\pb_dsi_raw_fmax_checker_20260721.v"),
    (Join-Path $root "rtl\pb_dsi_raw_fmax_reg_bank_20260721.v"),
    (Join-Path $root "rtl\pb_p4_dsi_raw_fmax_lq144_top_20260721.v"),
    (Join-Path $root "sim\tb_pb_dsi_raw_fmax_checker_20260721.v")
) | ForEach-Object { $_.Replace('\', '/') }

Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -LiteralPath "work" -Recurse -Force
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    & $vlog -quiet -sv @sources 2>&1 | Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
    $output = & $vsim -c -quiet tb_pb_dsi_raw_fmax_checker_20260721 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
    if ($text -notmatch "PASS tb_pb_dsi_raw_fmax_checker_20260721") {
        throw "simulation ended without PASS marker"
    }
    if ($text -match "FAIL") { throw "simulation reported FAIL" }
} finally {
    Pop-Location
}

Write-Host "PASS tb_pb_dsi_raw_fmax_checker_20260721"
