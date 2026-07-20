param(
    [switch]$StrictBudget,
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
$outDir = Join-Path $productRoot "reports\modelsim_c4_encoder_budget\$stamp"
New-Item -ItemType Directory -Force $outDir | Out-Null

$rtl = Join-Path $productRoot "rtl\pb_stats_replay_encoder_c4_minibundle_pipe_20260720.v"
$tb = Join-Path $productRoot "sim\tb_pb_c4_encoder_budget_20260720.v"
$log = Join-Path $outDir "vsim.log"

Push-Location $outDir
try {
    & $vlib work | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "vlib failed with exit code $LASTEXITCODE"
    }

    $compileOutput = & $vlog -quiet -sv +define+SIM $rtl $tb 2>&1
    if ($LASTEXITCODE -ne 0) {
        $compileOutput | Write-Host
        throw "vlog failed with exit code $LASTEXITCODE"
    }

    $vsimArgs = @("-c", "-quiet", "tb_pb_c4_encoder_budget_20260720")
    if ($StrictBudget) {
        $vsimArgs += "+STRICT_BUDGET"
    }
    $vsimArgs += @("-do", "run -all; quit -f")
    $simOutput = & $vsim @vsimArgs 2>&1
    $simExit = $LASTEXITCODE
    $simOutput | Tee-Object -FilePath $log
    $simText = $simOutput -join "`n"

    if ($simExit -ne 0 -or
        $simText -match "(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]") {
        throw "C4 encoder budget simulation failed; see $log"
    }
    if ($simText -notmatch "PASS tb_pb_c4_encoder_budget_20260720") {
        throw "C4 encoder budget PASS marker missing; see $log"
    }
} finally {
    Pop-Location
}

Write-Host "PASS C4 encoder budget"
Write-Host "Log: $log"
