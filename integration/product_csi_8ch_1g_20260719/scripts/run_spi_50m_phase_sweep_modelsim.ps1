param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$repoDir = Split-Path -Parent (Split-Path -Parent $projectDir)
$runStamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$outDir = Join-Path $repoDir ".tmp/product_csi_spi50_phase_$runStamp"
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

$bridge = Join-Path $projectDir `
    "../product_stage_a_osr8_only_20260711/rtl/pb_spi_reg_bridge_20260711.v"
$testbench = Join-Path $projectDir `
    "sim/tb_pb_spi_bridge_50m_phase_sweep_20260720.v"
$test = "tb_pb_spi_bridge_50m_phase_sweep_20260720"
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
    & $vmap work work | Out-Null
    $compile = & $vlog -quiet -sv $bridge $testbench 2>&1
    $compile | Set-Content -LiteralPath "vlog.log"
    if ($LASTEXITCODE -ne 0) {
        throw "vlog failed; see $outDir/vlog.log"
    }

    $output = & $vsim -c -quiet $test -do $doFile 2>&1
    $output | Set-Content -LiteralPath "vsim.log"
    $text = $output -join "`n"
    $results = $text -split "`n" | Where-Object {
        $_ -match "SPI_PHASE_RESULT|PASS $test"
    }
    $results | Write-Host
    if ($LASTEXITCODE -ne 0 -or
        $text -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]' -or
        $text -notmatch "PASS $test") {
        throw "simulation failed; see $outDir/vsim.log"
    }
    Write-Host "Logs: $outDir"
} finally {
    Pop-Location
}
