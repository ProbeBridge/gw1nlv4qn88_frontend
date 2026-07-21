param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir "..")).Path
$outDir = Join-Path $root "reports\modelsim_core"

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
    (Join-Path $root "rtl\pb_dsi_rx_lp_hs_ctrl_20260721.v"),
    (Join-Path $root "rtl\pb_dsi_rx_monitor_20260721.v"),
    (Join-Path $root "rtl\pb_dsi_rx_trace_ram_20260721.v"),
    (Join-Path $root "rtl\pb_dsi_rx_reg_bank_20260721.v"),
    (Join-Path $root "sim\tb_pb_p4_dsi_rx_probe_core_20260721.v")
) | ForEach-Object { $_.Replace('\', '/') }
$doFile = Join-Path $outDir "run.do"
@"
onbreak {quit -f}
onerror {quit -f}
run -all
quit -f
"@ | Set-Content -LiteralPath $doFile -Encoding ascii

Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -LiteralPath "work" -Recurse -Force
    }
    & $vlib work | Tee-Object -FilePath "vlib.log"
    if ($LASTEXITCODE -ne 0) { throw "vlib failed" }
    & $vmap work work | Tee-Object -FilePath "vmap.log"
    if ($LASTEXITCODE -ne 0) { throw "vmap failed" }
    & $vlog -quiet -sv +define+SIM @sources 2>&1 |
        Tee-Object -FilePath "vlog.log"
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }
    $output = & $vsim -c -quiet tb_pb_p4_dsi_rx_probe_core_20260721 `
        -do $doFile 2>&1
    $exitCode = $LASTEXITCODE
    $output | Tee-Object -FilePath "vsim.log"
    $text = $output -join "`n"
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
    if ($text -notmatch "PASS tb_pb_p4_dsi_rx_probe_core_20260721") {
        throw "Simulation ended without PASS marker; see $outDir\vsim.log"
    }
    if ($text -match "FAIL") {
        throw "Simulation reported FAIL; see $outDir\vsim.log"
    }
} finally {
    Pop-Location
}

Write-Host "PASS tb_pb_p4_dsi_rx_probe_core_20260721"
