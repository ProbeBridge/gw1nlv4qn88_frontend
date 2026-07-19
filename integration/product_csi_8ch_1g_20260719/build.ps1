$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$outputBase = "fpga_product_csi_8ch_1g_lq144"
$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path -LiteralPath $_ } |
    Select-Object -First 1
if (-not $gowin) {
    throw "gw_sh.exe not found"
}

Push-Location $projectDir
try {
    $env:QT_OPENGL = "software"
    Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue
    & $gowin "run.tcl" 2>&1 | Tee-Object -FilePath "reports/gowin_build.log"
    if ($LASTEXITCODE -ne 0) {
        throw "gw_sh failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$pnrDir = Join-Path $projectDir "impl/pnr"
$bitstream = Join-Path $pnrDir "$outputBase.fs"
$timing = Join-Path $pnrDir "$outputBase.tr"
$report = Join-Path $pnrDir "$outputBase.rpt.txt"
foreach ($path in @($bitstream, $timing, $report)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing build artifact: $path"
    }
}

$timingText = Get-Content -LiteralPath $timing -Raw
$slackMatches = [regex]::Matches($timingText, '(?m)^Slack\s*:\s*(-?[0-9.]+)')
$slacks = @($slackMatches | ForEach-Object { [double]$_.Groups[1].Value })
if ($slacks.Count -eq 0) {
    throw "Timing report contains no path slacks"
}
$negative = @($slacks | Where-Object { $_ -lt 0.0 })
$minimum = ($slacks | Measure-Object -Minimum).Minimum

$reportText = Get-Content -LiteralPath $report -Raw
$logic = [regex]::Match($reportText, '(?m)^\s*Logic\s+\|\s+([0-9]+)/4608')
$registers = [regex]::Match($reportText, '(?m)^\s*Register\s+\|\s+([0-9]+)/3756')
$bsram = [regex]::Match($reportText, '(?m)^\s*BSRAM\s+\|\s+([0-9]+)/10')
$oser = [regex]::Match($reportText, '(?m)^\s*--OSER8\s+\|\s+([0-9]+)\s*$')
if (-not ($logic.Success -and $registers.Success -and
          $bsram.Success -and $oser.Success)) {
    throw "Resource report is missing required totals"
}
if ([int]$bsram.Groups[1].Value -ne 10) {
    throw "Expected exactly ten BSRAM blocks"
}
if ([int]$oser.Groups[1].Value -ne 3) {
    throw "Expected exactly three OSER8 serializers"
}

$hash = Get-FileHash -Algorithm SHA256 -LiteralPath $bitstream
Write-Host "Bitstream: $bitstream"
Write-Host "SHA256: $($hash.Hash.ToLowerInvariant())"
Write-Host ("Minimum analyzed slack: {0:F3} ns" -f $minimum)
Write-Host "Negative analyzed paths: $($negative.Count)"
Write-Host "Resources: Logic=$($logic.Groups[1].Value), Registers=$($registers.Groups[1].Value), BSRAM=$($bsram.Groups[1].Value), OSER8=$($oser.Groups[1].Value)"
Write-Host "This script only builds; it never programs FPGA SRAM or flash."
if ($negative.Count -ne 0) {
    throw "Timing failed with $($negative.Count) negative analyzed path slacks"
}
