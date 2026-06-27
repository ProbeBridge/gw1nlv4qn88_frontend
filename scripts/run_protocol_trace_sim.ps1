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

$outDir = Join-Path $repo "reports\sim"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$vvpOut = Join-Path $outDir "tb_protocol_trace.vvp"

Push-Location $repo
try {
    & $iverilog.Source -g2012 `
        -o $vvpOut `
        (Join-Path $repo "src\rtl\la_rle_stream_encoder.v") `
        (Join-Path $repo "sim\tb_protocol_trace.v")
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_protocol_trace.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "scripts\decode_protocol_trace.py") $outDir
    if ($LASTEXITCODE -ne 0) { throw "protocol decode failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "scripts\csv_words_to_sr.py") `
        (Join-Path $outDir "protocol_parlio.csv") `
        (Join-Path $outDir "protocol_parlio.sr")
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
