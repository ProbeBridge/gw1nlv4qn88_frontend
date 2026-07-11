$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$outDir = Join-Path $root "reports\sim_stage_a_lane4"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$iverilogCandidates = @(
    "C:\iverilog\bin\iverilog.exe",
    "D:\iverilog\bin\iverilog.exe"
)
$iverilog = $iverilogCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iverilog) {
    $cmd = Get-Command iverilog.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $iverilog = $cmd.Source
    } else {
        throw "iverilog.exe not found"
    }
}

$vvpCandidates = @(
    "C:\iverilog\bin\vvp.exe",
    "D:\iverilog\bin\vvp.exe"
)
$vvp = $vvpCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $vvp) {
    $cmd = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $vvp = $cmd.Source
    } else {
        throw "vvp.exe not found"
    }
}

$filterSimv = Join-Path $outDir "tb_pb_osr8_filter_20260711.vvp"
& $iverilog -g2012 -o $filterSimv `
    (Join-Path $root "rtl\pb_osr8_filter_20260711.v") `
    (Join-Path $root "sim\tb_pb_osr8_filter_20260711.v")
if ($LASTEXITCODE -ne 0) { throw "iverilog failed for tb_pb_osr8_filter_20260711" }
& $vvp $filterSimv
if ($LASTEXITCODE -ne 0) { throw "vvp failed for tb_pb_osr8_filter_20260711" }

$laneSimv = Join-Path $outDir "tb_pb_osr8_lane4_20260711.vvp"
& $iverilog -g2012 -o $laneSimv `
    (Join-Path $root "rtl\pb_osr8_filter_20260711.v") `
    (Join-Path $root "rtl\pb_osr8_lane4_20260711.v") `
    (Join-Path $root "sim\tb_pb_osr8_lane4_20260711.v")
if ($LASTEXITCODE -ne 0) { throw "iverilog failed for tb_pb_osr8_lane4_20260711" }
& $vvp $laneSimv
if ($LASTEXITCODE -ne 0) { throw "vvp failed for tb_pb_osr8_lane4_20260711" }

$topSimv = Join-Path $outDir "tb_pb_stage_a_lane4_lq144_top_20260711.vvp"
& $iverilog -g2012 -DSIM -o $topSimv `
    (Join-Path $root "rtl\pb_spi_reg_bridge_20260711.v") `
    (Join-Path $root "rtl\pb_capture_reg_bank_20260711.v") `
    (Join-Path $root "rtl\pb_rpll_sdiv4_dyn_20260711.v") `
    (Join-Path $root "rtl\pb_sample_clock_ctrl_20260711.v") `
    (Join-Path $root "rtl\pb_osr8_filter_20260711.v") `
    (Join-Path $root "rtl\pb_osr8_lane4_20260711.v") `
    (Join-Path $root "rtl\pb_stage_a_lane4_lq144_top_20260711.v") `
    (Join-Path $root "sim\tb_pb_stage_a_lane4_lq144_top_20260711.v")
if ($LASTEXITCODE -ne 0) { throw "iverilog failed for tb_pb_stage_a_lane4_lq144_top_20260711" }
& $vvp $topSimv
if ($LASTEXITCODE -ne 0) { throw "vvp failed for tb_pb_stage_a_lane4_lq144_top_20260711" }
