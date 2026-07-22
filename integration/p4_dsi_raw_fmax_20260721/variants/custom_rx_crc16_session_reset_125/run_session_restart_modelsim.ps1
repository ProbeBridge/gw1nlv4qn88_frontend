$ErrorActionPreference = "Stop"

$root = (Resolve-Path $PSScriptRoot).Path
$sharedRx = (Resolve-Path (Join-Path $root "..\..\rtl\pb_mipi_rx_tlvds_2lane_min_20260721.v")).Path
$primSim = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\simlib\gw1n\prim_sim.v"
$workRoot = Join-Path $root "reports\modelsim_session_restart"
$work = Join-Path $workRoot "work"
$vlog = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vlog.exe"
$vsim = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vsim.exe"
$vlib = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vlib.exe"
$vmap = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vmap.exe"

if (Test-Path -LiteralPath $workRoot) {
    Remove-Item -LiteralPath $workRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
Push-Location $workRoot
try {
    & $vlib $work
    & $vmap work $work
    & $vlog -work work $primSim $sharedRx `
        (Join-Path $root "pb_iodelay_dynamic_ctrl_3ch_20260722.v") `
        (Join-Path $root "pb_mipi_rx_tlvds_2lane_session_reset_20260722.v") `
        (Join-Path $root "sim\tb_pb_mipi_rx_session_restart_20260722.v")
    if ($LASTEXITCODE -ne 0) { throw "vlog failed with exit code $LASTEXITCODE" }
    $oldPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & $vsim -c -lib work `
        tb_pb_mipi_rx_session_restart_20260722 `
        -do "run -all; quit -f" 2>&1
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPreference
    $output | Set-Content -LiteralPath (Join-Path $workRoot "vsim.log")
    $output
    if ($exitCode -ne 0) { throw "vsim failed with exit code $exitCode" }
} finally {
    Pop-Location
}

$transcript = Get-Content -LiteralPath (Join-Path $workRoot "vsim.log") -Raw
if ($transcript -notmatch
    "PASS tb_pb_mipi_rx_session_restart_20260722" -or
    $transcript -match
    "FAIL tb_pb_mipi_rx_session_restart_20260722") {
    throw "session-restart simulation failed"
}
