param(
    [string] $ModelSimBin = ""
)

$ErrorActionPreference = "Stop"
$productRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $productRoot)
if (-not $ModelSimBin) {
    $knownBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
    if (Test-Path -LiteralPath (Join-Path $knownBin "vsim.exe")) {
        $ModelSimBin = $knownBin
    } else {
        $vsimCommand = Get-Command vsim.exe -ErrorAction Stop
        $ModelSimBin = Split-Path -Parent $vsimCommand.Source
    }
}
$vlib = Join-Path $ModelSimBin "vlib.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
foreach ($tool in @($vlib, $vlog, $vsim)) {
    if (-not (Test-Path -LiteralPath $tool)) {
        throw "Missing ModelSim executable: $tool"
    }
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$outDir = Join-Path $repoRoot ".tmp\sample_clock_ext_qualified_$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$sources = @(
    (Join-Path $repoRoot "integration\product_stage_a_osr8_only_20260711\rtl\pb_clkdiv4_20260711.v"),
    (Join-Path $productRoot "rtl\pb_sample_clock_fixed_80_ext_qualified_20260720.v"),
    (Join-Path $productRoot "sim\tb_pb_sample_clock_fixed_80_ext_qualified_20260720.v")
)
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
    if ($LASTEXITCODE -ne 0) {
        throw "vlib failed with exit code $LASTEXITCODE"
    }
    $compileOutput = & $vlog -quiet -sv +define+SIM @sources 2>&1
    $compileOutput | Set-Content -LiteralPath "vlog.log"
    if ($LASTEXITCODE -ne 0) {
        $compileOutput | Write-Host
        throw "vlog failed; see $outDir/vlog.log"
    }
    $simOutput = & $vsim -c -quiet `
        tb_pb_sample_clock_fixed_80_ext_qualified_20260720 `
        -do $doFile 2>&1
    $simExit = $LASTEXITCODE
    $simOutput | Set-Content -LiteralPath "vsim.log"
    $simText = $simOutput -join "`n"
    if ($simExit -ne 0 -or
        $simText -match "(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]" -or
        $simText -notmatch "PASS tb_pb_sample_clock_fixed_80_ext_qualified_20260720") {
        $simOutput | Write-Host
        throw "External-qualified sample clock failed; see $outDir/vsim.log"
    }
    $simOutput | Where-Object {
        $_ -match "PASS tb_pb_sample_clock_fixed_80_ext_qualified_20260720"
    } | Write-Host
    Write-Host "Log: $outDir\vsim.log"
} finally {
    Pop-Location
}
