$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$BuildDir = Join-Path $PSScriptRoot "build_phase_bsram_ring_4ch_8slot"
$Output = Join-Path $BuildDir "tb_phase_bsram_ring_4ch_8slot.vvp"

New-Item -ItemType Directory -Force $BuildDir | Out-Null

& $Iverilog -g2005-sv -DSIM `
    -s tb_pb_lv9_phase_bsram_ring_4ch_8slot_20260731 `
    -o $Output `
    (Join-Path $ProjectRoot "rtl\pb_lv9_sdpb_512x32_2048x8_20260731.v") `
    (Join-Path $ProjectRoot "rtl\pb_lv9_phase_bsram_ring_4ch_8slot_20260731.v") `
    (Join-Path $PSScriptRoot "tb_pb_lv9_phase_bsram_ring_4ch_8slot_20260731.v")
if ($LASTEXITCODE -ne 0) {
    throw "iverilog failed for phase-BSRAM ring"
}

& $Vvp $Output
if ($LASTEXITCODE -ne 0) {
    throw "simulation failed for phase-BSRAM ring"
}
