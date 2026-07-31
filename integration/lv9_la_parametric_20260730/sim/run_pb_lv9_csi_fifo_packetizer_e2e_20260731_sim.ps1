$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$RepoRoot = (Resolve-Path (Join-Path $Root "..\..")).Path
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Top = "tb_pb_csi_fifo_packetizer_e2e_20260719"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("tb_pb_lv9_csi_e2e_{0}.vvp" -f `
        [System.Guid]::NewGuid().ToString("N"))

$Sources = @(
    (Join-Path $Root "rtl\pb_lv9_frame_async_fifo_4096x32_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_frame_fifo_to_csi16_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_csi_stream_start_ctrl_20260731.v"),
    (Join-Path $Root "rtl\csi\pb_csi2_custom_packet_dphy_2lane_f7.v"),
    (Join-Path $SimDir "pb_lv9_csi_e2e_compat_20260731.v"),
    (Join-Path $RepoRoot `
        "integration\product_csi_8ch_1g_20260719\sim\tb_pb_csi_fifo_packetizer_e2e_20260719.v")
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
        $Text -notmatch
        "PASS tb_pb_csi_fifo_packetizer_e2e_20260719") {
        throw "CSI FIFO/packetizer E2E simulation failed"
    }
    Write-Host "PASS LV9 CSI FIFO/packetizer E2E"
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}
