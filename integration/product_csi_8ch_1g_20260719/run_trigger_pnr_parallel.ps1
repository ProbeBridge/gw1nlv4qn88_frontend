[CmdletBinding()]
param(
    [string] $RunId = "",
    [ValidateRange(1, 3)]
    [int] $MaxParallel = 3,
    [ValidateRange(0, 10)]
    [int] $LicenseRetryCount = 5,
    [ValidateRange(5, 300)]
    [int] $LicenseRetryDelaySeconds = 20
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$projectName = "fpga_product_csi_8ch_1g_lq144.gprj"
$outputBase = "fpga_product_csi_8ch_1g_lq144"
$topModule = "pb_stage_a_ides_stats_frame_csi_8ch_top_20260719"

function Write-JsonFile {
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [object] $Value
    )

    $json = $Value | ConvertTo-Json -Depth 12
    [System.IO.File]::WriteAllText(
        $Path,
        $json + [Environment]::NewLine,
        (New-Object System.Text.UTF8Encoding($false)))
}

function Write-AsciiLines {
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [string[]] $Lines
    )

    [System.IO.File]::WriteAllLines($Path, $Lines, [System.Text.Encoding]::ASCII)
}

function Get-InputFiles {
    param([Parameter(Mandatory = $true)] [string] $ProjectPath)

    [xml] $projectXml = Get-Content -LiteralPath $ProjectPath -Raw
    $projectDirectory = Split-Path -Parent $ProjectPath
    $files = @($ProjectPath)
    foreach ($fileNode in $projectXml.Project.FileList.File) {
        if ([string] $fileNode.enable -ne "1") {
            continue
        }
        $resolved = [System.IO.Path]::GetFullPath(
            (Join-Path $projectDirectory ([string] $fileNode.path)))
        if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
            throw "Project input does not exist: $resolved"
        }
        $files += $resolved
    }
    return @($files | Select-Object -Unique)
}

