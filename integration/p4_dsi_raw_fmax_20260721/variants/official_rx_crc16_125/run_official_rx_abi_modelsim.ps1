param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path $PSScriptRoot).Path
$outDir = Join-Path $root "reports\modelsim_official_rx_abi"
$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -LiteralPath "work" -Recurse -Force
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    & $vlog -quiet -sv `
        (Join-Path $root "pb_dsi_crc16_profile_reg_bank_20260722.v") `
        (Join-Path $root "tb_pb_dsi_raw_fmax_official_rx_abi_20260722.v") `
        2>&1 | Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
    $output = & $vsim -c -quiet `
        tb_pb_dsi_raw_fmax_official_rx_abi_20260722 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
    if ($text -notmatch
        "PASS tb_pb_dsi_raw_fmax_official_rx_abi_20260722") {
        throw "simulation ended without PASS marker"
    }
    if ($text -match "FAIL") { throw "simulation reported FAIL" }
} finally {
    Pop-Location
}

Write-Host "PASS tb_pb_dsi_raw_fmax_official_rx_abi_20260722"
