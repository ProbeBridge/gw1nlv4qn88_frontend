param(
    [double]$ClkMHz = 125.0,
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
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$safeClk = ("{0:0.###}" -f $ClkMHz).Replace(".", "p")
$targetName = "gowin_hb_group4_shared_div_majority_pr_lv4"
$workDir = Join-Path $ipDir ("reports\{0}\clk{1}mhz" -f $targetName, $safeClk)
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

$periodText = "{0:0.000}" -f (1000.0 / $ClkMHz)

Push-Location $repo
try {
    @"
create_clock -name clk -period $periodText [get_ports {clk}]
set_false_path -from [get_pins {dut/cfg_*/Q}] -setup
set_false_path -from [get_pins {cfg_*/Q}] -setup
"@ | Set-Content -Path $sdc -Encoding ascii

    @"
IO_LOC "clk" 56;
IO_LOC "reset_n" 121;
IO_LOC "status[0]" 3;
IO_LOC "status[1]" 6;
IO_LOC "status[2]" 23;
IO_LOC "status[3]" 24;
IO_LOC "status[4]" 26;
IO_LOC "status[5]" 27;
IO_LOC "status[6]" 29;
IO_LOC "status[7]" 30;

IO_PORT "clk" IO_TYPE=LVCMOS33 PULL_MODE=NONE;
IO_PORT "reset_n" IO_TYPE=LVCMOS18 PULL_MODE=UP;
IO_PORT "status[0]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[1]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[2]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[3]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[4]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[5]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[6]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
IO_PORT "status[7]" IO_TYPE=LVCMOS33 PULL_MODE=NONE DRIVE=8;
"@ | Set-Content -Path $cst -Encoding ascii

    $files = @(
        (Join-Path $ipDir "rtl\hb_group4_shared_div_majority_filter.v")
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
    <Device name="GW1N-4" pn="GW1N-LV4LQ144C6/I5">gw1n4-011</Device>
    <FileList>
$fileEntries
        <File path="$(To-GowinPath $sdc)" type="file.sdc" enable="1"/>
        <File path="$(To-GowinPath $cst)" type="file.cst" enable="1"/>
    </FileList>
</Project>
"@ | Set-Content -Path $project -Encoding ascii

@"
open_project $(To-GowinPath $project)
set_device -name GW1N-4 GW1N-LV4LQ144C6/I5
set_option -top_module hb_group4_shared_div_majority_pr_top
set_option -global_freq $ClkMHz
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

        throw "Gowin group4 shared-div majority LV4 failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}
