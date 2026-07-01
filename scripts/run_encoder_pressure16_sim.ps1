param(
    [int]$RawChannels = 0,
    [int]$Blocks = 32,
    [ValidateSet(0, 1)]
    [int]$ForceRaw = 0,
    [int]$MaxCapCycles = 200000,
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) { $iverilog = @{ Source = $fallback } } else { throw "iverilog not found" }
}
if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) { $vvp = @{ Source = $fallback } } else { throw "vvp not found" }
}

$outDir = Join-Path $repo "reports\sim\encoder_pressure16"
$vvpOut = Join-Path $outDir "tb_la_encoder_pressure16.vvp"
$log = Join-Path $outDir ("pressure_rawch{0}_forceraw{1}_blocks{2}.log" -f $RawChannels, $ForceRaw, $Blocks)

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    $defines = @(
        "-DTB_PRESSURE_RAW_CH=$RawChannels",
        "-DTB_PRESSURE_BLOCKS=$Blocks",
        "-DTB_PRESSURE_FORCE_RAW=$ForceRaw",
        "-DTB_PRESSURE_MAX_CAP_CYCLES=$MaxCapCycles"
    )
    if (-not $Vcd) {
        $defines += "-DNO_VCD"
    }

    $iverilogArgs = @(
        "-g2012",
        "-DSIM"
    ) + $defines + @(
        "-I",
        (Join-Path $repo "src\rtl"),
        "-y",
        (Join-Path $repo "src\rtl"),
        "-s",
        "tb_la_encoder_pressure16",
        "-o",
        $vvpOut,
        (Join-Path $repo "sim\tb_la_encoder_pressure16.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
