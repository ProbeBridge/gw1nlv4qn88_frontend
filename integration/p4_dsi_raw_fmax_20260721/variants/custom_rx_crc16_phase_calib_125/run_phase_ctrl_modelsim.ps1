$ErrorActionPreference = "Stop"
$root = (Resolve-Path $PSScriptRoot).Path
$workRoot = Join-Path $root "reports\modelsim_phase_ctrl"
$work = Join-Path $workRoot "work"
$transcript = Join-Path $workRoot "transcript.log"

if (Test-Path -LiteralPath $workRoot) {
    Remove-Item -LiteralPath $workRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $work | Out-Null

Push-Location $workRoot
try {
    & vlib $work | Out-Null
    & vmap work $work | Out-Null
    & vlog -work work `
        (Join-Path $root "pb_mipi_rx_tlvds_2lane_phase_calib_20260722.v") `
        (Join-Path $root "sim\tb_pb_dsi_phase_calib_ctrl_20260722.v")
    if ($LASTEXITCODE -ne 0) { throw "vlog failed: $LASTEXITCODE" }
    & vsim -c -lib work tb_pb_dsi_phase_calib_ctrl_20260722 `
        -do "run -all; quit -f" 2>&1 | Tee-Object -FilePath $transcript
    if ($LASTEXITCODE -ne 0) { throw "vsim failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

$text = Get-Content -LiteralPath $transcript -Raw
if ($text -notmatch "PASS tb_pb_dsi_phase_calib_ctrl_20260722" -or
    $text -match "FAIL tb_pb_dsi_phase_calib_ctrl_20260722") {
    throw "phase controller regression failed: $transcript"
}
