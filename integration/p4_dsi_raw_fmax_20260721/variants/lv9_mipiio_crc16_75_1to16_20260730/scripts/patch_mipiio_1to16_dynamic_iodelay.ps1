param(
    [Parameter(Mandatory = $true)][string] $Source,
    [Parameter(Mandatory = $true)][string] $Destination,
    [switch] $BypassLaneAlignment,
    [switch] $RawIdesOutput
)

$ErrorActionPreference = "Stop"
if ($BypassLaneAlignment -and $RawIdesOutput) {
    throw "Choose only one of -BypassLaneAlignment or -RawIdesOutput"
}
$sourcePath = (Resolve-Path -LiteralPath $Source).Path
$destinationPath = [System.IO.Path]::GetFullPath($Destination)
$lines = [System.Collections.Generic.List[string]]::new()
foreach ($line in [System.IO.File]::ReadAllLines($sourcePath)) {
    $lines.Add($line)
}

function Find-UniqueLine {
    param([string] $Pattern, [string] $Description)

    $indices = @()
    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -match $Pattern) {
            $indices += $index
        }
    }
    if ($indices.Count -ne 1) {
        throw "Expected one $Description line, found $($indices.Count)"
    }
    return $indices[0]
}

$modulePortIndex = Find-UniqueLine `
    -Pattern '^\s*data_term_en,\s*$' `
    -Description "module data_term_en port"
$lines.Insert($modulePortIndex + 1, "`tdelay_sdtap,")
$lines.Insert($modulePortIndex + 2, "`tdelay_setn,")
$lines.Insert($modulePortIndex + 3, "`tdelay_value,")
$lines.Insert($modulePortIndex + 4, "`tdelay_flag,")

$inputIndex = Find-UniqueLine `
    -Pattern '^input data_term_en;\s*$' `
    -Description "data_term_en declaration"
$lines.Insert($inputIndex + 1, "input [1:0] delay_sdtap;")
$lines.Insert($inputIndex + 2, "input [1:0] delay_setn;")
$lines.Insert($inputIndex + 3, "input [1:0] delay_value;")
$lines.Insert($inputIndex + 4, "output [1:0] delay_flag;")

$wireIndex = Find-UniqueLine `
    -Pattern '^wire data_term_en;\s*$' `
    -Description "data_term_en wire"
$lines.Insert($wireIndex + 1, "wire [1:0] delay_sdtap;")
$lines.Insert($wireIndex + 2, "wire [1:0] delay_setn;")
$lines.Insert($wireIndex + 3, "wire [1:0] delay_value;")
$lines.Insert($wireIndex + 4, "wire [1:0] delay_flag;")

foreach ($lane in @(0, 1)) {
    $instancePattern =
        "^IODELAY\s+\\DPHY_RX_INST/u_idesx8/udel_dataini$lane\s+\(\s*$"
    $instanceIndex = Find-UniqueLine `
        -Pattern $instancePattern `
        -Description "lane$lane IODELAY instance"
    $endIndex = $instanceIndex + 1
    while (($endIndex -lt $lines.Count) -and
           ($lines[$endIndex] -notmatch '^\);\s*$')) {
        $endIndex++
    }
    if ($endIndex -ge $lines.Count) {
        throw "Lane$lane IODELAY instance has no closing parenthesis"
    }

    $seen = [ordered]@{ SETN = 0; SDTAP = 0; VALUE = 0; DF = 0 }
    for ($index = $instanceIndex + 1; $index -lt $endIndex; $index++) {
        if ($lines[$index] -match '^\s*\.SETN\(GND\),\s*$') {
            $lines[$index] = "`t.SETN(delay_setn[$lane]),"
            $seen["SETN"] = [int]$seen["SETN"] + 1
        } elseif ($lines[$index] -match '^\s*\.SDTAP\(GND\),\s*$') {
            $lines[$index] = "`t.SDTAP(delay_sdtap[$lane]),"
            $seen["SDTAP"] = [int]$seen["SDTAP"] + 1
        } elseif ($lines[$index] -match '^\s*\.VALUE\(GND\),\s*$') {
            $lines[$index] = "`t.VALUE(delay_value[$lane]),"
            $seen["VALUE"] = [int]$seen["VALUE"] + 1
        } elseif ($lines[$index] -match '^\s*\.DF\(.+\)\s*$') {
            $lines[$index] = "`t.DF(delay_flag[$lane])"
            $seen["DF"] = [int]$seen["DF"] + 1
        }
    }
    foreach ($port in $seen.Keys) {
        if ($seen[$port] -ne 1) {
            throw "Lane$lane IODELAY expected one $port port, found $($seen[$port])"
        }
    }

    $staticPattern =
        "^defparam\s+\\DPHY_RX_INST/u_idesx8/udel_dataini$lane\s+" +
        "\.C_STATIC_DLY=\d+;\s*$"
    $staticIndex = Find-UniqueLine `
        -Pattern $staticPattern `
        -Description "lane$lane static delay"
    $lines[$staticIndex] =
        "defparam \DPHY_RX_INST/u_idesx8/udel_dataini$lane " +
        ".C_STATIC_DLY=0;"
}

$outputMode = "aligned"
if ($BypassLaneAlignment -or $RawIdesOutput) {
    $dataOut1WireIndex = Find-UniqueLine `
        -Pattern '^wire \[15:0\] data_out1;\s*$' `
        -Description "data_out1 wire"
    $lines.Insert(
        $dataOut1WireIndex + 1,
        "wire [15:0] pb_internal_aligned_data_out0;"
    )
    $lines.Insert(
        $dataOut1WireIndex + 2,
        "wire [15:0] pb_internal_aligned_data_out1;"
    )

    foreach ($lane in @(0, 1)) {
        $replacementCount = 0
        for ($index = 0; $index -lt $lines.Count; $index++) {
            if ($lines[$index] -match (
                "^(\s*)\.Q\(data_out$lane\[(\d+)\]\)(,?)\s*$"
            )) {
                $indent = $Matches[1]
                $bit = $Matches[2]
                $comma = $Matches[3]
                $lines[$index] =
                    "$indent.Q(pb_internal_aligned_data_out$lane[$bit])$comma"
                $replacementCount++
            }
        }
        if ($replacementCount -ne 16) {
            throw (
                "Expected 16 lane$lane aligned output drivers, found " +
                $replacementCount
            )
        }
    }

    $assignIndex = Find-UniqueLine `
        -Pattern '^wire reset_n;\s*$' `
        -Description "reset_n wire"
    if ($BypassLaneAlignment) {
        $lines.Insert(
            $assignIndex + 1,
            "assign data_out0 = \DPHY_RX_INST/u_Aligner/lane0 ;"
        )
        $lines.Insert(
            $assignIndex + 2,
            "assign data_out1 = \DPHY_RX_INST/u_Aligner/lane1 ;"
        )
        $outputMode = "per-lane-aligned"
    } else {
        $lines.Insert(
            $assignIndex + 1,
            "assign data_out0 = \DPHY_RX_INST/data0 ;"
        )
        $lines.Insert(
            $assignIndex + 2,
            "assign data_out1 = \DPHY_RX_INST/data1 ;"
        )
        $outputMode = "raw-ides"
    }
}

$destinationDirectory = Split-Path -Parent $destinationPath
New-Item -ItemType Directory -Force -Path $destinationDirectory | Out-Null
[System.IO.File]::WriteAllLines(
    $destinationPath,
    $lines,
    [System.Text.Encoding]::ASCII
)
Write-Host (
    "Patched dynamic 1:16 MIPI-IO IODELAY netlist " +
    "(output=$outputMode): $destinationPath"
)
