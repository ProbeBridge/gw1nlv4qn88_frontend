$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir "..")).Path
$workRoot = Join-Path $root "reports\modelsim_custom_rx_aligner"
$work = Join-Path $workRoot "work"
$vlog = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vlog.exe"
$vsim = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vsim.exe"
$vlib = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vlib.exe"
$vmap = "C:\intelFPGA\20.1\modelsim_ase\win32aloem\vmap.exe"

New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
if (Test-Path -LiteralPath $work) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
& $vlib $work
& $vmap work $work
& $vlog -work work `
    (Join-Path $root "rtl\pb_mipi_rx_tlvds_2lane_min_20260721.v") `
    (Join-Path $root "sim\tb_pb_dsi_b8_aligner_2lane_20260721.v")
& $vsim -c -lib work tb_pb_dsi_b8_aligner_2lane_20260721 `
    -do "run -all; quit -f" | Tee-Object -FilePath (Join-Path $workRoot "transcript")

$transcript = Get-Content -LiteralPath (Join-Path $workRoot "transcript") -Raw
if ($transcript -notmatch "PASS tb_pb_dsi_b8_aligner_2lane_20260721" -or
    $transcript -match "FAIL tb_pb_dsi_b8_aligner_2lane_20260721") {
    throw "custom RX aligner simulation failed"
}
