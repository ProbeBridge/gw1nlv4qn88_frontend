param(
    [ValidateSet(8, 12, 16)]
    [int[]]$NumChannels = @(8, 12, 16)
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$RepoRoot = (Resolve-Path (Join-Path $ProjectRoot "..\..")).Path
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$BuildDir = Join-Path $PSScriptRoot "build_cm_ring_bank"

New-Item -ItemType Directory -Force $BuildDir | Out-Null

foreach ($Channels in $NumChannels) {
    $Output = Join-Path $BuildDir "tb_cm_ring_bank_${Channels}ch.vvp"
    & $Iverilog -g2005-sv -DSIM `
        "-Ptb_pb_lv9_cm_ring_bank_param_20260730.NUM_CHANNELS=$Channels" `
        -s tb_pb_lv9_cm_ring_bank_param_20260730 `
        -o $Output `
        (Join-Path $ProjectRoot "rtl\pb_lv9_cm_ring_stats_4ch_8slot_20260730.v") `
        (Join-Path $ProjectRoot "rtl\pb_lv9_cm_ring_bank_param_20260730.v") `
        (Join-Path $RepoRoot "integration\product_csi_8ch_1g_20260719\rtl\pb_cm_ring_stats_4ch_8slot_20260720.v") `
        (Join-Path $PSScriptRoot "tb_pb_lv9_cm_ring_bank_param_20260730.v")
    if ($LASTEXITCODE -ne 0) {
        throw "iverilog failed for NUM_CHANNELS=$Channels"
    }

    & $Vvp $Output
    if ($LASTEXITCODE -ne 0) {
        throw "simulation failed for NUM_CHANNELS=$Channels"
    }
}
