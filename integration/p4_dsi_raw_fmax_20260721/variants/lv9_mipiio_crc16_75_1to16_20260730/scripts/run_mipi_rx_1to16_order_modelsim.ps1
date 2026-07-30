param(
    [string] $ModelSimBin = "D:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$variantDir = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $variantDir "reports\modelsim_mipi_rx_1to16_order"
$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
$prim = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\simlib\gw1n\prim_sim.v"
$vendorNetlist = Join-Path $variantDir `
    "rtl\mipi_rx_advance_mipiio_2lane_1to16\mipi_rx_advance_mipiio_2lane_1to16.vo"
$testbench = Join-Path $variantDir `
    "sim\tb_mipi_rx_advance_mipiio_1to16_order_20260730.v"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -LiteralPath "work" -Recurse -Force
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    & $vlog -quiet -sv $prim $vendorNetlist $testbench `
        2>&1 | Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
    $output = & $vsim -c -quiet `
        tb_mipi_rx_advance_mipiio_1to16_order_20260730 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
    if ($text -notmatch
        "PASS tb_mipi_rx_advance_mipiio_1to16_order_20260730") {
        throw "simulation ended without PASS marker"
    }
    if ($text -match "FAIL") { throw "simulation reported FAIL" }
} finally {
    Pop-Location
}

Write-Host "PASS tb_mipi_rx_advance_mipiio_1to16_order_20260730"
