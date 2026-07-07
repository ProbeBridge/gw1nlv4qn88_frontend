param(
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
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

$outDir = Join-Path $root "reports\sim\direct_pipeline"
$vvpOut = Join-Path $outDir "tb_hb_r800_r640_direct_pipeline.vvp"
$log = Join-Path $outDir "tb_hb_r800_r640_direct_pipeline.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$defines = @("-DSIM")
if (-not $Vcd) {
    $defines += "-DNO_VCD"
}

$args = @(
    "-g2012"
) + $defines + @(
    "-I", (Join-Path $root "rtl"),
    "-I", (Join-Path $root "src_rtl"),
    "-y", (Join-Path $root "rtl"),
    "-y", (Join-Path $root "src_rtl"),
    "-s", "tb_hb_r800_r640_direct_pipeline",
    "-o", $vvpOut,
    (Join-Path $root "src_rtl\la_board_sdp36_dc.v"),
    (Join-Path $root "src_rtl\la_async_fifo_small.v"),
    (Join-Path $root "rtl\hb_r800_r640_direct_pipeline.v"),
    (Join-Path $root "sim\tb_hb_r800_r640_direct_pipeline.v")
)

Push-Location $root
try {
    & $iverilog.Source @args
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
