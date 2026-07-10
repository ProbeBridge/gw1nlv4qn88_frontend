param(
    [ValidateSet("scan", "program")]
    [string]$Mode = "program",
    [int]$AdapterKhz = 100,
    [int]$DelaySeconds = 3,
    [string]$OpenOcd = "",
    [string]$OpenOcdScripts = "",
    [string]$Bitstream = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$targetRoot = Resolve-Path (Join-Path $scriptDir "..")

function Resolve-OpenOcdPath {
    param([string]$PathOrCommand)
    if ($PathOrCommand) {
        return (Resolve-Path $PathOrCommand).Path
    }
    $preferred = "G:\daplink_hs\openocd-hb\install\bin\openocd.exe"
    if (Test-Path $preferred) {
        return (Resolve-Path $preferred).Path
    }
    $cmd = Get-Command openocd.exe -ErrorAction SilentlyContinue
    if (-not $cmd) {
        throw "openocd.exe not found. Add a working OpenOCD build to PATH or pass -OpenOcd explicitly."
    }
    return $cmd.Source
}

function Resolve-OpenOcdScriptsPath {
    param([string]$OpenOcdExe, [string]$ExplicitScripts)
    if ($ExplicitScripts) {
        return (Resolve-Path $ExplicitScripts).Path
    }

    $binDir = Split-Path -Parent $OpenOcdExe
    $installDir = Split-Path -Parent $binDir
    $candidates = @(
        (Join-Path $installDir "share\openocd\scripts"),
        (Join-Path $installDir "openocd\scripts"),
        (Join-Path $installDir "tools\scripts")
    )
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) {
            return (Resolve-Path $candidate).Path
        }
    }
    throw "OpenOCD scripts directory not found near $OpenOcdExe. Pass -OpenOcdScripts explicitly."
}

if (-not $Bitstream) {
    $Bitstream = Join-Path $targetRoot "impl\pnr\fpga_spi_pll_clock_la_lq144.fs"
}

$openOcdPath = Resolve-OpenOcdPath -PathOrCommand $OpenOcd
$scriptsPath = Resolve-OpenOcdScriptsPath -OpenOcdExe $openOcdPath -ExplicitScripts $OpenOcdScripts

Write-Host "LA mapping for this test:"
Write-Host "  CH12 = ESP32-P4 IO32 = JTAG TCK"
Write-Host "  CH13 = ESP32-P4 IO26 = JTAG TMS"
Write-Host "  CH14 = ESP32-P4 IO27 = JTAG TDI"
Write-Host "  CH15 = ESP32-P4 IO23 = JTAG TDO"
Write-Host ""
Write-Host "Mode        : $Mode"
Write-Host "Adapter speed: $AdapterKhz kHz"
Write-Host "Delay       : $DelaySeconds s"
Write-Host "OpenOCD     : $openOcdPath"
Write-Host "Scripts     : $scriptsPath"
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
