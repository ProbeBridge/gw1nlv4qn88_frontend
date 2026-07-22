param(
    [int] $LicenseRetryCount = 3,
    [int] $LicenseRetryDelaySeconds = 10,
    [ValidateSet(0, 1)]
    [int] $PlaceOption = 1,
    [ValidateSet(0, 1)]
    [int] $ClockRouteOrder = 0,
    [ValidateSet(0, 1)]
    [int] $ReplicateResources = 0,
    [ValidateSet(0, 1, 2)]
    [int] $RouteOption = 2
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$root = (Resolve-Path $PSScriptRoot).Path
$project = Join-Path $root "fpga_p4_dsi_raw_fmax_crc16_session_reset_125_lq144.gprj"
$reportDir = Join-Path $root "reports\gowin_crc16_session_reset_125_lq144"
$tcl = Join-Path $reportDir "run.tcl"
$log = Join-Path $reportDir "gw_sh.log"
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"

if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Gowin shell not found: $gowin"
}
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

@"
open_project $($project.Replace('\', '/'))
set_device -name GW1N-4B GW1N-LV4LQ144C6/I5
set_option -top_module pb_p4_dsi_raw_fmax_lq144_top_20260721
set_option -output_base_name fpga_p4_dsi_raw_fmax_crc16_session_reset_125_lq144
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order $ClockRouteOrder
set_option -replicate_resources $ReplicateResources
set_option -place_option $PlaceOption
set_option -route_option $RouteOption
set_option -gen_text_timing_rpt 1
run all
exit
"@ | Set-Content -LiteralPath $tcl -Encoding ascii

$attempt = 0
while ($true) {
    $attempt++
    Push-Location $root
    try {
        $oldPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & $gowin $tcl 2>&1 | Tee-Object -FilePath $log
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldPreference
    } finally {
        Pop-Location
    }
    if ($exitCode -eq 0) { break }
    $logText = Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue
    $licenseFailure = $logText -match
        "License verification failed|Server not responding|FlexNet|lmgrd"
    if ($licenseFailure -and ($attempt -le $LicenseRetryCount)) {
        Start-Sleep -Seconds $LicenseRetryDelaySeconds
        continue
    }
    throw "Gowin implementation failed with exit code $exitCode; see $log"
}

$fs = Join-Path $root "impl\pnr\fpga_p4_dsi_raw_fmax_crc16_session_reset_125_lq144.fs"
if (-not (Test-Path -LiteralPath $fs -PathType Leaf)) {
    throw "implementation completed without expected bitstream: $fs"
}
Write-Host "Built $fs"
