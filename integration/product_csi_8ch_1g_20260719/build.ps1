[CmdletBinding()]
param(
    [ValidateRange(0, 10)]
    [int] $LicenseRetryCount = 5,
    [ValidateRange(5, 300)]
    [int] $LicenseRetryDelaySeconds = 20
)

$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$outputBase = "fpga_product_csi_8ch_1g_lq144"
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Signoff Gowin 1.9.12.03 not found: $gowin"
}

$projectPath = Join-Path $projectDir "fpga_product_csi_8ch_1g_lq144.gprj"
$clockAudit = Join-Path $projectDir "scripts/assert_external_clock_sources.ps1"
& $clockAudit -ProjectPath $projectPath

$reportsDir = Join-Path $projectDir "reports"
$pnrDir = Join-Path $projectDir "impl/pnr"
$netlist = Join-Path $projectDir "impl/gwsynthesis/$outputBase.vg"
$bitstream = Join-Path $pnrDir "$outputBase.fs"
$timing = Join-Path $pnrDir "$outputBase.tr"
$report = Join-Path $pnrDir "$outputBase.rpt.txt"
New-Item -ItemType Directory -Path $reportsDir -Force | Out-Null

$buildLog = Join-Path $reportsDir "gowin_build.log"
$buildPassed = $false
for ($attempt = 1; $attempt -le ($LicenseRetryCount + 1); $attempt++) {
    # Never accept an artifact left by an earlier run or retry if Gowin exits
    # without regenerating every signoff output.
    foreach ($path in @($netlist, $bitstream, $timing, $report)) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Remove-Item -LiteralPath $path -Force
        }
    }

    Push-Location $projectDir
    try {
        $env:QT_OPENGL = "software"
        Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue
        $buildOutput = @(& $gowin "run.tcl" 2>&1)
        $buildExit = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    $buildOutput | Tee-Object -FilePath $buildLog | Write-Host
    if ($buildExit -eq 0) {
        $buildPassed = $true
        break
    }

    $licenseFailure = ($buildOutput -join "`n") -match
        '(?i)license.*(failed|verification|responding|checkout|server)'
    if ($licenseFailure -and $attempt -le $LicenseRetryCount) {
        Write-Warning ("Gowin license unavailable on attempt {0}; retrying in {1} seconds" -f
            $attempt, $LicenseRetryDelaySeconds)
        Start-Sleep -Seconds $LicenseRetryDelaySeconds
        continue
    }
    throw "gw_sh failed with exit code $buildExit"
}
if (-not $buildPassed) {
    throw "Gowin build exhausted its license retries"
}

foreach ($path in @($netlist, $bitstream, $timing, $report)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing build artifact: $path"
    }
}
& $clockAudit -ProjectPath $projectPath -NetlistPath $netlist `
    -PnrReportPath $report

$timingText = Get-Content -LiteralPath $timing -Raw
$slackMatches = [regex]::Matches($timingText, '(?m)^Slack\s*:\s*(-?[0-9.]+)')
$slacks = @($slackMatches | ForEach-Object { [double]$_.Groups[1].Value })
if ($slacks.Count -eq 0) {
    throw "Timing report contains no path slacks"
}
$negative = @($slacks | Where-Object { $_ -lt 0.0 })
$minimum = ($slacks | Measure-Object -Minimum).Minimum

function Get-ClockFmaxMHz {
    param(
        [Parameter(Mandatory = $true)] [string] $TimingReport,
        [Parameter(Mandatory = $true)] [string] $ClockName
    )

    $escapedClock = [regex]::Escape($ClockName)
    $match = [regex]::Match(
        $TimingReport,
        '(?m)^\s*\d+\s+' + $escapedClock +
            '\s+[0-9.]+\(MHz\)\s+([0-9.]+)\(MHz\)')
    if (-not $match.Success) {
        throw "Fmax row is missing for clock $ClockName"
    }
    return [double]$match.Groups[1].Value
}

$clockTargets = @(
    [pscustomobject]@{ Name = 'osc_50m'; TargetMHz = 50.0 },
    [pscustomobject]@{ Name = 'sample_pclk_20'; TargetMHz = 20.0 },
    [pscustomobject]@{ Name = 'csi_byteclk_125'; TargetMHz = 125.0 }
)
$clockMargins = @($clockTargets | ForEach-Object {
    $fmaxMHz = Get-ClockFmaxMHz -TimingReport $timingText -ClockName $_.Name
    [pscustomobject]@{
        Name = $_.Name
        TargetMHz = $_.TargetMHz
        FmaxMHz = $fmaxMHz
        PeriodMargin = 1.0 - ($_.TargetMHz / $fmaxMHz)
    }
})

$reportText = Get-Content -LiteralPath $report -Raw
$logic = [regex]::Match($reportText, '(?m)^\s*Logic\s+\|\s+([0-9]+)/4608')
$registers = [regex]::Match($reportText, '(?m)^\s*Register\s+\|\s+([0-9]+)/3756')
$bsram = [regex]::Match($reportText, '(?m)^\s*BSRAM\s+\|\s+([0-9]+)/10')
$ides = [regex]::Match($reportText, '(?m)^\s*--IDES8\s+\|\s+([0-9]+)\s*$')
$oser = [regex]::Match($reportText, '(?m)^\s*--OSER8\s+\|\s+([0-9]+)\s*$')
if (-not ($logic.Success -and $registers.Success -and
          $bsram.Success -and $ides.Success -and $oser.Success)) {
    throw "Resource report is missing required totals"
}
if ([int]$bsram.Groups[1].Value -ne 10) {
    throw "Expected exactly ten BSRAM blocks"
}
if ([int]$ides.Groups[1].Value -ne 4) {
    throw "Expected exactly four IDES8 deserializers"
}
if ([int]$oser.Groups[1].Value -ne 3) {
    throw "Expected exactly three OSER8 serializers"
}

$hash = Get-FileHash -Algorithm SHA256 -LiteralPath $bitstream
Write-Host "Bitstream: $bitstream"
Write-Host "SHA256: $($hash.Hash.ToLowerInvariant())"
Write-Host ("Minimum analyzed slack: {0:F3} ns" -f $minimum)
Write-Host "Negative analyzed paths: $($negative.Count)"
foreach ($clock in $clockMargins) {
    Write-Host ("Clock {0}: target={1:F3} MHz Fmax={2:F3} MHz period-margin={3:F1}%" -f
        $clock.Name, $clock.TargetMHz, $clock.FmaxMHz,
        (100.0 * $clock.PeriodMargin))
    if ($clock.PeriodMargin -lt 0.30) {
        Write-Warning ("Clock {0} does not meet the 30% period-margin objective" -f
            $clock.Name)
    }
}
Write-Host "Resources: Logic=$($logic.Groups[1].Value), Registers=$($registers.Groups[1].Value), BSRAM=$($bsram.Groups[1].Value), IDES8=$($ides.Groups[1].Value), OSER8=$($oser.Groups[1].Value)"
Write-Host "This script only builds; it never programs FPGA SRAM or flash."
if ($negative.Count -ne 0) {
    throw "Timing failed with $($negative.Count) negative analyzed path slacks"
}
