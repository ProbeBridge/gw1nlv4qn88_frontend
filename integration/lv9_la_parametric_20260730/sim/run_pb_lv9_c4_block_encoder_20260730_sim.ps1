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

    $runs = @(
        @{ Name = "legacy"; DirectStats = 0 },
        @{ Name = "direct"; DirectStats = 1 }
    )
    $tracePaths = @{}
    foreach ($run in $runs) {
        $log = Join-Path $outDir "vsim_$($run.Name).log"
        $trace = Join-Path $outDir "frames_$($run.Name).txt"
        $traceArgument = "+TRACE_FILE=" + $trace.Replace("\", "/")
        $vsimArgs = @(
            "-c",
            "-quiet",
            "-gDIRECT_RUN_STATS=$($run.DirectStats)",
            "tb_pb_lv9_c4_block_encoder_20260730",
            $traceArgument,
            "-do",
            "run -all; quit -f"
        )
        $simOutput = & $vsim @vsimArgs 2>&1
        $simExit = $LASTEXITCODE
        $simOutput | Tee-Object -FilePath $log
        $simText = $simOutput -join "`n"

        if ($simExit -ne 0 -or
            $simText -match "(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]") {
            throw "LV9 C4 encoder $($run.Name) simulation failed; see $log"
        }
        $passPattern =
            "PASS tb_pb_lv9_c4_block_encoder_20260730 direct_stats=$($run.DirectStats)"
        if ($simText -notmatch [regex]::Escape($passPattern)) {
            throw "LV9 C4 encoder $($run.Name) PASS marker missing; see $log"
        }
        if (-not (Test-Path $trace)) {
            throw "LV9 C4 encoder $($run.Name) frame trace missing: $trace"
        }
        $tracePaths[$run.Name] = $trace
    }

    $legacyHash = (Get-FileHash -Algorithm SHA256 `
        $tracePaths["legacy"]).Hash
    $directHash = (Get-FileHash -Algorithm SHA256 `
        $tracePaths["direct"]).Hash
    $legacyWordCount = (Get-Content $tracePaths["legacy"]).Count
    $directWordCount = (Get-Content $tracePaths["direct"]).Count
    if ($legacyWordCount -ne $directWordCount -or
        $legacyHash -ne $directHash) {
        throw "Legacy/direct frame traces differ: legacy words=$legacyWordCount hash=$legacyHash direct words=$directWordCount hash=$directHash"
    }
} finally {
    Pop-Location
}

Write-Host "PASS LV9 C4 block encoder legacy + direct stats"
Write-Host "Frame words compared: $legacyWordCount"
Write-Host "Frame trace SHA256: $legacyHash"
Write-Host "Logs: $outDir"
