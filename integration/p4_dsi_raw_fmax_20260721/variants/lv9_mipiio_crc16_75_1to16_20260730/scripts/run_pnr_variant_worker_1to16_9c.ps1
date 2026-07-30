param(
    [Parameter(Mandatory = $true)][string] $VariantDir,
    [Parameter(Mandatory = $true)][string] $Gowin,
    [int] $MaxLicenseRetries = 8
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
$env:QT_QUICK_BACKEND = "software"
$env:QSG_RHI_BACKEND = "software"
$env:LIBGL_ALWAYS_SOFTWARE = "1"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$resolvedDir = (Resolve-Path -LiteralPath $VariantDir).Path
$tcl = Join-Path $resolvedDir "run.tcl"
$log = Join-Path $resolvedDir "gw_sh.log"
$outputBase = "fpga_p4_dsi_crc25_mipiio_1to16_lv9"

Push-Location $resolvedDir
try {
    for ($attempt = 1; $attempt -le $MaxLicenseRetries; $attempt++) {
        $oldPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $output = & $Gowin $tcl 2>&1
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldPreference
        $output | Tee-Object -FilePath $log
        $text = $output | Out-String

        $licenseBusy = $text -match
            "License verification failed|Server not responding|Checkout.*failed"
        if ($licenseBusy -and $attempt -lt $MaxLicenseRetries) {
            Start-Sleep -Seconds 2
            continue
        }

        $timing = Join-Path $resolvedDir "impl\pnr\$outputBase.tr"
        $bitstream = Join-Path $resolvedDir "impl\pnr\$outputBase.fs"
        $complete = (Test-Path -LiteralPath $timing) -and
                    (Test-Path -LiteralPath $bitstream)
        if ($complete -and $text -notmatch "(?m)^ERROR\s+\(") {
            exit 0
        }
        exit 2
    }
    exit 3
} finally {
    Pop-Location
}
