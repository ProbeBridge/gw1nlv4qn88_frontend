$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$project = Join-Path $ipDir "fpga_bridge_swd_protocol_pr.gprj"
$logDir = Join-Path $ipDir "reports\gowin_bridge_swd_protocol_pr_lv4"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"
$part = "GW1N-LV4LQ144C6/I5"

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
set_device -name GW1N-4 $part
set_option -top_module fpga_bridge_swd_protocol_pr_top
set_option -output_base_name fpga_bridge_swd_protocol_pr_lv4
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
