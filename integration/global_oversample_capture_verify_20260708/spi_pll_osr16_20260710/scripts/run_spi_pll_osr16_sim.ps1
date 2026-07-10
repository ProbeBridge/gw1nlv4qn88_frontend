$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Resolve-Path (Join-Path $scriptDir "..")
$repo = Resolve-Path (Join-Path $root "..")
$outDir = Join-Path $root "reports\sim"
$vvpOut = Join-Path $outDir "tb_spi_pll_osr16.vvp"
$log = Join-Path $outDir "tb_spi_pll_osr16.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$iverilogCandidates = @(
    "C:\iverilog\bin\iverilog.exe",
    "iverilog.exe"
)
$iverilog = $iverilogCandidates | Where-Object {
    if ($_ -eq "iverilog.exe") { Get-Command $_ -ErrorAction SilentlyContinue } else { Test-Path $_ }
} | Select-Object -First 1
if (-not $iverilog) {
    throw "iverilog.exe not found"
}

$vvpCandidates = @(
    "C:\iverilog\bin\vvp.exe",
    "vvp.exe"
)
$vvp = $vvpCandidates | Where-Object {
    if ($_ -eq "vvp.exe") { Get-Command $_ -ErrorAction SilentlyContinue } else { Test-Path $_ }
} | Select-Object -First 1
if (-not $vvp) {
    throw "vvp.exe not found"
}

& $iverilog `
    -g2012 `
    -DSIM `
    -s tb_spi_pll_osr16 `
    -o $vvpOut `
    (Join-Path $repo "rtl\gowin_rpll_50m_dyn_id_fbd_sdiv2.v") `
    (Join-Path $repo "rtl\spi_reg_bridge.v") `
    (Join-Path $root "rtl\spi_pll_osr16_lq144_top.v") `
    (Join-Path $root "sim\tb_spi_pll_osr16.v")

& $vvp $vvpOut 2>&1 | Tee-Object -FilePath $log

if (-not (Select-String -Path $log -Pattern "PASS tb_spi_pll_osr16" -Quiet)) {
    throw "simulation did not report PASS"
}
