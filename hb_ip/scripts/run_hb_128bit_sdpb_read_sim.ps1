param(
    [switch]$Vcd
)

$ErrorActionPreference = "Stop"

$scriptDir = $PSScriptRoot
$ipDir = Split-Path -Parent $scriptDir
$repo = Split-Path -Parent $ipDir
$outDir = Join-Path $ipDir "reports\sim"
$log = Join-Path $outDir "tb_hb_128bit_sdpb_read.log"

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

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Push-Location $repo
try {
    $baseDefines = @("-DSIM")
    if (-not $Vcd) {
        $baseDefines += "-DNO_VCD"
    }

    $modes = @(
        @{ Name = "bypass";   Defines = @() },
        @{ Name = "pipeline"; Defines = @("-DREAD_MODE_PIPE") }
    )

    if (Test-Path $log) { Remove-Item -LiteralPath $log }
    foreach ($mode in $modes) {
        $vvpOut = Join-Path $outDir ("tb_hb_128bit_sdpb_read_{0}.vvp" -f $mode.Name)
        $defines = $baseDefines + $mode.Defines

        $iverilogArgs = @(
            "-g2012"
        ) + $defines + @(
            "-I", (Join-Path $ipDir "rtl"),
            "-s", "tb_hb_128bit_sdpb_read",
            "-o", $vvpOut,
            (Join-Path $ipDir "rtl\hb_128bit_sdpb_read.v"),
            (Join-Path $ipDir "sim\tb_hb_128bit_sdpb_read.v")
        )

        & $iverilog.Source @iverilogArgs
        if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

        & $vvp.Source $vvpOut | Tee-Object -FilePath $log -Append
        if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
    }
} finally {
    Pop-Location
}
