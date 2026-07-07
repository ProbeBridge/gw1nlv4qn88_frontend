param(
    [ValidateSet("r800", "legacy500")]
    [string]$ClockProfile = "r800",
    [double]$OscMHz = 50.0,
    [double]$FclkFastMHz = 500.0,
    [double]$PclkFastMHz = 125.0,
    [double]$FclkSlowMHz = 125.0,
    [double]$PclkSlowMHz = 31.25,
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

if ($ClockProfile -eq "r800") {
    $FclkFastMHz = 400.0
    $PclkFastMHz = 100.0
    $FclkSlowMHz = 100.0
    $PclkSlowMHz = 25.0
    $topModule = "hb_prediv8_2rate_clkcascade_r800_pr_top"
} else {
    $topModule = "hb_prediv8_2rate_clkcascade_pr_top"
}

$targetName = "gowin_hb_prediv8_2rate_clkcascade_pr_lv4"
$workDir = Join-Path $ipDir ("reports\{0}\{1}_margin{2:0.##}" -f $targetName, $ClockProfile, $FmaxMargin)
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
$fclkFastPeriodText = "{0:0.000}" -f (1000.0 / $FclkFastMHz)
$fclkSlowPeriodText = "{0:0.000}" -f (1000.0 / $FclkSlowMHz)
$pclkFastRequiredMHz = $PclkFastMHz * $FmaxMargin
$pclkSlowRequiredMHz = $PclkSlowMHz * $FmaxMargin
$pclkFastPeriodText = "{0:0.000}" -f (1000.0 / $pclkFastRequiredMHz)
$pclkSlowPeriodText = "{0:0.000}" -f (1000.0 / $pclkSlowRequiredMHz)
$globalFreq = [Math]::Max($pclkFastRequiredMHz, $pclkSlowRequiredMHz)

Push-Location $repo
try {
    @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_fast -period $fclkFastPeriodText [get_nets {fclk_fast}]
create_clock -name pclk_fast -period $pclkFastPeriodText [get_nets {pclk_fast}]
create_clock -name fclk_slow -period $fclkSlowPeriodText [get_nets {fclk_slow}]
create_clock -name pclk_slow -period $pclkSlowPeriodText [get_nets {pclk_slow}]
set_clock_groups -asynchronous -group [get_clocks {pclk_fast}] -group [get_clocks {pclk_slow}]
"@ | Set-Content -Path $sdc -Encoding ascii

    @"
// GW1N-LV4LQ144 two-rate CLKDIV cascade prediv8 probe.
// CH0~15 use TLVDS-style P/N pairs. RTL exposes only the P-side signal;
// the paired N pin is consumed implicitly by the LVDS25 input buffer.
// Bank0 debug/reset uses 1.8V; other banks use 3.3V-compatible LVDS25 IO.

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
        (Join-Path $ipDir "rtl\hb_prediv8_2rate_clkcascade_probe.v")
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
        throw "Gowin two-rate CLKDIV cascade prediv8 LV4 failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}
