param(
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

$outDir = Join-Path $repo "reports\sim\bank128_replay_packet16"
$vvpOut = Join-Path $outDir "tb_la_bank128_replay_packet16.vvp"
$log = Join-Path $outDir "tb_la_bank128_replay_packet16.log"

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
        "-y",
        (Join-Path $repo "src\rtl"),
        "-s",
        "tb_la_bank128_replay_packet16",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\la_board_sdp36_dc.v"),
        (Join-Path $repo "src\rtl\la_board_raw_bank128_dc.v"),
        (Join-Path $repo "src\rtl\la_channel_tile64_bank128.v"),
        (Join-Path $repo "src\rtl\la_row128_channel_stage64.v"),
        (Join-Path $repo "src\rtl\la_bank128_replay_stage64.v"),
        (Join-Path $repo "src\rtl\la_cm64_packet16.v"),
        (Join-Path $repo "sim\tb_la_bank128_replay_packet16.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
