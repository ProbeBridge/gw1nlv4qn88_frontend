param(
    [double]$OscMHz = 50.0,
    [double]$PclkMHz = 125.0,
    [int]$RouteMaxfan = 9,
    [int]$PlaceOption = 0,
    [int]$RouteOption = 0,
    [int]$MaxLicenseRetries = 12,
    [switch]$UnconstrainedLaPins,
    [switch]$SplitCompatiblePins,
    [switch]$MarginProbe,
    [switch]$FrontendRingProbe,
    [switch]$ConstrainLaLvds25,
    [switch]$Bank33Anchors,
    [double]$FmaxMargin = 1.30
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

$safePclk = ("{0:0.###}" -f $PclkMHz).Replace(".", "p")
$pinMode = if ($UnconstrainedLaPins) {
    "autopins"
} elseif ($SplitCompatiblePins) {
    "tlvds_splitpins"
} else {
    "fixedpins"
}
$targetName = "gowin_hb_rpll2_2dcs_split_clock_probe_pr_lv4"
$probeMode = if ($FrontendRingProbe) {
    if ($MarginProbe) { "frontend_ring_margin" } else { "frontend_ring_dynamic" }
} else {
    if ($MarginProbe) { "margin" } else { "dynamic" }
}
$workDir = Join-Path $ipDir ("reports\{0}\r1000_r640_pclk{1}mhz\{2}\{3}" -f $targetName, $safePclk, $pinMode, $probeMode)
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
$requiredPclkMHz = $PclkMHz * $FmaxMargin
$marginPclkPeriodText = "{0:0.000}" -f (1000.0 / $requiredPclkMHz)
$fclkPeriodText = "{0:0.000}" -f (1000.0 / ($PclkMHz * 4.0))
$topModule = if ($FrontendRingProbe) {
    "hb_rpll2_2dcs_frontend_ring_probe_top"
} elseif ($MarginProbe) {
    "hb_rpll2_2dcs_split_margin_probe_top"
} else {
    "hb_rpll2_2dcs_split_clock_probe_top"
}
$globalFreq = if ($MarginProbe) { $requiredPclkMHz } else { $PclkMHz }
$laDataPorts = @(
    "la_din_p[0]", "la_din_p[1]", "la_din_p[2]", "la_din_p[3]",
    "la_din_p[4]", "la_din_p[5]", "la_din_p[6]", "la_din_p[7]",
    "la_din_p[8]", "la_din_p[9]", "la_din_p[10]", "la_din_p[11]",
    "la_din_p[12]", "la_din_p[13]", "la_din_p[14]", "la_din_p[15]"
)
$laRefPorts = @(
    "la_ref_n[0]", "la_ref_n[1]", "la_ref_n[2]", "la_ref_n[3]",
    "la_ref_n[4]", "la_ref_n[5]", "la_ref_n[6]", "la_ref_n[7]",
    "la_ref_n[8]", "la_ref_n[9]", "la_ref_n[10]", "la_ref_n[11]",
    "la_ref_n[12]", "la_ref_n[13]", "la_ref_n[14]", "la_ref_n[15]"
)
$laAllPorts = $laDataPorts + $laRefPorts

$laIoLines = if ($ConstrainLaLvds25) {
    ($laAllPorts | ForEach-Object {
        "IO_PORT `"$_`" IO_TYPE=LVDS25;"
    }) -join "`r`n"
} else {
    "// LA P/N IO_TYPE constraints intentionally omitted; TLVDS_IBUF infers LVDS25."
}

$anchorLocLines = if ($Bank33Anchors) {
@"
IO_LOC "bank33_anchor[0]" 44;
IO_LOC "bank33_anchor[1]" 23;
"@
} else {
    "// Bank2/Bank3 3.3V anchor outputs intentionally left unconstrained."
}

$anchorIoLines = if ($Bank33Anchors) {
@"
IO_PORT "bank33_anchor[0]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "bank33_anchor[1]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
"@
} else {
    "// Bank2/Bank3 3.3V anchor IO_TYPE constraints intentionally omitted."
}

$laLocLines = if ($UnconstrainedLaPins) {
    "// LA TLVDS P/N IO_LOC constraints intentionally omitted for FCLK-region feasibility probe."
} elseif ($SplitCompatiblePins) {
@"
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
"@
} else {
@"
IO_LOC "la_din_p[0]" 58;
IO_LOC "la_din_p[1]" 62;
IO_LOC "la_din_p[2]" 64;
IO_LOC "la_din_p[3]" 66;
IO_LOC "la_din_p[4]" 70;
IO_LOC "la_din_p[5]" 75;
IO_LOC "la_din_p[6]" 78;
IO_LOC "la_din_p[7]" 38;
IO_LOC "la_din_p[8]" 42;
IO_LOC "la_din_p[9]" 25;
IO_LOC "la_din_p[10]" 27;
IO_LOC "la_din_p[11]" 29;
IO_LOC "la_din_p[12]" 7;
IO_LOC "la_din_p[13]" 9;
IO_LOC "la_din_p[14]" 102;
IO_LOC "la_din_p[15]" 100;

IO_LOC "la_ref_n[0]" 59;
IO_LOC "la_ref_n[1]" 63;
IO_LOC "la_ref_n[2]" 65;
IO_LOC "la_ref_n[3]" 67;
IO_LOC "la_ref_n[4]" 71;
IO_LOC "la_ref_n[5]" 72;
IO_LOC "la_ref_n[6]" 76;
IO_LOC "la_ref_n[7]" 39;
IO_LOC "la_ref_n[8]" 43;
IO_LOC "la_ref_n[9]" 26;
IO_LOC "la_ref_n[10]" 28;
IO_LOC "la_ref_n[11]" 30;
IO_LOC "la_ref_n[12]" 8;
IO_LOC "la_ref_n[13]" 10;
IO_LOC "la_ref_n[14]" 101;
IO_LOC "la_ref_n[15]" 99;
"@
}

Push-Location $repo
try {
    if ($FrontendRingProbe -and $MarginProbe) {
        @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_4ch_frontend -period $fclkPeriodText [get_pins {cluster_4ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name fclk_12ch_frontend -period $fclkPeriodText [get_pins {cluster_12ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name pclk_4ch_frontend -period $marginPclkPeriodText [get_pins {cluster_4ch/pclk_div4/clkdiv_inst/CLKOUT}]
create_clock -name pclk_12ch_frontend -period $marginPclkPeriodText [get_pins {cluster_12ch/pclk_div4/clkdiv_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {pclk_4ch_frontend}] -group [get_clocks {pclk_12ch_frontend}]
"@ | Set-Content -Path $sdc -Encoding ascii
    } elseif ($MarginProbe) {
        @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
create_clock -name fclk_4ch_margin -period $fclkPeriodText [get_pins {cluster_4ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name fclk_12ch_margin -period $fclkPeriodText [get_pins {cluster_12ch/dhcen_fclk/dhcen_inst/CLKOUT}]
create_clock -name pclk_4ch_margin -period $marginPclkPeriodText [get_pins {cluster_4ch/pclk_div4/clkdiv_inst/CLKOUT}]
create_clock -name pclk_12ch_margin -period $marginPclkPeriodText [get_pins {cluster_12ch/pclk_div4/clkdiv_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {osc_50m}] -group [get_clocks {pclk_4ch_margin}] -group [get_clocks {pclk_12ch_margin}]
"@ | Set-Content -Path $sdc -Encoding ascii
    } else {
        @"
create_clock -name osc_50m -period $oscPeriodText [get_ports {osc_50m}]
derive_clocks -freq $PclkMHz
"@ | Set-Content -Path $sdc -Encoding ascii
    }

    @"
// GW1N-LV4LQ144 2xrPLL(R1000/R640) + 2xDCS split probe.
// DCS0 drives CH0~3 with one CLKDIV/4. DCS1 drives CH4~15 with one CLKDIV/4.
// Bank rule: bank0 debug/reset uses 1.8V; LA pins use TLVDS_IBUF P/N pairs.

IO_LOC "osc_50m" 98;
IO_LOC "reset_n" 121;

$laLocLines

$anchorLocLines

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

$anchorIoLines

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
        (Join-Path $repo "src\rtl\la_board_sdp36.v"),
        (Join-Path $ipDir "rtl\hb_group4_prediv8_majority_filter.v"),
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

        if ($exitCode -eq 0) { break }
        if (Test-LicenseFailure $text) {
            if ($attempt -ge $MaxLicenseRetries) {
                throw "Gowin license/server failure repeated $attempt times"
            }
            Start-Sleep -Seconds 8
            continue
        }
        throw "Gowin 2DCS split clock probe LV4 failed with exit code $exitCode"
    }

    if ($MarginProbe) {
        $tr = Join-Path $workDir "impl\pnr\probe.tr"
        if (-not (Test-Path $tr)) {
            throw "Timing report not found for margin probe: $tr"
        }

        $timingText = Get-Content -Path $tr -Raw
        $fmaxMatches = [regex]::Matches(
            $timingText,
            '(?m)^\s*\d+\s+(\S*pclk\S*)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)'
        )
        $pclkFmax = @()
        foreach ($match in $fmaxMatches) {
            $pclkFmax += [pscustomobject]@{
                Name = $match.Groups[1].Value
                ConstraintMHz = [double]$match.Groups[2].Value
                FmaxMHz = [double]$match.Groups[3].Value
            }
        }

        if ($pclkFmax.Count -lt 2) {
            throw "Could not parse both PCLK Fmax lines from $tr"
        }

        $minFmax = ($pclkFmax | Measure-Object -Property FmaxMHz -Minimum).Minimum
        $summary = ($pclkFmax | ForEach-Object {
            "{0}: constraint={1:0.###}MHz fmax={2:0.###}MHz" -f $_.Name, $_.ConstraintMHz, $_.FmaxMHz
        }) -join "; "

        if ($minFmax -lt $requiredPclkMHz) {
            throw ("PCLK Fmax margin check failed: required >= {0:0.###}MHz, min={1:0.###}MHz; {2}" -f $requiredPclkMHz, $minFmax, $summary)
        }

        Write-Host ("PCLK Fmax margin check passed: required >= {0:0.###}MHz, min={1:0.###}MHz; {2}" -f $requiredPclkMHz, $minFmax, $summary)
    }
} finally {
    Pop-Location
}
