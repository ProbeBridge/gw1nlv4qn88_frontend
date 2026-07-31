[CmdletBinding()]
param(
    [ValidateSet("io", "capture", "pipeline")]
    [string] $Stage = "io",

    [ValidateSet("validated", "baseline", "timing", "timing_p2")]
    [string] $Strategy = "validated",

    [ValidateSet(8, 12, 16)]
    [int[]] $ChannelCounts = @(8, 12, 16),

    [ValidateRange(1, 3)]
    [int] $MaxParallel = 3,

    [ValidateRange(6.0, 10.0)]
    [double] $ByteclkPeriodNs = 7.915,

    [int] $LicenseRetryCount = 5,
    [int] $LicenseRetryDelaySeconds = 10
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir "..")).Path
$variantScript = Join-Path $scriptDir "run_gowin_lv9_la_variant.ps1"

$powerShellCommand = Get-Command pwsh.exe -ErrorAction SilentlyContinue
if (-not $powerShellCommand) {
    $powerShellCommand = Get-Command powershell.exe -ErrorAction Stop
}

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$launcherDir = Join-Path $root "reports\matrix_launch\$timestamp"
New-Item -ItemType Directory -Force -Path $launcherDir | Out-Null

$pending = [System.Collections.Generic.Queue[int]]::new()
foreach ($channelCount in ($ChannelCounts | Sort-Object -Unique)) {
    $pending.Enqueue($channelCount)
}

$running = @()
$failures = @()

while ($pending.Count -gt 0 -or $running.Count -gt 0) {
    while ($pending.Count -gt 0 -and $running.Count -lt $MaxParallel) {
        $channelCount = $pending.Dequeue()
        $stdoutPath = Join-Path $launcherDir "${channelCount}ch.stdout.txt"
        $stderrPath = Join-Path $launcherDir "${channelCount}ch.stderr.txt"
        $arguments = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", "`"$variantScript`"",
            "-ChannelCount", $channelCount,
            "-Stage", $Stage,
            "-Strategy", $Strategy,
            "-ByteclkPeriodNs", $ByteclkPeriodNs,
            "-LicenseRetryCount", $LicenseRetryCount,
            "-LicenseRetryDelaySeconds", $LicenseRetryDelaySeconds
        )

        Write-Host "Starting $Stage/${channelCount}ch/$Strategy"
        $process = Start-Process -FilePath $powerShellCommand.Source `
            -ArgumentList $arguments `
            -RedirectStandardOutput $stdoutPath `
            -RedirectStandardError $stderrPath `
            -WindowStyle Hidden `
            -PassThru

        $running += [pscustomobject]@{
            ChannelCount = $channelCount
            Process = $process
            Stdout = $stdoutPath
            Stderr = $stderrPath
        }
    }

    $stillRunning = @()
    foreach ($entry in $running) {
        if (-not $entry.Process.HasExited) {
            $stillRunning += $entry
            continue
        }

        $entry.Process.WaitForExit()
        $entry.Process.Refresh()
        $exitCode = $entry.Process.ExitCode
        if ($null -eq $exitCode) {
            $stdoutText = Get-Content -Path $entry.Stdout -Raw `
                -ErrorAction SilentlyContinue
            $exitCode = if ($stdoutText -match "PASS build") { 0 } else { 1 }
        }
        if ($exitCode -eq 0) {
            Write-Host "PASS $Stage/$($entry.ChannelCount)ch/$Strategy"
        } else {
            Write-Host "FAIL $Stage/$($entry.ChannelCount)ch/$Strategy exit=$exitCode"
            $failures += $entry
        }
        Write-Host "stdout=$($entry.Stdout)"
        Write-Host "stderr=$($entry.Stderr)"
    }
    $running = $stillRunning

    if ($pending.Count -gt 0 -or $running.Count -gt 0) {
        Start-Sleep -Milliseconds 500
    }
}

Write-Host "launcher_dir=$launcherDir"
if ($failures.Count -gt 0) {
    $failedChannels = ($failures | ForEach-Object { "$($_.ChannelCount)ch" }) -join ", "
    throw "Gowin matrix failed for: $failedChannels"
}

Write-Host "PASS Gowin matrix: $Stage $($ChannelCounts.Count) variants"
