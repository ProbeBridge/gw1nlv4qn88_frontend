param(
    [ValidateSet("scan", "program")]
    [string]$Mode = "program",
    [int]$AdapterKhz = 100,
    [int]$DelaySeconds = 3,
    [string]$OpenOcd = "D:\hbpn\openocd-hb\install\bin\openocd.exe",
    [string]$OpenOcdScripts = "D:\hbpn\openocd-hb\install\share\openocd\scripts",
    [string]$Bitstream = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$targetRoot = Resolve-Path (Join-Path $scriptDir "..")

if (-not $Bitstream) {
    $Bitstream = Join-Path $targetRoot "impl\pnr\fpga_spi_pll_clock_la_lq144.fs"
}

$openOcdPath = Resolve-Path $OpenOcd
$scriptsPath = Resolve-Path $OpenOcdScripts

Write-Host "LA mapping for this test:"
Write-Host "  CH12 = ESP32-P4 IO32 = JTAG TCK"
Write-Host "  CH13 = ESP32-P4 IO26 = JTAG TMS"
Write-Host "  CH14 = ESP32-P4 IO27 = JTAG TDI"
Write-Host "  CH15 = ESP32-P4 IO23 = JTAG TDO"
Write-Host ""
Write-Host "Mode        : $Mode"
Write-Host "Adapter speed: $AdapterKhz kHz"
Write-Host "Delay       : $DelaySeconds s"
if ($Mode -eq "program") {
    $bitstreamPath = Resolve-Path $Bitstream
    Write-Host "Bitstream   : $bitstreamPath"
}
Write-Host ""
Write-Host "Arm DSLogic now; OpenOCD starts after the delay."
Start-Sleep -Seconds $DelaySeconds

if ($Mode -eq "scan") {
    $command = "init; scan_chain; shutdown"
} else {
    $fsPath = (Resolve-Path $Bitstream).Path.Replace("\", "/")
    $command = "init; scan_chain; pld load 0 $fsPath; shutdown"
}

& $openOcdPath `
    -s $scriptsPath `
    -f interface/cmsis-dap.cfg `
    -c "transport select jtag" `
    -c "adapter speed $AdapterKhz" `
    -f fpga/gowin_gw1n.cfg `
    -c $command

exit $LASTEXITCODE
