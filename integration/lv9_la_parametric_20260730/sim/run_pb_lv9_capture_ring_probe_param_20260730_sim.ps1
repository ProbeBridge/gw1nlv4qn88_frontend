param(
    [ValidateSet(8, 12, 16)]
    [int[]]$NumChannels = @(8, 12, 16),
    [switch]$ProductMode,
    [switch]$KeepWave
)

$ErrorActionPreference = "Stop"
$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$OutDir = Join-Path $SimDir "out"
$WaveFile = Join-Path $SimDir `
    "tb_pb_lv9_capture_ring_probe_param_20260730.vcd"
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"

New-Item -ItemType Directory -Force $OutDir | Out-Null
if (!(Test-Path $Iverilog)) {
    $IverilogCommand = Get-Command iverilog.exe `
        -ErrorAction SilentlyContinue
    if (!$IverilogCommand) {
        throw "iverilog.exe not found"
    }
    $Iverilog = $IverilogCommand.Source
}
if (!(Test-Path $Vvp)) {
    $VvpCommand = Get-Command vvp.exe -ErrorAction SilentlyContinue
    if (!$VvpCommand) {
        throw "vvp.exe not found"
    }
    $Vvp = $VvpCommand.Source
}

Push-Location $SimDir
try {
    $Defines = @("-DSIM")
    if ($KeepWave) {
        $Defines += "-DDUMP_WAVE"
    }

    foreach ($Channels in $NumChannels) {
        $OutFile = Join-Path $OutDir `
            "tb_pb_lv9_capture_ring_probe_${Channels}ch.vvp"
        $ParameterOverrides = @(
            "-Ptb_pb_lv9_capture_ring_probe_param_20260730.NUM_CHANNELS=$Channels"
        )
        if ($ProductMode) {
            $ParameterOverrides += @(
                "-Ptb_pb_lv9_capture_ring_probe_param_20260730.KEEP_GROUP_CHECKSUMS=0",
                "-Ptb_pb_lv9_capture_ring_probe_param_20260730.KEEP_INTEGRITY_CHECKS=0"
            )
        }
        & $Iverilog -g2012 -Wall @Defines `
            -s tb_pb_lv9_capture_ring_probe_param_20260730 `
            @ParameterOverrides `
            -o $OutFile `
            (Join-Path $Root `
                "rtl\pb_lv9_cm_ring_stats_4ch_8slot_20260730.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_cm_ring_bank_param_20260730.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_sdpb_512x32_2048x8_20260731.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_phase_bsram_ring_4ch_8slot_20260731.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_block_desc_cdc_20260730.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_sample_trigger_param_20260730.v") `
            (Join-Path $Root `
                "rtl\pb_lv9_capture_ring_probe_param_20260730.v") `
            (Join-Path $SimDir `
                "tb_pb_lv9_capture_ring_probe_param_20260730.v")
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for NUM_CHANNELS=$Channels"
        }

        & $Vvp $OutFile
        if ($LASTEXITCODE -ne 0) {
            throw "simulation failed for NUM_CHANNELS=$Channels"
        }
    }
} finally {
    Pop-Location
    if (!$KeepWave -and (Test-Path $WaveFile)) {
        Remove-Item -LiteralPath $WaveFile
    }
}
