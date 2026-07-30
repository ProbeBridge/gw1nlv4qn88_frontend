$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $here 'sim_protocol_work'
$log = Join-Path $here 'sim_protocol.log'

if (Test-Path -LiteralPath $work) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
vlib $work | Out-Null
vlog -work $work `
    (Join-Path $here 'pb_csi2_custom_packet_dphy_2lane_f7.v') `
    (Join-Path $here 'tb_pb_csi2_custom_packet_dphy_2lane_f7_fixed_gap0.v')
if ($LASTEXITCODE -ne 0) { throw 'ModelSim compile failed' }

vsim -c -lib $work tb_pb_csi2_custom_packet_dphy_2lane_f7_fixed_gap0 `
    -l $log -do 'run -all; quit -f'
if ($LASTEXITCODE -ne 0) { throw 'ModelSim run failed' }

$text = Get-Content -LiteralPath $log -Raw
if ($text -notmatch 'PASS: F7 one-hot fixed-zero-packet-gap custom 2-lane CSI-2') {
    throw 'Protocol simulation PASS marker missing'
}
Remove-Item -LiteralPath $work -Recurse -Force
