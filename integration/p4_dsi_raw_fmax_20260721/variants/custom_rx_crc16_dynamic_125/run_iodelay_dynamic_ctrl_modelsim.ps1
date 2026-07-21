$ErrorActionPreference = "Stop"

$root = (Resolve-Path $PSScriptRoot).Path
$workRoot = Join-Path $root "reports\modelsim_iodelay_dynamic_ctrl"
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
    (Join-Path $root "pb_iodelay_dynamic_ctrl_2lane_20260721.v") `
    (Join-Path $root "sim\tb_pb_iodelay_dynamic_ctrl_2lane_20260721.v")
if ($LASTEXITCODE -ne 0) {
    throw "vlog failed with exit code $LASTEXITCODE"
}
& $vsim -c -lib work tb_pb_iodelay_dynamic_ctrl_2lane_20260721 `
    -do "run -all; quit -f" |
    Tee-Object -FilePath (Join-Path $workRoot "transcript")
if ($LASTEXITCODE -ne 0) {
    throw "vsim failed with exit code $LASTEXITCODE"
}

$transcript = Get-Content -LiteralPath (Join-Path $workRoot "transcript") -Raw
if ($transcript -notmatch
    "PASS tb_pb_iodelay_dynamic_ctrl_2lane_20260721" -or
    $transcript -match
    "FAIL tb_pb_iodelay_dynamic_ctrl_2lane_20260721") {
    throw "dynamic IODELAY controller simulation failed"
}
