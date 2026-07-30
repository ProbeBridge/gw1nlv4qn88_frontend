param(
    [int] $LicenseRetryCount = 5,
    [int] $LicenseRetryDelaySeconds = 3
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$variantDir = Split-Path -Parent $PSScriptRoot
$project = Join-Path $variantDir `
    "fpga_p4_dsi_crc25_mipiio_1to16_lv9.gprj"
$reportDir = Join-Path $variantDir `
    "reports\gowin_crc25_mipiio_1to16_lv9"
$tcl = Join-Path $reportDir "run.tcl"
$log = Join-Path $reportDir "gw_sh.log"
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$outputBase = "fpga_p4_dsi_crc25_mipiio_1to16_lv9"

if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Gowin shell not found: $gowin"
}

$ipc = Join-Path $variantDir `
    "rtl\mipi_rx_advance_mipiio_2lane_1to16\mipi_rx_advance_mipiio_2lane_1to16.ipc"
if (-not (Test-Path -LiteralPath $ipc -PathType Leaf)) {
    throw "Generated MIPI IO RX 1:16 IP is missing; run the generator first"
}
$ipcText = Get-Content -LiteralPath $ipc -Raw
foreach ($required in @(
    "target_device=gw1n9c-017",
    "DPHY_MIPI_IO=true",
    "LANE0_IO_TYPE=MIPI IO",
    "LANE1_IO_TYPE=MIPI IO",
    "MODE=16"
)) {
    if (-not $ipcText.Contains($required)) {
        throw "Generated MIPI IO RX 1:16 IP failed audit: missing '$required'"
    }
}

New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

@"
open_project $($project.Replace('\', '/'))
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
set_option -top_module pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730
set_option -output_base_name $outputBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order 0
set_option -replicate_resources 0
set_option -place_option 2
set_option -route_option 1
set_option -route_maxfan 5
set_option -correct_hold_violation 0
set_option -gen_text_timing_rpt 1
run all
exit
"@ | Set-Content -LiteralPath $tcl -Encoding ascii

$attempt = 0
while ($true) {
    $attempt++
    Push-Location $variantDir
    try {
        $oldPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & $gowin $tcl 2>&1 | Tee-Object -FilePath $log
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldPreference
    } finally {
        Pop-Location
    }

    if ($exitCode -eq 0) {
        break
    }

    $logText = Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue
    $licenseFailure = $logText -match
        "License verification failed|Server not responding|FlexNet|lmgrd"
    if ($licenseFailure -and ($attempt -le $LicenseRetryCount)) {
        Start-Sleep -Seconds $LicenseRetryDelaySeconds
        continue
    }
    throw "Gowin implementation failed with exit code $exitCode; see $log"
}

$pnrDir = Join-Path $variantDir "impl\pnr"
$fs = Join-Path $pnrDir "$outputBase.fs"
$tr = Join-Path $pnrDir "$outputBase.tr"
$rpt = Join-Path $pnrDir "$outputBase.rpt.txt"
$pin = Join-Path $pnrDir "$outputBase.pin.html"
foreach ($artifact in @($fs, $tr, $rpt, $pin)) {
    if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
        throw "Implementation completed without expected artifact: $artifact"
    }
}

$timingText = Get-Content -LiteralPath $tr -Raw
$setup = [regex]::Match(
    $timingText,
    "<Numbers of Setup Violated Endpoints>:(\d+)"
)
$hold = [regex]::Match(
    $timingText,
    "<Numbers of Hold Violated Endpoints>:(\d+)"
)
if (-not ($setup.Success -and $hold.Success)) {
    throw "Timing report is missing setup/hold endpoint totals"
}

$pinText = Get-Content -LiteralPath $pin -Raw
foreach ($port in @(
    "dsi_mipi_clk_p", "dsi_mipi_clk_n",
    "dsi_mipi_d0_p", "dsi_mipi_d0_n",
    "dsi_mipi_d1_p", "dsi_mipi_d1_n"
)) {
    if (-not $pinText.Contains($port)) {
        throw "Pin report is missing MIPI port $port"
    }
}
if ([regex]::Matches($pinText, "MIPI").Count -lt 6) {
    throw "Pin report does not show all six D-PHY pads as MIPI IO"
}

$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $fs).Hash.ToLowerInvariant()
Write-Host "Built $fs"
Write-Host "SHA256 $hash"
Write-Host "Timing setup=$($setup.Groups[1].Value) hold=$($hold.Groups[1].Value)"
