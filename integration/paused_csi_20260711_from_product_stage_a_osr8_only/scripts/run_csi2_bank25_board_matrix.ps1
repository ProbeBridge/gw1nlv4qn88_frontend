param(
    [int[]]$Rates = @(100, 200, 400),
    [string[]]$Drives = @("1.25", "2.0", "2.5", "3.5"),
    [int[]]$BitSlips = @(0, 1, 2, 3, 4, 5, 6, 7),
    [int]$TimeoutMs = 1000,
    [int]$SettleMs = 1150,
    [int]$ReadyTimeoutMs = 750,
    [int]$ObserveMs = 50,
    [int]$Repeat = 1,
    [string]$PythonExe = "python",
    [string]$ProbeBridgeRoot = "D:\hbpn\probebridge",
    [string]$BitstreamOverride = "",
    [string]$ExpectedBuildIdOverride = "",
    [string]$VariantLabelOverride = "",
    [ValidateRange(1, 2)]
    [int]$P4DataLanes = 1,
    [ValidateRange(8, 32760)]
    [int]$P4HRes = 64,
    [ValidateRange(1, 4095)]
    [int]$P4VRes = 1,
    [ValidateSet(0, 1)]
    [int]$ExpectedHasHsync = 1,
    [ValidateRange(1, 4095)]
    [int]$ExpectedHadr = 8,
    [ValidateRange(1, 4095)]
    [int]$ExpectedVadr = 1,
    [ValidateRange(0, 2147483647)]
    [int]$ExpectedReceivedBytes = 64,
    [ValidatePattern('^0x[0-9a-fA-F]{8}$')]
    [string]$ExpectedChecksum = "0x6d3a0905",
    [ValidatePattern('^0x[0-9a-fA-F]{8}$')]
    [string]$ExpectedFirstWord = "0x03020100",
    [switch]$OfficialPacketizerResetGate,
    [ValidateSet(0x00, 0x08, 0x10, 0x18, 0x20, 0x28, 0x30, 0x38)]
    [int]$OfficialTxTransformMask = 0,
    [ValidateSet(0x00, 0x40, 0x80, 0xC0)]
    [int]$OfficialSotTimingMask = 0,
    [ValidateSet(20, 25)]
    [int]$PhyClockMHz = 20,
    [ValidateRange(0, 65535)]
    [int]$ExpectedHsBurstCount = 3,
    [ValidateRange(0, 65535)]
    [int]$ExpectedHsActiveCycles = 105,
    [ValidateRange(-1, 65535)]
    [int]$ExpectedHsSotB8Count = -1,
    [ValidateRange(0, 1500)]
    [int]$P4RateMbps = 0,
    [ValidateRange(-1, 63)]
    [int]$P4HsfreqOverride = -1,
    [switch]$Continuous,
    [switch]$SkipProgram,
    [switch]$ExtendedByteClockMetadata
)

$ErrorActionPreference = "Stop"

