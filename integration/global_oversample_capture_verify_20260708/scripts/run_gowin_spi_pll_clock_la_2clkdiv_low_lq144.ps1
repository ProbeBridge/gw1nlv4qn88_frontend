param(
    [ValidateSet("125k", "97k")]
    [string] $Profile = "125k",
    [int] $LicenseRetryCount = 5,
    [int] $LicenseRetryDelaySeconds = 10
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$project = Join-Path $root "fpga_spi_pll_clock_la_2clkdiv_low_lq144.gprj"

if ($Profile -eq "125k") {
    $topModule = "spi_pll_clock_la_2clkdiv_low_125k_lq144_top"
    $outBase = "fpga_spi_pll_clock_la_2clkdiv_low_125k_lq144"
} else {
    $topModule = "spi_pll_clock_la_2clkdiv_low_97k_lq144_top"
    $outBase = "fpga_spi_pll_clock_la_2clkdiv_low_97k_lq144"
}

$logDir = Join-Path $root "reports\gowin_spi_pll_clock_la_2clkdiv_low_lq144"
$log = Join-Path $logDir "gw_sh_$Profile.log"
$tcl = Join-Path $logDir "run_$Profile.tcl"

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
run all
exit
"@ | Set-Content -Path $tcl -Encoding ascii

    Invoke-GowinWithLicenseRetry -Exe $gowin -TclPath $tcl -LogPath $log
} finally {
    Pop-Location
}
