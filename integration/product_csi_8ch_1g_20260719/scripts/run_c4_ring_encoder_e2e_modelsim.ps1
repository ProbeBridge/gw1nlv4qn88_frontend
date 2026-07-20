param(
    [string]$ModelSimBin = ""
)

$ErrorActionPreference = "Stop"
$productRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if (-not $ModelSimBin) {
    $vsimCommand = Get-Command vsim.exe -ErrorAction Stop
    $ModelSimBin = Split-Path -Parent $vsimCommand.Source
}

$vlib = Join-Path $ModelSimBin "vlib.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
foreach ($tool in @($vlib, $vlog, $vsim)) {
    if (-not (Test-Path $tool)) {
        throw "ModelSim tool not found: $tool"
    }
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$outDir = Join-Path $productRoot "reports\modelsim_c4_ring_encoder_e2e\$stamp"
New-Item -ItemType Directory -Force $outDir | Out-Null

$ringRtl = Join-Path $productRoot "rtl\pb_cm_ring_stats_4ch_8slot_20260720.v"
$encoderRtl = Join-Path $productRoot "rtl\pb_stats_replay_encoder_c4_minibundle_pipe_20260720.v"
$tb = Join-Path $productRoot "sim\tb_pb_c4_ring_encoder_e2e_20260720.v"
$log = Join-Path $outDir "vsim.log"

Push-Location $outDir
try {
    & $vlib work | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "vlib failed with exit code $LASTEXITCODE"
    }

    $compileOutput = & $vlog -quiet -sv +define+SIM `
        $ringRtl $encoderRtl $tb 2>&1
    if ($LASTEXITCODE -ne 0) {
        $compileOutput | Write-Host
        throw "vlog failed with exit code $LASTEXITCODE"
    }

    $simOutput = & $vsim -c -quiet tb_pb_c4_ring_encoder_e2e_20260720 `
        -do "run -all; quit -f" 2>&1
    $simExit = $LASTEXITCODE
    $simOutput | Tee-Object -FilePath $log
    $simText = $simOutput -join "`n"

    if ($simExit -ne 0 -or
        $simText -match "(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]") {
        throw "C4 ring/encoder E2E simulation failed; see $log"
    }
    if ($simText -notmatch
        "PASS tb_pb_c4_ring_encoder_e2e_20260720") {
        throw "C4 ring/encoder E2E PASS marker missing; see $log"
    }
} finally {
    Pop-Location
}

Write-Host "PASS C4 ring/encoder E2E"
Write-Host "Log: $log"
