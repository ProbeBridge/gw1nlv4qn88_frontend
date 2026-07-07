param(
    [ValidateSet("r800", "fast", "slow")]
    [string]$Profile = "r800",
    [double]$OscMHz = 50.0,
    [double]$FclkRootMHz = 500.0,
    [double]$ReadMHz = 125.0,
    [double]$R800FclkMHz = 400.0,
    [double]$R800PclkMHz = 100.0,
    [double]$SlowFclkMHz = 125.0,
    [double]$SlowPclkMHz = 31.25,
    [double]$FmaxMargin = 1.30,
    [int]$RouteMaxfan = 9,
    [int]$PlaceOption = 0,
    [int]$RouteOption = 0,
    [int]$MaxLicenseRetries = 12
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gowin) {
    $cmd = Get-Command gw_sh.exe -ErrorAction SilentlyContinue
    if ($cmd) { $gowin = $cmd.Source } else { throw "gw_sh.exe not found" }
}

$targetName = "gowin_hb_prediv8_global_profile_pr_lv4"
$workDir = Join-Path $ipDir ("reports\{0}\{1}" -f $targetName, $Profile)
$project = Join-Path $workDir "probe.gprj"
$sdc = Join-Path $workDir "probe.sdc"
$cst = Join-Path $workDir "probe.cst"
$runTcl = Join-Path $workDir "run.tcl"
$log = Join-Path $workDir "gw_sh.log"

New-Item -ItemType Directory -Force -Path $workDir | Out-Null

