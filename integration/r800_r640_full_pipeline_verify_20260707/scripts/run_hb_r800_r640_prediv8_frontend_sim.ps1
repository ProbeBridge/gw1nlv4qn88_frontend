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

$outDir = Join-Path $ipDir "reports\sim\hb_r800_r640_prediv8_frontend"
$vvpOut = Join-Path $outDir "tb_hb_r800_r640_prediv8_frontend.vvp"
$log = Join-Path $outDir "tb_hb_r800_r640_prediv8_frontend.log"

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
        "tb_hb_r800_r640_prediv8_frontend",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\gowin_clkdiv4_local.v"),
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $ipDir "rtl\hb_pllo_4group_dcs_clock_probe.v"),
        (Join-Path $ipDir "rtl\hb_r800_r640_prediv8_frontend.v"),
        (Join-Path $ipDir "sim\tb_hb_r800_r640_prediv8_frontend.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
