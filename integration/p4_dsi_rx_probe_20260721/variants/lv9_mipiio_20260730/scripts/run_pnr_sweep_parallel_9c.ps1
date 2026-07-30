param(
    [string] $SweepRoot = ""
)

$ErrorActionPreference = "Stop"
$variantRoot = Split-Path -Parent $PSScriptRoot
$p4Root = (Resolve-Path (Join-Path $variantRoot "..\..")).Path
$integrationRoot = Split-Path -Parent $p4Root
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$worker = Join-Path $PSScriptRoot "run_pnr_variant_worker_9c.ps1"
$outputBase = "fpga_p4_dsi_rx_mipiio_lv9"

foreach ($required in @($gowin, $worker)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Missing required file: $required"
    }
}

if ([string]::IsNullOrWhiteSpace($SweepRoot)) {
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $SweepRoot = "G:\agent_test_project\lv9_dsi_rx_pnr_$stamp"
}
$sweepPath = [System.IO.Path]::GetFullPath($SweepRoot)
if (Test-Path -LiteralPath $sweepPath) {
    throw "Sweep output already exists: $sweepPath"
}
New-Item -ItemType Directory -Path $sweepPath | Out-Null

$variants = @(
    [pscustomobject]@{ Name = "p0_f4_rep0"; Place = 0; Fan = 4; Rep = 0 },
    [pscustomobject]@{ Name = "p0_f5_rep0"; Place = 0; Fan = 5; Rep = 0 },
    [pscustomobject]@{ Name = "p0_f6_rep0"; Place = 0; Fan = 6; Rep = 0 },
    [pscustomobject]@{ Name = "p0_f8_rep0"; Place = 0; Fan = 8; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f4_rep0"; Place = 1; Fan = 4; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f5_rep0"; Place = 1; Fan = 5; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f6_rep1"; Place = 1; Fan = 6; Rep = 1 },
    [pscustomobject]@{ Name = "p1_f8_rep1"; Place = 1; Fan = 8; Rep = 1 },
    [pscustomobject]@{ Name = "p2_f4_rep0"; Place = 2; Fan = 4; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f5_rep0"; Place = 2; Fan = 5; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f6_rep1"; Place = 2; Fan = 6; Rep = 1 },
    [pscustomobject]@{ Name = "p2_f8_rep1"; Place = 2; Fan = 8; Rep = 1 }
)

$sourceMap = [ordered]@{
    "mipi_rx_advance_mipiio_2lane.v" =
        (Join-Path $variantRoot "rtl\mipi_rx_advance_mipiio_2lane\mipi_rx_advance_mipiio_2lane.v")
    "pb_mipi_rx_advance_mipiio_compat_20260730.v" =
        (Join-Path $variantRoot "rtl\pb_mipi_rx_advance_mipiio_compat_20260730.v")
    "pb_p4_dsi_rx_mipiio_lv9_top_20260730.v" =
        (Join-Path $variantRoot "rtl\pb_p4_dsi_rx_mipiio_lv9_top_20260730.v")
    "pb_dsi_rx_lp_hs_ctrl_20260721.v" =
        (Join-Path $p4Root "rtl\pb_dsi_rx_lp_hs_ctrl_20260721.v")
    "pb_dsi_rx_monitor_20260721.v" =
        (Join-Path $p4Root "rtl\pb_dsi_rx_monitor_20260721.v")
    "pb_dsi_rx_trace_ram_20260721.v" =
        (Join-Path $p4Root "rtl\pb_dsi_rx_trace_ram_20260721.v")
    "pb_dsi_rx_reg_bank_20260721.v" =
        (Join-Path $p4Root "rtl\pb_dsi_rx_reg_bank_20260721.v")
    "pb_p4_dsi_rx_probe_lq144_top_20260721.v" =
        (Join-Path $p4Root "rtl\pb_p4_dsi_rx_probe_lq144_top_20260721.v")
    "pb_spi_reg_bridge_20260711.v" =
        (Join-Path $integrationRoot "product_stage_a_osr8_only_20260711\rtl\pb_spi_reg_bridge_20260711.v")
}
foreach ($source in $sourceMap.Values) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Missing sweep source: $source"
    }
}

$cstSource = Join-Path $variantRoot "constraints\p4_dsi_rx_mipiio_lv9.cst"
$sdcSource = Join-Path $variantRoot "constraints\p4_dsi_rx_mipiio_lv9.sdc"
$launched = @()

