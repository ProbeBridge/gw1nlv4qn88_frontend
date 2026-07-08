param(
    [string] $FsFile = "",
    [ValidateSet("Sram", "SramVerify", "SramJtag1149", "SramJtag1149Verify", "Flash", "FlashVerify", "ScanOnly")]
    [string] $Operation = "SramJtag1149",
    [string] $Frequency = "10MHz",
    [string] $Device = "GW1N-4B",
    [int] $CableIndex = 1,
    [int] $Location = 7201,
    [string] $ExpectedId = "0x1100381B",
    [string] $Programmer = "C:\Gowin\Gowin_V1.9.12.03_x64\Programmer\bin\programmer_cli.exe"
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $Programmer)) {
    throw "programmer_cli.exe not found: $Programmer"
}

$logDir = Join-Path $repo "reports\program_fpga_ft232_bound"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$scanLog = Join-Path $logDir "scan_$stamp.log"
$programLog = Join-Path $logDir "program_$stamp.log"

function Invoke-Programmer {
    param([string[]] $ArgsList, [string] $LogPath)

    Write-Host "programmer_cli $($ArgsList -join ' ')"
    $output = & $Programmer @ArgsList 2>&1
    $exitCode = $LASTEXITCODE
    $output | Set-Content -Path $LogPath -Encoding ascii
    $output | ForEach-Object { Write-Host $_ }
    return [int]$exitCode
}

$scanArgs = @(
    "--scan",
    "--cable-index", "$CableIndex",
    "--location", "$Location",
    "--frequency", "$Frequency"
)
$scanExit = Invoke-Programmer -ArgsList $scanArgs -LogPath $scanLog
if ($scanExit -ne 0) {
    throw "Bound FT232/Gowin FT2CH cable scan failed. Expected location=$Location. See $scanLog"
}

$scanText = Get-Content -Raw -LiteralPath $scanLog
if ($ExpectedId -and $scanText -notmatch [regex]::Escape($ExpectedId)) {
    throw "Unexpected FPGA JTAG ID on bound FT232 cable. Expected $ExpectedId. See $scanLog"
}
if ($Operation -eq "ScanOnly") {
    Write-Host "ScanOnly passed: cable-index=$CableIndex location=$Location frequency=$Frequency id=$ExpectedId"
    exit 0
}

if (-not $FsFile) {
    $defaultFs = Join-Path $repo "impl\pnr\fpga_spi_slave_lq144_probe.fs"
    $FsFile = $defaultFs
}
$resolvedFs = Resolve-Path -LiteralPath $FsFile -ErrorAction Stop

$runIndex = @{
    Sram = 2
    SramVerify = 4
    SramJtag1149 = 16
    SramJtag1149Verify = 17
    Flash = 5
    FlashVerify = 6
}[$Operation]

$programArgs = @(
    "--device", $Device,
    "--run", "$runIndex",
    "--fsFile", $resolvedFs.Path,
    "--cable-index", "$CableIndex",
    "--location", "$Location",
    "--frequency", "$Frequency"
)
$programExit = Invoke-Programmer -ArgsList $programArgs -LogPath $programLog
if ($programExit -ne 0) {
    throw "FPGA programming failed. See $programLog"
}

Write-Host "FPGA programming passed:"
Write-Host "  fs=$($resolvedFs.Path)"
Write-Host "  operation=$Operation run=$runIndex"
Write-Host "  cable-index=$CableIndex location=$Location frequency=$Frequency"
Write-Host "  scan_log=$scanLog"
Write-Host "  program_log=$programLog"
