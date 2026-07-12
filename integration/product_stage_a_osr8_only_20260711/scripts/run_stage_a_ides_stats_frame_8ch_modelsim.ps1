param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem",
    [string] $RunId = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..")).Path
$reportRoot = Join-Path $projectRoot "reports\modelsim_ides_stats_frame_8ch_top"

function Find-ModelSimBin {
    param([string] $ExplicitBin)

    if ($ExplicitBin -and
        (Test-Path (Join-Path $ExplicitBin "vlib.exe")) -and
        (Test-Path (Join-Path $ExplicitBin "vlog.exe")) -and
        (Test-Path (Join-Path $ExplicitBin "vsim.exe"))) {
        return (Resolve-Path -LiteralPath $ExplicitBin).Path
    }

    $vsimCmd = Get-Command vsim.exe -ErrorAction SilentlyContinue
    if ($vsimCmd) {
        $candidate = Split-Path -Parent $vsimCmd.Source
        if ((Test-Path (Join-Path $candidate "vlib.exe")) -and
            (Test-Path (Join-Path $candidate "vlog.exe"))) {
            return $candidate
        }
    }

    $patterns = @(
        "C:\intelFPGA\*\modelsim_ase\win32aloem",
        "D:\intelFPGA\*\modelsim_ase\win32aloem",
        "C:\intelFPGA_lite\*\modelsim_ase\win32aloem",
        "D:\intelFPGA_lite\*\modelsim_ase\win32aloem",
        "C:\questasim*\win64",
        "D:\questasim*\win64"
    )
    foreach ($pattern in $patterns) {
        foreach ($dir in Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue) {
            if ((Test-Path (Join-Path $dir.FullName "vlib.exe")) -and
                (Test-Path (Join-Path $dir.FullName "vlog.exe")) -and
                (Test-Path (Join-Path $dir.FullName "vsim.exe"))) {
                return $dir.FullName
            }
        }
    }

    throw "ModelSim/Questa not found. Pass -ModelSimBin <...\win32aloem or ...\win64>."
}

$modelSimDir = Find-ModelSimBin -ExplicitBin $ModelSimBin
$vlib = Join-Path $modelSimDir "vlib.exe"
$vmap = Join-Path $modelSimDir "vmap.exe"
$vlog = Join-Path $modelSimDir "vlog.exe"
$vsim = Join-Path $modelSimDir "vsim.exe"

if (-not $RunId) {
    $RunId = "run_{0}_{1}" -f (Get-Date -Format "yyyyMMdd_HHmmssfff"), $PID
}
if ($RunId -notmatch '^[A-Za-z0-9_.-]+$') {
    throw "RunId may contain only letters, digits, dot, underscore, and hyphen."
}

