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

$outDir = Join-Path $repo "reports\sim\board_test_lq144"
$waveDir = Join-Path $repo "wave\la_capture_board_test_lq144"
$vvpOut = Join-Path $outDir "tb_la_capture_board_test_lq144.vvp"
$prefix = "la_capture_board_test_lq144"
$sr = Join-Path $waveDir "$prefix.sr"
$dsl = Join-Path $waveDir "$prefix.dsl"
$decoder = Join-Path $waveDir "$prefix`_parallel16_decoder.json"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

Push-Location $repo
try {
    & $iverilog.Source -g2012 -DSIM `
        -o $vvpOut `
        (Join-Path $repo "sim\gowin_ddr_16bit_sim.v") `
        (Join-Path $repo "src\rtl\gowin_rpll_20m_to_200m.v") `
        (Join-Path $repo "src\rtl\la_sample_to_channel_major.v") `
        (Join-Path $repo "src\rtl\la_board_sdp36.v") `
        (Join-Path $repo "src\rtl\la_board_raw_bank128.v") `
        (Join-Path $repo "src\rtl\la_board_sdp36_dc.v") `
        (Join-Path $repo "src\rtl\la_board_raw_bank128_dc.v") `
        (Join-Path $repo "src\rtl\la_async_fifo_small.v") `
        (Join-Path $repo "src\rtl\la_sync_fifo_small.v") `
        (Join-Path $repo "src\rtl\la_sync_fifo18.v") `
        (Join-Path $repo "src\rtl\la_raw_rle_mix_encoder16.v") `
        (Join-Path $repo "src\rtl\la_capture_board_test_lq144.v") `
        (Join-Path $repo "sim\tb_la_capture_board_test_lq144.v")
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_la_capture_board_test_lq144.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    Copy-Item -Force (Join-Path $outDir "tb_la_capture_board_test_lq144.vcd") (Join-Path $waveDir "$prefix.vcd")
    Copy-Item -Force (Join-Path $outDir "board_test_parallel8.csv") (Join-Path $waveDir "$prefix`_parallel8.csv")
    Copy-Item -Force (Join-Path $outDir "board_test_parallel16.csv") (Join-Path $waveDir "$prefix`_parallel16.csv")

    python (Join-Path $repo "scripts\verify_board_test_stream.py") (Join-Path $waveDir "$prefix`_parallel8.csv")
    if ($LASTEXITCODE -ne 0) { throw "board stream verification failed with exit code $LASTEXITCODE" }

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
