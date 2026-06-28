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
$capDir = Join-Path $repo "caputure\csi2_la_packetizer"
$vvpOut = Join-Path $outDir "tb_csi2_la_packetizer.vvp"
$dsview = "D:\hbpn\tools\sr_to_dsview_fast.py"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $capDir | Out-Null

Push-Location $repo
try {
    & $iverilog.Source -g2012 `
        -o $vvpOut `
        (Join-Path $repo "src\rtl\csi2_la_packetizer.v") `
        (Join-Path $repo "sim\tb_csi2_la_packetizer.v")
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_csi2_la_packetizer.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    python (Join-Path $repo "scripts\check_csi2_la_packet.py") `
        (Join-Path $outDir "csi2_la_packetizer_words.csv")
    if ($LASTEXITCODE -ne 0) { throw "CSI-2 packet check failed with exit code $LASTEXITCODE" }

    Copy-Item -Force (Join-Path $outDir "tb_csi2_la_packetizer.vcd") `
        (Join-Path $capDir "tb_csi2_la_packetizer.vcd")
    Copy-Item -Force (Join-Path $outDir "csi2_la_packetizer_words.csv") `
        (Join-Path $capDir "csi2_la_packetizer_words.csv")

    python (Join-Path $repo "scripts\parallel16_words_to_parallel8_sr.py") `
        (Join-Path $capDir "csi2_la_packetizer_words.csv") `
        $capDir `
        "csi2_la_packetizer"
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }

    foreach ($lane in @("lane0", "lane1")) {
        $sr = Join-Path $capDir "csi2_la_packetizer_$lane.sr"
        $dsl = Join-Path $capDir "csi2_la_packetizer_$lane.dsl"
        python $dsview $sr -o $dsl --decoder-json (Join-Path $capDir "csi2_la_packetizer_parallel8_decoder.json") --force
        if ($LASTEXITCODE -ne 0) { throw "DSL conversion failed with exit code $LASTEXITCODE" }
    }
} finally {
    Pop-Location
}
