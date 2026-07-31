$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("tb_pb_lv9_frame_fifo_4096x32_20260731_{0}.vvp" -f `
        [System.Guid]::NewGuid().ToString("N"))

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

try {
    & $Iverilog -g2012 -Wall `
        -s tb_pb_lv9_frame_fifo_4096x32_20260731 `
        -o $OutFile `
        (Join-Path $Root `
            "rtl\pb_lv9_frame_fifo_4096x32_20260731.v") `
        (Join-Path $SimDir `
            "tb_pb_lv9_frame_fifo_4096x32_20260731.v")
    if ($LASTEXITCODE -ne 0) {
        throw "iverilog compile failed with exit code $LASTEXITCODE"
    }

    & $Vvp $OutFile
    if ($LASTEXITCODE -ne 0) {
        throw "vvp failed with exit code $LASTEXITCODE"
    }
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}
