param(
    [double]$OscMHz = 50.0,
    [double]$FclkMHz = 500.0,
    [double]$PclkMHz = 125.0,
    [double]$EncMHz = 125.0,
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
    if ($cmd) {
        $gowin = $cmd.Source
    } else {
        throw "gw_sh.exe not found"
    }
}

$safePclk = ("{0:0.###}" -f $PclkMHz).Replace(".", "p")
$targetName = "gowin_hb_prediv8_4x4_cdc_ring_pr_lv4"
$workDir = Join-Path $ipDir ("reports\{0}\pclk{1}mhz" -f $targetName, $safePclk)
$project = Join-Path $workDir "probe.gprj"
$sdc = Join-Path $workDir "probe.sdc"
$cst = Join-Path $workDir "probe.cst"
$runTcl = Join-Path $workDir "run.tcl"
$log = Join-Path $workDir "gw_sh.log"

New-Item -ItemType Directory -Force -Path $workDir | Out-Null

function To-GowinPath([string]$Path) {
    return $Path.Replace("\", "/")
}

function Test-LicenseFailure([string]$Text) {
    return ($Text -match "License verification failed") -or
           ($Text -match "Server not responding") -or
           ($Text -match "license.*failed") -or
           ($Text -match "Checkout.*failed")
}

$oscPeriodText = "{0:0.000}" -f (1000.0 / $OscMHz)
$fclkPeriodText = "{0:0.000}" -f (1000.0 / $FclkMHz)
$pclkPeriodText = "{0:0.000}" -f (1000.0 / $PclkMHz)
$encPeriodText = "{0:0.000}" -f (1000.0 / $EncMHz)
$laPorts = @(
    "la_din_p[0]", "la_ref_n[0]",
    "la_din_p[1]", "la_ref_n[1]",
    "la_din_p[2]", "la_ref_n[2]",
    "la_din_p[3]", "la_ref_n[3]",
    "la_din_p[4]", "la_ref_n[4]",
    "la_din_p[5]", "la_ref_n[5]",
    "la_din_p[6]", "la_ref_n[6]",
    "la_din_p[7]", "la_ref_n[7]",
    "la_din_p[8]", "la_ref_n[8]",
    "la_din_p[9]", "la_ref_n[9]",
    "la_din_p[10]", "la_ref_n[10]",
    "la_din_p[11]", "la_ref_n[11]",
    "la_din_p[12]", "la_ref_n[12]",
    "la_din_p[13]", "la_ref_n[13]",
    "la_din_p[14]", "la_ref_n[14]",
    "la_din_p[15]", "la_ref_n[15]"
)
$laIoLines = ($laPorts | ForEach-Object {
    "IO_PORT `"$_`" IO_TYPE=LVCMOS33 PULL_MODE=NONE;"
}) -join "`r`n"

Push-Location $repo
try {
    @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name ides_fclk -period $fclkPeriodText [get_nets {ides_fclk}]
create_clock -name enc_clk -period $encPeriodText [get_nets {enc_clk}]
create_clock -name ides_pclk0 -period $pclkPeriodText [get_nets {ides_pclk0}]
create_clock -name ides_pclk1 -period $pclkPeriodText [get_nets {ides_pclk1}]
create_clock -name ides_pclk2 -period $pclkPeriodText [get_nets {ides_pclk2}]
create_clock -name ides_pclk3 -period $pclkPeriodText [get_nets {ides_pclk3}]
set_clock_groups -asynchronous -group [get_clocks {enc_clk}] -group [get_clocks {ides_pclk0}] -group [get_clocks {ides_pclk1}] -group [get_clocks {ides_pclk2}] -group [get_clocks {ides_pclk3}]
"@ | Set-Content -Path $sdc -Encoding ascii

    @"
// GW1N-LV4LQ144 4x4ch CDC block-ring probe pinout.
// Bank rule: bank0 debug/reset uses 1.8V, LA/osc pins in other banks use
// LVCMOS33 as the TLVDS-compatible placeholder.

IO_LOC "osc_50m" 98;
IO_LOC "reset_n" 121;

IO_LOC "la_din_p[0]" 58;
IO_LOC "la_ref_n[0]" 59;
IO_LOC "la_din_p[1]" 62;
IO_LOC "la_ref_n[1]" 63;
IO_LOC "la_din_p[2]" 64;
IO_LOC "la_ref_n[2]" 65;
IO_LOC "la_din_p[3]" 66;
IO_LOC "la_ref_n[3]" 67;
IO_LOC "la_din_p[4]" 70;
IO_LOC "la_ref_n[4]" 71;
IO_LOC "la_din_p[5]" 75;
IO_LOC "la_ref_n[5]" 72;
IO_LOC "la_din_p[6]" 78;
IO_LOC "la_ref_n[6]" 76;
IO_LOC "la_din_p[7]" 38;
IO_LOC "la_ref_n[7]" 39;
IO_LOC "la_din_p[8]" 42;
IO_LOC "la_ref_n[8]" 43;
IO_LOC "la_din_p[9]" 25;
IO_LOC "la_ref_n[9]" 26;
IO_LOC "la_din_p[10]" 27;
IO_LOC "la_ref_n[10]" 28;
IO_LOC "la_din_p[11]" 29;
IO_LOC "la_ref_n[11]" 30;
IO_LOC "la_din_p[12]" 7;
IO_LOC "la_ref_n[12]" 8;
IO_LOC "la_din_p[13]" 9;
IO_LOC "la_ref_n[13]" 10;
IO_LOC "la_din_p[14]" 102;
IO_LOC "la_ref_n[14]" 101;
IO_LOC "la_din_p[15]" 100;
IO_LOC "la_ref_n[15]" 99;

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

$laIoLines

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
        (Join-Path $repo "src\rtl\gowin_rpll_50m_to_500m.v"),
        (Join-Path $repo "src\rtl\gowin_clkdiv4_local.v"),
        (Join-Path $repo "src\gowin_ddr_input1bit\gowin_ddr.v"),
        (Join-Path $repo "src\rtl\la_board_sdp36_dc.v"),
        (Join-Path $repo "src\rtl\la_async_fifo_small.v"),
        (Join-Path $ipDir "rtl\hb_group4_prediv8_majority_filter.v"),
        (Join-Path $ipDir "rtl\hb_prediv8_4x4_cdc_ring_probe.v")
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
set_option -top_module hb_prediv8_4x4_cdc_ring_pr_top
set_option -global_freq $PclkMHz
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

        if ($exitCode -eq 0) {
            break
        }

        if (Test-LicenseFailure $text) {
            if ($attempt -ge $MaxLicenseRetries) {
                throw "Gowin license/server failure repeated $attempt times"
            }
            Start-Sleep -Seconds 8
            continue
        }

        throw "Gowin prediv8 4x4 CDC ring LV4 failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}
