$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$project = Join-Path $repo "fpga_la_frontend_lv2_skeleton.gprj"
$logDir = Join-Path $repo "reports\gowin_lv2_skeleton"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

Push-Location $repo
try {
    @"
open_project $($project.Replace('\', '/'))
set_option -top_module la_lv2_resource_skeleton_top
set_option -use_jtag_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -use_i2c_as_gpio 1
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
