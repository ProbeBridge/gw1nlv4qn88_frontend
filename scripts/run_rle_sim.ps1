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

$vvpOut = Join-Path $outDir "tb_la_rle_stream_encoder.vvp"
$words = Join-Path $outDir "tb_la_rle_stream_encoder_words.csv"
$sr = Join-Path $outDir "tb_la_rle_stream_encoder.sr"

Push-Location $repo
try {
    & $iverilog.Source -g2012 `
        -o $vvpOut `
        (Join-Path $repo "src\rtl\la_rle_stream_encoder.v") `
        (Join-Path $repo "sim\tb_la_rle_stream_encoder.v")

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_la_rle_stream_encoder.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }
    python (Join-Path $repo "scripts\verify_rle_records.py") $words
    if ($LASTEXITCODE -ne 0) { throw "RLE verification failed with exit code $LASTEXITCODE" }
    python (Join-Path $repo "scripts\csv_words_to_sr.py") $words $sr
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
