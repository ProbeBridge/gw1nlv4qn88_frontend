$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Top = "tb_pb_lv9_encoder_clock_62m5_20260731"
$OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
    ("tb_pb_lv9_encoder_clk_{0}.vvp" -f `
        [System.Guid]::NewGuid().ToString("N"))

$Sources = @(
    (Join-Path $Root "rtl\pb_lv9_encoder_clock_62m5_20260731.v"),
    (Join-Path $SimDir "tb_pb_lv9_encoder_clock_62m5_20260731.v")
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
        "PASS tb_pb_lv9_encoder_clock_62m5_20260731") {
        throw "encoder clock divide simulation failed"
    }
    Write-Host "PASS LV9 encoder 125 MHz to 62.5 MHz divider model"
} finally {
    if (Test-Path -LiteralPath $OutFile) {
        Remove-Item -LiteralPath $OutFile
    }
}
