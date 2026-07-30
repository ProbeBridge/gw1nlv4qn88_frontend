param(
    [int[]] $Taps = @(0, 4, 8, 12, 16, 20, 24, 28),
    [int[]] $Data0Taps = @(),
    [int[]] $Data1Taps = @(),
    [switch] $ExternalTermination,
    [string] $SweepRoot = ""
)

$ErrorActionPreference = "Stop"
$variantRoot = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path (Join-Path $variantRoot "..\..\..\..")).Path
$generator = Join-Path $PSScriptRoot `
    "generate_mipi_rx_advance_mipiio_2lane_1to16.ps1"
$worker = Join-Path $PSScriptRoot `
    "run_pnr_variant_worker_1to16_9c.ps1"
$gowin = "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe"
$outputBase = "fpga_p4_dsi_crc25_mipiio_1to16_lv9"

foreach ($required in @($generator, $worker, $gowin)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Missing required file: $required"
    }
}
if (($Data0Taps.Count -eq 0) -xor ($Data1Taps.Count -eq 0)) {
    throw "Data0Taps and Data1Taps must be provided together"
}
$pairMode = $Data0Taps.Count -ne 0
if ($pairMode) {
    $delayPairs = foreach ($data0Tap in $Data0Taps) {
        foreach ($data1Tap in $Data1Taps) {
            [pscustomobject]@{
                Data0Tap = $data0Tap
                Data1Tap = $data1Tap
            }
        }
    }
} else {
    $delayPairs = foreach ($tap in $Taps) {
        [pscustomobject]@{
            Data0Tap = $tap
            Data1Tap = $tap
        }
    }
}
if ($delayPairs.Count -gt 16) {
    throw "At most 16 IODELAY variants may run in parallel"
}
foreach ($pair in $delayPairs) {
    foreach ($tap in @($pair.Data0Tap, $pair.Data1Tap)) {
        if ($tap -lt 0 -or $tap -gt 127) {
            throw "IODELAY tap outside 0..127: $tap"
        }
    }
}

if ([string]::IsNullOrWhiteSpace($SweepRoot)) {
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $SweepRoot = "G:\agent_test_project\lv9_dsi_1to16_iodelay_$stamp"
}
$sweepPath = [System.IO.Path]::GetFullPath($SweepRoot)
if (Test-Path -LiteralPath $sweepPath) {
    throw "Sweep output already exists: $sweepPath"
}
New-Item -ItemType Directory -Path $sweepPath | Out-Null

$sourceMap = [ordered]@{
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
foreach ($source in $sourceMap.Values) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Missing sweep source: $source"
    }
}

$cstSource = Join-Path $variantRoot `
    "constraints\p4_dsi_crc25_mipiio_1to16_lv9.cst"
$sdcSource = Join-Path $variantRoot `
    "constraints\p4_dsi_crc25_mipiio_1to16_lv9.sdc"
$prepared = @()

