param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem",
    [string] $RunId = ""
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = (Resolve-Path (Join-Path $scriptDir "..")).Path
$reportRoot = Join-Path $projectRoot "reports\modelsim_frame_fifo_csi"

if (-not $RunId) {
    $RunId = "run_{0}_{1}" -f (Get-Date -Format "yyyyMMdd_HHmmssfff"), $PID
}
$outDir = Join-Path $reportRoot $RunId
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
foreach ($tool in @($vlib, $vmap, $vlog, $vsim)) {
    if (-not (Test-Path -LiteralPath $tool)) {
        throw "Missing ModelSim executable: $tool"
    }
}

$sources = @(
    "rtl\pb_frame_async_fifo_4096x32_20260719.v",
    "rtl\pb_frame_fifo_to_csi16_20260719.v",
    "sim\tb_pb_frame_async_fifo_4096x32_20260719.v",
    "sim\tb_pb_frame_fifo_to_csi16_20260719.v"
) | ForEach-Object { (Join-Path $projectRoot $_).Replace("\", "/") }

$doFile = Join-Path $outDir "run.do"
@"
onbreak {quit -f}
onerror {quit -f}
run -all
quit -f
"@ | Set-Content -LiteralPath $doFile -Encoding ascii

Push-Location $outDir
try {
    & $vlib work | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "vlib failed" }
    & $vmap work work | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "vmap failed" }

    $compile = & $vlog -quiet -sv @sources 2>&1
    $compile | Set-Content -LiteralPath (Join-Path $outDir "vlog.log")
    if ($LASTEXITCODE -ne 0) { throw "vlog failed; see $outDir\vlog.log" }

    $tests = @(
        "tb_pb_frame_async_fifo_4096x32_20260719",
        "tb_pb_frame_fifo_to_csi16_20260719"
    )
    foreach ($test in $tests) {
        $log = Join-Path $outDir ("vsim_{0}.log" -f $test)
        $output = & $vsim -c -quiet $test -do $doFile 2>&1
        $exitCode = $LASTEXITCODE
        $output | Set-Content -LiteralPath $log
        $text = $output -join "`n"
        if ($exitCode -ne 0 -or
            $text -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]' -or
            $text -notmatch ("PASS {0}" -f $test)) {
            throw "$test failed; see $log"
        }
        Write-Host "PASS $test"
    }

    $outDir | Set-Content -LiteralPath (Join-Path $reportRoot "latest_run.txt") -Encoding ascii
    Write-Host "Logs: $outDir"
} finally {
    Pop-Location
}
