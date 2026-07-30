$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $scriptDir "common\run_gowin_custom_build.ps1") `
    -ProjectDir $scriptDir `
    -OutputBase "fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap"
