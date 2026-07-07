param(
    [double]$TargetMHz = 130.0,
    [int]$RouteMaxfan = 10,
    [int]$PlaceOption = 0,
    [int]$RouteOption = 0,
    [int]$MaxLicenseRetries = 8
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$root = Split-Path -Parent $PSScriptRoot
$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gowin) {
    $cmd = Get-Command gw_sh.exe -ErrorAction SilentlyContinue
    if ($cmd) { $gowin = $cmd.Source } else { throw "gw_sh.exe not found" }
}

$targetName = "gowin_hb_r800_r640_direct_pipeline_pr_lv4"
$workDir = Join-Path $root ("reports\{0}\{1:0.###}m_p{2}_r{3}_fan{4}" -f $targetName, $TargetMHz, $PlaceOption, $RouteOption, $RouteMaxfan)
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

$periodText = "{0:0.000}" -f (1000.0 / $TargetMHz)

Push-Location $root
try {
    @"
create_clock -name clk -period $periodText [get_ports {clk}]
set_false_path -from [get_ports {reset_n}]
"@ | Set-Content -Path $sdc -Encoding ascii

    @"
// GW1N-LV4LQ144 direct R800/R640 pipeline PR probe.
// This is an internal single-clock timing/resource probe for:
// collector -> per-channel raw ring -> 2x encoder -> 2x frame FIFO -> CSI arbiter.

IO_LOC "clk" 98;
IO_LOC "reset_n" 121;

IO_LOC "status[0]" 142;
IO_LOC "status[1]" 141;
IO_LOC "status[2]" 140;
IO_LOC "status[3]" 139;
IO_LOC "status[4]" 138;
IO_LOC "status[5]" 137;
IO_LOC "status[6]" 136;
IO_LOC "status[7]" 135;

IO_PORT "clk" IO_TYPE=LVCMOS33 PULL_MODE=NONE;
IO_PORT "reset_n" IO_TYPE=LVCMOS18 PULL_MODE=UP;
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
        (Join-Path $root "src_rtl\la_board_sdp36_dc.v"),
        (Join-Path $root "src_rtl\la_async_fifo_small.v"),
        (Join-Path $root "src_rtl\la_sync_fifo_small.v"),
        (Join-Path $root "rtl\hb_r800_r640_direct_pipeline.v")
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
set_option -top_module hb_r800_r640_direct_pipeline_pr_top
set_option -global_freq $TargetMHz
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
        throw "Gowin direct pipeline LV4 PR failed with exit code $exitCode"
    }

    $tr = Join-Path $workDir "impl\pnr\probe.tr"
    if (-not (Test-Path $tr)) {
        throw "Timing report not found: $tr"
    }
    $timingText = Get-Content -Path $tr -Raw
    $fmaxMatches = [regex]::Matches(
        $timingText,
        '(?m)^\s*\d+\s+(clk\S*)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)\s+([0-9]+(?:\.[0-9]+)?)\(MHz\)'
    )
    $bestFmax = $null
    foreach ($match in $fmaxMatches) {
        $fmax = [double]$match.Groups[3].Value
        if ($null -eq $bestFmax -or $fmax -gt $bestFmax) {
            $bestFmax = $fmax
        }
    }
    if ($null -eq $bestFmax) {
        throw "Could not confirm direct pipeline clk Fmax >= $TargetMHz MHz from $tr"
    }
    if ($bestFmax -lt $TargetMHz) {
        throw ("Direct pipeline PR timing failed: required >= {0:0.###}MHz, got {1:0.###}MHz" -f $TargetMHz, $bestFmax)
    }
    Write-Host ("Direct pipeline PR timing passed: required >= {0:0.###}MHz, got {1:0.###}MHz" -f $TargetMHz, $bestFmax)
} finally {
    Pop-Location
}
