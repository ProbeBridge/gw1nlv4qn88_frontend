$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$project = Join-Path $ipDir "fpga_sm128_to_cm128_tile8_pr_lv4.gprj"
$logDir = Join-Path $ipDir "reports\gowin_sm128_to_cm128_tile8_pr_lv4"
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

Push-Location $repo
try {
    @"
open_project $($project.Replace('\', '/'))
set_device -name GW1N-4 GW1N-LV4LQ144C6/I5
set_option -top_module sm128_to_cm128_tile8_pr_top
set_option -output_base_name fpga_sm128_to_cm128_tile8_pr_lv4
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
