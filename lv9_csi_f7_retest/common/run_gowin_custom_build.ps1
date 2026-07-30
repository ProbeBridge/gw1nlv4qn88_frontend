param(
    [Parameter(Mandatory = $true)][string] $ProjectDir,
    [Parameter(Mandatory = $true)][string] $OutputBase
)

$ErrorActionPreference = "Stop"
$projectDir = (Resolve-Path -LiteralPath $ProjectDir).Path
$tcl = Join-Path $projectDir "run.tcl"
$log = Join-Path $projectDir "gowin_build.log"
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
    $attempt = 0
    while ($true) {
        $attempt++
        & $gowin $tcl 2>&1 | Tee-Object -FilePath $log
        if ($LASTEXITCODE -eq 0) {
            break
        }
        $logText = Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue
        if ($attempt -lt 6 -and
            $logText -match 'License verification failed|Server not responding') {
            Write-Host "Gowin license busy; retry $attempt/5 after 10 seconds"
            Start-Sleep -Seconds 10
        } else {
            throw "gw_sh failed with exit code $LASTEXITCODE"
        }
    }
} finally {
    Pop-Location
}

$pnrDir = Join-Path $projectDir "impl\pnr"
$bitstream = Join-Path $pnrDir "$OutputBase.fs"
$timing = Join-Path $pnrDir "$OutputBase.tr"
$report = Join-Path $pnrDir "$OutputBase.rpt.txt"
$pins = Join-Path $pnrDir "$OutputBase.pin.html"
foreach ($path in @($bitstream, $timing, $report, $pins)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Missing build artifact: $path"
    }
}

$timingText = Get-Content -LiteralPath $timing -Raw
$slackMatches = [regex]::Matches($timingText, '(?m)^Slack\s*:\s*(-?[0-9.]+)')
if ($slackMatches.Count -eq 0) {
    throw "Timing report contains no path slacks"
}
$slacks = @($slackMatches | ForEach-Object { [double]$_.Groups[1].Value })
$negative = @($slacks | Where-Object { $_ -lt 0.0 })
$minimum = ($slacks | Measure-Object -Minimum).Minimum

$reportText = Get-Content -LiteralPath $report -Raw
$logic = [regex]::Match($reportText, '(?m)^\s*Logic\s+\|\s+([0-9]+)/[0-9]+')
$registers = [regex]::Match($reportText, '(?m)^\s*Register\s+\|\s+([0-9]+)/[0-9]+')
$bsram = [regex]::Match($reportText, '(?m)^\s*BSRAM\s+\|\s+([0-9]+)/[0-9]+')
$oser = [regex]::Match($reportText, '(?m)^\s*--OSER8\s+\|\s+([0-9]+)\s*$')
if (-not ($logic.Success -and $registers.Success -and $oser.Success)) {
    throw "Resource report is missing Logic/Register/OSER8 totals"
}
if ([int]$oser.Groups[1].Value -ne 3) {
    throw "Expected exactly three OSER8 serializers"
}

$synthNetlist = Join-Path $projectDir "impl\gwsynthesis\$OutputBase.vg"
if (-not (Test-Path -LiteralPath $synthNetlist)) {
    throw "Missing synthesis netlist: $synthNetlist"
}
$netlistText = Get-Content -LiteralPath $synthNetlist -Raw
if ($netlistText -match 'u_cmd_buf|u_data_buf|MIPI_DSI_CSI2_TX') {
    throw "Generic Gowin CSI packetizer or command/data buffer remains"
}

$hash = Get-FileHash -Algorithm SHA256 -LiteralPath $bitstream
Write-Host "Bitstream: $bitstream"
Write-Host "SHA256: $($hash.Hash.ToLowerInvariant())"
Write-Host ("Minimum analyzed slack: {0:F3} ns" -f $minimum)
Write-Host "Negative analyzed paths: $($negative.Count)"
$bsramUsed = if ($bsram.Success) { $bsram.Groups[1].Value } else { "0" }
Write-Host "Resources: Logic=$($logic.Groups[1].Value), Registers=$($registers.Groups[1].Value), BSRAM=$bsramUsed, OSER8=$($oser.Groups[1].Value)"
Write-Host "This script only builds; it never programs FPGA SRAM or flash."
if ($negative.Count -ne 0) {
    throw "Timing failed with $($negative.Count) negative analyzed path slacks"
}
