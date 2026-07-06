param(
    [ValidateSet("lv4", "lv9")]
    [string] $Device = "lv4"
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$project = Join-Path $ipDir "fpga_spi_fifo_bridge_pr.gprj"

$deviceInfo = @{
    "lv4" = @{
        Name = "GW1N-4"
        Part = "GW1N-LV4LQ144C6/I5"
    }
    "lv9" = @{
        Name = "GW1N-9"
        Part = "GW1N-LV9LQ144C6/I5"
    }
}

$devName = $deviceInfo[$Device].Name
$part = $deviceInfo[$Device].Part
$outBase = "fpga_spi_fifo_bridge_pr_$Device"
$logDir = Join-Path $ipDir "reports\gowin_spi_fifo_bridge_pr_$Device"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"

$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gowin) {
    $cmd = Get-Command gw_sh.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $gowin = $cmd.Source
    } else {
        throw "gw_sh.exe not found"
    }
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

& powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir "generate_gowin_fifo_hs_ip.ps1") -Part $part

Push-Location $ipDir
try {
    @"
open_project $($project.Replace('\', '/'))
set_device -name $devName $part
set_option -top_module fpga_spi_fifo_bridge_pr_top
set_option -output_base_name $outBase
run all
exit
"@ | Set-Content -Path $tcl -Encoding ascii

    & $gowin $tcl 2>&1 | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) {
        throw "gw_sh failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}
