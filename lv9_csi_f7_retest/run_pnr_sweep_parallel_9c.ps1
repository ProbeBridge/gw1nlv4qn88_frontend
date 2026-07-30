param(
    [string]$SweepRoot = "",
    [ValidateSet("baseline", "timing", "fine", "ultrafine")]
    [string]$VariantSet = "baseline",
    [switch]$SummarizeOnly
)

$ErrorActionPreference = "Stop"
$baseDir = $PSScriptRoot
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$worker = Join-Path $baseDir "run_pnr_variant_worker_9c.ps1"
$variantTcl = Join-Path $baseDir "run_pnr_variant_env_9c.tcl"
$outputBase = "fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap"

foreach ($required in @($gowin, $worker, $variantTcl)) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "Missing required file: $required"
    }
}

if ($SummarizeOnly -and [string]::IsNullOrWhiteSpace($SweepRoot)) {
    throw "-SweepRoot is required with -SummarizeOnly"
}
if (-not $SummarizeOnly -and [string]::IsNullOrWhiteSpace($SweepRoot)) {
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $SweepRoot = Join-Path $baseDir "pnr_sweeps\gw1n9c_$stamp"
}
$sweepPath = [System.IO.Path]::GetFullPath($SweepRoot)
if ($SummarizeOnly -and -not (Test-Path -LiteralPath $sweepPath)) {
    throw "Sweep output does not exist: $sweepPath"
}
if (-not $SummarizeOnly -and (Test-Path -LiteralPath $sweepPath)) {
    throw "Sweep output already exists: $sweepPath"
}
if (-not $SummarizeOnly) {
    New-Item -ItemType Directory -Path $sweepPath | Out-Null
}

