$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $here 'modelsim_shell_bundle_work'
$transcript = Join-Path $here 'modelsim_shell_bundle_transcript.log'

if (Test-Path -LiteralPath $work) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
vlib $work | Out-Null

$sources = @(
    (Join-Path $here 'mipi_tx_advance_tlvds_sim_stub.v'),
    (Join-Path $here 'pb_spi_reg_bridge_20260711.v'),
    (Join-Path $here 'pb_csi2_custom_packet_dphy_2lane.v'),
    (Join-Path $here 'pb_csi2_custom_tx_shell.v'),
    (Join-Path $here 'tb_pb_csi2_custom_tx_shell_phy_bundle.v')
)

& vlog +define+SIM -work $work @sources
if ($LASTEXITCODE -ne 0) { throw 'ModelSim compile failed' }

& vsim -c -lib $work tb_pb_csi2_custom_tx_shell_phy_bundle `
    -do "log -r /*; run -all; quit -f" 2>&1 | Tee-Object -FilePath $transcript
if ($LASTEXITCODE -ne 0) { throw 'ModelSim run failed' }

$text = Get-Content -LiteralPath $transcript -Raw
if ($text -notmatch 'PASS: registered shell PHY bundle') {
    throw 'Shell PHY bundle simulation did not emit the expected PASS marker'
}

