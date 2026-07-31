$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Top = "tb_pb_lv9_capture_source_stage_param_20260731"
$Rtl = Join-Path $Root `
    "rtl\pb_lv9_capture_source_stage_param_20260731.v"
$Tb = Join-Path $SimDir `
    "tb_pb_lv9_capture_source_stage_param_20260731.v"

foreach ($ChannelCount in @(8, 12, 16)) {
    $OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
        ("tb_pb_lv9_capture_source_stage_n{0}_{1}.vvp" -f `
            $ChannelCount, [System.Guid]::NewGuid().ToString("N"))
    try {
        & $Iverilog -g2012 -Wall -s $Top `
            "-P$Top.NUM_CHANNELS=$ChannelCount" `
            -o $OutFile $Rtl $Tb
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for NUM_CHANNELS=$ChannelCount"
        }
        $Output = & $Vvp $OutFile 2>&1
        $ExitCode = $LASTEXITCODE
        $Output | Write-Host
        $Text = $Output -join "`n"
        $Pass = "PASS capture-source-stage N=$ChannelCount"
        if ($ExitCode -ne 0 -or $Text -match "\bFAIL\b" -or
            $Text -notmatch [regex]::Escape($Pass)) {
            throw "capture source stage failed for NUM_CHANNELS=$ChannelCount"
        }
    } finally {
        if (Test-Path -LiteralPath $OutFile) {
            Remove-Item -LiteralPath $OutFile
        }
    }
}

Write-Host "PASS LV9 capture source stage 8/12/16"
