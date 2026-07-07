param(
    [double]$OscMHz = 50.0,
    [double]$Pclk800MHz = 100.0,
    [double]$Pclk640MHz = 80.0,
    [double]$FmaxMargin = 1.30,
    [int]$RouteMaxfan = 10,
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

$targetName = "gowin_hb_r800_r640_rate_frontend_pr_lv4"
$workDir = Join-Path $ipDir ("reports\{0}\margin{1:0.##}" -f $targetName, $FmaxMargin)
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
$fclk800PeriodText = "{0:0.000}" -f (1000.0 / ($Pclk800MHz * 4.0))
$fclk640PeriodText = "{0:0.000}" -f (1000.0 / ($Pclk640MHz * 4.0))
$pclk800RequiredMHz = $Pclk800MHz * $FmaxMargin
$pclk640RequiredMHz = $Pclk640MHz * $FmaxMargin
$pclk800PeriodText = "{0:0.000}" -f (1000.0 / $pclk800RequiredMHz)
$pclk640PeriodText = "{0:0.000}" -f (1000.0 / $pclk640RequiredMHz)
$globalFreq = [Math]::Max($pclk800RequiredMHz, $pclk640RequiredMHz)

Push-Location $repo
try {
    @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_4ch_r800 -period $fclk800PeriodText [get_pins {cluster_4ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name fclk_12ch_r640 -period $fclk640PeriodText [get_pins {cluster_12ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name pclk_4ch_r800_margin -period $pclk800PeriodText [get_pins {cluster_4ch/pclk_div4/clkdiv_inst/CLKOUT}]
create_clock -name pclk_12ch_r640_margin -period $pclk640PeriodText [get_pins {cluster_12ch/pclk_div4/clkdiv_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {pclk_4ch_r800_margin}] -group [get_clocks {pclk_12ch_r640_margin}]
set_false_path -from [get_pins {cfg_*/Q}] -setup
set_false_path -from [get_pins {group*/rate_filter/cfg_*/Q}] -setup
"@ | Set-Content -Path $sdc -Encoding ascii

    @"
// GW1N-LV4LQ144 R800+R640 rate-profile frontend PR probe.
// CH0~3 use DCS-selected R800 in this margin probe. CH4~15 use R640.
// LA pins are true TLVDS P/N pairs. Bank0 debug/reset uses 1.8V.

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

IO_LOC "la_ref_n[0]" 28;
IO_LOC "la_ref_n[1]" 30;
IO_LOC "la_ref_n[2]" 79;
IO_LOC "la_ref_n[3]" 81;
IO_LOC "la_ref_n[4]" 59;
IO_LOC "la_ref_n[5]" 63;
IO_LOC "la_ref_n[6]" 65;
IO_LOC "la_ref_n[7]" 67;
IO_LOC "la_ref_n[8]" 71;
IO_LOC "la_ref_n[9]" 72;
IO_LOC "la_ref_n[10]" 76;
IO_LOC "la_ref_n[11]" 39;
IO_LOC "la_ref_n[12]" 43;
IO_LOC "la_ref_n[13]" 49;
IO_LOC "la_ref_n[14]" 51;
IO_LOC "la_ref_n[15]" 54;

IO_LOC "bank33_anchor[0]" 44;
IO_LOC "bank33_anchor[1]" 23;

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
IO_PORT "la_ref_n[0]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[1]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[2]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[3]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[4]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[5]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[6]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[7]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[8]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[9]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[10]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[11]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[12]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[13]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[14]" IO_TYPE=LVDS25;
IO_PORT "la_ref_n[15]" IO_TYPE=LVDS25;

IO_PORT "bank33_anchor[0]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "bank33_anchor[1]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;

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
        (Join-Path $repo "src\rtl\gowin_clkdiv4_local.v"),
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $ipDir "rtl\hb_pllo_4group_dcs_clock_probe.v")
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
set_option -top_module hb_rpll2_r800_r640_rate_frontend_pr_top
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

        if ($exitCode -eq 0) { break }
        if (Test-LicenseFailure $text) {
            if ($attempt -ge $MaxLicenseRetries) {
                throw "Gowin license/server failure repeated $attempt times"
            }
            Start-Sleep -Seconds 8
            continue
        }
        throw "Gowin R800/R640 rate frontend LV4 failed with exit code $exitCode"
    }

    $tr = Join-Path $workDir "impl\pnr\probe.tr"
    if (-not (Test-Path $tr)) {
        throw "Timing report not found: $tr"
    }
    $timingText = Get-Content -Path $tr -Raw
    $fmaxMatches = [regex]::Matches(
        $timingText,
        '(?m)^\s*\d+\s+(pclk_\S+)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)'
    )
    $seen800 = $false
    $seen640 = $false
    foreach ($match in $fmaxMatches) {
        $name = $match.Groups[1].Value
        $fmax = [double]$match.Groups[3].Value
        if ($name -eq "pclk_4ch_r800_margin") {
            $seen800 = $true
            if ($fmax -lt $pclk800RequiredMHz) {
                throw ("R800 PCLK margin failed: required >= {0:0.###}MHz, got {1:0.###}MHz" -f $pclk800RequiredMHz, $fmax)
            }
        }
        if ($name -eq "pclk_12ch_r640_margin") {
            $seen640 = $true
            if ($fmax -lt $pclk640RequiredMHz) {
                throw ("R640 PCLK margin failed: required >= {0:0.###}MHz, got {1:0.###}MHz" -f $pclk640RequiredMHz, $fmax)
            }
        }
    }
    if (-not $seen800 -or -not $seen640) {
        throw "Could not parse both R800/R640 PCLK Fmax lines from $tr"
    }
    Write-Host ("R800/R640 PCLK margin check passed: R800 >= {0:0.###}MHz, R640 >= {1:0.###}MHz" -f $pclk800RequiredMHz, $pclk640RequiredMHz)
} finally {
    Pop-Location
}
