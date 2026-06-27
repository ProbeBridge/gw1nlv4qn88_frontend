param(
    [ValidateSet("16bit", "1bitx16")]
    [string] $Variant = "16bit"
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$project = Join-Path $repo "fpga_la_frontend_$Variant.gprj"
$logDir = Join-Path $repo "reports\gowin_$Variant"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"
$top = if ($Variant -eq "16bit") { "la_frontend_16bit_impl_top" } else { "la_frontend_1bitx16_impl_top" }

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

Push-Location $repo
try {
    @"
open_project $($project.Replace('\', '/'))
set_option -top_module $top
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