function Get-InputManifest {
    param(
        [Parameter(Mandatory = $true)] [string] $RepositoryRoot,
        [Parameter(Mandatory = $true)] [string[]] $Files
    )

    $rootPrefix = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd('\') + '\'
    $records = @()
    foreach ($file in ($Files | Sort-Object)) {
        $fullPath = [System.IO.Path]::GetFullPath($file)
        if (-not $fullPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Input is outside repository: $fullPath"
        }
        $records += [pscustomobject][ordered]@{
            Path = $fullPath.Substring($rootPrefix.Length).Replace('\', '/')
            Bytes = [int64] (Get-Item -LiteralPath $fullPath).Length
            Sha256 = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
    return @($records)
}

function Copy-ProjectSnapshot {
    param(
        [Parameter(Mandatory = $true)] [string] $RepositoryRoot,
        [Parameter(Mandatory = $true)] [string] $SnapshotRoot,
        [Parameter(Mandatory = $true)] [string[]] $Files
    )

    $rootPrefix = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd('\') + '\'
    foreach ($file in $Files) {
        $fullPath = [System.IO.Path]::GetFullPath($file)
        $relative = $fullPath.Substring($rootPrefix.Length)
        $destination = Join-Path $SnapshotRoot $relative
        $destinationDirectory = Split-Path -Parent $destination
        New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null
        Copy-Item -LiteralPath $fullPath -Destination $destination -Force
    }
}

function Get-TimingResult {
    param([Parameter(Mandatory = $true)] [string] $TimingPath)

    $result = [ordered]@{
        SetupViolatedEndpoints = $null
        HoldViolatedEndpoints = $null
        WorstDetailedSlackNs = $null
        NegativeDetailedSlackCount = $null
    }
    if (-not (Test-Path -LiteralPath $TimingPath -PathType Leaf)) {
        return $result
    }

    $text = Get-Content -LiteralPath $TimingPath -Raw
    if ($text -match '<Numbers of Setup Violated Endpoints>:\s*(\d+)') {
        $result.SetupViolatedEndpoints = [int] $matches[1]
    }
    if ($text -match '<Numbers of Hold Violated Endpoints>:\s*(\d+)') {
        $result.HoldViolatedEndpoints = [int] $matches[1]
    }

    $slacks = @()
    foreach ($match in [regex]::Matches($text, '(?m)^Slack\s*:\s*(-?\d+(?:\.\d+)?)\s*$')) {
        $slacks += [double]::Parse(
            $match.Groups[1].Value,
            [System.Globalization.CultureInfo]::InvariantCulture)
    }
    if ($slacks.Count -gt 0) {
        $result.WorstDetailedSlackNs = [double] (($slacks | Measure-Object -Minimum).Minimum)
        $result.NegativeDetailedSlackCount = @($slacks | Where-Object { $_ -lt 0.0 }).Count
    }
    return $result
}

function Get-ResourceResult {
    param([Parameter(Mandatory = $true)] [string] $ReportPath)

    $result = [ordered]@{}
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf)) {
        return $result
    }
    foreach ($line in (Get-Content -LiteralPath $ReportPath)) {
        if ($line -match '^\s*(Logic|Register|CLS|BSRAM)\s*\|\s*(\d+)\s*/\s*(\d+)\s*\|\s*(\d+)%') {
            $key = $matches[1]
            $result[$key] = [ordered]@{
                Used = [int] $matches[2]
                Total = [int] $matches[3]
                Percent = [int] $matches[4]
            }
        }
    }
    return $result
}

if (-not (Test-Path -LiteralPath $gowin -PathType Leaf)) {
    throw "Gowin shell not found: $gowin"
}

$productDirectory = Split-Path -Parent $PSCommandPath
$repositoryRoot = [System.IO.Path]::GetFullPath((Join-Path $productDirectory '..\..'))
$sourceProject = Join-Path $productDirectory $projectName
$clockAudit = Join-Path $productDirectory 'scripts\assert_external_clock_sources.ps1'
& $clockAudit -ProjectPath $sourceProject
$inputFiles = Get-InputFiles -ProjectPath $sourceProject
$inputManifest = Get-InputManifest -RepositoryRoot $repositoryRoot -Files $inputFiles

if ([string]::IsNullOrWhiteSpace($RunId)) {
    $RunId = Get-Date -Format 'yyyyMMdd_HHmmss'
}
$reportRoot = Join-Path $repositoryRoot ".tmp\trigger_pnr_parallel\$RunId"
if (Test-Path -LiteralPath $reportRoot) {
    throw "Run directory already exists: $reportRoot"
}
New-Item -ItemType Directory -Path $reportRoot -Force | Out-Null
Write-JsonFile -Path (Join-Path $reportRoot 'input_manifest.json') -Value $inputManifest

$strategies = @(
    [pscustomobject][ordered]@{
        Name = 'place0_route1_baseline'
        ClockRouteOrder = 0
        ReplicateResources = 0
        PlaceOption = 0
        RouteOption = 1
        RouteMaxfan = 23
        RetrySkewSeconds = 0
    },
    [pscustomobject][ordered]@{
        Name = 'place1_route1_timing'
        ClockRouteOrder = 0
        ReplicateResources = 0
        PlaceOption = 1
        RouteOption = 1
        RouteMaxfan = 23
        RetrySkewSeconds = 7
    },
    [pscustomobject][ordered]@{
        Name = 'place0_route1_replicate9'
        ClockRouteOrder = 1
        ReplicateResources = 1
        PlaceOption = 0
        RouteOption = 1
        RouteMaxfan = 9
        RetrySkewSeconds = 14
    }
)

$pending = [System.Collections.Generic.Queue[object]]::new()
foreach ($strategy in $strategies) {
    $strategyRoot = Join-Path $reportRoot $strategy.Name
    $snapshotRoot = Join-Path $strategyRoot 'workspace'
    Copy-ProjectSnapshot `
        -RepositoryRoot $repositoryRoot `
        -SnapshotRoot $snapshotRoot `
        -Files $inputFiles

    $snapshotProduct = Join-Path $snapshotRoot 'integration\product_csi_8ch_1g_20260719'
    $runTcl = Join-Path $snapshotProduct 'run_strategy.tcl'
    Write-AsciiLines -Path $runTcl -Lines @(
        "open_project $projectName",
        'set_device -name GW1N-4B GW1N-LV4LQ144C6/I5',
        "set_option -top_module $topModule",
        "set_option -output_base_name $outputBase",
        'set_option -use_jtag_as_gpio 0',
        'set_option -use_sspi_as_gpio 1',
        'set_option -use_mspi_as_gpio 1',
        'set_option -timing_driven 1',
        "set_option -clock_route_order $($strategy.ClockRouteOrder)",
        "set_option -replicate_resources $($strategy.ReplicateResources)",
        "set_option -place_option $($strategy.PlaceOption)",
        "set_option -route_option $($strategy.RouteOption)",
        "set_option -route_maxfan $($strategy.RouteMaxfan)",
        'set_option -gen_text_timing_rpt 1',
        'run all',
        'exit'
    )
    Write-JsonFile -Path (Join-Path $strategyRoot 'strategy.json') -Value $strategy
    $pending.Enqueue([pscustomobject]@{
        Strategy = $strategy
        Root = $strategyRoot
        Product = $snapshotProduct
        RunTcl = $runTcl
    })
}

$worker = {
    param(
        [string] $StrategyName,
        [string] $Executable,
        [string] $ProductDirectory,
        [string] $StrategyRoot,
        [int] $RetryCount,
        [int] $RetryDelaySeconds,
        [int] $RetrySkewSeconds
    )

    $ErrorActionPreference = 'Continue'
    $env:QT_OPENGL = 'software'
    Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

    $attemptDirectory = Join-Path $StrategyRoot 'attempts'
    $userStateDirectory = Join-Path $StrategyRoot 'gowin_user_state'
    $localAppData = Join-Path $userStateDirectory 'LocalAppData'
    $appData = Join-Path $userStateDirectory 'AppData'
    $temp = Join-Path $userStateDirectory 'Temp'
    New-Item -ItemType Directory -Path $attemptDirectory -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $localAppData 'GowinSemi\IDE\cache') -Force | Out-Null
    New-Item -ItemType Directory -Path $appData -Force | Out-Null
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    $env:LOCALAPPDATA = $localAppData
    $env:APPDATA = $appData
    $env:TEMP = $temp
    $env:TMP = $temp

    $combinedLog = Join-Path $StrategyRoot 'gowin.log'
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText(
        $combinedLog,
        "strategy=$StrategyName`r`nstarted=$((Get-Date).ToString('o'))`r`n",
        $encoding)

    $attempt = 0
    $exitCode = -1
    $licenseFailure = $false
    $oldLocation = Get-Location
    try {
        Set-Location -LiteralPath $ProductDirectory
        while ($attempt -lt (1 + $RetryCount)) {
            $attempt++
            $lines = @()
            try {
                $lines = @(& $Executable 'run_strategy.tcl' 2>&1 | ForEach-Object { $_.ToString() })
                $exitCode = if ($null -eq $LASTEXITCODE) { -1 } else { [int] $LASTEXITCODE }
            } catch {
                $lines += $_.Exception.ToString()
                $exitCode = -1
            }

            $attemptLog = Join-Path $attemptDirectory ('gw_sh_attempt_{0:D2}.log' -f $attempt)
            [System.IO.File]::WriteAllLines($attemptLog, [string[]] $lines, $encoding)
            [System.IO.File]::AppendAllText(
                $combinedLog,
                "`r`n===== attempt $attempt exit=$exitCode =====`r`n" +
                    [string]::Join([Environment]::NewLine, [string[]] $lines) +
                    [Environment]::NewLine,
                $encoding)

            $attemptText = [string]::Join([Environment]::NewLine, [string[]] $lines)
            $licenseFailure = $attemptText -match
                'License verification failed|Server not responding|license.*failed|FlexNet|lmgrd|Checkout.*failed'
            if (($exitCode -eq 0) -and (-not $licenseFailure)) {
                break
            }
            if ($licenseFailure -and ($attempt -lt (1 + $RetryCount))) {
                Start-Sleep -Seconds ($RetryDelaySeconds + $RetrySkewSeconds)
                continue
            }
            break
        }
    } finally {
        Set-Location -LiteralPath $oldLocation.Path
    }

    [pscustomobject][ordered]@{
        Strategy = $StrategyName
        Attempts = $attempt
        ExitCode = $exitCode
        LicenseFailure = $licenseFailure
    }
}

$running = @()
$jobResults = @{}
while (($pending.Count -gt 0) -or ($running.Count -gt 0)) {
    while (($pending.Count -gt 0) -and ($running.Count -lt $MaxParallel)) {
        $item = $pending.Dequeue()
        $job = Start-Job -ScriptBlock $worker -ArgumentList @(
            $item.Strategy.Name,
            $gowin,
            $item.Product,
            $item.Root,
            $LicenseRetryCount,
            $LicenseRetryDelaySeconds,
            $item.Strategy.RetrySkewSeconds
        )
        $running += [pscustomobject]@{
            Item = $item
            Job = $job
        }
        Write-Host "Started $($item.Strategy.Name), job $($job.Id)"
    }

    $completedJob = Wait-Job -Job @($running | ForEach-Object { $_.Job }) -Any
    $entry = $running | Where-Object { $_.Job.Id -eq $completedJob.Id } | Select-Object -First 1
    $received = @(Receive-Job -Job $completedJob)
    $result = if ($received.Count -gt 0) {
        $received[-1]
    } else {
        [pscustomobject]@{
            Strategy = $entry.Item.Strategy.Name
            Attempts = 0
            ExitCode = -1
            LicenseFailure = $false
        }
    }
    $jobResults[[string] $result.Strategy] = $result
    Write-Host "Finished $($result.Strategy), exit $($result.ExitCode), attempts $($result.Attempts)"
    Remove-Job -Job $completedJob
    $running = @($running | Where-Object { $_.Job.Id -ne $completedJob.Id })
}

$results = @()
foreach ($strategy in $strategies) {
    $strategyRoot = Join-Path $reportRoot $strategy.Name
    $workerResult = $jobResults[$strategy.Name]
    $pnrDirectory = Join-Path $strategyRoot 'workspace\integration\product_csi_8ch_1g_20260719\impl\pnr'
    $timingPath = Join-Path $pnrDirectory "$outputBase.tr"
    $reportPath = Join-Path $pnrDirectory "$outputBase.rpt.txt"
    $bitstreamPath = Join-Path $pnrDirectory "$outputBase.fs"
    $netlistPath = Join-Path $strategyRoot (
        'workspace\integration\product_csi_8ch_1g_20260719\impl\gwsynthesis\' +
        "$outputBase.vg")
    $timing = Get-TimingResult -TimingPath $timingPath
    $resources = Get-ResourceResult -ReportPath $reportPath
    $clockAuditPassed = $false
    $clockAuditLog = Join-Path $strategyRoot 'clock_audit.log'
    if ($workerResult.ExitCode -eq 0 -and -not $workerResult.LicenseFailure) {
        try {
            $auditOutput = @(& $clockAudit `
                -ProjectPath (Join-Path $strategyRoot (
                    'workspace\integration\product_csi_8ch_1g_20260719\' +
                    $projectName)) `
                -NetlistPath $netlistPath `
                -PnrReportPath $reportPath 2>&1)
            $auditOutput | Set-Content -LiteralPath $clockAuditLog
            $clockAuditPassed = $true
        } catch {
            $_ | Out-String | Set-Content -LiteralPath $clockAuditLog
        }
    }
    $passed = (
        ($workerResult.ExitCode -eq 0) -and
        (-not $workerResult.LicenseFailure) -and
        $clockAuditPassed -and
        ($null -ne $timing.SetupViolatedEndpoints) -and
        ($timing.SetupViolatedEndpoints -eq 0) -and
        ($timing.HoldViolatedEndpoints -eq 0) -and
        ($null -ne $timing.NegativeDetailedSlackCount) -and
        ($timing.NegativeDetailedSlackCount -eq 0) -and
        (Test-Path -LiteralPath $bitstreamPath -PathType Leaf))
    $results += [pscustomobject][ordered]@{
        Strategy = $strategy.Name
        Passed = $passed
        ClockAuditPassed = $clockAuditPassed
        Worker = $workerResult
        Options = $strategy
        Timing = $timing
        Resources = $resources
        Bitstream = if (Test-Path -LiteralPath $bitstreamPath) {
            [ordered]@{
                Path = $bitstreamPath.Substring($reportRoot.Length + 1).Replace('\', '/')
                Bytes = [int64] (Get-Item -LiteralPath $bitstreamPath).Length
                Sha256 = (Get-FileHash -LiteralPath $bitstreamPath -Algorithm SHA256).Hash.ToLowerInvariant()
            }
        } else {
            $null
        }
    }
}

Write-JsonFile -Path (Join-Path $reportRoot 'summary.json') -Value $results
$results | Select-Object `
    Strategy,
    Passed,
    @{Name = 'SetupViolations'; Expression = { $_.Timing.SetupViolatedEndpoints }},
    @{Name = 'HoldViolations'; Expression = { $_.Timing.HoldViolatedEndpoints }},
    ClockAuditPassed,
    @{Name = 'WorstSlackNs'; Expression = { $_.Timing.WorstDetailedSlackNs }},
    @{Name = 'Logic'; Expression = { if ($_.Resources.Contains('Logic')) { $_.Resources.Logic.Used } }},
    @{Name = 'Register'; Expression = { if ($_.Resources.Contains('Register')) { $_.Resources.Register.Used } }},
    @{Name = 'CLS'; Expression = { if ($_.Resources.Contains('CLS')) { $_.Resources.CLS.Used } }},
    @{Name = 'BSRAM'; Expression = { if ($_.Resources.Contains('BSRAM')) { $_.Resources.BSRAM.Used } }} |
    Export-Csv -LiteralPath (Join-Path $reportRoot 'summary.csv') -NoTypeInformation -Encoding ASCII

$results | Format-Table `
    Strategy,
    Passed,
    @{Label = 'Setup'; Expression = { $_.Timing.SetupViolatedEndpoints }},
    @{Label = 'Hold'; Expression = { $_.Timing.HoldViolatedEndpoints }},
    @{Label = 'Worst(ns)'; Expression = { $_.Timing.WorstDetailedSlackNs }} `
    -AutoSize
Write-Host "Reports: $reportRoot"

if (@($results | Where-Object { $_.Passed }).Count -eq 0) {
    exit 2
}
