param(
    [ValidateRange(0, 127)][int] $Data0Delay = 0,
    [ValidateRange(0, 127)][int] $Data1Delay = 0,
    [switch] $DelayScan,
    [string] $OutputRoot = "",
    [string] $WorkDir = ""
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$variantDir = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$defaultOutputRoot = Join-Path $variantDir "rtl"
$defaultWorkDir = Join-Path $variantDir ".tmp\mipi_rx_generate"
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = $defaultOutputRoot
}
if ([string]::IsNullOrWhiteSpace($WorkDir)) {
    $WorkDir = $defaultWorkDir
}
$outputRoot = [System.IO.Path]::GetFullPath($OutputRoot)
$outputDir = Join-Path $outputRoot "mipi_rx_advance_mipiio_2lane_1to16"
$workDir = [System.IO.Path]::GetFullPath($WorkDir)
$tclPath = Join-Path $workDir "generate.tcl"
$logPath = Join-Path $workDir "generate.log"

if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Required Gowin shell not found: $gowin"
}

New-Item -ItemType Directory -Force -Path $outputRoot, $workDir | Out-Null
$outputUnix = $outputRoot.Replace('\', '/')
$workUnix = $workDir.Replace('\', '/')
$delayScanValue = if ($DelayScan) { "true" } else { "false" }

@"
create_project -name p4_dsi_rx_mipiio_1to16_ip_generate -dir $workUnix -pn GW1N-LV9LQ144C6/I5 -device_version NA -force
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
create_ipc -name mipi_rx_advance -module_name MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top -language Verilog -file_name mipi_rx_advance_mipiio_2lane_1to16 -dir $outputUnix -force
set_property -dict {CONFIG.MIPI_D-PHY_Mode {1:16} CONFIG.D-PHY_Lane0 true CONFIG.D-PHY_Lane1 true CONFIG.D-PHY_Lane2 false CONFIG.D-PHY_Lane3 false CONFIG.CLK_IO_ELVDS false CONFIG.CLK_IO_TLVDS false CONFIG.CLK_IO_MIPI_IO true CONFIG.Lane0_IO_TYPE {MIPI IO} CONFIG.Lane1_IO_TYPE {MIPI IO} CONFIG.HS_Data0_IO_Delay_Value $Data0Delay CONFIG.HS_Data1_IO_Delay_Value $Data1Delay CONFIG.Lane0_IO_Delay_Scan_Enable $delayScanValue CONFIG.Lane1_IO_Delay_Scan_Enable $delayScanValue CONFIG.Turns_on_Lane0_Byte_Alignment true CONFIG.Turns_on_Lane1_Byte_Alignment true CONFIG.Turns_on_Lane_Alignment true CONFIG.Simulation false} [get_ips MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top]
report_property [get_ips MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top]
generate_target [get_ips MIPI_RX_Advance_MIPIIO_2Lane_1to16_Top]
exit
"@ | Set-Content -LiteralPath $tclPath -Encoding ascii

Push-Location $variantDir
try {
    $oldPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & $gowin $tclPath 2>&1
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $oldPreference
    $output | Tee-Object -FilePath $logPath
    if ($exitCode -ne 0) {
        throw "MIPI RX 1:16 IP generation failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}

$top = Join-Path $outputDir "mipi_rx_advance_mipiio_2lane_1to16.v"
if (-not (Test-Path -LiteralPath $top -PathType Leaf)) {
    throw "Generated MIPI RX 1:16 top not found: $top"
}

Write-Host "Generated $top (data0=$Data0Delay, data1=$Data1Delay, scan=$DelayScan)"