$outDir = Join-Path $reportRoot $RunId
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$relativeSources = @(
    "rtl\pb_spi_reg_bridge_20260711.v",
    "rtl\pb_capture_reg_bank_product_20260712.v",
    "rtl\pb_rpll_sdiv4_dyn_20260711.v",
    "rtl\pb_clkdiv4_20260711.v",
    "rtl\pb_sample_clock_ctrl_80_20260712.v",
    "rtl\pb_fast_clock_75_20260712.v",
    "rtl\pb_tlvds_ides8_8ch_20260712.v",
    "rtl\pb_synthetic_counter16_cm_20260712.v",
    "rtl\pb_sample_trigger_8ch_20260712.v",
    "rtl\pb_cm_ring_stats_16ch_shared_20260712.v",
    "rtl\pb_stats_replay_encoder_20260712.v",
    "rtl\pb_stats_replay_encoder_word_pipeline_20260712.v",
    "rtl\pb_frame_async_fifo_20260711.v",
    "rtl\pb_frame_sync_fifo_20260712.v",
    "rtl\pb_frame_burst_reader_20260712.v",
    "rtl\pb_frame_reg_overlay_product_20260712.v",
    "rtl\pb_stage_a_ides_stats_frame_8ch_top_20260712.v",
    "sim\tb_pb_sample_clock_ctrl_80_20260712.v",
    "sim\tb_pb_spi_reg_bridge_fastclk_20260712.v",
    "sim\tb_pb_sample_trigger_8ch_20260712.v",
    "sim\tb_pb_cm_ring_stats_16ch_shared_20260712.v",
    "sim\tb_pb_stats_replay_encoder_word_pipeline_20260712.v",
    "sim\tb_pb_stats_boundary_20260712.v",
    "sim\tb_pb_stage_a_ides_stats_frame_8ch_top_20260712.v"
)
$sources = $relativeSources | ForEach-Object {
    $source = Join-Path $projectRoot $_
    if (-not (Test-Path -LiteralPath $source)) {
        throw "Missing simulation source: $source"
    }
    $source.Replace("\", "/")
}

$doFile = Join-Path $outDir "run.do"
$vlibLog = Join-Path $outDir "vlib.log"
$vmapLog = Join-Path $outDir "vmap.log"
$vlogLog = Join-Path $outDir "vlog.log"
$clockLog = Join-Path $outDir "vsim_sample_clock_ctrl.log"
$spiLog = Join-Path $outDir "vsim_spi_fastclk.log"
$triggerLog = Join-Path $outDir "vsim_trigger.log"
$ringLog = Join-Path $outDir "vsim_shared_ring.log"
$encoderLog = Join-Path $outDir "vsim_word_pipeline_encoder.log"
$boundaryLog = Join-Path $outDir "vsim_boundary.log"
$vsimLog = Join-Path $outDir "vsim.log"

@"
onbreak {quit -f}
onerror {quit -f}
run -all
quit -f
"@ | Set-Content -LiteralPath $doFile -Encoding ascii

Push-Location $outDir
try {
    $vlibOutput = & $vlib work 2>&1
    $vlibExit = $LASTEXITCODE
    $vlibOutput | Tee-Object -FilePath $vlibLog
    if ($vlibExit -ne 0) { throw "vlib failed with exit code $vlibExit" }

    $vmapOutput = & $vmap work work 2>&1
    $vmapExit = $LASTEXITCODE
    $vmapOutput | Tee-Object -FilePath $vmapLog
    if ($vmapExit -ne 0) { throw "vmap failed with exit code $vmapExit" }

    $vlogOutput = & $vlog -quiet -sv +define+SIM @sources 2>&1
    $vlogExit = $LASTEXITCODE
    $vlogOutput | Tee-Object -FilePath $vlogLog
    if ($vlogExit -ne 0) { throw "vlog failed with exit code $vlogExit" }

    $clockOutput = & $vsim -c -quiet `
        tb_pb_sample_clock_ctrl_80_20260712 -do $doFile 2>&1
    $clockExit = $LASTEXITCODE
    $clockOutput | Tee-Object -FilePath $clockLog
    $clockText = $clockOutput -join "`n"
    if ($clockExit -ne 0) {
        throw "sample-clock controller vsim failed with exit code $clockExit; see $clockLog"
    }
    if ($clockText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Sample-clock controller ModelSim reported a fatal/error/failure; see $clockLog"
    }
    if ($clockText -notmatch 'PASS tb_pb_sample_clock_ctrl_80_20260712') {
        throw "Sample-clock controller ModelSim ended without the required PASS marker; see $clockLog"
    }

    $spiOutput = & $vsim -c -quiet `
        tb_pb_spi_reg_bridge_fastclk_20260712 -do $doFile 2>&1
    $spiExit = $LASTEXITCODE
    $spiOutput | Tee-Object -FilePath $spiLog
    $spiText = $spiOutput -join "`n"
    if ($spiExit -ne 0) {
        throw "fast-clock SPI vsim failed with exit code $spiExit; see $spiLog"
    }
    if ($spiText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Fast-clock SPI ModelSim reported a fatal/error/failure; see $spiLog"
    }
    if ($spiText -notmatch 'PASS tb_pb_spi_reg_bridge_fastclk_20260712') {
        throw "Fast-clock SPI ModelSim ended without the required PASS marker; see $spiLog"
    }

    $triggerOutput = & $vsim -c -quiet `
        tb_pb_sample_trigger_8ch_20260712 -do $doFile 2>&1
    $triggerExit = $LASTEXITCODE
    $triggerOutput | Tee-Object -FilePath $triggerLog
    $triggerText = $triggerOutput -join "`n"
    if ($triggerExit -ne 0) {
        throw "trigger vsim failed with exit code $triggerExit; see $triggerLog"
    }
    if ($triggerText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Trigger ModelSim reported a fatal/error/failure; see $triggerLog"
    }
    if ($triggerText -notmatch 'PASS tb_pb_sample_trigger_8ch_20260712') {
        throw "Trigger ModelSim ended without the required PASS marker; see $triggerLog"
    }

    $ringOutput = & $vsim -c -quiet `
        tb_pb_cm_ring_stats_16ch_shared_20260712 -do $doFile 2>&1
    $ringExit = $LASTEXITCODE
    $ringOutput | Tee-Object -FilePath $ringLog
    $ringText = $ringOutput -join "`n"
    if ($ringExit -ne 0) {
        throw "shared-ring vsim failed with exit code $ringExit; see $ringLog"
    }
    if ($ringText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Shared-ring ModelSim reported a fatal/error/failure; see $ringLog"
    }
    if ($ringText -notmatch 'PASS tb_pb_cm_ring_stats_16ch_shared_20260712') {
        throw "Shared-ring ModelSim ended without the required PASS marker; see $ringLog"
    }

    $encoderOutput = & $vsim -c -quiet `
        tb_pb_stats_replay_encoder_word_pipeline_20260712 -do $doFile 2>&1
    $encoderExit = $LASTEXITCODE
    $encoderOutput | Tee-Object -FilePath $encoderLog
    $encoderText = $encoderOutput -join "`n"
    if ($encoderExit -ne 0) {
        throw "word-pipeline encoder vsim failed with exit code $encoderExit; see $encoderLog"
    }
    if ($encoderText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Word-pipeline encoder ModelSim reported a fatal/error/failure; see $encoderLog"
    }
    if ($encoderText -notmatch 'PASS tb_pb_stats_replay_encoder_word_pipeline_20260712') {
        throw "Word-pipeline encoder ModelSim ended without the required PASS marker; see $encoderLog"
    }

    $boundaryOutput = & $vsim -c -quiet tb_pb_stats_boundary_20260712 `
        -do $doFile 2>&1
    $boundaryExit = $LASTEXITCODE
    $boundaryOutput | Tee-Object -FilePath $boundaryLog
    $boundaryText = $boundaryOutput -join "`n"
    if ($boundaryExit -ne 0) {
        throw "boundary vsim failed with exit code $boundaryExit; see $boundaryLog"
    }
    if ($boundaryText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "Boundary ModelSim reported a fatal/error/failure; see $boundaryLog"
    }
    if ($boundaryText -notmatch 'PASS tb_pb_stats_boundary_20260712') {
        throw "Boundary ModelSim ended without the required PASS marker; see $boundaryLog"
    }

    $vsimOutput = & $vsim -c -quiet `
        tb_pb_stage_a_ides_stats_frame_8ch_top_20260712 -do $doFile 2>&1
    $vsimExit = $LASTEXITCODE
    $vsimOutput | Tee-Object -FilePath $vsimLog
    $vsimText = $vsimOutput -join "`n"

    if ($vsimExit -ne 0) {
        throw "vsim failed with exit code $vsimExit; see $vsimLog"
    }
    if ($vsimText -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]') {
        throw "ModelSim reported a fatal/error/failure; see $vsimLog"
    }
    if ($vsimText -notmatch 'PASS tb_pb_stage_a_ides_stats_frame_8ch_top_20260712') {
        throw "ModelSim ended without the required PASS marker; see $vsimLog"
    }

    $latestFile = Join-Path $reportRoot "latest_run.txt"
    $outDir | Set-Content -LiteralPath $latestFile -Encoding ascii
    Write-Host "PASS ModelSim sample-clock, fast-clock SPI, shared-ring, encoder, boundary, and full-top validation"
    Write-Host "ModelSim: $modelSimDir"
    Write-Host "Sample clock: $clockLog"
    Write-Host "Fast-clock SPI: $spiLog"
    Write-Host "Trigger: $triggerLog"
    Write-Host "Shared ring: $ringLog"
    Write-Host "Encoder: $encoderLog"
    Write-Host "Boundary: $boundaryLog"
    Write-Host "Full top: $vsimLog"
} finally {
    Pop-Location
}
