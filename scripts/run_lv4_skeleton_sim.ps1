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
$capDir = Join-Path $repo "caputure\lv4_skeleton"
$vvpOut = Join-Path $outDir "tb_lv4_rle_resource_skeleton.vvp"
$dsview = "D:\hbpn\tools\sr_to_dsview_fast.py"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $capDir | Out-Null

Push-Location $repo
try {
    & $iverilog.Source -g2012 -DSIM `
        -o $vvpOut `
        (Join-Path $repo "src\rtl\la_sample_to_channel_major.v") `
        (Join-Path $repo "src\rtl\la_lv4_rle_resource_skeleton.v") `
        (Join-Path $repo "sim\tb_lv4_rle_resource_skeleton.v")
    if ($LASTEXITCODE -ne 0) { throw "iverilog failed with exit code $LASTEXITCODE" }

    & $vvp.Source $vvpOut | Tee-Object -FilePath (Join-Path $outDir "tb_lv4_rle_resource_skeleton.log")
    if ($LASTEXITCODE -ne 0) { throw "vvp failed with exit code $LASTEXITCODE" }

    Copy-Item -Force (Join-Path $outDir "tb_lv4_rle_resource_skeleton.vcd") (Join-Path $capDir "tb_lv4_rle_resource_skeleton.vcd")
    Copy-Item -Force (Join-Path $outDir "lv4_skeleton_parlio.csv") (Join-Path $capDir "lv4_skeleton_parlio.csv")
    Copy-Item -Force (Join-Path $outDir "lv4_skeleton_spi.csv") (Join-Path $capDir "lv4_skeleton_spi.csv")

    python (Join-Path $repo "scripts\lv4_parlio_csv_to_sr.py") `
        (Join-Path $capDir "lv4_skeleton_parlio.csv") `
        $capDir
    if ($LASTEXITCODE -ne 0) { throw "SR conversion failed with exit code $LASTEXITCODE" }

    foreach ($lane in @("lo", "hi")) {
        $sr = Join-Path $capDir "lv4_skeleton_parlio_$lane.sr"
        $dsl = Join-Path $capDir "lv4_skeleton_parlio_$lane.dsl"
        python $dsview $sr -o $dsl --decoder-json (Join-Path $capDir "parallel8_decoder.json") --force
        if ($LASTEXITCODE -ne 0) { throw "DSL conversion failed with exit code $LASTEXITCODE" }
    }

    $sigrokCmd = Get-Command sigrok-cli -ErrorAction SilentlyContinue
    if ($sigrokCmd) {
        $sigrok = $sigrokCmd.Source
    } elseif (Test-Path "D:\hbpn\tools\sigrok-cli-installed\sigrok-cli.exe") {
        $sigrok = "D:\hbpn\tools\sigrok-cli-installed\sigrok-cli.exe"
    } else {
        throw "sigrok-cli not found"
    }

    foreach ($lane in @("lo", "hi")) {
        & $sigrok -i (Join-Path $capDir "lv4_skeleton_parlio_$lane.sr") -I srzip `
            -P "parallel:clock_edge=rising:wordsize=8:endianness=little" `
            -A "parallel=items" --protocol-decoder-samplenum |
            Set-Content -Encoding ascii (Join-Path $capDir "decoded_parlio_$lane.txt")
        if ($LASTEXITCODE -ne 0) { throw "sigrok-cli parallel decode failed with exit code $LASTEXITCODE" }
    }
} finally {
    Pop-Location
}
