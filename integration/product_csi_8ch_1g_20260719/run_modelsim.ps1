param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoDir = Split-Path -Parent (Split-Path -Parent $projectDir)
$runStamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$outDir = Join-Path $repoDir ".tmp/product_csi_e2e_$runStamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$vlib = Join-Path $ModelSimBin "vlib.exe"
$vmap = Join-Path $ModelSimBin "vmap.exe"
$vlog = Join-Path $ModelSimBin "vlog.exe"
$vsim = Join-Path $ModelSimBin "vsim.exe"
foreach ($tool in @($vlib, $vmap, $vlog, $vsim)) {
    if (-not (Test-Path -LiteralPath $tool)) {
        throw "Missing ModelSim executable: $tool"
    }
}

$sources = @(
    "../product_stage_a_osr8_only_20260711/rtl/pb_frame_async_fifo_4096x32_20260719.v",
    "../product_stage_a_osr8_only_20260711/rtl/pb_frame_fifo_to_csi16_20260719.v",
    "rtl/pb_csi2_custom_packet_dphy_2lane_f5b_timing2_20260720.v",
    "rtl/pb_csi_stream_start_ctrl_20260719.v",
    "sim/tb_pb_csi_fifo_packetizer_e2e_20260719.v"
) | ForEach-Object { (Join-Path $projectDir $_).Replace("\", "/") }

$doFile = Join-Path $outDir "run.do"
@"
onbreak {quit -f}
onerror {quit -f}
run -all
quit -f
"@ | Set-Content -LiteralPath $doFile -Encoding ascii

Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -Recurse -Force -LiteralPath "work"
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    $compile = & $vlog -quiet -sv @sources 2>&1
    $compile | Set-Content -LiteralPath "vlog.log"
    if ($LASTEXITCODE -ne 0) {
        throw "vlog failed; see $outDir/vlog.log"
    }
    $runs = @(
        @{ Name = "production_1920x8"; Lines = 8; Frames = 1 },
        @{ Name = "restart_1920x2"; Lines = 2; Frames = 2 }
    )
    foreach ($run in $runs) {
        $logName = "vsim_$($run.Name).log"
        $vsimArgs = @(
            "-c",
            "-quiet",
            "-gLINES_PER_FRAME=$($run.Lines)",
            "-gFRAME_COUNT=$($run.Frames)",
            "tb_pb_csi_fifo_packetizer_e2e_20260719",
            "-do",
            $doFile
        )
        $ErrorActionPreference = "Continue"
        try {
            $output = & $vsim @vsimArgs 2>&1
        } finally {
            $ErrorActionPreference = "Stop"
        }
        $exitCode = $LASTEXITCODE
        $output | Set-Content -LiteralPath $logName
        $text = $output -join "`n"
        if ($exitCode -ne 0 -or
            $text -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]' -or
            $text -notmatch 'PASS tb_pb_csi_fifo_packetizer_e2e_20260719') {
            throw "end-to-end simulation $($run.Name) failed; see $outDir/$logName"
        }
        Write-Host ($text -split "`n" | Where-Object {
            $_ -match 'PASS tb_pb_csi_fifo_packetizer_e2e_20260719'
        })
    }
    Write-Host "Logs: $outDir"
} finally {
    Pop-Location
}