function To-GowinPath([string]$Path) { return $Path.Replace("\", "/") }
function Test-LicenseFailure([string]$Text) {
    return ($Text -match "License verification failed") -or
           ($Text -match "Server not responding") -or
           ($Text -match "license.*failed") -or
           ($Text -match "Checkout.*failed")
}

$oscPeriodText = "{0:0.000}" -f (1000.0 / $OscMHz)
$fclkRootPeriodText = "{0:0.000}" -f (1000.0 / $FclkRootMHz)
$readPeriodText = "{0:0.000}" -f (1000.0 / $ReadMHz)
$r800FclkPeriodText = "{0:0.000}" -f (1000.0 / $R800FclkMHz)
$r800PclkRequiredMHz = $R800PclkMHz * $FmaxMargin
$r800PclkPeriodText = "{0:0.000}" -f (1000.0 / $r800PclkRequiredMHz)
$slowFclkPeriodText = "{0:0.000}" -f (1000.0 / $SlowFclkMHz)
$slowPclkPeriodText = "{0:0.000}" -f (1000.0 / $SlowPclkMHz)
$globalFreq = $ReadMHz

if ($Profile -eq "r800") {
    $topModule = "hb_prediv8_global_r800_pr_top"
    $globalFreq = $r800PclkRequiredMHz
    $sdcText = @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_root -period $r800FclkPeriodText [get_nets {fclk_root}]
create_clock -name pclk_global -period $r800PclkPeriodText [get_nets {pclk_global}]
"@
} elseif ($Profile -eq "fast") {
    $topModule = "hb_prediv8_global_fast_pr_top"
    $sdcText = @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_root -period $fclkRootPeriodText [get_nets {fclk_root}]
create_clock -name pclk_global -period $readPeriodText [get_nets {pclk_global}]
"@
} else {
    $topModule = "hb_prediv8_global_slow_pr_top"
    $sdcText = @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_root -period $fclkRootPeriodText [get_nets {fclk_root}]
create_clock -name rd_clk_fast -period $readPeriodText [get_nets {rd_clk_fast}]
create_clock -name cap_fclk -period $slowFclkPeriodText [get_nets {cap_fclk}]
create_clock -name cap_pclk -period $slowPclkPeriodText [get_nets {cap_pclk}]
set_clock_groups -asynchronous -group [get_clocks {rd_clk_fast}] -group [get_clocks {cap_pclk}]
"@
}

Push-Location $repo
try {
    $sdcText | Set-Content -Path $sdc -Encoding ascii

    @"
// GW1N-LV4LQ144 single-global-profile prediv8 probe.
// CH0~15 share one capture FCLK/PCLK profile. RTL exposes only P-side
// TLVDS/LVDS25 inputs; paired N pins are consumed implicitly by the buffer.

IO_LOC "osc_50m" 98;
IO_LOC "reset_n" 121;

IO_LOC "la_din_p[0]" 27;
IO_LOC "la_din_p[1]" 29;
IO_LOC "la_din_p[2]" 80;
IO_LOC "la_din_p[3]" 82;
IO_LOC "la_din_p[4]" 58;
IO_LOC "la_din_p[5]" 62;
IO_LOC "la_din_p[6]" 64;
IO_LOC "la_din_p[7]" 66;
IO_LOC "la_din_p[8]" 70;
IO_LOC "la_din_p[9]" 75;
IO_LOC "la_din_p[10]" 78;
IO_LOC "la_din_p[11]" 38;
IO_LOC "la_din_p[12]" 42;
IO_LOC "la_din_p[13]" 48;
IO_LOC "la_din_p[14]" 50;
IO_LOC "la_din_p[15]" 52;

IO_LOC "status[0]" 142;
IO_LOC "status[1]" 141;
IO_LOC "status[2]" 140;
IO_LOC "status[3]" 139;
IO_LOC "status[4]" 138;
IO_LOC "status[5]" 137;
IO_LOC "status[6]" 136;
IO_LOC "status[7]" 135;

IO_PORT "osc_50m" IO_TYPE=LVCMOS33 PULL_MODE=NONE;
IO_PORT "reset_n" IO_TYPE=LVCMOS18 PULL_MODE=UP;

IO_PORT "la_din_p[0]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[1]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[2]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[3]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[4]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[5]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[6]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[7]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[8]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[9]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[10]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[11]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[12]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[13]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[14]" IO_TYPE=LVDS25;
IO_PORT "la_din_p[15]" IO_TYPE=LVDS25;
IO_PORT "status[0]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[1]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[2]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[3]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[4]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[5]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[6]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[7]" IO_TYPE=LVCMOS18 PULL_MODE=NONE DRIVE=8;
"@ | Set-Content -Path $cst -Encoding ascii

    $files = @(
        (Join-Path $repo "src\rtl\gowin_rpll_50m_to_400m.v"),
        (Join-Path $repo "src\rtl\gowin_rpll_50m_to_500m.v"),
        (Join-Path $repo "src\rtl\gowin_clkdiv4_local.v"),
        (Join-Path $repo "src\gowin_ddr_input1bit\gowin_ddr.v"),
        (Join-Path $repo "src\rtl\la_board_sdp36_dc.v"),
        (Join-Path $repo "src\rtl\la_async_fifo_small.v"),
        (Join-Path $ipDir "rtl\hb_group4_prediv8_majority_filter.v"),
        (Join-Path $ipDir "rtl\hb_prediv8_4x4_cdc_ring_probe.v"),
        (Join-Path $ipDir "rtl\hb_prediv8_global_profile_probe.v")
    )
    $fileEntries = ($files | ForEach-Object {
        "        <File path=""$(To-GowinPath $_)"" type=""file.verilog"" enable=""1""/>"
    }) -join "`n"

    @"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gowin-fpga-project>
<Project>
    <Template>FPGA</Template>
    <Version>5</Version>
    <Device name="GW1N-4B" pn="GW1N-LV4LQ144C6/I5">gw1n4b-011</Device>
    <FileList>
$fileEntries
        <File path="$(To-GowinPath $sdc)" type="file.sdc" enable="1"/>
        <File path="$(To-GowinPath $cst)" type="file.cst" enable="1"/>
    </FileList>
</Project>
"@ | Set-Content -Path $project -Encoding ascii

@"
open_project $(To-GowinPath $project)
set_device -name GW1N-4B GW1N-LV4LQ144C6/I5
set_option -top_module $topModule
set_option -global_freq $globalFreq
set_option -timing_driven 1
set_option -clock_route_order 1
set_option -replicate_resources 1
set_option -place_option $PlaceOption
set_option -route_option $RouteOption
set_option -route_maxfan $RouteMaxfan
set_option -gen_text_timing_rpt 1
run all
exit
"@ | Set-Content -Path $runTcl -Encoding ascii

    $attempt = 0
    while ($true) {
        $attempt++
        "Attempt $attempt" | Tee-Object -FilePath $log
        $oldErrorAction = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $output = & $gowin $runTcl 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldErrorAction
        $output | Tee-Object -FilePath $log -Append
        $text = ($output | Out-String)

        if (($exitCode -eq 0) -or
            (($text -match "Timing analysis completed") -and
             ($text -match "Bitstream generation completed"))) { break }
        if (Test-LicenseFailure $text) {
            if ($attempt -ge $MaxLicenseRetries) {
                throw "Gowin license/server failure repeated $attempt times"
            }
            Start-Sleep -Seconds 8
            continue
        }
        throw "Gowin single-global-profile prediv8 LV4 failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}
