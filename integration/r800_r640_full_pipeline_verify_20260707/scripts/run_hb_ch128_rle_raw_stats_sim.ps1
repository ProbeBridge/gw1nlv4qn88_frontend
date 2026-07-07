param(
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$outDir = Join-Path $ipDir "reports\sim"
$vvpOut = Join-Path $outDir "tb_hb_ch128_rle_raw_stats.vvp"
$log = Join-Path $outDir "tb_hb_ch128_rle_raw_stats.log"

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

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    $defines = @("-DSIM")
    if (-not $Vcd) {
        $defines += "-DNO_VCD"
    }

    $iverilogArgs = @(
        "-g2012"
    ) + $defines + @(
        "-I", (Join-Path $ipDir "rtl"),
        "-s", "tb_hb_ch128_rle_raw_stats",
        "-o", $vvpOut,
        (Join-Path $ipDir "rtl\sm128_to_cm128_tile8.v"),
        (Join-Path $ipDir "rtl\hb_ch128_rle_raw_stats.v"),
        (Join-Path $ipDir "sim\tb_hb_ch128_rle_raw_stats.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
