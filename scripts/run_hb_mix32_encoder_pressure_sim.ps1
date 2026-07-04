param(
    [ValidateSet(2, 4)]
    [int]$StagePages = 4,
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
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

$outDir = Join-Path $repo "reports\sim\hb_mix32_encoder_pressure"
$vvpOut = Join-Path $outDir "tb_hb_mix32_encoder_pressure_p$StagePages.vvp"
$log = Join-Path $outDir "tb_hb_mix32_encoder_pressure_p$StagePages.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    $defines = @("-DSTAGE_PAGES=$StagePages")
    if (-not $Vcd) {
        $defines += "-DNO_VCD"
    }

    $iverilogArgs = @(
        "-g2012",
        "-DSIM"
    ) + $defines + @(
        "-I",
        (Join-Path $repo "src\rtl"),
        "-y",
        (Join-Path $repo "src\rtl"),
        "-s",
        "tb_hb_mix32_encoder_pressure",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $repo "src\rtl\hb_mix32_stage_sdpb_pages.v"),
        (Join-Path $repo "src\rtl\hb_mix32_encoder_core.v"),
        (Join-Path $repo "sim\tb_hb_mix32_encoder_pressure.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
