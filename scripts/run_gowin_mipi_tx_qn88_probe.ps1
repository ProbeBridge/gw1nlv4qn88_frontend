$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$genDir = Join-Path $repo "reports\gowin_mipi_tx_qn88_generate_probe"
$pnrDir = Join-Path $repo "reports\gowin_mipi_tx_qn88_pnr_probe"
$project = Join-Path $repo "fpga_mipi_tx_qn88_probe.gprj"

New-Item -ItemType Directory -Force -Path $genDir | Out-Null
New-Item -ItemType Directory -Force -Path $pnrDir | Out-Null

$repoUnix = $repo.Replace('\', '/')
$genTcl = Join-Path $genDir "generate_mipi_tx_qn88.tcl"
$genLog = Join-Path $genDir "generate_mipi_tx_qn88.log"
$pnrTcl = Join-Path $pnrDir "run.tcl"
$pnrLog = Join-Path $pnrDir "gw_sh.log"

Push-Location $repo
try {
    @"
create_project -name mipi_tx_qn88_generate_probe -dir $repoUnix/reports/gowin_mipi_tx_qn88_generate_probe -pn GW1N-LV4QN88C6/I5 -device_version NA -force
create_ipc -name mipi_dsi_csi2_tx -module_name CSI2_TX_QN88 -language Verilog -file_name csi2_tx_qn88 -dir $repoUnix/reports/gowin_mipi_tx_qn88_generate_probe/src -force
report_property [get_ips CSI2_TX_QN88]
create_ipc -name mipi_tx_advance -module_name MIPI_TX_QN88 -language Verilog -file_name mipi_tx_qn88 -dir $repoUnix/reports/gowin_mipi_tx_qn88_generate_probe/src -force
set_property {CONFIG.MIPI_D-PHY_Mode} {8:1} [get_ips MIPI_TX_QN88]
set_property {CONFIG.D-PHY_CLK} {true} [get_ips MIPI_TX_QN88]
set_property {CONFIG.D-PHY_Lane0} {true} [get_ips MIPI_TX_QN88]
set_property {CONFIG.D-PHY_Lane1} {true} [get_ips MIPI_TX_QN88]
set_property {CONFIG.D-PHY_Lane2} {false} [get_ips MIPI_TX_QN88]
set_property {CONFIG.D-PHY_Lane3} {false} [get_ips MIPI_TX_QN88]
set_property {CONFIG.CLK_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
set_property {CONFIG.Lane0_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
set_property {CONFIG.Lane1_IO_TYPE} {MIPI IO} [get_ips MIPI_TX_QN88]
set_property {CONFIG.LP_mode_on_clock_lane} {true} [get_ips MIPI_TX_QN88]
set_property {CONFIG.LP_mode_on_data_lane_0} {true} [get_ips MIPI_TX_QN88]
set_property {CONFIG.LP_mode_on_data_lane_1} {true} [get_ips MIPI_TX_QN88]
report_property [get_ips MIPI_TX_QN88]
generate_target [get_ips MIPI_TX_QN88]
exit
"@ | Set-Content -Path $genTcl -Encoding ascii

    & $gowin $genTcl 2>&1 | Tee-Object -FilePath $genLog
    if ($LASTEXITCODE -ne 0) {
        throw "MIPI TX IP generation probe failed with exit code $LASTEXITCODE"
    }

    @"
open_project $($project.Replace('\', '/'))
set_option -top_module mipi_tx_qn88_probe_top
run all
exit
"@ | Set-Content -Path $pnrTcl -Encoding ascii

    & $gowin $pnrTcl 2>&1 | Tee-Object -FilePath $pnrLog
    if ($LASTEXITCODE -ne 0) {
        throw "MIPI TX PnR probe failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}
