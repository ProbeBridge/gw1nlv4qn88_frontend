$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "..\common\run_gowin_custom_build.ps1") `
    -ProjectDir $scriptDir `
    -OutputBase "fpga_csi2_f2_custom_2lane_800m_1920x546"
