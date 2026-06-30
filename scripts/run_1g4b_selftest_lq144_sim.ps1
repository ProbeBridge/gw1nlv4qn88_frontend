param(
    [ValidateSet(0, 1)]
    [int]$ForceRaw = 1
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

$outDir = Join-Path $repo "reports\sim\1g4b_selftest_lq144"
$waveDir = Join-Path $repo "wave\la_capture_1g4b_selftest_lq144"
$vvpOut = Join-Path $outDir "tb_la_capture_1g4b_selftest_lq144.vvp"
$prefix = "la_capture_1g4b_selftest_lq144"
$sr = Join-Path $waveDir "$prefix.sr"
$dsl = Join-Path $waveDir "$prefix.dsl"
$decoder = Join-Path $waveDir "$prefix`_parallel16_decoder.json"
$expectedPacket = if ($ForceRaw -eq 1) { "raw" } else { "mix" }

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

Push-Location $repo
try {
    $iverilogArgs = @(
        "-g2012",
        "-DSIM",
        "-DTB_FORCE_RAW=$ForceRaw",
        "-I",
        (Join-Path $repo "src\rtl"),
        "-y",
        (Join-Path $repo "src\rtl"),
        "-s",
        "tb_la_capture_1g4b_selftest_lq144",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $repo "sim\tb_la_capture_1g4b_selftest_lq144.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_la_capture_1g4b_selftest_lq144.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    Copy-Item -Force (Join-Path $outDir "tb_la_capture_1g4b_selftest_lq144.vcd") (Join-Path $waveDir "$prefix.vcd")
    Copy-Item -Force (Join-Path $outDir "board_test_parallel8.csv") (Join-Path $waveDir "$prefix`_parallel8.csv")
    Copy-Item -Force (Join-Path $outDir "board_test_parallel16.csv") (Join-Path $waveDir "$prefix`_parallel16.csv")

    python (Join-Path $repo "scripts\verify_1g4b_selftest_stream.py") (Join-Path $waveDir "$prefix`_parallel8.csv") $expectedPacket
    if ($LASTEXITCODE -ne 0) { throw "1g4b selftest stream verification failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "scripts\board_parallel16_csv_to_sr.py") `
        (Join-Path $waveDir "$prefix`_parallel16.csv") `
        $waveDir `
        $prefix
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "skill\sr_to_dsview_fast.py") $sr -o $dsl --decoder-json $decoder --force
    if ($LASTEXITCODE -ne 0) { throw "DSL conversion failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
