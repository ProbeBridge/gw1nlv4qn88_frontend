$ErrorActionPreference = "Stop"

$root = (Resolve-Path $PSScriptRoot).Path
$workRoot = Join-Path $root "reports\modelsim_session_reset_regs"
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
    & $vlog -work work `
        (Join-Path $root "pb_dsi_crc16_session_reset_reg_bank_20260722.v") `
        (Join-Path $root "sim\tb_pb_dsi_raw_fmax_session_reset_regs_20260722.v")
    if ($LASTEXITCODE -ne 0) { throw "vlog failed with exit code $LASTEXITCODE" }
    $oldPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & $vsim -c -lib work `
        tb_pb_dsi_raw_fmax_session_reset_regs_20260722 `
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
    "PASS tb_pb_dsi_raw_fmax_session_reset_regs_20260722" -or
    $transcript -match
    "FAIL tb_pb_dsi_raw_fmax_session_reset_regs_20260722") {
    throw "session-reset register simulation failed"
}
