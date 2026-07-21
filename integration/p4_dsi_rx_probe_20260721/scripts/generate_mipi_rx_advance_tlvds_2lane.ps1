$ErrorActionPreference = "Stop"

$projectDir = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$outputRoot = Join-Path $projectDir "rtl"
$outputDir = Join-Path $outputRoot "mipi_rx_advance_tlvds_2lane"
$workDir = Join-Path $projectDir ".tmp\mipi_rx_generate"
$tclPath = Join-Path $workDir "generate.tcl"
$logPath = Join-Path $workDir "generate.log"

if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Required Gowin shell not found: $gowin"
}

New-Item -ItemType Directory -Force -Path $outputRoot, $workDir | Out-Null
$projectUnix = $projectDir.Replace('\', '/')
$outputUnix = $outputRoot.Replace('\', '/')
$workUnix = $workDir.Replace('\', '/')

@"
create_project -name p4_dsi_rx_ip_generate -dir $workUnix -pn GW1N-LV4LQ144C6/I5 -device_version NA -force
create_ipc -name mipi_rx_advance -module_name MIPI_RX_Advance_TLVDS_2Lane_Top -language Verilog -file_name mipi_rx_advance_tlvds_2lane -dir $outputUnix -force
set_property {CONFIG.MIPI_D-PHY_Mode} {1:8} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.D-PHY_Lane0} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.D-PHY_Lane1} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.D-PHY_Lane2} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.D-PHY_Lane3} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.CLK_IO_ELVDS} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.CLK_IO_TLVDS} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.CLK_IO_MIPI_IO} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Lane0_IO_TYPE} {TLVDS} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Lane1_IO_TYPE} {TLVDS} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.LP_Mode_on_Clock_Lane} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.LP_Mode_on_Data_Lane0} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.LP_Mode_on_Data_Lane1} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Turns_on_Lane0_Byte_Alignment} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Turns_on_Lane1_Byte_Alignment} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Turns_on_Lane_Alignment} {true} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Lane0_IO_Delay_Scan_Enable} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Lane1_IO_Delay_Scan_Enable} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
set_property {CONFIG.Simulation} {false} [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
report_property [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
generate_target [get_ips MIPI_RX_Advance_TLVDS_2Lane_Top]
exit
"@ | Set-Content -LiteralPath $tclPath -Encoding ascii

Push-Location $projectDir
try {
    & $gowin $tclPath 2>&1 | Tee-Object -FilePath $logPath
    if ($LASTEXITCODE -ne 0) {
        throw "MIPI RX IP generation failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$top = Join-Path $outputDir "mipi_rx_advance_tlvds_2lane.v"
if (-not (Test-Path -LiteralPath $top -PathType Leaf)) {
    throw "Generated MIPI RX top not found: $top"
}

Write-Host "Generated $top"
