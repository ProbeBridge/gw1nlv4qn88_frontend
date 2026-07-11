param(
    [string] $ModelSimBin = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$outDir = Join-Path $root "reports\sim_stage_a_frame_lean_modelsim"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Find-ModelSimBin {
    param([string] $ExplicitBin)

    if ($ExplicitBin) {
        $resolved = Resolve-Path -LiteralPath $ExplicitBin -ErrorAction Stop
        return $resolved.Path
    }

    $vsimCmd = Get-Command vsim.exe -ErrorAction SilentlyContinue
    if ($vsimCmd) {
        return Split-Path -Parent $vsimCmd.Source
    }

    $patterns = @(
        "C:\questasim64_*\win64",
        "C:\questasim_*\win64",
        "C:\modeltech64_*\win64",
        "C:\modeltech_*\win64",
        "D:\questasim64_*\win64",
        "D:\questasim_*\win64",
        "D:\modeltech64_*\win64",
        "D:\modeltech_*\win64",
        "C:\intelFPGA_lite\*\modelsim_ase\win32aloem",
        "D:\intelFPGA_lite\*\modelsim_ase\win32aloem",
        "C:\intelFPGA\*\modelsim_ase\win32aloem",
        "D:\intelFPGA\*\modelsim_ase\win32aloem"
    )

    foreach ($pattern in $patterns) {
        foreach ($dir in Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue) {
            $vsim = Join-Path $dir.FullName "vsim.exe"
            $vlog = Join-Path $dir.FullName "vlog.exe"
            $vlib = Join-Path $dir.FullName "vlib.exe"
            if ((Test-Path $vsim) -and (Test-Path $vlog) -and (Test-Path $vlib)) {
                return $dir.FullName
            }
        }
    }

    throw "ModelSim/Questa not found. Install it, add vsim.exe to PATH, or pass -ModelSimBin <...\win64 or ...\win32aloem>."
}

$modelSimDir = Find-ModelSimBin -ExplicitBin $ModelSimBin
$vlib = Join-Path $modelSimDir "vlib.exe"
$vmap = Join-Path $modelSimDir "vmap.exe"
$vlog = Join-Path $modelSimDir "vlog.exe"
$vsim = Join-Path $modelSimDir "vsim.exe"

$files = @(
    "rtl\pb_spi_reg_bridge_20260711.v",
    "rtl\pb_capture_reg_bank_16ch_20260711.v",
    "rtl\pb_rpll_sdiv4_dyn_20260711.v",
    "rtl\pb_sample_clock_ctrl_20260711.v",
    "rtl\pb_fast_clock_80_20260711.v",
    "rtl\pb_osr8_filter_20260711.v",
    "rtl\pb_osr8_lane4_20260711.v",
    "rtl\pb_block_descriptor_fifo_20260711.v",
    "rtl\pb_raw_ring_4ch_20260711.v",
    "rtl\pb_stage_a_4ch_group_20260711.v",
    "rtl\pb_frame_async_fifo_20260711.v",
    "rtl\pb_frame_reg_overlay_20260711.v",
    "rtl\pb_replay_encoder_pipe_20260711.v",
    "rtl\pb_stage_a_frame_lean_top_20260711.v",
    "sim\tb_pb_stage_a_frame_lean_top_20260711.v"
) | ForEach-Object { (Join-Path $root $_).Replace("\", "/") }

$doFile = Join-Path $outDir "run.do"
$vsimLog = Join-Path $outDir "vsim.log"
@"
onbreak {quit -f}
run -all
quit -f
"@ | Set-Content -Path $doFile -Encoding ascii

Push-Location $outDir
try {
    if (-not (Test-Path "work")) {
        & $vlib work
        if ($LASTEXITCODE -ne 0) { throw "vlib failed" }
    }
    & $vmap work work
    if ($LASTEXITCODE -ne 0) { throw "vmap failed" }

    & $vlog -quiet -sv +define+SIM @files
    if ($LASTEXITCODE -ne 0) { throw "vlog failed" }

    $vsimOutput = & $vsim -c -quiet tb_pb_stage_a_frame_lean_top_20260711 -do $doFile 2>&1
    $vsimExit = $LASTEXITCODE
    $vsimOutput | Tee-Object -FilePath $vsimLog
    if ($vsimExit -ne 0) { throw "vsim failed" }
    $vsimText = $vsimOutput -join "`n"
    if ($vsimText -match "\*\* Fatal|FAIL |Errors:\s*[1-9]") {
        throw "vsim reported simulation failure; see $vsimLog"
    }
    if ($LASTEXITCODE -ne 0) { throw "vsim failed" }
} finally {
    Pop-Location
}
