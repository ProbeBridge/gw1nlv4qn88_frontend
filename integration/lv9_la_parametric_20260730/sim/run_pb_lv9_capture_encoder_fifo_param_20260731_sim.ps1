param(
    [int[]] $ChannelCounts = @(8, 12, 16),
    [switch] $ServiceProfile,
    [switch] $BacklogProfile,
    [switch] $AdmissionProfile,
    [switch] $LongProfile
)

$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"

if (!(Test-Path -LiteralPath $Iverilog)) {
    $IverilogCommand = Get-Command iverilog.exe `
        -ErrorAction SilentlyContinue
    if (!$IverilogCommand) {
        throw "iverilog.exe not found"
    }
    $Iverilog = $IverilogCommand.Source
}
if (!(Test-Path -LiteralPath $Vvp)) {
    $VvpCommand = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if (!$VvpCommand) {
        throw "vvp.exe not found"
    }
    $Vvp = $VvpCommand.Source
}

$Top = "tb_pb_lv9_capture_encoder_fifo_param_20260731"
$RtlFiles = @(
    (Join-Path $Root "rtl\pb_lv9_cm_ring_stats_4ch_8slot_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_cm_ring_bank_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_sdpb_512x32_2048x8_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_phase_bsram_ring_4ch_8slot_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_sample_trigger_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_block_desc_cdc_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_capture_ring_probe_param_20260730.v"),
    (Join-Path $Root "rtl\pb_lv9_payload_entry_fifo_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_c4_block_encoder_fast_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_single_encoder_backend_param_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_frame_async_fifo_4096x32_20260731.v"),
    (Join-Path $Root "rtl\pb_lv9_capture_encoder_fifo_param_20260731.v")
)
$Testbench = Join-Path $SimDir `
    "tb_pb_lv9_capture_encoder_fifo_param_20260731.v"

$EnabledProfileCount = 0
foreach ($ProfileEnabled in @(
    $ServiceProfile,
    $BacklogProfile,
    $AdmissionProfile,
    $LongProfile
)) {
    if ($ProfileEnabled) {
        $EnabledProfileCount += 1
    }
}
if ($EnabledProfileCount -gt 1) {
    throw "E2E profile switches are mutually exclusive"
}

if ($EnabledProfileCount -ne 0) {
    $RunChannelCounts = @(8)
} else {
    $RunChannelCounts = $ChannelCounts
}

foreach ($ChannelCount in $RunChannelCounts) {
    $ProfileArgs = @()
    if ($ServiceProfile) {
        $ProfileArgs += "-P$Top.SERVICE_PROFILE=1"
    }
    if ($BacklogProfile) {
        $ProfileArgs += "-P$Top.BACKLOG_PROFILE=1"
    }
    if ($AdmissionProfile) {
        $ProfileArgs += "-P$Top.ADMISSION_PROFILE=1"
    }
    if ($LongProfile) {
        $ProfileArgs += "-P$Top.LONG_PROFILE=1"
    }
    $OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
        ("tb_pb_lv9_capture_encoder_fifo_n{0}_{1}_{2}.vvp" -f `
            $ChannelCount,
            $(if ($ServiceProfile) {
                "service"
            } elseif ($BacklogProfile) {
                "backlog"
            } elseif ($AdmissionProfile) {
                "admission"
            } elseif ($LongProfile) {
                "long"
            } else {
                "normal"
            }),
            [System.Guid]::NewGuid().ToString("N"))
    try {
        & $Iverilog -g2012 -Wall -DSIM `
            -s $Top `
            "-P$Top.NUM_CHANNELS=$ChannelCount" `
            @ProfileArgs `
            -o $OutFile `
            @RtlFiles `
            $Testbench
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for NUM_CHANNELS=$ChannelCount"
        }

        $SimOutput = & $Vvp $OutFile 2>&1
        $SimExit = $LASTEXITCODE
        $SimOutput | Write-Host
        $SimText = $SimOutput -join "`n"
        if ($SimExit -ne 0 -or $SimText -match "\bFAIL\b") {
            throw "vvp failed for NUM_CHANNELS=$ChannelCount"
        }
        $PassMarker = if ($ServiceProfile) {
            "PASS capture_encoder_fifo_service N=$ChannelCount"
        } elseif ($BacklogProfile) {
            "PASS capture_encoder_fifo_backlog N=$ChannelCount"
        } elseif ($AdmissionProfile) {
            "PASS capture_encoder_fifo_admission N=$ChannelCount"
        } elseif ($LongProfile) {
            "PASS capture_encoder_fifo_long N=$ChannelCount"
        } else {
            "PASS capture_encoder_fifo N=$ChannelCount"
        }
        if ($SimText -notmatch [regex]::Escape($PassMarker)) {
            throw "PASS marker missing for NUM_CHANNELS=$ChannelCount"
        }
    } finally {
        if (Test-Path -LiteralPath $OutFile) {
            Remove-Item -LiteralPath $OutFile
        }
    }
}

if ($ServiceProfile) {
    Write-Host "PASS LV9 real-ring encoder service profile N=8"
} elseif ($BacklogProfile) {
    Write-Host "PASS LV9 descriptor backlog profile N=8"
} elseif ($AdmissionProfile) {
    Write-Host "PASS LV9 frame admission boundary profile N=8"
} elseif ($LongProfile) {
    Write-Host "PASS LV9 continuous 8-channel throughput profile N=8"
} else {
    Write-Host ("PASS LV9 capture/encoder/FIFO {0}" -f
        ($RunChannelCounts -join "/"))
}