foreach ($variant in $variants) {
    $dir = Join-Path $sweepPath $variant.Name
    $rtlDir = Join-Path $dir "rtl"
    $constraintDir = Join-Path $dir "constraints"
    New-Item -ItemType Directory -Path $dir, $rtlDir, $constraintDir |
        Out-Null
    foreach ($entry in $sourceMap.GetEnumerator()) {
        Copy-Item -LiteralPath $entry.Value -Destination (Join-Path $rtlDir $entry.Key)
    }
    Copy-Item -LiteralPath $cstSource -Destination $constraintDir
    Copy-Item -LiteralPath $sdcSource -Destination $constraintDir

    $gprj = @"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gowin-fpga-project>
<Project>
    <Template>FPGA</Template>
    <Version>5</Version>
    <Device name="GW1N-9C" pn="GW1N-LV9LQ144C6/I5">gw1n9c-017</Device>
    <FileList>
        <File path="rtl/mipi_rx_advance_mipiio_2lane.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_mipi_rx_advance_mipiio_compat_20260730.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_spi_reg_bridge_20260711.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_lp_hs_ctrl_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_monitor_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_trace_ram_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_reg_bank_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_p4_dsi_rx_probe_lq144_top_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_p4_dsi_rx_mipiio_lv9_top_20260730.v" type="file.verilog" enable="1"/>
        <File path="constraints/p4_dsi_rx_mipiio_lv9.cst" type="file.cst" enable="1"/>
        <File path="constraints/p4_dsi_rx_mipiio_lv9.sdc" type="file.sdc" enable="1"/>
    </FileList>
</Project>
"@
    [System.IO.File]::WriteAllText(
        (Join-Path $dir "$outputBase.gprj"),
        $gprj
    )

    $tcl = @"
open_project $outputBase.gprj
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
set_option -top_module pb_p4_dsi_rx_mipiio_lv9_top_20260730
set_option -output_base_name $outputBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order 0
set_option -replicate_resources $($variant.Rep)
set_option -place_option $($variant.Place)
set_option -route_option 1
set_option -route_maxfan $($variant.Fan)
set_option -correct_hold_violation 0
set_option -gen_text_timing_rpt 1
run all
exit
"@
    [System.IO.File]::WriteAllText((Join-Path $dir "run.tcl"), $tcl)

    $stdout = Join-Path $dir "worker.stdout.log"
    $stderr = Join-Path $dir "worker.stderr.log"
    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $worker,
        "-VariantDir", $dir,
        "-Gowin", $gowin
    )
    $process = Start-Process -FilePath "powershell.exe" `
        -ArgumentList $arguments -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $launched += [pscustomobject]@{
        Variant = $variant
        Dir = $dir
        Process = $process
    }
}

foreach ($item in $launched) {
    $item.Process.WaitForExit()
}

$results = foreach ($item in $launched) {
    $variant = $item.Variant
    $dir = $item.Dir
    $timing = Join-Path $dir "impl\pnr\$outputBase.tr"
    $bitstream = Join-Path $dir "impl\pnr\$outputBase.fs"
    $pin = Join-Path $dir "impl\pnr\$outputBase.pin.html"
    $buildLog = Join-Path $dir "gw_sh.log"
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
        (Test-Path -LiteralPath $bitstream) -and
        (Test-Path -LiteralPath $pin)) {
        $timingText = Get-Content -LiteralPath $timing -Raw
        $pinText = Get-Content -LiteralPath $pin -Raw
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
            "(?m)^\s*\d+\s+dsi_byte_clk_margin13\s+[0-9.]+\(MHz\)\s+([0-9.]+)\(MHz\)"
        )
        $pinsAreMipi =
            $pinText -match "dsi_mipi_clk_p" -and
            ([regex]::Matches($pinText, "MIPI").Count -ge 6)

        if ($setupMatch.Success -and $holdMatch.Success -and
            $slackMatches.Count -gt 0 -and $pinsAreMipi) {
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
    }

    [pscustomobject]@{
        Variant = $variant.Name
        Status = $status
        Place = $variant.Place
        Route = 1
        Maxfan = $variant.Fan
        Replicate = $variant.Rep
        SetupViolations = $setup
        HoldViolations = $hold
        WorstSlackNs = $worstSlack
        ByteclkFmaxMHz = $byteFmax
        SHA256 = $hash
        Directory = $dir
    }
}

$sorted = $results | Sort-Object `
    @{ Expression = {
        if ($_.Status -eq "PASS") { 0 }
        elseif ($_.Status -eq "TIMING_FAIL") { 1 }
        else { 2 }
    }; Ascending = $true }, `
    @{ Expression = "WorstSlackNs"; Descending = $true }

$summary = Join-Path $sweepPath "summary.csv"
$sorted | Export-Csv -LiteralPath $summary -NoTypeInformation -Encoding UTF8
$sorted | Format-Table -AutoSize `
    Variant, Status, WorstSlackNs, ByteclkFmaxMHz, SetupViolations,
    HoldViolations
Write-Host "Summary: $summary"

if (-not ($results | Where-Object { $_.Status -eq "PASS" })) {
    exit 4
}