if ($SettleMs -le $TimeoutMs) {
    throw "SettleMs must be greater than TimeoutMs"
}
if ($ReadyTimeoutMs -le 0 -or $ReadyTimeoutMs -ge $TimeoutMs) {
    throw "ReadyTimeoutMs must be positive and less than TimeoutMs"
}
if ($ObserveMs -le 0 -or $ObserveMs -ge $SettleMs) {
    throw "ObserveMs must be positive and less than SettleMs"
}
if ($Repeat -lt 1) {
    throw "Repeat must be at least 1"
}
if (($P4HRes % 8) -ne 0) {
    throw "P4HRes must be divisible by 8"
}
$configuredFrameBytes = $P4HRes * $P4VRes
if ($ExpectedReceivedBytes -gt $configuredFrameBytes) {
    throw "ExpectedReceivedBytes must not exceed the configured frame size ($configuredFrameBytes bytes)"
}
$expectedChecksumNormalized = $ExpectedChecksum.ToLowerInvariant()
$expectedFirstWordNormalized = $ExpectedFirstWord.ToLowerInvariant()
if ($OfficialSotTimingMask -ne 0 -and -not $OfficialPacketizerResetGate) {
    throw "OfficialSotTimingMask requires OfficialPacketizerResetGate"
}
if ($OfficialSotTimingMask -ne 0 -and $OfficialTxTransformMask -ne 0) {
    throw "OfficialSotTimingMask requires OfficialTxTransformMask=0"
}
if (($OfficialPacketizerResetGate -or $OfficialTxTransformMask -ne 0 -or $OfficialSotTimingMask -ne 0) -and
    @($BitSlips | Where-Object { $_ -ne 0 }).Count -ne 0) {
    throw "Official packetizer controls use ctrl bits 2..7 and require BitSlips=0"
}
if ([string]::IsNullOrWhiteSpace($BitstreamOverride) -and
    ($OfficialPacketizerResetGate -or $OfficialTxTransformMask -ne 0 -or $OfficialSotTimingMask -ne 0) -and
    @($Rates | Where-Object { $_ -ne 200 }).Count -ne 0) {
    throw "Automatically selected official packetizer builds are available at 200 Mbps only"
}
if ($ExtendedByteClockMetadata -and
    (-not $OfficialPacketizerResetGate -or [string]::IsNullOrWhiteSpace($BitstreamOverride))) {
    throw "-ExtendedByteClockMetadata requires -OfficialPacketizerResetGate and -BitstreamOverride"
}
if ($OfficialPacketizerResetGate -and
    -not [string]::IsNullOrWhiteSpace($BitstreamOverride) -and
    -not $ExtendedByteClockMetadata) {
    $ratesRequiringExtendedByteClock = @($Rates | Where-Object { ($_ * 125) -gt 0xffff })
    if ($ratesRequiringExtendedByteClock.Count -ne 0) {
        throw "16-bit BYTECLK_KHZ metadata cannot represent rate(s) $($ratesRequiringExtendedByteClock -join ',') Mbps; use -ExtendedByteClockMetadata for custom builds that define SPI 0x29"
    }
}

$resetGateMask = if ($OfficialPacketizerResetGate) { 0x04 } else { 0x00 }
$idleControl = $resetGateMask -bor $OfficialTxTransformMask -bor $OfficialSotTimingMask
$dataInvertEnabled = ($OfficialTxTransformMask -band 0x08) -ne 0
$bitReverseEnabled = ($OfficialTxTransformMask -band 0x20) -ne 0
$defaultExpectedSotB8Count = if (-not $dataInvertEnabled -and -not $bitReverseEnabled) {
    3
} elseif (-not $dataInvertEnabled -and $bitReverseEnabled) {
    1
} else {
    0
}
$expectedSotB8Count = if ($ExpectedHsSotB8Count -ge 0) {
    $ExpectedHsSotB8Count
} else {
    $defaultExpectedSotB8Count
}

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$matrixDir = Join-Path $root "reports\csi_bank25_matrix_clockfix"
$reportDir = Join-Path $matrixDir "board"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

$runId = Get-Date -Format "yyyyMMdd_HHmmss"
$csvPath = Join-Path $reportDir "board_matrix_$runId.csv"
$logPath = Join-Path $reportDir "board_matrix_$runId.log"
$latestCsv = Join-Path $reportDir "board_matrix_latest.csv"
$latestLog = Join-Path $reportDir "board_matrix_latest.log"

$programmer = "C:\Users\felix\.codex\skills\openocd-program-gowin-sram\scripts\program_gowin_gw1n_ram_openocd.py"
$spiTool = Join-Path $ProbeBridgeRoot "code\hbprobe\tools\hbprobe_fpga_spi.py"
$csiTool = Join-Path $ProbeBridgeRoot "code\hbprobe\tools\hbprobe_csi_rx_smoke.py"
foreach ($path in @($programmer, $spiTool, $csiTool)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "required tool missing: $path" }
}