if ($VariantSet -eq "baseline") {
    $variants = @(
        [pscustomobject]@{ Name = "p0_r1_f3";  Place = 0; Route = 1; Fan = 3;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f4";  Place = 0; Route = 1; Fan = 4;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f5";  Place = 0; Route = 1; Fan = 5;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f6";  Place = 0; Route = 1; Fan = 6;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f7";  Place = 0; Route = 1; Fan = 7;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f8";  Place = 0; Route = 1; Fan = 8;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f9";  Place = 0; Route = 1; Fan = 9;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p0_r1_f10"; Place = 0; Route = 1; Fan = 10; Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p1_r1_f5";  Place = 1; Route = 1; Fan = 5;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p1_r1_f6";  Place = 1; Route = 1; Fan = 6;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p2_r1_f5";  Place = 2; Route = 1; Fan = 5;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 },
        [pscustomobject]@{ Name = "p2_r1_f6";  Place = 2; Route = 1; Fan = 6;  Rep = 1; Hold = 0; Clock = 0; Period = 8.0 }
    )
} elseif ($VariantSet -eq "timing") {
    # The second set keeps the known-best route algorithm and disables hold
    # correction (there are no hold violations). A slightly tighter byte-clock
    # target is used only to steer placement; any winner is signed off again
    # against the original 8.000 ns constraint before programming.
    $variants = @(
        [pscustomobject]@{ Name = "t78_p0_f4_rep1_c0"; Place = 0; Route = 1; Fan = 4; Rep = 1; Hold = 0; Clock = 0; Period = 7.8 },
        [pscustomobject]@{ Name = "t78_p0_f5_rep1_c0"; Place = 0; Route = 1; Fan = 5; Rep = 1; Hold = 0; Clock = 0; Period = 7.8 },
        [pscustomobject]@{ Name = "t78_p2_f4_rep1_c0"; Place = 2; Route = 1; Fan = 4; Rep = 1; Hold = 0; Clock = 0; Period = 7.8 },
        [pscustomobject]@{ Name = "t78_p2_f5_rep1_c0"; Place = 2; Route = 1; Fan = 5; Rep = 1; Hold = 0; Clock = 0; Period = 7.8 },
        [pscustomobject]@{ Name = "t76_p0_f4_rep0_c0"; Place = 0; Route = 1; Fan = 4; Rep = 0; Hold = 0; Clock = 0; Period = 7.6 },
        [pscustomobject]@{ Name = "t76_p0_f5_rep0_c0"; Place = 0; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.6 },
        [pscustomobject]@{ Name = "t76_p2_f4_rep0_c0"; Place = 2; Route = 1; Fan = 4; Rep = 0; Hold = 0; Clock = 0; Period = 7.6 },
        [pscustomobject]@{ Name = "t76_p2_f5_rep0_c0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.6 },
        [pscustomobject]@{ Name = "t74_p0_f4_rep1_c1"; Place = 0; Route = 1; Fan = 4; Rep = 1; Hold = 0; Clock = 1; Period = 7.4 },
        [pscustomobject]@{ Name = "t74_p0_f5_rep1_c1"; Place = 0; Route = 1; Fan = 5; Rep = 1; Hold = 0; Clock = 1; Period = 7.4 },
        [pscustomobject]@{ Name = "t74_p2_f5_rep1_c1"; Place = 2; Route = 1; Fan = 5; Rep = 1; Hold = 0; Clock = 1; Period = 7.4 },
        [pscustomobject]@{ Name = "t74_p2_f6_rep1_c1"; Place = 2; Route = 1; Fan = 6; Rep = 1; Hold = 0; Clock = 1; Period = 7.4 }
    )
} elseif ($VariantSet -eq "fine") {
    # Fine search around the best result from the timing set:
    # place=2, route=1, maxfan=5, replicate=0, period=7.6 ns.
    $variants = @(
        [pscustomobject]@{ Name = "t745_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.45 },
        [pscustomobject]@{ Name = "t750_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.50 },
        [pscustomobject]@{ Name = "t755_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.55 },
        [pscustomobject]@{ Name = "t765_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.65 },
        [pscustomobject]@{ Name = "t770_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.70 },
        [pscustomobject]@{ Name = "t775_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.75 },
        [pscustomobject]@{ Name = "t785_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.85 },
        [pscustomobject]@{ Name = "t790_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5;  Rep = 0; Hold = 0; Clock = 0; Period = 7.90 },
        [pscustomobject]@{ Name = "t760_p2_f6_rep0"; Place = 2; Route = 1; Fan = 6;  Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f7_rep0"; Place = 2; Route = 1; Fan = 7;  Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f8_rep0"; Place = 2; Route = 1; Fan = 8;  Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f9_rep0"; Place = 2; Route = 1; Fan = 9;  Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f10_rep0"; Place = 2; Route = 1; Fan = 10; Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f12_rep0"; Place = 2; Route = 1; Fan = 12; Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f16_rep0"; Place = 2; Route = 1; Fan = 16; Rep = 0; Hold = 0; Clock = 0; Period = 7.60 },
        [pscustomobject]@{ Name = "t760_p2_f23_rep0"; Place = 2; Route = 1; Fan = 23; Rep = 0; Hold = 0; Clock = 0; Period = 7.60 }
    )
} else {
    # The fine set reached 123.957 MHz at 7.850 ns. Gowin placement changes
    # discontinuously with the requested period, so scan 16 nearby midpoints.
    $variants = @(
        [pscustomobject]@{ Name = "t7805_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.805 },
        [pscustomobject]@{ Name = "t7815_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.815 },
        [pscustomobject]@{ Name = "t7825_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.825 },
        [pscustomobject]@{ Name = "t7835_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.835 },
        [pscustomobject]@{ Name = "t7845_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.845 },
        [pscustomobject]@{ Name = "t7855_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.855 },
        [pscustomobject]@{ Name = "t7865_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.865 },
        [pscustomobject]@{ Name = "t7875_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.875 },
        [pscustomobject]@{ Name = "t7885_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.885 },
        [pscustomobject]@{ Name = "t7895_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.895 },
        [pscustomobject]@{ Name = "t7905_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.905 },
        [pscustomobject]@{ Name = "t7915_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.915 },
        [pscustomobject]@{ Name = "t7925_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.925 },
        [pscustomobject]@{ Name = "t7935_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.935 },
        [pscustomobject]@{ Name = "t7945_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.945 },
        [pscustomobject]@{ Name = "t7955_p2_f5_rep0"; Place = 2; Route = 1; Fan = 5; Rep = 0; Hold = 0; Clock = 0; Period = 7.955 }
    )
}

$sourceFiles = @(
    "$outputBase.gprj",
    "$outputBase.cst",
    "$outputBase.sdc",
    "pb_csi2_custom_packet_dphy_2lane_f7.v",
    "pb_csi2_custom_tx_shell_f7.v",
    "pb_csi2_f7_custom_2lane_1000m_sys_framegap_top.v"
)

$launched = @()
if ($SummarizeOnly) {
    foreach ($variant in $variants) {
        $launched += [pscustomobject]@{
            Variant = $variant
            Dir = Join-Path $sweepPath $variant.Name
            Process = $null
        }
    }
} else {
    foreach ($variant in $variants) {
        $variantDir = Join-Path $sweepPath $variant.Name
        New-Item -ItemType Directory -Path $variantDir | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $variantDir "common") |
            Out-Null

        foreach ($name in $sourceFiles) {
            Copy-Item -LiteralPath (Join-Path $baseDir $name) `
                -Destination (Join-Path $variantDir $name)
        }
        $variantSdc = Join-Path $variantDir "$outputBase.sdc"
        $periodText = $variant.Period.ToString(
            "0.000",
            [System.Globalization.CultureInfo]::InvariantCulture
        )
        $halfPeriodText = ($variant.Period / 2.0).ToString(
            "0.000",
            [System.Globalization.CultureInfo]::InvariantCulture
        )
        $sdcText = [System.IO.File]::ReadAllText($variantSdc)
        $newSdcText = $sdcText.Replace(
            "create_clock -name byteclk_125 -period 8.000 -waveform {0.000 4.000}",
            "create_clock -name byteclk_125 -period $periodText -waveform {0.000 $halfPeriodText}"
        )
        if ($newSdcText -eq $sdcText -and $variant.Period -ne 8.0) {
            throw "Could not set byteclk period in $variantSdc"
        }
        [System.IO.File]::WriteAllText($variantSdc, $newSdcText)
        Get-ChildItem -LiteralPath (Join-Path $baseDir "common") -File |
            Copy-Item -Destination (Join-Path $variantDir "common")
        Copy-Item -LiteralPath $variantTcl -Destination $variantDir

        $stdout = Join-Path $variantDir "worker.stdout.log"
        $stderr = Join-Path $variantDir "worker.stderr.log"
        $arguments = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", $worker,
            "-VariantDir", $variantDir,
            "-Gowin", $gowin,
            "-PlaceOption", [string]$variant.Place,
            "-RouteOption", [string]$variant.Route,
            "-RouteMaxfan", [string]$variant.Fan,
            "-ReplicateResources", [string]$variant.Rep,
            "-CorrectHold", [string]$variant.Hold,
            "-ClockRouteOrder", [string]$variant.Clock
        )
        $process = Start-Process -FilePath "powershell.exe" `
            -ArgumentList $arguments -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $launched += [pscustomobject]@{
            Variant = $variant
            Dir = $variantDir
            Process = $process
        }
    }
}

if (-not $SummarizeOnly) {
    foreach ($item in $launched) {
        $item.Process.WaitForExit()
    }
}

$results = foreach ($item in $launched) {
    $variant = $item.Variant
    $variantDir = $item.Dir
    $timing = Join-Path $variantDir "impl\pnr\$outputBase.tr"
    $bitstream = Join-Path $variantDir "impl\pnr\$outputBase.fs"
    $buildLog = Join-Path $variantDir "gw_sh.log"
    $logText = if (Test-Path -LiteralPath $buildLog) {
        Get-Content -LiteralPath $buildLog -Raw
    } else {
        ""
    }

    $status = "BUILD_FAIL"
    $setup = 9999
    $hold = 9999
    $worstSlack = [double]::NegativeInfinity
    $byteFmax = 0.0
    $hash = ""

    if ($logText -notmatch "(?m)^ERROR\s+\(" -and
        (Test-Path -LiteralPath $timing) -and
        (Test-Path -LiteralPath $bitstream)) {
        $timingText = Get-Content -LiteralPath $timing -Raw
        $setupMatch = [regex]::Match(
            $timingText,
            "<Numbers of Setup Violated Endpoints>:(\d+)"
        )
        $holdMatch = [regex]::Match(
            $timingText,
            "<Numbers of Hold Violated Endpoints>:(\d+)"
        )
        $slackMatches = [regex]::Matches(
            $timingText,
            "(?m)^Slack\s*:\s*(-?[0-9.]+)"
        )
        $fmaxMatch = [regex]::Match(
            $timingText,
            "(?m)^\s*\d+\s+byteclk_125\s+[0-9.]+\(MHz\)\s+([0-9.]+)\(MHz\)"
        )

        if ($setupMatch.Success -and $holdMatch.Success -and
            $slackMatches.Count -gt 0) {
            $setup = [int]$setupMatch.Groups[1].Value
            $hold = [int]$holdMatch.Groups[1].Value
            $slacks = @($slackMatches | ForEach-Object {
                [double]$_.Groups[1].Value
            })
            $worstSlack = ($slacks | Measure-Object -Minimum).Minimum
            if ($fmaxMatch.Success) {
                $byteFmax = [double]$fmaxMatch.Groups[1].Value
            }
            $hash = (Get-FileHash -Algorithm SHA256 `
                -LiteralPath $bitstream).Hash.ToLowerInvariant()
            $status = if ($setup -eq 0 -and $hold -eq 0) {
                "PASS"
            } else {
                "TIMING_FAIL"
            }
        }
    } elseif ($logText -match "unrouted nets") {
        $status = "UNROUTED"
    }

    [pscustomobject]@{
        Variant = $variant.Name
        Status = $status
        Place = $variant.Place
        Route = $variant.Route
        Maxfan = $variant.Fan
        Replicate = $variant.Rep
        ClockRouteOrder = $variant.Clock
        ConstraintPeriodNs = $variant.Period
        SetupViolations = $setup
        HoldViolations = $hold
        WorstSlackNs = $worstSlack
        ByteclkFmaxMHz = $byteFmax
        SHA256 = $hash
        Directory = $variantDir
    }
}

$sorted = $results | Sort-Object `
    @{ Expression = {
        if ($_.Status -eq "PASS") { 0 }
        elseif ($_.Status -eq "TIMING_FAIL") { 1 }
        else { 2 }
    }; Ascending = $true }, `
    @{ Expression = "SetupViolations"; Ascending = $true }, `
    @{ Expression = "WorstSlackNs"; Descending = $true }

$summary = Join-Path $sweepPath "summary.csv"
$sorted | Export-Csv -LiteralPath $summary -NoTypeInformation -Encoding UTF8
$sorted | Format-Table -AutoSize `
    Variant, Status, SetupViolations, HoldViolations, WorstSlackNs,
    ByteclkFmaxMHz
Write-Host "Summary: $summary"

if (-not ($results | Where-Object { $_.Status -eq "PASS" })) {
    exit 4
}
