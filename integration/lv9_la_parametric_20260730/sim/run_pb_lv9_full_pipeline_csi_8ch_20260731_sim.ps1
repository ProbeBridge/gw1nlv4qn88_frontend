$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Top = "tb_pb_lv9_full_pipeline_csi_8ch_20260731"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("tb_pb_lv9_full_pipeline_csi_8ch_{0}.vvp" -f `
        [System.Guid]::NewGuid().ToString("N"))

$Sources = @(
    (Join-Path $Root "rtl\pb_lv9_cm_ring_stats_4ch_8slot_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_cm_ring_bank_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_sdpb_512x32_2048x8_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_phase_bsram_ring_4ch_8slot_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_sample_trigger_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_block_desc_cdc_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_capture_ring_probe_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_payload_entry_fifo_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_c4_block_encoder_fast_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_single_encoder_backend_param_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_frame_async_fifo_4096x32_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_capture_encoder_fifo_param_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_frame_fifo_to_csi16_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_csi_stream_start_ctrl_20260731.v"),
    (Join-Path $Root "rtl\csi\pb_csi2_custom_packet_dphy_2lane_f7.v"),
    (Join-Path $SimDir "tb_pb_lv9_full_pipeline_csi_8ch_20260731.v")
)

try {
    & $Iverilog -g2012 -Wall -DSIM -s $Top -o $OutFile @Sources
    if ($LASTEXITCODE -ne 0) {
        throw "iverilog compile failed"
    }

    $Output = & $Vvp $OutFile 2>&1
    $ExitCode = $LASTEXITCODE
    $Output | Write-Host
    $Text = $Output -join "`n"
    if ($ExitCode -ne 0 -or $Text -match "\bFAIL\b" -or
        $Text -notmatch "PASS full_pipeline_csi") {
        throw "full 8-channel capture-to-CSI simulation failed"
    }
    Write-Host "PASS LV9 full 8-channel capture-to-CSI pipeline"
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}
