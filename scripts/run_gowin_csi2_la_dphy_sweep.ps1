param(
    [ValidateSet("elvds", "tlvds")]
    [string]$Variant = "elvds",

    [double]$ByteClkMHz = 100.0
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$safeFreq = ("{0:0.###}" -f $ByteClkMHz).Replace(".", "p")
$workDir = Join-Path $repo ("reports\gowin_csi2_la_dphy_sweep\{0}_{1}mhz" -f $Variant, $safeFreq)
$project = Join-Path $workDir "probe.gprj"
$sdc = Join-Path $workDir "probe.sdc"
$cst = Join-Path $workDir "probe.cst"
$tcl = Join-Path $workDir "run.tcl"
$log = Join-Path $workDir "gw_sh.log"

New-Item -ItemType Directory -Force -Path $workDir | Out-Null

if ($Variant -eq "elvds") {
    $top = "csi2_la_dphy_probe_top"
    $mipiFile = Join-Path $repo "src\mipi_tx_advance_2\mipi_tx_advance.v"
    $topFile = Join-Path $repo "src\rtl\csi2_la_dphy_probe_top.v"
} else {
    $top = "csi2_la_dphy_probe_tlvds_top"
    $mipiFile = Join-Path $repo "src\mipi_tx_advance_tlvds\mipi_tx_advance_tlvds.v"
    $topFile = Join-Path $repo "src\rtl\csi2_la_dphy_probe_tlvds_top.v"
}

$packetizerFile = Join-Path $repo "src\rtl\csi2_la_packetizer.v"
$bytePeriodNs = 1000.0 / $ByteClkMHz
$bitPeriodNs = $bytePeriodNs / 8.0
$bytePeriodText = "{0:0.000}" -f $bytePeriodNs
$bitPeriodText = "{0:0.000}" -f $bitPeriodNs

function To-GowinPath([string]$Path) {
    return $Path.Replace("\", "/")
}

@"
create_clock -name byteclk -period $bytePeriodText [get_ports {byteclk}]
create_clock -name clk_bit -period $bitPeriodText [get_ports {clk_bit}]
create_clock -name clk_bit_90 -period $bitPeriodText [get_ports {clk_bit_90}]
"@ | Set-Content -Path $sdc -Encoding ascii

if ($Variant -eq "tlvds") {
    @"
IO_LOC "HS_CLK_P" 17;
IO_LOC "HS_CLK_N" 18;
IO_LOC "HS_DATA0_P" 19;
IO_LOC "HS_DATA0_N" 20;
IO_LOC "HS_DATA1_P" 25;
IO_LOC "HS_DATA1_N" 26;

IO_LOC "reset_n" 57;
IO_LOC "byteclk" 11;
IO_LOC "clk_bit" 52;
IO_LOC "clk_bit_90" 35;
IO_LOC "frame_active" 13;
IO_LOC "probe" 14;
IO_LOC "LP_CLK[0]" 50;
IO_LOC "LP_CLK[1]" 51;
IO_LOC "LP_DATA0[0]" 48;
IO_LOC "LP_DATA0[1]" 53;
IO_LOC "LP_DATA1[0]" 15;
IO_LOC "LP_DATA1[1]" 16;

IO_PORT "reset_n" IO_TYPE=LVCMOS18 PULL_MODE=UP;
IO_PORT "byteclk" IO_TYPE=LVCMOS18 PULL_MODE=UP;
IO_PORT "clk_bit" IO_TYPE=LVCMOS18 PULL_MODE=UP;
IO_PORT "clk_bit_90" IO_TYPE=LVCMOS33 PULL_MODE=UP;
IO_PORT "frame_active" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "probe" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_CLK[0]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_CLK[1]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_DATA0[0]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_DATA0[1]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_DATA1[0]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
IO_PORT "LP_DATA1[1]" IO_TYPE=LVCMOS18 PULL_MODE=UP DRIVE=8;
"@ | Set-Content -Path $cst -Encoding ascii
} else {
    if (Test-Path $cst) {
        Remove-Item -LiteralPath $cst -Force
    }
}

$cstEntry = ""
if (Test-Path $cst) {
    $cstEntry = "        <File path=""$(To-GowinPath $cst)"" type=""file.cst"" enable=""1""/>"
}

@"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gowin-fpga-project>
<Project>
    <Template>FPGA</Template>
    <Version>5</Version>
    <Device name="GW1N-4" pn="GW1N-LV4QN88C6/I5">gw1n4-004</Device>
    <FileList>
        <File path="$(To-GowinPath $mipiFile)" type="file.verilog" enable="1"/>
        <File path="$(To-GowinPath $packetizerFile)" type="file.verilog" enable="1"/>
        <File path="$(To-GowinPath $topFile)" type="file.verilog" enable="1"/>
        <File path="$(To-GowinPath $sdc)" type="file.sdc" enable="1"/>
$cstEntry
    </FileList>
</Project>
"@ | Set-Content -Path $project -Encoding ascii

Push-Location $repo
try {
    @"
open_project $(To-GowinPath $project)
set_option -top_module $top
set_option -global_freq $ByteClkMHz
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
