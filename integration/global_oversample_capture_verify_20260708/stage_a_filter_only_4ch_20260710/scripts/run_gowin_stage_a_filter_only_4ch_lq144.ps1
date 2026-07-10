param(
    [ValidateSet("osr8", "generic")]
    [string] $Profile = "osr8",
    [int] $LicenseRetryCount = 5,
    [int] $LicenseRetryDelaySeconds = 10
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$project = Join-Path $root "fpga_stage_a_filter_only_4ch_lq144.gprj"
$topModule = if ($Profile -eq "osr8") {
    "spi_stage_a_filter_only_4ch_lq144_osr8_20260710_top"
} else {
    "spi_stage_a_filter_only_4ch_lq144_20260710_top"
}
$outBase = if ($Profile -eq "osr8") {
    "fpga_stage_a_filter_only_4ch_lq144_osr8"
} else {
    "fpga_stage_a_filter_only_4ch_lq144_generic"
}
$logDir = Join-Path $root "reports\gowin_stage_a_filter_only_4ch_lq144"
$log = Join-Path $logDir "gw_sh.log"
$tcl = Join-Path $logDir "run.tcl"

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

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

function Test-GowinLicenseFailure {
    param([string] $Path)
    if (-not (Test-Path $Path)) {
        return $false
    }
    $text = Get-Content -Path $Path -Raw -ErrorAction SilentlyContinue
    return $text -match "License verification failed|Server not responding|license.*failed|FlexNet|lmgrd"
}

function Invoke-GowinWithLicenseRetry {
    param([string] $Exe, [string] $TclPath, [string] $LogPath)
    $attempt = 0
    while ($true) {
        $attempt++
        Write-Host "gw_sh attempt $attempt"
        $oldErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & $Exe $TclPath 2>&1 | Tee-Object -FilePath $LogPath
        $gowinExit = $LASTEXITCODE
        $ErrorActionPreference = $oldErrorActionPreference

        if ($gowinExit -eq 0) {
            return
        }
        $licenseFailed = Test-GowinLicenseFailure -Path $LogPath
        if ($licenseFailed -and $attempt -le $LicenseRetryCount) {
            Write-Warning "Gowin license server failure on attempt $attempt; retrying in $LicenseRetryDelaySeconds seconds"
            Start-Sleep -Seconds $LicenseRetryDelaySeconds
            continue
        }
        if ($licenseFailed) {
            throw "gw_sh license failure persisted after $attempt attempts"
        }
        throw "gw_sh failed with exit code $gowinExit"
    }
}

Push-Location $root
try {
    @"
open_project $($project.Replace('\', '/'))
set_device -name GW1N-4B GW1N-LV4LQ144C6/I5
set_option -top_module $topModule
set_option -output_base_name $outBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order 1
set_option -replicate_resources 1
set_option -place_option 0
set_option -route_option 1
set_option -route_maxfan 23
set_option -gen_text_timing_rpt 1
run all
exit
"@ | Set-Content -Path $tcl -Encoding ascii

    Invoke-GowinWithLicenseRetry -Exe $gowin -TclPath $tcl -LogPath $log
} finally {
    Pop-Location
}
