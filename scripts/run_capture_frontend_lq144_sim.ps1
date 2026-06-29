$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
$vvp = Get-Command vvp -ErrorAction SilentlyContinue
$python = Get-Command python -ErrorAction SilentlyContinue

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

if (-not $python) {
    throw "python not found in PATH"
}

$sigrok = Get-Command sigrok-cli -ErrorAction SilentlyContinue
if (-not $sigrok) {
    $fallback = "C:\Program Files\sigrok\sigrok-cli\sigrok-cli.exe"
    if (Test-Path $fallback) {
        $sigrok = @{ Source = $fallback }
    } else {
        throw "sigrok-cli not found in PATH or default install path"
    }
}

$outDir = Join-Path $repo "reports\sim\la_capture_frontend_lq144"
$waveDir = Join-Path $repo "wave\la_capture_frontend_lq144"
$vvpOut = Join-Path $outDir "tb_la_capture_frontend_lq144.vvp"
$log = Join-Path $outDir "tb_la_capture_frontend_lq144.log"
$vcd = Join-Path $waveDir "la_capture_frontend_lq144_pass.vcd"
$converter = Join-Path $repo "skill\sr_to_dsview_fast.py"
$vcdToDsl = Join-Path $repo "skill\vcd_to_dsl.py"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $waveDir | Out-Null

Push-Location $repo
try {
    & $iverilog.Source -g2012 `
        -o $vvpOut `
        (Join-Path $repo "sim\gowin_ddr_16bit_sim.v") `
        (Join-Path $repo "src\rtl\la_sample_to_channel_major.v") `
        (Join-Path $repo "src\rtl\la_frontend_16bit.v") `
        (Join-Path $repo "src\rtl\la_capture_frontend_lq144.v") `
        (Join-Path $repo "sim\tb_la_capture_frontend_lq144.v")

    & $vvp.Source $vvpOut 2>&1 | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) {
        throw "vvp failed with exit code $LASTEXITCODE"
    }

    $logText = Get-Content -LiteralPath $log -Raw
    if ($logText -notmatch "PASS la_capture_frontend_lq144") {
        throw "simulation did not report PASS"
    }

    & $python.Source $vcdToDsl $vcd `
        --output-dir $waveDir `
        --stem "la_capture_frontend_lq144_pass" `
        --sigrok-cli $sigrok.Source `
        --converter $converter `
        --numchannels 64 `
        --samplerate 400000000 `
        --force
} finally {
    Pop-Location
}
