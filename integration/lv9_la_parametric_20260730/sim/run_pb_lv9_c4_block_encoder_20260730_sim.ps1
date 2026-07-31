param(
    [string]$ModelSimBin = ""
)

$ErrorActionPreference = "Stop"
$simRoot = (Resolve-Path $PSScriptRoot).Path
$projectRoot = (Resolve-Path (Join-Path $simRoot "..")).Path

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
$outDir = Join-Path $simRoot "out\lv9_c4_encoder\$stamp"
New-Item -ItemType Directory -Force $outDir | Out-Null

$queueRtl = Join-Path $projectRoot `
    "rtl\pb_lv9_payload_entry_fifo_20260731.v"
$rtl = Join-Path $projectRoot `
    "rtl\pb_lv9_c4_block_encoder_fast_20260731.v"
$tb = Join-Path $simRoot "tb_pb_lv9_c4_block_encoder_20260730.v"
$log = Join-Path $outDir "vsim.log"

Push-Location $outDir
try {
    & $vlib work | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "vlib failed with exit code $LASTEXITCODE"
    }

    $compileOutput = & $vlog -quiet -sv +define+SIM `
        $queueRtl $rtl $tb 2>&1
    if ($LASTEXITCODE -ne 0) {
        $compileOutput | Write-Host
        throw "vlog failed with exit code $LASTEXITCODE"
    }

    $simOutput = & $vsim -c -quiet `
        tb_pb_lv9_c4_block_encoder_20260730 `
        -do "run -all; quit -f" 2>&1
    $simExit = $LASTEXITCODE
    $simOutput | Tee-Object -FilePath $log
    $simText = $simOutput -join "`n"

    if ($simExit -ne 0 -or
        $simText -match "(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]") {
        throw "LV9 C4 encoder simulation failed; see $log"
    }
    if ($simText -notmatch
        "PASS tb_pb_lv9_c4_block_encoder_20260730") {
        throw "LV9 C4 encoder PASS marker missing; see $log"
    }
} finally {
    Pop-Location
}

Write-Host "PASS LV9 C4 block encoder"
Write-Host "Log: $log"