Set-Content -LiteralPath $logPath -Encoding utf8 -Value @(
    "CSI Bank1=2.5V corrected-clock board matrix",
    "run_id=$runId",
    "rates=$($Rates -join ',')",
    "drives_mA=$($Drives -join ',')",
    "bit_slips=$($BitSlips -join ',')",
    "timeout_ms=$TimeoutMs settle_ms=$SettleMs ready_timeout_ms=$ReadyTimeoutMs observe_ms=$ObserveMs repeat=$Repeat phy_clock_mhz=$PhyClockMHz p4_rate_override_mbps=$P4RateMbps p4_hsfreq_override=$P4HsfreqOverride p4_data_lanes=$P4DataLanes p4_resolution=${P4HRes}x${P4VRes} configured_frame_bytes=$configuredFrameBytes",
    "bitstream_override=$BitstreamOverride expected_build_id_override=$ExpectedBuildIdOverride variant_label_override=$VariantLabelOverride expected_hadr=$ExpectedHadr expected_vadr=$ExpectedVadr expected_has_hsync=$ExpectedHasHsync expected_received_bytes=$ExpectedReceivedBytes expected_checksum=$expectedChecksumNormalized expected_first_word=$expectedFirstWordNormalized continuous=$Continuous skip_program=$SkipProgram official_packetizer_reset_gate=$OfficialPacketizerResetGate extended_byte_clock_metadata=$ExtendedByteClockMetadata official_tx_transform_mask=0x$('{0:x2}' -f $OfficialTxTransformMask) official_sot_timing_mask=0x$('{0:x2}' -f $OfficialSotTimingMask) idle_control=0x$('{0:x2}' -f $idleControl) expected_hs_bursts=$ExpectedHsBurstCount expected_hs_active_cycles=$ExpectedHsActiveCycles expected_sot_b8_count=$expectedSotB8Count",
    "started=$((Get-Date).ToString('o'))"
)

function Add-RunLog {
    param([string]$Label, [string]$Text)
    Add-Content -LiteralPath $logPath -Encoding utf8 -Value @(
        "",
        "===== $Label at $((Get-Date).ToString('o')) =====",
        $Text
    )
}

function Invoke-PythonChecked {
    param(
        [string]$Label,
        [string]$Script,
        [string[]]$ToolArgs
    )

    $allArgs = @("-B", $Script) + $ToolArgs
    $savedPreference = $ErrorActionPreference
    $output = @()
    $exitCode = -1
    try {
        $ErrorActionPreference = "Continue"
        $output = @(& $PythonExe @allArgs 2>&1 | ForEach-Object { $_.ToString() })
        if ($null -ne $LASTEXITCODE) { $exitCode = [int]$LASTEXITCODE }
    } finally {
        $ErrorActionPreference = $savedPreference
    }

    $text = [string]::Join([Environment]::NewLine, [string[]]$output)
    Add-RunLog -Label $Label -Text $text
    if ($exitCode -ne 0) {
        throw "$Label failed with exit code $exitCode; see $logPath"
    }
    return $text
}

function Get-MatchValue {
    param(
        [string]$Text,
        [string]$Pattern,
        [string]$Default = ""
    )
    $match = [regex]::Match($Text, $Pattern)
    if ($match.Success) { return $match.Groups[1].Value }
    return $Default
}

function Invoke-SpiWrite {
    param([int]$Address, [int]$Value, [string]$Label)
    Invoke-PythonChecked -Label $Label -Script $spiTool -ToolArgs @(
        "write", ("0x{0:x2}" -f $Address), ("0x{0:x2}" -f $Value)
    ) | Out-Null
}

function Invoke-SpiReadByte {
    param([int]$Address, [string]$Label)
    $readText = Invoke-PythonChecked -Label $Label -Script $spiTool -ToolArgs @(
        "read", ("0x{0:x2}" -f $Address)
    )
    $hexValue = Get-MatchValue -Text $readText -Pattern 'read8 addr=0x[0-9a-fA-F]+ value=0x([0-9a-fA-F]{2})'
    if (-not $hexValue) { throw "$Label returned no byte value" }
    return [Convert]::ToInt32($hexValue, 16)
}

function Read-HsTelemetry {
    param([string]$Label)
    $burstLo = Invoke-SpiReadByte -Address 0x1a -Label "$Label burst low"
    $burstHi = Invoke-SpiReadByte -Address 0x1b -Label "$Label burst high"
    $cyclesLo = Invoke-SpiReadByte -Address 0x1c -Label "$Label cycles low"
    $cyclesHi = Invoke-SpiReadByte -Address 0x1d -Label "$Label cycles high"
    $b8Lo = Invoke-SpiReadByte -Address 0x1e -Label "$Label B8 low"
    $b8Hi = Invoke-SpiReadByte -Address 0x1f -Label "$Label B8 high"
    return [pscustomobject]@{
        BurstCount = $burstLo -bor ($burstHi -shl 8)
        ActiveCycles = $cyclesLo -bor ($cyclesHi -shl 8)
        SotB8Count = $b8Lo -bor ($b8Hi -shl 8)
    }
}

