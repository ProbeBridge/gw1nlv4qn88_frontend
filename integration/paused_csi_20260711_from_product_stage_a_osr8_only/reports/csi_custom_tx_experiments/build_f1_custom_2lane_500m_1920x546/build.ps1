$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "..\common\run_gowin_custom_build.ps1") `
    -ProjectDir $scriptDir `
    -OutputBase "fpga_csi2_f1_custom_2lane_500m_1920x546"
