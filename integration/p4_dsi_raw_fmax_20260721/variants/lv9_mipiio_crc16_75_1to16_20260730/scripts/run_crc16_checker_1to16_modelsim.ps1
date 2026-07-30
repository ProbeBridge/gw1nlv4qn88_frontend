param(
    [string] $ModelSimBin = "D:\intelFPGA\20.1\modelsim_ase\win32aloem",
    [switch] $EvenWidthFastPath
)

$ErrorActionPreference = "Stop"
$variantDir = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path (Join-Path $variantDir "..\..\..\..")).Path
$outDir = Join-Path $variantDir "reports\modelsim_crc16_checker_1to16"
$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
$legacyChecker = Join-Path $repo `
    "integration\p4_dsi_raw_fmax_20260721\variants\official_rx_crc16_125\pb_dsi_raw_fmax_crc16_only_checker_20260722.v"
$checker = Join-Path $variantDir `
    "rtl\pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v"
$testbench = Join-Path $variantDir `
    "sim\tb_pb_dsi_crc16_checker_1to16_20260730.v"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -LiteralPath "work" -Recurse -Force
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    $defines = @()
    if ($EvenWidthFastPath) {
        $defines += "+define+PB_DSI_EVEN_WIDTH_FASTPATH"
    }
    & $vlog -quiet -sv @defines $legacyChecker $checker $testbench `
        2>&1 | Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
    $output = & $vsim -c -quiet tb_pb_dsi_crc16_checker_1to16_20260730 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
    if ($text -notmatch "PASS tb_pb_dsi_crc16_checker_1to16_20260730") {
        throw "simulation ended without PASS marker"
    }
    if ($text -match "FAIL") { throw "simulation reported FAIL" }
} finally {
    Pop-Location
}

Write-Host "PASS tb_pb_dsi_crc16_checker_1to16_20260730"
