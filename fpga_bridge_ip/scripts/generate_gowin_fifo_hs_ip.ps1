param(
    [string] $Part = "GW1N-LV4LQ144C6/I5"
)

$ErrorActionPreference = "Stop"

$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$workDir = Join-Path $ipDir "reports\gowin_fifo_hs_ip_gen"
$outDir = Join-Path $ipDir "ip\gowin_fifo_hs_2k8"
$tcl = Join-Path $workDir "generate.tcl"
$log = Join-Path $workDir "gw_sh.log"

$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gowin) {
    $cmd = Get-Command gw_sh.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $gowin = $cmd.Source
    } else {
        throw "gw_sh.exe not found"
    }
}

New-Item -ItemType Directory -Force -Path $workDir | Out-Null
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$workDirTcl = $workDir.Replace('\', '/')
$outDirTcl = $outDir.Replace('\', '/')

@"
create_project -name fifo_hs_ip_gen -dir "$workDirTcl/project" -pn $Part -device_version NA -force
create_ipc -name fifo_hs -module_name gowin_fifo_hs_2k8 -language Verilog -file_name gowin_fifo_hs_2k8 -dir "$outDirTcl" -force
set_property -dict {CONFIG.Write_Depth 2048 CONFIG.Write_Data_Width 8 CONFIG.Read_Depth 2048 CONFIG.Read_Data_Num true CONFIG.Write_Data_Num true CONFIG.En_Reset true CONFIG.BSRAM true CONFIG.SSRAM false CONFIG.REG false CONFIG.Standard_FIFO true CONFIG.First_Word_Fall_Through false CONFIG.Output_Registers_Selected false CONFIG.Almost_Full_Flag false CONFIG.Almost_Empty_Flag false CONFIG.ECC_Selected false} [get_ips gowin_fifo_hs_2k8]
generate_target [get_ips gowin_fifo_hs_2k8]
exit
"@ | Set-Content -Path $tcl -Encoding ascii

Push-Location $ipDir
try {
    & $gowin $tcl 2>&1 | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) {
        throw "gw_sh failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}
