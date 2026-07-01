param(
    [ValidateSet(0, 1)]
    [int]$ForceRaw = 1
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$modelsimCandidates = @(
    "C:\intelFPGA\20.1\modelsim_ase\win32aloem",
    "D:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$modelsim = $modelsimCandidates | Where-Object {
    (Test-Path (Join-Path $_ "vlib.exe")) -and
    (Test-Path (Join-Path $_ "vlog.exe")) -and
    (Test-Path (Join-Path $_ "vsim.exe"))
} | Select-Object -First 1

if (-not $modelsim) {
    $vsimCmd = Get-Command vsim.exe -ErrorAction SilentlyContinue
    if ($vsimCmd) {
        $modelsim = Split-Path -Parent $vsimCmd.Source
    } else {
        throw "ModelSim executables not found"
    }
}

$vlib = Join-Path $modelsim "vlib.exe"
$vlog = Join-Path $modelsim "vlog.exe"
$vsim = Join-Path $modelsim "vsim.exe"

$outDir = Join-Path $repo "reports\sim\1g4b_selftest_lq144"
$msimDir = Join-Path $outDir "modelsim"
$waveDir = Join-Path $repo "wave\la_capture_1g4b_selftest_lq144"
$prefix = "la_capture_1g4b_selftest_lq144"
$sr = Join-Path $waveDir "$prefix.sr"
$dsl = Join-Path $waveDir "$prefix.dsl"
$decoder = Join-Path $waveDir "$prefix`_parallel16_decoder.json"
$expectedPacket = if ($ForceRaw -eq 1) { "raw" } else { "mix" }

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $msimDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

Push-Location $repo
try {
    if (Test-Path (Join-Path $msimDir "work")) {
        Remove-Item -Recurse -Force (Join-Path $msimDir "work")
    }

    & $vlib (Join-Path $msimDir "work") | Tee-Object -FilePath (Join-Path $msimDir "vlib.log")
    if ($LASTEXITCODE -ne 0) { throw "vlib failed with exit code $LASTEXITCODE" }

    $sources = @(
        "src\rtl\gowin_rpll_50m_to_500m.v",
        "src\rtl\gowin_clkdiv4_local.v",
        "src\rtl\la_sample_to_channel_major.v",
        "src\rtl\la_iir_glitch_filter16.v",
        "src\rtl\la_board_sdp36.v",
        "src\rtl\la_board_raw_bank128.v",
        "src\rtl\la_board_sdp36_dc.v",
        "src\rtl\la_board_raw_bank128_dc.v",
        "src\rtl\la_async_fifo_small.v",
        "src\rtl\la_sync_fifo_small.v",
        "src\rtl\la_sync_fifo18.v",
        "src\rtl\la_raw_rle_mix_encoder16.v",
        "src\rtl\la_capture_1g4b_selftest_lq144.v",
        "sim\tb_la_capture_1g4b_selftest_lq144.v"
    )

    & $vlog -work (Join-Path $msimDir "work") "+define+SIM" "+define+TB_FORCE_RAW=$ForceRaw" @sources 2>&1 |
        Tee-Object -FilePath (Join-Path $msimDir "vlog.log")
    if ($LASTEXITCODE -ne 0) { throw "vlog failed with exit code $LASTEXITCODE" }

    $do = "run -all; quit -f"
    & $vsim -c -lib (Join-Path $msimDir "work") tb_la_capture_1g4b_selftest_lq144 -do $do 2>&1 |
        Tee-Object -FilePath (Join-Path $msimDir "vsim.log")
    if ($LASTEXITCODE -ne 0) { throw "vsim failed with exit code $LASTEXITCODE" }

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
