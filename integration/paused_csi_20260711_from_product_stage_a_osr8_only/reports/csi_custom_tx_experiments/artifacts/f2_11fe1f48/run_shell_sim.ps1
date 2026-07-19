$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $here 'sim_shell_work'
$log = Join-Path $here 'sim_shell.log'

if (Test-Path -LiteralPath $work) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
vlib $work | Out-Null
vlog +define+SIM -work $work `
    (Join-Path $here 'src\common\mipi_tx_advance_tlvds_sim_stub.v') `
    (Join-Path $here 'src\common\pb_spi_reg_bridge_20260711.v') `
    (Join-Path $here 'src\project\pb_csi2_custom_packet_dphy_2lane_f2.v') `
    (Join-Path $here 'src\project\pb_csi2_custom_tx_shell_f2.v') `
    (Join-Path $here 'src\project\tb_pb_csi2_custom_tx_shell_phy_bundle_f2_fixed_gap0.v')
if ($LASTEXITCODE -ne 0) { throw 'ModelSim compile failed' }

vsim -c -lib $work tb_pb_csi2_custom_tx_shell_phy_bundle_f2_fixed_gap0 `
    -l $log -do 'log -r /*; run -all; quit -f'
if ($LASTEXITCODE -ne 0) { throw 'ModelSim run failed' }

$text = Get-Content -LiteralPath $log -Raw
if ($text -notmatch 'PASS: F2 fixed-zero-gap shell PHY bundle') {
    throw 'Shell simulation PASS marker missing'
}
Remove-Item -LiteralPath $work -Recurse -Force

