param(
    [ValidateSet(4, 16)]
    [int] $Channels = 4,
    [ValidateSet("osr1", "osr2", "osr4", "osr8", "dyn")]
    [string] $Profile = "dyn",
    [double] $ClkMHz = 130.0,
    [int] $RouteMaxfan = 23,
    [int] $PlaceOption = 0,
    [int] $RouteOption = 1,
    [int] $LicenseRetryCount = 8,
    [int] $LicenseRetryDelaySeconds = 8
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$repo = Resolve-Path (Join-Path $root "..\..\..")
$safeClk = ("{0:0.###}" -f $ClkMHz).Replace(".", "p")
$workDir = Join-Path $root ("reports\gowin_osr_only_pr_20260710\{0}\ch{1}_clk{2}mhz" -f $Profile, $Channels, $safeClk)
$project = Join-Path $workDir "probe.gprj"
$sdc = Join-Path $workDir "probe.sdc"
$cst = Join-Path $workDir "probe.cst"
$tcl = Join-Path $workDir "run.tcl"
$log = Join-Path $workDir "gw_sh.log"
$outBase = "fpga_osr_${Profile}_ch${Channels}_clk${safeClk}"
$topModule = "hb_osr_probe_${Channels}ch_${Profile}_top_20260710"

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

New-Item -ItemType Directory -Force -Path $workDir | Out-Null

function To-GowinPath([string] $Path) {
    return $Path.Replace("\", "/")
}

function Test-GowinLicenseFailure {
    param([string] $Text)
    return ($Text -match "License verification failed") -or
           ($Text -match "Server not responding") -or
           ($Text -match "license.*failed") -or
           ($Text -match "Checkout.*failed") -or
           ($Text -match "FlexNet") -or
           ($Text -match "lmgrd")
}

$periodText = "{0:0.000}" -f (1000.0 / $ClkMHz)
$halfPeriodText = "{0:0.000}" -f (500.0 / $ClkMHz)

@"
create_clock -name clk -period $periodText -waveform {0.000 $halfPeriodText} [get_ports {clk}]
"@ | Set-Content -Path $sdc -Encoding ascii

@"
IO_LOC "clk" 98;
IO_LOC "reset_n" 121;
IO_LOC "status[0]" 23;
IO_LOC "status[1]" 24;
IO_LOC "status[2]" 25;
IO_LOC "status[3]" 26;
IO_LOC "status[4]" 27;
IO_LOC "status[5]" 28;
IO_LOC "status[6]" 29;
IO_LOC "status[7]" 30;

IO_PORT "clk" IO_TYPE=LVCMOS18 PULL_MODE=NONE;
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

$rtl = Join-Path $root "rtl\hb_osr8_only_probe_20260710.v"
@"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gowin-fpga-project>
<Project>
    <Template>FPGA</Template>
    <Version>5</Version>
    <Device name="GW1N-4B" pn="GW1N-LV4LQ144C6/I5">gw1n4b-011</Device>
    <FileList>
        <File path="$(To-GowinPath $rtl)" type="file.verilog" enable="1"/>
        <File path="$(To-GowinPath $sdc)" type="file.sdc" enable="1"/>
        <File path="$(To-GowinPath $cst)" type="file.cst" enable="1"/>
    </FileList>
</Project>
"@ | Set-Content -Path $project -Encoding ascii

@"
open_project $(To-GowinPath $project)
set_device -name GW1N-4B GW1N-LV4LQ144C6/I5
set_option -top_module $topModule
set_option -output_base_name $outBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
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
"@ | Set-Content -Path $tcl -Encoding ascii

Push-Location $repo
try {
    $attempt = 0
    while ($true) {
        $attempt++
        Write-Host "gw_sh attempt $attempt"
        $oldErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $output = & $gowin $tcl 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldErrorActionPreference
        $output | Tee-Object -FilePath $log
        $text = ($output | Out-String)

        if ($exitCode -eq 0) {
            break
        }
        if ((Test-GowinLicenseFailure -Text $text) -and ($attempt -le $LicenseRetryCount)) {
            Write-Warning "Gowin license/server failure on attempt $attempt; retrying in $LicenseRetryDelaySeconds seconds"
            Start-Sleep -Seconds $LicenseRetryDelaySeconds
            continue
        }
        throw "gw_sh failed with exit code $exitCode"
    }
} finally {
    Pop-Location
}
