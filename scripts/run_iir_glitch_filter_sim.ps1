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

$outDir = Join-Path $repo "reports\sim\iir_glitch_filter"
$waveDir = Join-Path $repo "wave\la_iir_glitch_filter"
$vvpOut = Join-Path $outDir "tb_la_iir_glitch_filter16.vvp"
$prefix = "la_iir_glitch_filter"
$sr = Join-Path $waveDir "$prefix.sr"
$dsl = Join-Path $waveDir "$prefix.dsl"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

Push-Location $repo
try {
    $iverilogArgs = @(
        "-g2012",
        "-DSIM",
        "-I",
        (Join-Path $repo "src\rtl"),
        "-s",
        "tb_la_iir_glitch_filter16",
        "-o",
        $vvpOut,
        (Join-Path $repo "src\rtl\la_iir_glitch_filter16.v"),
        (Join-Path $repo "sim\tb_la_iir_glitch_filter16.v")
    )

    & $iverilog.Source @iverilogArgs
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_la_iir_glitch_filter16.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    Copy-Item -Force (Join-Path $outDir "tb_la_iir_glitch_filter16.vcd") (Join-Path $waveDir "$prefix.vcd")
    Copy-Item -Force (Join-Path $outDir "iir_glitch_filter.csv") (Join-Path $waveDir "$prefix.csv")

    python (Join-Path $repo "scripts\iir_filter_csv_to_sr.py") `
        (Join-Path $waveDir "$prefix.csv") `
        $sr
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "skill\sr_to_dsview_fast.py") $sr -o $dsl --force
    if ($LASTEXITCODE -ne 0) { throw "DSL conversion failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
