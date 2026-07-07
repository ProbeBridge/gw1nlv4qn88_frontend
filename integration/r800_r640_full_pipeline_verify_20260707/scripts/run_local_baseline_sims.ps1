param(
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) { $iverilog = @{ Source = $fallback } } else { throw "iverilog not found" }
}
if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) { $vvp = @{ Source = $fallback } } else { throw "vvp not found" }
}

$outDir = Join-Path $root "reports\sim\baseline"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Invoke-IverilogSim {
    param(
        [string]$Name,
        [string]$Top,
        [string[]]$Files,
        [string[]]$ExtraArgs = @()
    )

    $vvpOut = Join-Path $outDir "$Name.vvp"
    $log = Join-Path $outDir "$Name.log"
    $defines = @("-DSIM")
    if (-not $Vcd) {
        $defines += "-DNO_VCD"
    }

    $args = @(
        "-g2012"
    ) + $defines + @(
        "-I", (Join-Path $root "rtl"),
        "-I", (Join-Path $root "src_rtl"),
        "-y", (Join-Path $root "rtl"),
        "-y", (Join-Path $root "src_rtl"),
        "-s", $Top,
        "-o", $vvpOut
    ) + $ExtraArgs + $Files

    Push-Location $root
    try {
        & $iverilog.Source @args
        if ($LASTEXITCODE -ne 0) { throw "$Name iverilog failed with exit code $LASTEXITCODE" }

        & $vvp.Source $vvpOut | Tee-Object -FilePath $log
        if ($LASTEXITCODE -ne 0) { throw "$Name vvp failed with exit code $LASTEXITCODE" }
    } finally {
        Pop-Location
    }
}

Invoke-IverilogSim `
    -Name "tb_hb_r800_r640_prediv8_frontend" `
    -Top "tb_hb_r800_r640_prediv8_frontend" `
    -Files @(
        (Join-Path $root "src_rtl\gowin_clkdiv4_local.v"),
        (Join-Path $root "src_rtl\la_board_sdp36.v"),
        (Join-Path $root "rtl\hb_pllo_4group_dcs_clock_probe.v"),
        (Join-Path $root "rtl\hb_r800_r640_prediv8_frontend.v"),
        (Join-Path $root "sim\tb_hb_r800_r640_prediv8_frontend.v")
    )

Invoke-IverilogSim `
    -Name "tb_hb_ch128_rle_raw_stats" `
    -Top "tb_hb_ch128_rle_raw_stats" `
    -Files @(
        (Join-Path $root "rtl\sm128_to_cm128_tile8.v"),
        (Join-Path $root "rtl\hb_ch128_rle_raw_stats.v"),
        (Join-Path $root "sim\tb_hb_ch128_rle_raw_stats.v")
    )

Invoke-IverilogSim `
    -Name "tb_hb_stat16_stage_encoder" `
    -Top "tb_hb_stat16_stage_encoder" `
    -Files @(
        (Join-Path $root "src_rtl\la_board_sdp36.v"),
        (Join-Path $root "src_rtl\hb_mix32_stage_sdpb_pages.v"),
        (Join-Path $root "rtl\hb_stat16_stage_encoder.v"),
        (Join-Path $root "sim\tb_hb_stat16_stage_encoder.v")
    )

Invoke-IverilogSim `
    -Name "tb_csi2_la_packetizer" `
    -Top "tb_csi2_la_packetizer" `
    -Files @(
        (Join-Path $root "src_rtl\csi2_la_packetizer.v"),
        (Join-Path $root "sim\tb_csi2_la_packetizer.v")
    )

python (Join-Path $root "scripts\check_csi2_la_packet.py") `
    (Join-Path $root "reports\sim\csi2_la_packetizer_words.csv")
if ($LASTEXITCODE -ne 0) { throw "CSI-2 packet check failed with exit code $LASTEXITCODE" }
