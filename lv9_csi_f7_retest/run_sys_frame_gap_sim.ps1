$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $here 'sim_sys_frame_gap_work'
$log = Join-Path $here 'sim_sys_frame_gap.log'

if (Test-Path -LiteralPath $work) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
vlib $work | Out-Null
vlog +define+SIM -work $work `
    (Join-Path $here 'common\mipi_tx_advance_tlvds_sim_stub.v') `
    (Join-Path $here 'common\pb_spi_reg_bridge_20260711.v') `
    (Join-Path $here 'pb_csi2_custom_packet_dphy_2lane_f7.v') `
    (Join-Path $here 'pb_csi2_custom_tx_shell_f7.v') `
    (Join-Path $here 'tb_pb_csi2_custom_tx_shell_sys_frame_gap_f7.v')
if ($LASTEXITCODE -ne 0) { throw 'ModelSim compile failed' }

vsim -c -lib $work tb_pb_csi2_custom_tx_shell_sys_frame_gap_f7 `
    -l $log -do 'run -all; quit -f'
if ($LASTEXITCODE -ne 0) { throw 'ModelSim run failed' }

$text = Get-Content -LiteralPath $log -Raw
if ($text -notmatch 'PASS: F7 external-50MHz inter-frame gap and single-shot scheduler') {
    throw 'Frame-gap scheduler simulation PASS marker missing'
}
Remove-Item -LiteralPath $work -Recurse -Force
