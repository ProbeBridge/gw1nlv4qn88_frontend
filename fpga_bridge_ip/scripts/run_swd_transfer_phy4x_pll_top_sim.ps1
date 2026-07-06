param(
    [switch] $Vcd
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$outDir = Join-Path $ipDir "reports\sim"
$workDir = Join-Path $outDir "modelsim_swd_transfer_phy4x_pll_top_work"
$log = Join-Path $outDir "tb_fpga_swd_transfer_phy4x_pll_top.log"

$vlib = Get-Command vlib -ErrorAction SilentlyContinue
$vlog = Get-Command vlog -ErrorAction SilentlyContinue
$vsim = Get-Command vsim -ErrorAction SilentlyContinue
if (-not $vlib -or -not $vlog -or -not $vsim) {
    $modelsim = "D:\intelFPGA\20.1\modelsim_ase\win32aloem"
    if (-not $vlib -and (Test-Path (Join-Path $modelsim "vlib.exe"))) { $vlib = @{ Source = (Join-Path $modelsim "vlib.exe") } }
    if (-not $vlog -and (Test-Path (Join-Path $modelsim "vlog.exe"))) { $vlog = @{ Source = (Join-Path $modelsim "vlog.exe") } }
    if (-not $vsim -and (Test-Path (Join-Path $modelsim "vsim.exe"))) { $vsim = @{ Source = (Join-Path $modelsim "vsim.exe") } }
}
if (-not $vlib -or -not $vlog -or -not $vsim) {
    throw "ModelSim vlib/vlog/vsim not found"
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if (Test-Path $workDir) {
    Remove-Item -Recurse -Force $workDir
}
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

Push-Location $repo
try {
    & $vlib.Source $workDir | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vlib failed with exit code $LASTEXITCODE" }

    $defines = @("+define+SIM", "+define+FPGA_BRIDGE_SIM_PHY")
    if (-not $Vcd) {
        $defines += "+define+NO_VCD"
    }

    $rtlFiles = @(
        (Join-Path $ipDir "rtl\fpga_bridge_rpll_50m_to_160m_80m.v"),
        (Join-Path $ipDir "rtl\fpga_swd_transfer_phy4x.v"),
        (Join-Path $ipDir "rtl\fpga_swd_phy_4x.v"),
        (Join-Path $ipDir "rtl\fpga_swd_transfer_phy4x_pll_pr_top.v"),
        (Join-Path $ipDir "sim\tb_fpga_swd_transfer_phy4x_pll_top.v")
    )

    & $vlog.Source -work $workDir @defines @rtlFiles 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "vlog failed with exit code $LASTEXITCODE" }

    & $vsim.Source -c -lib $workDir tb_fpga_swd_transfer_phy4x_pll_top -do "run -all; quit -f" 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "vsim failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
