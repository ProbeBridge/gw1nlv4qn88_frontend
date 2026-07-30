param(
    [Parameter(Mandatory = $true)][string]$VariantDir,
    [Parameter(Mandatory = $true)][string]$Gowin,
    [Parameter(Mandatory = $true)][int]$PlaceOption,
    [Parameter(Mandatory = $true)][int]$RouteOption,
    [Parameter(Mandatory = $true)][int]$RouteMaxfan,
    [Parameter(Mandatory = $true)][int]$ReplicateResources,
    [Parameter(Mandatory = $true)][int]$CorrectHold,
    [Parameter(Mandatory = $true)][int]$ClockRouteOrder,
    [int]$MaxLicenseRetries = 6
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$env:PNR_PLACE_OPTION = [string]$PlaceOption
$env:PNR_ROUTE_OPTION = [string]$RouteOption
$env:PNR_ROUTE_MAXFAN = [string]$RouteMaxfan
$env:PNR_REPLICATE_RESOURCES = [string]$ReplicateResources
$env:PNR_CORRECT_HOLD = [string]$CorrectHold
$env:PNR_CLOCK_ROUTE_ORDER = [string]$ClockRouteOrder

$resolvedDir = (Resolve-Path -LiteralPath $VariantDir).Path
$tcl = Join-Path $resolvedDir "run_pnr_variant_env_9c.tcl"
$log = Join-Path $resolvedDir "gw_sh.log"

Push-Location $resolvedDir
try {
    for ($attempt = 1; $attempt -le $MaxLicenseRetries; $attempt++) {
        $oldErrorAction = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $output = & $Gowin $tcl 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldErrorAction
        $output | Tee-Object -FilePath $log
        $text = $output | Out-String

        $licenseBusy = $text -match
            "License verification failed|Server not responding|Checkout.*failed"
        if ($licenseBusy -and $attempt -lt $MaxLicenseRetries) {
            Start-Sleep -Seconds 2
            continue
        }

        $outputBase = "fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap"
        $timing = Join-Path $resolvedDir "impl\pnr\$outputBase.tr"
        $bitstream = Join-Path $resolvedDir "impl\pnr\$outputBase.fs"
        $artifactsComplete =
            (Test-Path -LiteralPath $timing) -and
            (Test-Path -LiteralPath $bitstream)

        if ($artifactsComplete -and $text -notmatch "(?m)^ERROR\s+\(") {
            exit 0
        }
        if ($exitCode -ne 0 -or $text -match "(?m)^ERROR\s+\(") {
            exit 2
        }
        exit 0
    }
    exit 3
} finally {
    Pop-Location
}
