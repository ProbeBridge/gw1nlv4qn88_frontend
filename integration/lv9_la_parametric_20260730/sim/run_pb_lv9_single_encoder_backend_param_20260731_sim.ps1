$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"

if (!(Test-Path -LiteralPath $Iverilog)) {
    $IverilogCommand = Get-Command iverilog.exe `
        -ErrorAction SilentlyContinue
    if (!$IverilogCommand) {
        throw "iverilog.exe not found"
    }
    $Iverilog = $IverilogCommand.Source
}
if (!(Test-Path -LiteralPath $Vvp)) {
    $VvpCommand = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if (!$VvpCommand) {
        throw "vvp.exe not found"
    }
    $Vvp = $VvpCommand.Source
}

$Top = "tb_pb_lv9_single_encoder_backend_param_20260731"
$QueueRtl = Join-Path $Root `
    "rtl\pb_lv9_payload_entry_fifo_20260731.v"
$EncoderRtl = Join-Path $Root `
    "rtl\pb_lv9_c4_block_encoder_fast_20260731.v"
$BackendRtl = Join-Path $Root `
    "rtl\pb_lv9_single_encoder_backend_param_20260731.v"
$Testbench = Join-Path $SimDir `
    "tb_pb_lv9_single_encoder_backend_param_20260731.v"

foreach ($ChannelCount in @(8, 12, 16)) {
    $OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
        ("tb_pb_lv9_single_encoder_backend_n{0}_{1}.vvp" -f `
            $ChannelCount, [System.Guid]::NewGuid().ToString("N"))
    try {
        & $Iverilog -g2012 -Wall -DSIM `
            -s $Top `
            "-P$Top.NUM_CHANNELS=$ChannelCount" `
            -o $OutFile `
            $QueueRtl `
            $EncoderRtl `
            $BackendRtl `
            $Testbench
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for NUM_CHANNELS=$ChannelCount"
        }

        $SimOutput = & $Vvp $OutFile 2>&1
        $SimExit = $LASTEXITCODE
        $SimOutput | Write-Host
        $SimText = $SimOutput -join "`n"
        if ($SimExit -ne 0 -or $SimText -match "\bFAIL\b") {
            throw "vvp failed for NUM_CHANNELS=$ChannelCount"
        }
        if ($SimText -notmatch
            "PASS single_encoder_backend N=$ChannelCount") {
            throw "PASS marker missing for NUM_CHANNELS=$ChannelCount"
        }
    } finally {
        if (Test-Path -LiteralPath $OutFile) {
            Remove-Item -LiteralPath $OutFile
        }
    }
}

Write-Host "PASS LV9 single encoder backend 8/12/16"
