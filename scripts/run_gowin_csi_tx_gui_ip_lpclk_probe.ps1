$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$project = Join-Path $repo "fpga_csi_tx_gui_ip_lpclk_probe.gprj"
$logDir = Join-Path $repo "reports\gowin_csi_tx_gui_ip_lpclk_probe"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

Push-Location $repo
try {
    @"
open_project $($project.Replace('\', '/'))
set_option -top_module csi_tx_gui_ip_lpclk_probe_top
set_option -global_freq 66.667
set_option -timing_driven 1
set_option -clock_route_order 1
set_option -replicate_resources 1
set_option -gen_text_timing_rpt 1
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
