$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue

if (-not $iverilog) {
    $fallback = "C:\iverilog\bin\iverilog.exe"
    if (Test-Path $fallback) {
        $iverilog = @{ Source = $fallback }
    } else {
        throw "iverilog not found in PATH"
    }
}

if (-not $vvp) {
    $fallback = "C:\iverilog\bin\vvp.exe"
    if (Test-Path $fallback) {
        $vvp = @{ Source = $fallback }
    } else {
        throw "vvp not found in PATH"
    }
}

$outDir = Join-Path $repo "reports\sim"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

& $iverilog.Source -g2012 `
    -o (Join-Path $outDir "tb_la_sample_to_channel_major.vvp") `
    (Join-Path $repo "src\rtl\la_sample_to_channel_major.v") `
    (Join-Path $repo "sim\tb_la_sample_to_channel_major.v")

& $vvp.Source (Join-Path $outDir "tb_la_sample_to_channel_major.vvp") |
    Tee-Object -FilePath (Join-Path $outDir "tb_la_sample_to_channel_major.log")