foreach ($pair in $delayPairs) {
    $name = if ($pairMode) {
        "d0{0:d3}_d1{1:d3}" -f $pair.Data0Tap, $pair.Data1Tap
    } else {
        "d{0:d3}" -f $pair.Data0Tap
    }
    $dir = Join-Path $sweepPath $name
    $rtlDir = Join-Path $dir "rtl"
    $constraintDir = Join-Path $dir "constraints"
    $ipWorkDir = Join-Path $dir ".ip_generate"
    New-Item -ItemType Directory -Path $dir, $rtlDir, $constraintDir |
        Out-Null

    & $generator -Data0Delay $pair.Data0Tap `
        -Data1Delay $pair.Data1Tap `
        -OutputRoot $rtlDir -WorkDir $ipWorkDir
    if ($LASTEXITCODE -ne 0) {
        throw "MIPI RX IP generation failed for taps $($pair.Data0Tap)/$($pair.Data1Tap)"
    }

    foreach ($entry in $sourceMap.GetEnumerator()) {
        Copy-Item -LiteralPath $entry.Value `
            -Destination (Join-Path $rtlDir $entry.Key)
    }
    $selector = if ($ExternalTermination) {
@'
`define PB_DSI_RX_1TO16
`define PB_DSI_EXTERNAL_TERM
`include "pb_p4_dsi_raw_fmax_lq144_top_20260721.v"
'@
    } else {
@'
`define PB_DSI_RX_1TO16
`include "pb_p4_dsi_raw_fmax_lq144_top_20260721.v"
'@
    }
    $selector | Set-Content -LiteralPath `
        (Join-Path $rtlDir "pb_p4_dsi_raw_fmax_1to16_select_20260730.v") `
        -Encoding ascii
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
        <File path="rtl/mipi_rx_advance_mipiio_2lane_1to16/mipi_rx_advance_mipiio_2lane_1to16.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_mipi_rx_advance_mipiio_1to16_compat_20260730.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_spi_reg_bridge_20260711.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_rx_lp_hs_ctrl_20260721.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_raw_fmax_crc16_only_checker_20260722.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_raw_fmax_crc16_checker_1to16_20260730.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_dsi_crc16_profile_reg_bank_20260722.v" type="file.verilog" enable="1"/>
        <File path="rtl/pb_p4_dsi_raw_fmax_1to16_select_20260730.v" type="file.verilog" enable="1"/>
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
set_option -clock_route_order 1
set_option -replicate_resources 1
set_option -place_option 2
set_option -route_option 0
set_option -route_maxfan 8
set_option -correct_hold_violation 0
set_option -gen_text_timing_rpt 1
run all
exit
"@
    [System.IO.File]::WriteAllText((Join-Path $dir "run.tcl"), $tcl)
    $prepared += [pscustomobject]@{
        Name = $name
        Data0Tap = $pair.Data0Tap
        Data1Tap = $pair.Data1Tap
        Dir = $dir
    }
}

$launched = foreach ($item in $prepared) {
    $stdout = Join-Path $item.Dir "worker.stdout.log"
    $stderr = Join-Path $item.Dir "worker.stderr.log"
    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $worker,
        "-VariantDir", $item.Dir,
        "-Gowin", $gowin
    )
    $process = Start-Process -FilePath "powershell.exe" `
        -ArgumentList $arguments -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    [pscustomobject]@{
        Name = $item.Name
        Data0Tap = $item.Data0Tap
        Data1Tap = $item.Data1Tap
        Dir = $item.Dir
        Process = $process
    }
}

foreach ($item in $launched) {
    $item.Process.WaitForExit()
}

$results = foreach ($item in $launched) {
    $timing = Join-Path $item.Dir "impl\pnr\$outputBase.tr"
    $bitstream = Join-Path $item.Dir "impl\pnr\$outputBase.fs"
    $pin = Join-Path $item.Dir "impl\pnr\$outputBase.pin.html"
    $buildLog = Join-Path $item.Dir "gw_sh.log"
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
        $pinsAreMipi =
            $pinText -match "dsi_mipi_clk_p" -and
            ([regex]::Matches($pinText, "MIPI").Count -ge 6)

        if ($setupMatch.Success -and $holdMatch.Success -and
            $wordViolationMatch.Success -and $wordFmaxMatch.Success -and
            $pinsAreMipi) {
            $setup = [int]$setupMatch.Groups[1].Value
            $hold = [int]$holdMatch.Groups[1].Value
            $wordViolations = [int]$wordViolationMatch.Groups[1].Value
            $wordFmax = [double]$wordFmaxMatch.Groups[1].Value
            $hash = (Get-FileHash -Algorithm SHA256 `
                -LiteralPath $bitstream).Hash.ToLowerInvariant()
            $status = if (($wordViolations -eq 0) -and ($hold -eq 0)) {
                "WORD_PASS"
            } else {
                "TIMING_FAIL"
            }
        }
    }

    [pscustomobject]@{
        Variant = $item.Name
        Data0Tap = $item.Data0Tap
        Data1Tap = $item.Data1Tap
        Status = $status
        SetupViolations = $setup
        HoldViolations = $hold
        WordViolations = $wordViolations
        WordFmaxMHz = $wordFmax
        SHA256 = $hash
        Directory = $item.Dir
    }
}

$sorted = $results | Sort-Object Data0Tap, Data1Tap
$summary = Join-Path $sweepPath "summary.csv"
$sorted | Export-Csv -LiteralPath $summary -NoTypeInformation -Encoding UTF8
$sorted | Format-Table -AutoSize `
    Variant, Status, WordFmaxMHz, WordViolations, SetupViolations,
    HoldViolations
Write-Host "Summary: $summary"

if (-not ($results | Where-Object { $_.Status -eq "WORD_PASS" })) {
    exit 4
}
