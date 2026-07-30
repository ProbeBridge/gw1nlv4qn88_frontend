param(
    [string] $PreparedVariantRoot = "",
    [switch] $ExternalTermination,
    [switch] $DynamicDelay,
    [switch] $EvenWidthFastPath,
    [switch] $RawIdesB8Align,
    [string] $SweepRoot = ""
)

$ErrorActionPreference = "Stop"
$variantRoot = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path (Join-Path $variantRoot "..\..\..\..")).Path
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$worker = Join-Path $PSScriptRoot `
    "run_pnr_variant_worker_1to16_9c.ps1"
$outputBase = "fpga_p4_dsi_crc25_mipiio_1to16_lv9"

foreach ($required in @($gowin, $worker)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Missing required file: $required"
    }
}

if ([string]::IsNullOrWhiteSpace($SweepRoot)) {
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $SweepRoot = "G:\agent_test_project\lv9_dsi_1to16_pnr_$stamp"
}
$sweepPath = [System.IO.Path]::GetFullPath($SweepRoot)
if (Test-Path -LiteralPath $sweepPath) {
    throw "Sweep output already exists: $sweepPath"
}
New-Item -ItemType Directory -Path $sweepPath | Out-Null

$variants = @(
    [pscustomobject]@{ Name = "p0_f4_r0_c0_rep0";  Place = 0; Fan = 4;  Route = 0; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p0_f5_r1_c0_rep0";  Place = 0; Fan = 5;  Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p0_f6_r1_c1_rep1";  Place = 0; Fan = 6;  Route = 1; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p0_f8_r0_c1_rep1";  Place = 0; Fan = 8;  Route = 0; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p0_f10_r1_c0_rep0"; Place = 0; Fan = 10; Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f4_r0_c0_rep0";  Place = 1; Fan = 4;  Route = 0; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f5_r1_c0_rep0";  Place = 1; Fan = 5;  Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p1_f6_r1_c1_rep1";  Place = 1; Fan = 6;  Route = 1; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p1_f8_r0_c1_rep1";  Place = 1; Fan = 8;  Route = 0; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p1_f10_r1_c0_rep0"; Place = 1; Fan = 10; Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f4_r0_c0_rep0";  Place = 2; Fan = 4;  Route = 0; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f5_r1_c0_rep0";  Place = 2; Fan = 5;  Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f6_r1_c1_rep1";  Place = 2; Fan = 6;  Route = 1; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p2_f8_r0_c1_rep1";  Place = 2; Fan = 8;  Route = 0; Clock = 1; Rep = 1 },
    [pscustomobject]@{ Name = "p2_f10_r1_c0_rep0"; Place = 2; Fan = 10; Route = 1; Clock = 0; Rep = 0 },
    [pscustomobject]@{ Name = "p2_f12_r1_c0_rep0"; Place = 2; Fan = 12; Route = 1; Clock = 0; Rep = 0 }
)

$sourceMap = [ordered]@{
    "mipi_rx_advance_mipiio_2lane_1to16.v" =
        (Join-Path $variantRoot "rtl\mipi_rx_advance_mipiio_2lane_1to16\mipi_rx_advance_mipiio_2lane_1to16.v")
    "pb_mipi_rx_advance_mipiio_1to16_compat_20260730.v" =
        (Join-Path $variantRoot "rtl\pb_mipi_rx_advance_mipiio_1to16_compat_20260730.v")
    "pb_spi_reg_bridge_20260711.v" =
        (Join-Path $repo "integration\product_stage_a_osr8_only_20260711\rtl\pb_spi_reg_bridge_20260711.v")
    "pb_dsi_rx_lp_hs_ctrl_20260721.v" =
        (Join-Path $repo "integration\p4_dsi_rx_probe_20260721\rtl\pb_dsi_rx_lp_hs_ctrl_20260721.v")
    "pb_dsi_raw_fmax_crc16_only_checker_20260722.v" =
        (Join-Path $repo "integration\p4_dsi_raw_fmax_20260721\variants\official_rx_crc16_125\pb_dsi_raw_fmax_crc16_only_checker_20260722.v")
    "pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v" =
        (Join-Path $variantRoot "rtl\pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v")
    "pb_dsi_crc16_profile_reg_bank_20260722.v" =
        (Join-Path $repo "integration\p4_dsi_raw_fmax_20260721\variants\official_rx_crc16_125\pb_dsi_crc16_profile_reg_bank_20260722.v")
    "pb_p4_dsi_raw_fmax_lq144_top_20260721.v" =
        (Join-Path $repo "integration\p4_dsi_raw_fmax_20260721\rtl\pb_p4_dsi_raw_fmax_lq144_top_20260721.v")
    "pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730.v" =
        (Join-Path $variantRoot "rtl\pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730.v")
}
if (-not [string]::IsNullOrWhiteSpace($PreparedVariantRoot)) {
    $preparedPath = [System.IO.Path]::GetFullPath($PreparedVariantRoot)
    $preparedMipiSource = Join-Path $preparedPath `
        "rtl\mipi_rx_advance_mipiio_2lane_1to16.v"
    if (-not (Test-Path -LiteralPath $preparedMipiSource -PathType Leaf)) {
        $preparedMipiSource = Join-Path $preparedPath `
            "rtl\mipi_rx_advance_mipiio_2lane_1to16\mipi_rx_advance_mipiio_2lane_1to16.v"
    }
    $sourceMap["mipi_rx_advance_mipiio_2lane_1to16.v"] =
        $preparedMipiSource
    foreach ($name in @(
        "pb_mipi_rx_advance_mipiio_1to16_compat_20260730.v",
        "pb_spi_reg_bridge_20260711.v",
        "pb_dsi_rx_lp_hs_ctrl_20260721.v",
        "pb_dsi_raw_fmax_crc16_only_checker_20260722.v",
        "pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v",
        "pb_dsi_crc16_profile_reg_bank_20260722.v",
        "pb_p4_dsi_raw_fmax_lq144_top_20260721.v",
        "pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730.v"
    )) {
        $sourceMap[$name] = Join-Path $preparedPath "rtl\$name"
    }
}
if ($DynamicDelay) {
    $dynamicController = Join-Path $repo `
        "integration\p4_dsi_rx_probe_20260721\rtl\pb_iodelay_dynamic_ctrl_2lane_20260721.v"
    if (-not [string]::IsNullOrWhiteSpace($PreparedVariantRoot)) {
        $preparedController = Join-Path $preparedPath `
            "rtl\pb_iodelay_dynamic_ctrl_2lane_20260721.v"
        if (Test-Path -LiteralPath $preparedController -PathType Leaf) {
            $dynamicController = $preparedController
        }
    }
    $sourceMap["pb_iodelay_dynamic_ctrl_2lane_20260721.v"] =
        $dynamicController
}
if ($RawIdesB8Align) {
    $rawAligner = Join-Path $variantRoot `
        "rtl\pb_dsi_b8_aligner_2lane_1to16_20260730.v"
    if (-not [string]::IsNullOrWhiteSpace($PreparedVariantRoot)) {
        $preparedAligner = Join-Path $preparedPath `
            "rtl\pb_dsi_b8_aligner_2lane_1to16_20260730.v"
        if (Test-Path -LiteralPath $preparedAligner -PathType Leaf) {
            $rawAligner = $preparedAligner
        }
    }
    $sourceMap["pb_dsi_b8_aligner_2lane_1to16_20260730.v"] =
        $rawAligner
}
foreach ($source in $sourceMap.Values) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Missing sweep source: $source"
    }
}

$cstSource = Join-Path $variantRoot `
    "constraints\p4_dsi_crc25_mipiio_1to16_lv9.cst"
$sdcSource = Join-Path $variantRoot `
    "constraints\p4_dsi_crc25_mipiio_1to16_lv9.sdc"
if (-not [string]::IsNullOrWhiteSpace($PreparedVariantRoot)) {
    $cstSource = Join-Path $preparedPath `
        "constraints\p4_dsi_crc25_mipiio_1to16_lv9.cst"
    $sdcSource = Join-Path $preparedPath `
        "constraints\p4_dsi_crc25_mipiio_1to16_lv9.sdc"
}
$launched = @()

foreach ($variant in $variants) {
    $dir = Join-Path $sweepPath $variant.Name
    $rtlDir = Join-Path $dir "rtl"
    $constraintDir = Join-Path $dir "constraints"
    New-Item -ItemType Directory -Path $dir, $rtlDir, $constraintDir |
        Out-Null
    foreach ($entry in $sourceMap.GetEnumerator()) {
        Copy-Item -LiteralPath $entry.Value `
            -Destination (Join-Path $rtlDir $entry.Key)
    }
    $selectorLines = @(
        '`define PB_DSI_RX_1TO16'
    )
    if ($ExternalTermination) {
        $selectorLines += '`define PB_DSI_EXTERNAL_TERM'
    }
    if ($DynamicDelay) {
        $selectorLines += '`define PB_DSI_DYNAMIC_DELAY'
    }
    if ($EvenWidthFastPath) {
        $selectorLines += '`define PB_DSI_EVEN_WIDTH_FASTPATH'
    }
    if ($RawIdesB8Align) {
        $selectorLines += '`define PB_DSI_RAW_IDES_B8_ALIGN'
    }
    $selectorLines += `
        '`include "pb_p4_dsi_raw_fmax_lq144_top_20260721.v"'
    $selector = ($selectorLines -join [Environment]::NewLine) +
        [Environment]::NewLine
    $selector | Set-Content -LiteralPath `
        (Join-Path $rtlDir "pb_p4_dsi_raw_fmax_1to16_select_20260730.v") `
        -Encoding ascii
    Copy-Item -LiteralPath $cstSource -Destination $constraintDir
    Copy-Item -LiteralPath $sdcSource -Destination $constraintDir

    $dynamicControllerFile = if ($DynamicDelay) {
        '        <File path="rtl/pb_iodelay_dynamic_ctrl_2lane_20260721.v" type="file.verilog" enable="1"/>'
    } else {
        ""
    }
    $rawAlignerFile = if ($RawIdesB8Align) {
        '        <File path="rtl/pb_dsi_b8_aligner_2lane_1to16_20260730.v" type="file.verilog" enable="1"/>'
    } else {
        ""
    }
    $gprj = @"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gowin-fpga-project>
<Project>
    <Template>FPGA</Template>
    <Version>5</Version>
    <Device name="GW1N-9C" pn="GW1N-LV9LQ144C6/I5">gw1n9c-017</Device>
    <FileList>
        <File path="rtl/mipi_rx_advance_mipiio_2lane_1to16.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_p4_dsi_raw_fmax_1to16_select_20260730.v" type="file.verilog" enable="1"/>
$rawAlignerFile
        <File path="rtl/pb_mipi_rx_advance_mipiio_1to16_compat_20260730.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_spi_reg_bridge_20260711.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_lp_hs_ctrl_20260721.v" type="file.verilog" enable="1"/>
$dynamicControllerFile
        <File path="rtl/pb_dsi_raw_fmax_crc16_only_checker_20260722.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_crc16_profile_reg_bank_20260722.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730.v" type="file.verilog" enable="1"/>
        <File path="constraints/p4_dsi_crc25_mipiio_1to16_lv9.cst" type="file.cst" enable="1"/>
        <File path="constraints/p4_dsi_crc25_mipiio_1to16_lv9.sdc" type="file.sdc" enable="1"/>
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
set_option -top_module pb_p4_dsi_crc25_mipiio_1to16_lv9_top_20260730
set_option -output_base_name $outputBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order $($variant.Clock)
set_option -replicate_resources $($variant.Rep)
set_option -place_option $($variant.Place)
set_option -route_option $($variant.Route)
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
    $wordViolations = 9999
    $wordFmax = 0.0
    $hsFmax = 0.0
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
        $wordViolationMatch = [regex]::Match(
            $timingText,
            "(?m)^\s*dsi_word_clk_target75\s+setup\s+-?[0-9.]+\s+(\d+)"
        )
        $wordFmaxMatch = [regex]::Match(
            $timingText,
            "(?m)^\s*\d+\s+dsi_word_clk_target75\s+[0-9.]+\(MHz\)\s+([0-9.]+)\(MHz\)"
        )
        $hsFmaxMatch = [regex]::Match(
            $timingText,
            "(?m)^\s*\d+\s+dsi_hs_clk_target600\s+[0-9.]+\(MHz\)\s+([0-9.]+)\(MHz\)"
        )
        $pinsAreMipi =
            $pinText -match "dsi_mipi_clk_p" -and
            ([regex]::Matches($pinText, "MIPI").Count -ge 6)

        if ($setupMatch.Success -and $holdMatch.Success -and
            $wordViolationMatch.Success -and $wordFmaxMatch.Success -and
            $pinsAreMipi) {
            $setup = [int]$setupMatch.Groups[1].Value
            $hold = [int]$holdMatch.Groups[1].Value
            $wordViolations =
                [int]$wordViolationMatch.Groups[1].Value
            $wordFmax = [double]$wordFmaxMatch.Groups[1].Value
            if ($hsFmaxMatch.Success) {
                $hsFmax = [double]$hsFmaxMatch.Groups[1].Value
            }
            $hash = (Get-FileHash -Algorithm SHA256 `
                -LiteralPath $bitstream).Hash.ToLowerInvariant()
            $status = if (($wordViolations -eq 0) -and
                          ($hold -eq 0)) {
                "WORD_PASS"
            } else {
                "TIMING_FAIL"
            }
        }
    }

    [pscustomobject]@{
        Variant = $variant.Name
        Status = $status
        Place = $variant.Place
        Route = $variant.Route
        Maxfan = $variant.Fan
        ClockRoute = $variant.Clock
        Replicate = $variant.Rep
        SetupViolations = $setup
        HoldViolations = $hold
        WordViolations = $wordViolations
        WordFmaxMHz = $wordFmax
        HsReportedFmaxMHz = $hsFmax
        SHA256 = $hash
        Directory = $dir
    }
}

$sorted = $results | Sort-Object `
    @{ Expression = {
        if ($_.Status -eq "WORD_PASS") { 0 }
        elseif ($_.Status -eq "TIMING_FAIL") { 1 }
        else { 2 }
    }; Ascending = $true }, `
    @{ Expression = "WordFmaxMHz"; Descending = $true }

$summary = Join-Path $sweepPath "summary.csv"
$sorted | Export-Csv -LiteralPath $summary -NoTypeInformation -Encoding UTF8
$sorted | Format-Table -AutoSize `
    Variant, Status, WordFmaxMHz, WordViolations, SetupViolations,
    HoldViolations
Write-Host "Summary: $summary"

if (-not ($results | Where-Object { $_.Status -eq "WORD_PASS" })) {
    exit 4
}