function Clear-HsTelemetry {
    param([string]$Label)
    Invoke-SpiWrite -Address 0x19 -Value 0x01 -Label "$Label request"
    for ($poll = 0; $poll -lt 20; $poll++) {
        Start-Sleep -Milliseconds 2
        $clearStatus = Invoke-SpiReadByte -Address 0x19 -Label "$Label status $poll"
        $telemetry = Read-HsTelemetry -Label "$Label verify $poll"
        if (($clearStatus -band 0x02) -eq 0 -and
            $telemetry.BurstCount -eq 0 -and
            $telemetry.ActiveCycles -eq 0 -and
            $telemetry.SotB8Count -eq 0) {
            return
        }
    }
    throw "$Label did not clear telemetry"
}

$expectedBuildIds = @{
    50 = "86"
    60 = "85"
    70 = "84"
    80 = "83"
    100 = "80"
    200 = "81"
    400 = "82"
}
function Get-P4TrmHsFreq {
    param([int]$RateMbps)

    $ranges = @(
        @(80, 89, 0x00), @(90, 99, 0x10), @(100, 109, 0x20),
        @(110, 129, 0x01), @(130, 139, 0x11), @(140, 149, 0x21),
        @(150, 169, 0x02), @(170, 179, 0x12), @(180, 199, 0x22),
        @(200, 219, 0x03), @(220, 239, 0x13), @(240, 249, 0x23),
        @(250, 269, 0x04), @(270, 299, 0x14), @(300, 329, 0x05),
        @(330, 359, 0x15), @(360, 399, 0x25), @(400, 449, 0x06),
        @(450, 499, 0x16), @(500, 549, 0x07), @(550, 599, 0x17),
        @(600, 649, 0x08), @(650, 699, 0x18), @(700, 749, 0x09),
        @(750, 799, 0x19), @(800, 849, 0x29), @(850, 899, 0x39),
        @(900, 949, 0x0a), @(950, 999, 0x1a), @(1000, 1049, 0x2a),
        @(1050, 1099, 0x3a), @(1100, 1149, 0x0b), @(1150, 1199, 0x1b),
        @(1200, 1249, 0x2b), @(1250, 1299, 0x3b), @(1300, 1349, 0x0c),
        @(1350, 1399, 0x1c), @(1400, 1449, 0x2c), @(1450, 1500, 0x3c)
    )
    foreach ($range in $ranges) {
        if ($RateMbps -ge $range[0] -and $RateMbps -le $range[1]) {
            return [int]$range[2]
        }
    }
    throw "unsupported P4 configured rate: $RateMbps"
}
$rows = [System.Collections.Generic.List[object]]::new()

