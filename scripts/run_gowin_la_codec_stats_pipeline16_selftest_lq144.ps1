$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$project = Join-Path $repo "fpga_la_codec_stats_pipeline16_selftest_lq144.gprj"
$logDir = Join-Path $repo "reports\gowin_la_codec_stats_pipeline16_selftest_lq144"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"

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
set_device -name GW1N-4B GW1N-LV4LQ144C6/I5
set_option -top_module la_codec_stats_pipeline16_selftest_lq144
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
