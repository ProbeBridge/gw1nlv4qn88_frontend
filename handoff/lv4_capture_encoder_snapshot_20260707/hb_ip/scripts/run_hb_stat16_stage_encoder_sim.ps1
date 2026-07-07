param(
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) { $iverilog = @{ Source = $fallback } } else { throw "iverilog not found" }
}
if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) { $vvp = @{ Source = $fallback } } else { throw "vvp not found" }
}

$outDir = Join-Path $ipDir "reports\sim\hb_stat16_stage_encoder"
$vvpOut = Join-Path $outDir "tb_hb_stat16_stage_encoder.vvp"
$log = Join-Path $outDir "tb_hb_stat16_stage_encoder.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    $defines = @()
    if (-not $Vcd) {
        $defines += "-DNO_VCD"
    }

    $iverilogArgs = @(
        "-g2012",
        "-DSIM"
    ) + $defines + @(
        "-I",
        (Join-Path $repo "src\rtl"),
        "-I",
        (Join-Path $ipDir "rtl"),
        "-y",
        (Join-Path $repo "src\rtl"),
        "-y",
        (Join-Path $ipDir "rtl"),
        "-s",
        "tb_hb_stat16_stage_encoder",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $repo "src\rtl\hb_mix32_stage_sdpb_pages.v"),
        (Join-Path $ipDir "rtl\hb_stat16_stage_encoder.v"),
        (Join-Path $ipDir "sim\tb_hb_stat16_stage_encoder.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
