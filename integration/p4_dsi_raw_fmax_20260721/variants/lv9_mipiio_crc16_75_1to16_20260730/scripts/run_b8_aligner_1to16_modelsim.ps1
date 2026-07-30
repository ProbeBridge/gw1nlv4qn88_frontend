param(
    [string] $ModelSimBin = "D:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$variantDir = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $variantDir "reports\modelsim_b8_aligner_1to16"
$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
$aligner = Join-Path $variantDir `
    "rtl\pb_dsi_b8_aligner_2lane_1to16_20260730.v"
$testbench = Join-Path $variantDir `
    "sim\tb_pb_dsi_b8_aligner_1to16_20260730.v"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
Push-Location $outDir
try {
    $workPath = Join-Path $outDir "work"
    if (Test-Path -LiteralPath $workPath) {
        $resolvedWork = (Resolve-Path -LiteralPath $workPath).Path
        if (-not $resolvedWork.StartsWith(
            $outDir, [System.StringComparison]::OrdinalIgnoreCase
        )) {
            throw "Refusing to remove ModelSim work outside report root"
        }
        Remove-Item -LiteralPath $resolvedWork -Recurse -Force
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    & $vlog -quiet -sv $aligner $testbench 2>&1 |
        Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) {
        throw "vlog failed"
    }
    $output = & $vsim -c -quiet `
        tb_pb_dsi_b8_aligner_1to16_20260730 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) {
        throw "vsim failed with exit code $exitCode"
    }
    if ($text -notmatch "PASS tb_pb_dsi_b8_aligner_1to16_20260730") {
        throw "simulation ended without PASS marker"
    }
    if ($text -match "FAIL") {
        throw "simulation reported FAIL"
    }
} finally {
    Pop-Location
}

Write-Host "PASS tb_pb_dsi_b8_aligner_1to16_20260730"
