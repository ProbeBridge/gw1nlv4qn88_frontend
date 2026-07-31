$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"

if (!(Test-Path -LiteralPath $Iverilog)) {
    $IverilogCommand = Get-Command iverilog.exe -ErrorAction SilentlyContinue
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

$Top = "tb_pb_lv9_frame_async_fifo_catchup_20260731"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("{0}_{1}.vvp" -f $Top, [System.Guid]::NewGuid().ToString("N"))
$Rtl = Join-Path $Root `
    "rtl\pb_lv9_frame_async_fifo_4096x32_20260731.v"
$Testbench = Join-Path $SimDir `
    "tb_pb_lv9_frame_async_fifo_catchup_20260731.v"

try {
    & $Iverilog -g2012 -Wall -s $Top -o $OutFile $Rtl $Testbench
    if ($LASTEXITCODE -ne 0) {
        throw "iverilog compile failed"
    }

    $SimOutput = & $Vvp $OutFile 2>&1
    $SimExit = $LASTEXITCODE
    $SimOutput | Write-Host
    $SimText = $SimOutput -join "`n"
    if ($SimExit -ne 0 -or $SimText -match "\bFAIL\b") {
        throw "vvp failed"
    }
    if ($SimText -notmatch "PASS async_fifo_catchup") {
        throw "PASS marker missing"
    }
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}

Write-Host "PASS LV9 async frame FIFO catch-up regression"
