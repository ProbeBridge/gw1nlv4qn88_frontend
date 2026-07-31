param(
    [switch]$KeepWave
)

$ErrorActionPreference = "Stop"
$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$OutDir = Join-Path $SimDir "out"
$WaveFile = Join-Path $SimDir "tb_pb_lv9_block_desc_cdc_20260730.vcd"
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"

New-Item -ItemType Directory -Force $OutDir | Out-Null
if (!(Test-Path $Iverilog)) {
    $IverilogCommand = Get-Command iverilog.exe -ErrorAction SilentlyContinue
    if (!$IverilogCommand) {
        throw "iverilog.exe not found"
    }
    $Iverilog = $IverilogCommand.Source
}
if (!(Test-Path $Vvp)) {
    $VvpCommand = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if (!$VvpCommand) {
        throw "vvp.exe not found"
    }
    $Vvp = $VvpCommand.Source
}

Push-Location $SimDir
try {
    foreach ($Depth in @(8, 16)) {
        $OutFile = Join-Path $OutDir `
            "tb_pb_lv9_block_desc_cdc_20260730_d$Depth.vvp"
        & $Iverilog -g2012 -Wall `
            -s tb_pb_lv9_block_desc_cdc_20260730 `
            "-Ptb_pb_lv9_block_desc_cdc_20260730.DEPTH=$Depth" `
            -o $OutFile `
            (Join-Path $Root "rtl\pb_lv9_block_desc_cdc_20260730.v") `
            (Join-Path $SimDir "tb_pb_lv9_block_desc_cdc_20260730.v")
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for DEPTH=$Depth with exit code $LASTEXITCODE"
        }

        & $Vvp $OutFile
        if ($LASTEXITCODE -ne 0) {
            throw "vvp failed for DEPTH=$Depth with exit code $LASTEXITCODE"
        }
    }
} finally {
    Pop-Location
    if (!$KeepWave -and (Test-Path $WaveFile)) {
        Remove-Item -LiteralPath $WaveFile
    }
}
