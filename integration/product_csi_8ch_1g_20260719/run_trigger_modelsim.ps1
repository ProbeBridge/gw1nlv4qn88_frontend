param(
    [string] $ModelSimBin = "C:\intelFPGA\20.1\modelsim_ase\win32aloem"
)

$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoDir = Split-Path -Parent (Split-Path -Parent $projectDir)
$runStamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$outDir = Join-Path $repoDir ".tmp/product_csi_4ch_modelsim_trigger_$runStamp"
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

$projectPath = Join-Path $projectDir "fpga_product_csi_8ch_1g_lq144.gprj"
[xml]$project = Get-Content -LiteralPath $projectPath -Raw
$projectSources = @($project.Project.FileList.File | Where-Object {
    $_.enable -eq "1" -and $_.type -eq "file.verilog" -and
    ([string]$_.path -notmatch 'mipi_tx_advance_tlvds\.v$')
} | ForEach-Object {
    [System.IO.Path]::GetFullPath(
        (Join-Path $projectDir ([string]$_.path))).Replace("\", "/")
})
$testSources = @(
    "sim/tb_pb_stream_trigger_8ch_20260720.v",
    "sim/tb_pb_c4_encoder_minibundle_pipe_20260720.v",
    "sim/tb_pb_c4_encoder_minibundle_pipe_slots_20260720.v",
    "sim/tb_pb_capture_reg_bank_csi_trigger_20260720.v",
    "sim/tb_pb_tlvds_ides8_4ch_20260720.v",
    "sim/tb_pb_cm_ring_stats_4ch_8slot_20260720.v",
    "sim/tb_pb_sample_pll_fault_recovery_20260720.v",
    "sim/tb_pb_csi_phy_clock_start_sequence_20260720.v"
) | ForEach-Object { (Join-Path $projectDir $_).Replace("\", "/") }
$sources = @(
    (Join-Path $projectDir "sim/mipi_tx_advance_tlvds_sim_stub.v").Replace("\", "/")
) + $projectSources + $testSources

$doFile = Join-Path $outDir "run.do"
@"
onbreak {quit -f}
onerror {quit -f}
run -all
quit -f
"@ | Set-Content -LiteralPath $doFile -Encoding ascii

$tests = @(
    "tb_pb_stream_trigger_8ch_20260720",
    "tb_pb_c4_encoder_minibundle_pipe_20260720",
    "tb_pb_c4_encoder_minibundle_pipe_slots_20260720",
    "tb_pb_capture_reg_bank_csi_trigger_20260720",
    "tb_pb_tlvds_ides8_4ch_20260720",
    "tb_pb_cm_ring_stats_4ch_8slot_20260720",
    "tb_pb_sample_pll_fault_recovery_20260720",
    "tb_pb_csi_phy_clock_start_sequence_20260720"
)

Push-Location $outDir
try {
    if (Test-Path -LiteralPath "work") {
        Remove-Item -Recurse -Force -LiteralPath "work"
    }
    & $vlib work | Out-Null
    & $vmap work work | Out-Null
    $compile = & $vlog -quiet -sv "+define+SIM" @sources 2>&1
    $compile | Set-Content -LiteralPath "vlog.log"
    if ($LASTEXITCODE -ne 0) {
        throw "vlog failed; see $outDir/vlog.log"
    }

    foreach ($test in $tests) {
        $output = & $vsim -c -quiet $test -do $doFile 2>&1
        $output | Set-Content -LiteralPath "vsim_$test.log"
        $text = $output -join "`n"
        if ($LASTEXITCODE -ne 0 -or
            $text -match '(?im)\*\*\s+(Fatal|Error)|\bFAIL\b|Errors:\s*[1-9]' -or
            $text -notmatch "PASS $test") {
            throw "simulation $test failed; see $outDir/vsim_$test.log"
        }
        Write-Host ($text -split "`n" | Where-Object { $_ -match "PASS $test" })
    }
    Write-Host "Logs: $outDir"
} finally {
    Pop-Location
}
