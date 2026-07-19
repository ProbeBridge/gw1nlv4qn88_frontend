$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$simDir = Join-Path $scriptDir "sim"
$modelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
if (-not (Test-Path -LiteralPath (Join-Path $modelSimBin "vlog.exe"))) {
    throw "ModelSim vlog.exe not found at $modelSimBin"
}
$env:PATH = "$modelSimBin;$env:PATH"
New-Item -ItemType Directory -Force -Path $simDir | Out-Null

Push-Location $simDir
try {
    if (Test-Path -LiteralPath "work") {
        & vdel.exe -all -lib work | Out-Host
    }
    & vlib.exe work | Out-Host
    & vlog.exe -work work `
        (Join-Path $scriptDir "pb_csi2_custom_packet_dphy_2lane.v") `
        (Join-Path $scriptDir "tb_pb_csi2_custom_packet_dphy_2lane.v") | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "vlog failed with exit code $LASTEXITCODE"
    }

    & vsim.exe -c -lib work tb_pb_csi2_custom_packet_dphy_2lane `
        -do "run -all; quit -f" | Tee-Object -FilePath "simulation.log"
    if ($LASTEXITCODE -ne 0) {
        throw "vsim failed with exit code $LASTEXITCODE"
    }
    $result = Get-Content -LiteralPath "simulation.log" -Raw
    if ($result -notmatch "PASS: custom 2-lane CSI-2 full geometry") {
        throw "Simulation did not emit the expected PASS marker"
    }
    if ($result -match "\b(?:Error|Fatal):") {
        throw "Simulation log contains an error or fatal message"
    }
} finally {
    Pop-Location
}