try {
    foreach ($rate in $Rates) {
        if (-not $expectedBuildIds.ContainsKey($rate) -and
            [string]::IsNullOrWhiteSpace($BitstreamOverride)) {
            throw "unsupported rate without BitstreamOverride: $rate"
        }
        $p4Rate = if ($P4RateMbps -gt 0) { $P4RateMbps } else { $rate }
        $p4TrmHsFreq = Get-P4TrmHsFreq -RateMbps $p4Rate
        $p4AppliedHsFreq = if ($P4HsfreqOverride -ge 0) { $P4HsfreqOverride } else { $p4TrmHsFreq }
        $p4HsFreqArg = if ($P4HsfreqOverride -ge 0) { "0x{0:x2}" -f $P4HsfreqOverride } else { "trm" }
        $expectedP4HsFreq = "{0:x2}" -f $p4AppliedHsFreq
        if ($rate -lt 80 -and $P4RateMbps -eq 0) {
            throw "TX rates below 80 Mbps require an explicit supported -P4RateMbps override"
        }
        foreach ($drive in $Drives) {
            if ($drive -notin @("1.25", "2.0", "2.5", "3.5")) {
                throw "unsupported drive: $drive"
            }

            $tag = $drive.Replace('.', 'p')
            $variant = "r${rate}_d${tag}"
            if ($VariantLabelOverride) { $variant = $VariantLabelOverride }
            $base = Join-Path $matrixDir "build_$variant\impl\pnr\fpga_csi2_bank25_$variant"
            $bitstream = "$base.fs"
            $expectedBuildId = if ($expectedBuildIds.ContainsKey($rate)) {
                $expectedBuildIds[$rate]
            } else {
                ""
            }
            if ($BitstreamOverride) {
                $bitstream = (Resolve-Path -LiteralPath $BitstreamOverride).Path
                if (-not $ExpectedBuildIdOverride) {
                    throw "ExpectedBuildIdOverride is required with BitstreamOverride"
                }
                $expectedBuildId = $ExpectedBuildIdOverride.TrimStart('0', 'x').ToLowerInvariant()
            }
            if (-not (Test-Path -LiteralPath $bitstream)) { throw "bitstream missing: $bitstream" }

            if ($SkipProgram) {
                Write-Host "SKIP PROGRAM tx_rate=$rate Mbps p4_rate=$p4Rate Mbps drive=$drive mA"
                Add-RunLog -Label "program $variant skipped" -Text "Using the currently loaded FPGA image; SPI metadata verification follows."
            } else {
                Write-Host "PROGRAM tx_rate=$rate Mbps p4_rate=$p4Rate Mbps drive=$drive mA"
                $programOutput = Invoke-PythonChecked -Label "program $variant" -Script $programmer -ToolArgs @($bitstream)
                if ($programOutput -notmatch '0x1100381b' -or $programOutput -notmatch '0x0001f020') {
                    throw "program verification markers missing for $variant"
                }
            }

            Invoke-PythonChecked -Label "SPI config $variant" -Script $spiTool -ToolArgs @(
                "config", "--clock", "1000000", "--mode", "0"
            ) | Out-Null
            $magicText = Invoke-PythonChecked -Label "SPI magic $variant" -Script $spiTool -ToolArgs @("read", "0x00")
            $buildText = Invoke-PythonChecked -Label "SPI build $variant" -Script $spiTool -ToolArgs @("read", "0x01")
            $magic = Get-MatchValue -Text $magicText -Pattern 'read8 addr=0x00000000 value=0x([0-9a-fA-F]{2})'
            $buildId = Get-MatchValue -Text $buildText -Pattern 'read8 addr=0x00000001 value=0x([0-9a-fA-F]{2})'
            if ($magic.ToLowerInvariant() -ne "c7") { throw "bad FPGA magic for ${variant}: $magic" }
            if ($buildId.ToLowerInvariant() -ne $expectedBuildId) {
                throw "bad FPGA build ID for ${variant}: $buildId"
            }
            $fpgaByteClockMHz = ""
            $fpgaByteClockKHz = ""
            $fpgaByteClockMetadataBits = ""
            $fpgaRateMbps = ""
            if ($OfficialPacketizerResetGate) {
                if ($BitstreamOverride) {
                    $fpgaRateLo = Invoke-SpiReadByte -Address 0x20 -Label "SPI rate low $variant"
                    $fpgaRateHi = Invoke-SpiReadByte -Address 0x21 -Label "SPI rate high $variant"
                    $fpgaByteClockKHzLo = Invoke-SpiReadByte -Address 0x22 -Label "SPI byte clock low $variant"
                    $fpgaByteClockKHzHi = Invoke-SpiReadByte -Address 0x23 -Label "SPI byte clock high $variant"
                    $fpgaByteClockKHzUpper = if ($ExtendedByteClockMetadata) {
                        Invoke-SpiReadByte -Address 0x29 -Label "SPI byte clock upper $variant"
                    } else {
                        0
                    }
                    $fpgaRateMbps = $fpgaRateLo -bor ($fpgaRateHi -shl 8)
                    $fpgaByteClockKHz = $fpgaByteClockKHzLo -bor
                        ($fpgaByteClockKHzHi -shl 8) -bor
                        ($fpgaByteClockKHzUpper -shl 16)
                    $fpgaByteClockMetadataBits = if ($ExtendedByteClockMetadata) { 24 } else { 16 }
                    $expectedByteClockKHz = $rate * 125
                    if ($fpgaByteClockKHz -ne $expectedByteClockKHz -or $fpgaRateMbps -ne $rate) {
                        throw "official FPGA metadata mismatch for ${variant}: byteclk=${fpgaByteClockKHz}kHz (${fpgaByteClockMetadataBits}-bit) rate=${fpgaRateMbps}Mbps"
                    }
                    $fpgaByteClockMHz = $fpgaByteClockKHz / 1000.0
                } else {
                    $fpgaByteClockMHz = Invoke-SpiReadByte -Address 0x12 -Label "SPI byte clock $variant"
                    $fpgaRateMbps = Invoke-SpiReadByte -Address 0x15 -Label "SPI rate $variant"
                    if ($fpgaByteClockMHz -ne 25 -or $fpgaRateMbps -ne 200) {
                        throw "official FPGA metadata mismatch for ${variant}: byteclk=${fpgaByteClockMHz}MHz rate=${fpgaRateMbps}Mbps"
                    }
                }
            }

            Invoke-SpiWrite -Address 0x10 -Value $idleControl -Label "TX disable before $variant"
            $configText = Invoke-PythonChecked -Label "CSI config $variant" -Script $csiTool -ToolArgs @(
                "config", "--rate", "$p4Rate", "--lanes", "$P4DataLanes", "--h-res", "$P4HRes", "--v-res", "$P4VRes", "--hsfreq", "$p4HsFreqArg", "--phy-clock", "$PhyClockMHz"
            )
            if ($configText -notmatch "lanes=$P4DataLanes rate=${p4Rate}Mbps res=${P4HRes}x${P4VRes} frame_bytes=$configuredFrameBytes") {
                throw "P4 CSI configuration readback mismatch for $variant"
            }

            for ($iteration = 1; $iteration -le $Repeat; $iteration++) {
                foreach ($bitSlip in $BitSlips) {
                    if ($bitSlip -lt 0 -or $bitSlip -gt 7) { throw "unsupported bit slip: $bitSlip" }
                    $sample = "$variant slip=$bitSlip repeat=$iteration"
                    Write-Host "TEST $sample"
                    Invoke-SpiWrite -Address 0x10 -Value $idleControl -Label "TX idle $sample"
                    if ($OfficialPacketizerResetGate) {
                        Clear-HsTelemetry -Label "telemetry clear $sample"
                    }
                    $startText = Invoke-PythonChecked -Label "CSI start $sample" -Script $csiTool -ToolArgs @(
                        "start", "--timeout-ms", "$TimeoutMs"
                    )
                    if ($startText -notmatch 'active=1') {
                        throw "P4 CSI receiver did not enter active state for $sample"
                    }

                    $readyText = $startText
                    $readyPolls = 0
                    $readyDeadline = (Get-Date).AddMilliseconds($ReadyTimeoutMs)
                    while (
                        $readyText -notmatch 'csi_rx: state=running active=1' -or
                        $readyText -notmatch 'bridge: csi_en=0x00000001' -or
                        $readyText -notmatch "frame_cfg=.*\(hadr=$ExpectedHadr vadr=$ExpectedVadr has_hsync=$ExpectedHasHsync" -or
                        $readyText -notmatch "phy_dbg:.*applied=0x$expectedP4HsFreq"
                    ) {
                        if ((Get-Date) -ge $readyDeadline) {
                            throw "P4 CSI receiver was not fully ready within ${ReadyTimeoutMs}ms for $sample"
                        }
                        Start-Sleep -Milliseconds 20
                        $readyPolls++
                        $readyText = Invoke-PythonChecked -Label "CSI ready poll $readyPolls $sample" -Script $csiTool -ToolArgs @("status")
                    }

                    $controlBase = if ($Continuous) { 0x01 } else { 0x03 }
                    $control = $controlBase -bor ($bitSlip -shl 2) -bor $idleControl
                    Invoke-SpiWrite -Address 0x10 -Value $control -Label "TX trigger $sample"
                    Start-Sleep -Milliseconds $ObserveMs
                    $liveStatus = Invoke-PythonChecked -Label "CSI live status $sample" -Script $csiTool -ToolArgs @("status")
                    Start-Sleep -Milliseconds ($SettleMs - $ObserveMs)
                    $status = Invoke-PythonChecked -Label "CSI status $sample" -Script $csiTool -ToolArgs @("status")
                    Invoke-SpiWrite -Address 0x10 -Value $idleControl -Label "TX disable $sample"
                    $telemetry = [pscustomobject]@{ BurstCount = ""; ActiveCycles = ""; SotB8Count = "" }
                    if ($OfficialPacketizerResetGate) {
                        $telemetry = Read-HsTelemetry -Label "telemetry result $sample"
                        if (-not $Continuous -and
                            ($telemetry.BurstCount -ne $ExpectedHsBurstCount -or
                             $telemetry.ActiveCycles -ne $ExpectedHsActiveCycles -or
                             $telemetry.SotB8Count -ne $expectedSotB8Count)) {
                            throw "unexpected official packetizer telemetry for ${sample}: bursts=$($telemetry.BurstCount) cycles=$($telemetry.ActiveCycles) B8=$($telemetry.SotB8Count)"
                        }
                    }

                    $transDone = Get-MatchValue $status 'rx:.*?trans_done=(\d+)'
                    $received = Get-MatchValue $status 'rx:.*?received=(\d+)'
                    $checksum = Get-MatchValue $status 'rx:.*?checksum=(0x[0-9a-fA-F]+)'
                    $firstWord = Get-MatchValue $status 'rx:.*?first_word=(0x[0-9a-fA-F]+)'
                    $phyFatal = Get-MatchValue $status 'host_int:.*?phy_fatal=(0x[0-9a-fA-F]+)'
                    $pktFatal = Get-MatchValue $status 'host_int:.*?pkt_fatal=(0x[0-9a-fA-F]+)'
                    $phyInt = Get-MatchValue $status 'host_int:.*?phy=(0x[0-9a-fA-F]+)'
                    $boundaryInt = Get-MatchValue $status 'host_int:.*?bndry=(0x[0-9a-fA-F]+)'
                    $sequenceInt = Get-MatchValue $status 'host_int:.*?seq=(0x[0-9a-fA-F]+)'
                    $frameCrc = Get-MatchValue $status 'host_crc:.*?frame=(0x[0-9a-fA-F]+)'
                    $payloadCrc = Get-MatchValue $status 'host_crc:.*?payload=(0x[0-9a-fA-F]+)'
                    $dataId = Get-MatchValue $status 'host_crc:.*?data_id=(0x[0-9a-fA-F]+)'
                    $eccCorrected = Get-MatchValue $status 'host_crc:.*?ecc_corrected=(0x[0-9a-fA-F]+)'
                    $pass = (
                        $transDone -eq "1" -and $received -eq "$ExpectedReceivedBytes" -and
                        $checksum.ToLowerInvariant() -eq $expectedChecksumNormalized -and
                        $firstWord.ToLowerInvariant() -eq $expectedFirstWordNormalized -and
                        $phyFatal -eq "0x00000000" -and $pktFatal -eq "0x00000000" -and
                        $phyInt -eq "0x00000000" -and $boundaryInt -eq "0x00000000" -and
                        $sequenceInt -eq "0x00000000" -and $frameCrc -eq "0x00000000" -and
                        $payloadCrc -eq "0x00000000" -and $dataId -eq "0x00000000" -and
                        $eccCorrected -eq "0x00000000"
                    )

                    $rows.Add([pscustomobject][ordered]@{
                        Timestamp = (Get-Date).ToString('o')
                        Variant = $variant
                        RateMbps = $rate
                        P4RateMbps = $p4Rate
                        P4DataLanes = $P4DataLanes
                        P4HRes = $P4HRes
                        P4VRes = $P4VRes
                        ConfiguredFrameBytes = $configuredFrameBytes
                        ExpectedHadr = $ExpectedHadr
                        ExpectedVadr = $ExpectedVadr
                        ExpectedHasHsync = $ExpectedHasHsync
                        ExpectedReceivedBytes = $ExpectedReceivedBytes
                        ExpectedChecksum = $expectedChecksumNormalized
                        ExpectedFirstWord = $expectedFirstWordNormalized
                        DriveMa = $drive
                        BitSlip = $bitSlip
                        Repeat = $iteration
                        OfficialPacketizerResetGate = [bool]$OfficialPacketizerResetGate
                        OfficialTxTransformMask = "0x$('{0:x2}' -f $OfficialTxTransformMask)"
                        OfficialSotTimingMask = "0x$('{0:x2}' -f $OfficialSotTimingMask)"
                        IdleControl = "0x$('{0:x2}' -f $idleControl)"
                        Magic = "0x$magic"
                        BuildId = "0x$buildId"
                        FpgaByteClockMHz = $fpgaByteClockMHz
                        FpgaByteClockKHz = $fpgaByteClockKHz
                        FpgaByteClockMetadataBits = $fpgaByteClockMetadataBits
                        FpgaRateMbps = $fpgaRateMbps
                        ReadyPolls = $readyPolls
                        FpgaHsBurstCount = $telemetry.BurstCount
                        FpgaHsActiveCycles = $telemetry.ActiveCycles
                        FpgaHsSotB8Count = $telemetry.SotB8Count
                        LiveState = Get-MatchValue $liveStatus 'csi_rx: state=([^ ]+)'
                        LiveActive = Get-MatchValue $liveStatus 'csi_rx:.*?active=(\d+)'
                        LiveTransDone = Get-MatchValue $liveStatus 'rx:.*?trans_done=(\d+)'
                        LiveReceived = Get-MatchValue $liveStatus 'rx:.*?received=(\d+)'
                        LivePhyFatal = Get-MatchValue $liveStatus 'host_int:.*?phy_fatal=(0x[0-9a-fA-F]+)'
                        LivePktFatal = Get-MatchValue $liveStatus 'host_int:.*?pkt_fatal=(0x[0-9a-fA-F]+)'
                        LivePhyInt = Get-MatchValue $liveStatus 'host_int:.*?phy=(0x[0-9a-fA-F]+)'
                        LiveSequenceInt = Get-MatchValue $liveStatus 'host_int:.*?seq=(0x[0-9a-fA-F]+)'
                        LiveBridgeRaw = Get-MatchValue $liveStatus 'bridge:.*?int_raw=(0x[0-9a-fA-F]+)'
                        LiveBridgeStatus = Get-MatchValue $liveStatus 'bridge:.*?int_st=(0x[0-9a-fA-F]+)'
                        LiveBridgeFlow = Get-MatchValue $liveStatus 'bridge:.*?flow=(0x[0-9a-fA-F]+)'
                        LiveDataTypeCfg = Get-MatchValue $liveStatus 'bridge:.*?data_type_cfg=(0x[0-9a-fA-F]+)'
                        LiveEndianMode = Get-MatchValue $liveStatus 'bridge:.*?endian_mode=(0x[0-9a-fA-F]+)'
                        LiveStopState = Get-MatchValue $liveStatus 'phy:.*?stop=(0x[0-9a-fA-F]+)'
                        LiveStopClk = Get-MatchValue $liveStatus 'phy:.*?stop_clk=(\d+)'
                        LiveStopD0 = Get-MatchValue $liveStatus 'phy:.*?stop_d0=(\d+)'
                        State = Get-MatchValue $status 'csi_rx: state=([^ ]+)'
                        LastError = Get-MatchValue $status 'csi_rx:.*?last_error=(\d+)'
                        TransDone = $transDone
                        Received = $received
                        Checksum = $checksum
                        FirstWord = $firstWord
                        PhyFatal = $phyFatal
                        PktFatal = $pktFatal
                        PhyInt = $phyInt
                        BoundaryInt = $boundaryInt
                        SequenceInt = $sequenceInt
                        FrameCrc = $frameCrc
                        PayloadCrc = $payloadCrc
                        DataId = $dataId
                        EccCorrected = $eccCorrected
                        DataTypeCfg = Get-MatchValue $status 'bridge:.*?data_type_cfg=(0x[0-9a-fA-F]+)'
                        EndianMode = Get-MatchValue $status 'bridge:.*?endian_mode=(0x[0-9a-fA-F]+)'
                        StopState = Get-MatchValue $status 'phy:.*?stop=(0x[0-9a-fA-F]+)'
                        StopClk = Get-MatchValue $status 'phy:.*?stop_clk=(\d+)'
                        StopD0 = Get-MatchValue $status 'phy:.*?stop_d0=(\d+)'
                        HsFreq = Get-MatchValue $status 'phy_dbg:.*?applied=(0x[0-9a-fA-F]+)'
                        Pass = $pass
                    })
                    $rows | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding utf8
                }
            }

            Invoke-PythonChecked -Label "CSI stop $variant" -Script $csiTool -ToolArgs @("stop") | Out-Null
        }
    }
} finally {
    try { Invoke-SpiWrite -Address 0x10 -Value $idleControl -Label "final TX disable" } catch { Add-RunLog "final TX disable error" $_.Exception.ToString() }
    try { Invoke-PythonChecked -Label "final CSI stop" -Script $csiTool -ToolArgs @("stop") | Out-Null } catch { Add-RunLog "final CSI stop error" $_.Exception.ToString() }
    if ($rows.Count -gt 0) { $rows | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding utf8 }
    if (Test-Path -LiteralPath $csvPath) { Copy-Item -LiteralPath $csvPath -Destination $latestCsv -Force }
    Copy-Item -LiteralPath $logPath -Destination $latestLog -Force
}

$passCount = @($rows | Where-Object Pass).Count
Write-Host "DONE samples=$($rows.Count) pass=$passCount csv=$csvPath log=$logPath"
