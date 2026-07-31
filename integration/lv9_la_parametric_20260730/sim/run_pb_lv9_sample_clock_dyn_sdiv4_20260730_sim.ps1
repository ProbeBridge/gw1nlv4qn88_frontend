param()

$ErrorActionPreference = "Stop"

$simDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$integrationDir = Split-Path -Parent $simDir
$rtlFile = Join-Path $integrationDir "rtl\pb_lv9_sample_clock_dyn_sdiv4_20260730.v"
$tbFile = Join-Path $simDir "tb_pb_lv9_sample_clock_dyn_sdiv4_20260730.v"

$modelSimCandidates = @(@(
    $env:MODELSIM_BIN,
    "C:\intelFPGA\20.1\modelsim_ase\win32aloem",
    "C:\intelFPGA_lite\20.1\modelsim_ase\win32aloem"
) | Where-Object { $_ -and (Test-Path (Join-Path $_ "vsim.exe")) })

if ($modelSimCandidates.Count -eq 0) {
    throw "ModelSim was not found. Set MODELSIM_BIN to its executable directory."
}

$modelSimBin = $modelSimCandidates[0]
$runDir = Join-Path $env:TEMP (
    "pb_lv9_sample_clock_dyn_sdiv4_20260730_" +
    [Guid]::NewGuid().ToString("N")
)
New-Item -ItemType Directory -Path $runDir | Out-Null

Push-Location $runDir
try {
    & (Join-Path $modelSimBin "vlib.exe") work | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "vlib failed with exit code $LASTEXITCODE"
    }

    $compileOutput = & (Join-Path $modelSimBin "vlog.exe") `
        -sv "+define+SIM" $rtlFile $tbFile 2>&1
    $compileStatus = $LASTEXITCODE
    $compileOutput | Out-Host
    $compileOutput | Set-Content -Path (Join-Path $runDir "compile.log")
    if ($compileStatus -ne 0) {
        throw "vlog failed with exit code $compileStatus"
    }

    $simOutput = & (Join-Path $modelSimBin "vsim.exe") `
        -c tb_pb_lv9_sample_clock_dyn_sdiv4_20260730 `
        -do "run -all; quit -f" 2>&1
    $simStatus = $LASTEXITCODE
    $simOutput | Out-Host
    $simOutput | Set-Content -Path (Join-Path $runDir "simulation.log")
    $simText = $simOutput | Out-String

    if ($simStatus -ne 0) {
        throw "vsim failed with exit code $simStatus"
    }
    if ($simText -match "(?m)^FAIL") {
        throw "The testbench reported a failed check."
    }
    if ($simText -notmatch
        "PASS tb_pb_lv9_sample_clock_dyn_sdiv4_20260730") {
        throw "The testbench PASS marker was not found."
    }

    Write-Host "Simulation logs: $runDir"
} finally {
    Pop-Location
}
