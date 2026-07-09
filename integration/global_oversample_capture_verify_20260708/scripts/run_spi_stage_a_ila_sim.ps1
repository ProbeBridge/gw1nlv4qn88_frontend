param(
    [switch] $Vcd
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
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

$outDir = Join-Path $root "reports\sim\spi_stage_a_ila"
$vvpOut = Join-Path $outDir "tb_spi_stage_a_ila.vvp"
$log = Join-Path $outDir "tb_spi_stage_a_ila.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $root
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
        (Join-Path $root "rtl"),
        "-I",
        (Join-Path $root "src_rtl"),
        "-y",
        (Join-Path $root "rtl"),
        "-y",
        (Join-Path $root "src_rtl"),
        "-s",
        "tb_spi_stage_a_ila",
        "-o",
        $vvpOut,
        (Join-Path $root "rtl\hb_ila_sdp36.v"),
        (Join-Path $root "rtl\spi_reg_bridge.v"),
        (Join-Path $root "src_rtl\la_async_fifo_small.v"),
        (Join-Path $root "src_rtl\la_board_sdp36_dc.v"),
        (Join-Path $root "rtl\hb_global_oversample_stage_a_20260708.v"),
        (Join-Path $root "rtl\spi_stage_a_ila_lq144_top.v"),
        (Join-Path $root "sim\tb_spi_stage_a_ila.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    if (-not (Select-String -Path $log -Pattern "PASS tb_spi_stage_a_ila" -Quiet)) {
        throw "simulation did not report PASS"
    }
} finally {
    Pop-Location
}
