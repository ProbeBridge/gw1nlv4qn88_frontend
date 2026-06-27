$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repo "reports\sim"
$sigrokCmd = Get-Command sigrok-cli -ErrorAction SilentlyContinue
if ($sigrokCmd) {
    $sigrok = $sigrokCmd.Source
} elseif (Test-Path "D:\hbpn\tools\sigrok-cli-installed\sigrok-cli.exe") {
    $sigrok = "D:\hbpn\tools\sigrok-cli-installed\sigrok-cli.exe"
} else {
    throw "sigrok-cli not found"
}

python (Join-Path $repo "scripts\protocol_trace_to_sr.py") $outDir

& $sigrok -i (Join-Path $outDir "protocol_spi.sr") -I srzip `
    -P "spi:wordsize=32:bitorder=msb-first" `
    -A "spi=mosi-data" --protocol-decoder-samplenum |
    Set-Content -Encoding ascii (Join-Path $outDir "decoded_spi.csv")

& $sigrok -i (Join-Path $outDir "protocol_parlio_lo.sr") -I srzip `
    -P "parallel:clock_edge=rising:wordsize=1:endianness=little" `
    -A "parallel=items" --protocol-decoder-samplenum |
    Set-Content -Encoding ascii (Join-Path $outDir "decoded_parlio_lo.csv")

& $sigrok -i (Join-Path $outDir "protocol_parlio_hi.sr") -I srzip `
    -P "parallel:clock_edge=rising:wordsize=1:endianness=little" `
    -A "parallel=items" --protocol-decoder-samplenum |
    Set-Content -Encoding ascii (Join-Path $outDir "decoded_parlio_hi.csv")

for ($i = 0; $i -lt 16; $i++) {
    $name = "protocol_ides8_ch{0:D2}.sr" -f $i
    $out = "decoded_ides8_ch{0:D2}.csv" -f $i
    & $sigrok -i (Join-Path $outDir $name) -I srzip `
        -P "parallel:clock_edge=rising:wordsize=1:endianness=little" `
        -A "parallel=items" --protocol-decoder-samplenum |
        Set-Content -Encoding ascii (Join-Path $outDir $out)
}

& $sigrok -i (Join-Path $outDir "protocol_swd.sr") -I srzip `
    -P "swd:strict_start=no" --protocol-decoder-samplenum |
    Set-Content -Encoding ascii (Join-Path $outDir "decoded_swd.csv")

& $sigrok -i (Join-Path $outDir "protocol_jtag.sr") -I srzip `
    -P "jtag" --protocol-decoder-samplenum |
    Set-Content -Encoding ascii (Join-Path $outDir "decoded_jtag.csv")

python (Join-Path $repo "scripts\verify_sigrok_decoded.py") $outDir
