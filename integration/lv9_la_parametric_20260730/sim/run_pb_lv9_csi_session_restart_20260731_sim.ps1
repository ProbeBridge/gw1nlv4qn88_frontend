$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Top = "tb_pb_lv9_csi_session_restart_20260731"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("tb_pb_lv9_csi_restart_{0}.vvp" -f `
        [System.Guid]::NewGuid().ToString("N"))

$Sources = @(
    (Join-Path $Root "rtl\pb_lv9_frame_async_fifo_4096x32_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_frame_fifo_to_csi16_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_csi_stream_start_ctrl_20260731.v"),
    (Join-Path $Root "rtl\csi\pb_csi2_custom_packet_dphy_2lane_f7.v"),
    (Join-Path $SimDir "tb_pb_lv9_csi_session_restart_20260731.v")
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
        "PASS tb_pb_lv9_csi_session_restart_20260731") {
        throw "CSI stop/clear/restart simulation failed"
    }
    Write-Host "PASS LV9 CSI stop/clear/restart"
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}
