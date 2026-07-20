[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $ProjectPath,
    [string] $NetlistPath = "",
    [string] $PnrReportPath = ""
)

# Product policy: this is a hard gate with no command-line bypass. A permitted
# on-chip oscillator would require an explicit, human-reviewed source change.
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-CommentFreeVerilog {
    param([Parameter(Mandatory = $true)] [string] $Path)

    $text = Get-Content -LiteralPath $Path -Raw
    $text = [regex]::Replace($text, '(?s)/\*.*?\*/', '')
    return [regex]::Replace($text, '(?m)//.*$', '')
}

function Get-PrimitiveInstances {
    param(
        [Parameter(Mandatory = $true)] [string] $Text,
        [Parameter(Mandatory = $true)] [string] $Primitive
    )

    $escapedPrimitive = [regex]::Escape($Primitive)
    $pattern =
        '(?is)(?<![A-Za-z0-9_$])' + $escapedPrimitive +
        '(?![A-Za-z0-9_$])' +
        '\s*(?:#\s*\([^;]*?\)\s*)?' +
        '(?:\(\*.*?\*\)\s*)?' +
        '(?:\\\S+|[A-Za-z_$][A-Za-z0-9_$]*)\s*' +
        '\((?<ports>[^;]*?)\)\s*;'
    return @([regex]::Matches($Text, $pattern,
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase))
}

function Get-NamedPortNet {
    param(
        [Parameter(Mandatory = $true)] [string] $Ports,
        [Parameter(Mandatory = $true)] [string] $Port
    )

    $match = [regex]::Match(
        $Ports,
        '(?is)\.' + [regex]::Escape($Port) +
            '\s*\(\s*(?<net>[A-Za-z_$][A-Za-z0-9_$.\[\]]*)\s*\)',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $match.Success) {
        return $null
    }
    return $match.Groups['net'].Value
}

function Add-VerilogSource {
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[string]] $Seen,
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[string]] $Paths,
        [Parameter(Mandatory = $true)] [string] $ProjectDirectory
    )

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Verilog source not found: $fullPath"
    }
    if (-not $Seen.Add($fullPath)) {
        return
    }
    $Paths.Add($fullPath)

    $source = Get-CommentFreeVerilog -Path $fullPath
    $includes = [regex]::Matches(
        $source,
        '(?im)^\s*`include\s+"(?<path>[^"]+)"')
    foreach ($include in $includes) {
        $relativePath = $include.Groups['path'].Value
        $sourceRelative = Join-Path (Split-Path -Parent $fullPath) $relativePath
        $projectRelative = Join-Path $ProjectDirectory $relativePath
        if (Test-Path -LiteralPath $sourceRelative -PathType Leaf) {
            Add-VerilogSource -Path $sourceRelative -Seen $Seen -Paths $Paths `
                -ProjectDirectory $ProjectDirectory
        } elseif (Test-Path -LiteralPath $projectRelative -PathType Leaf) {
            Add-VerilogSource -Path $projectRelative -Seen $Seen -Paths $Paths `
                -ProjectDirectory $ProjectDirectory
        } else {
            throw "Included Verilog source cannot be audited: $relativePath (from $fullPath)"
        }
    }
}

$projectFullPath = [System.IO.Path]::GetFullPath($ProjectPath)
if (-not (Test-Path -LiteralPath $projectFullPath -PathType Leaf)) {
    throw "Project file not found: $projectFullPath"
}
$projectDirectory = Split-Path -Parent $projectFullPath
[xml]$project = Get-Content -LiteralPath $projectFullPath -Raw
$enabledFiles = @($project.Project.FileList.File | Where-Object {
    [string]$_.enable -eq "1"
})
$inputPaths = @($projectFullPath)
$listedVerilogPaths = @()
$cstPaths = @()
$sdcPaths = @()
foreach ($file in $enabledFiles) {
    $path = [System.IO.Path]::GetFullPath(
        (Join-Path $projectDirectory ([string]$file.path)))
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Enabled project input not found: $path"
    }
    $inputPaths += $path
    $fileType = [string]$file.type
    $extension = [System.IO.Path]::GetExtension($path)
    if ($fileType -match '(?i)^file\.(?:system)?verilog(?:header)?$' -or
        $extension -match '(?i)^\.(?:v|sv|vh|svh)$') {
        $listedVerilogPaths += $path
    } elseif ($fileType -match '(?i)^file\.cst$') {
        $cstPaths += $path
    } elseif ($fileType -match '(?i)^file\.sdc$') {
        $sdcPaths += $path
    }
}

$verilogSeen = New-Object 'System.Collections.Generic.HashSet[string]' `
    ([System.StringComparer]::OrdinalIgnoreCase)
$verilogList = New-Object 'System.Collections.Generic.List[string]'
foreach ($path in $listedVerilogPaths) {
    Add-VerilogSource -Path $path -Seen $verilogSeen -Paths $verilogList `
        -ProjectDirectory $projectDirectory
}
$verilogPaths = @($verilogList)
$inputPaths = @($inputPaths + $verilogPaths | Select-Object -Unique)

$oscillatorPattern =
    '(?<![A-Za-z0-9_$])(?:OSC[A-Za-z0-9_$]*|ROSC[A-Za-z0-9_$]*)' +
    '(?![A-Za-z0-9_$])' +
    '\s*(?:#\s*\([^;]*?\)\s*)?' +
    '(?:\(\*.*?\*\)\s*)?' +
    '(?:\\\S+|[A-Za-z_$][A-Za-z0-9_$]*)\s*\('
$oscillatorRegex = [regex]::new(
    $oscillatorPattern,
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor
    [System.Text.RegularExpressions.RegexOptions]::Singleline)
$combinedSource = New-Object System.Text.StringBuilder
$topSourceCount = 0
foreach ($path in $verilogPaths) {
    $source = Get-CommentFreeVerilog -Path $path
    if ($oscillatorRegex.IsMatch($source)) {
        throw "On-chip oscillator primitive is forbidden without manual authorization: $path"
    }
    $hasExternalInput = $source -match
        '\binput\s+(?:(?:wire|logic|reg)\s+)?(?:signed\s+)?' +
        '(?:\[[^\]]+\]\s*)?osc_50m\b'
    $hasDirectFastClock = $source -match
        '\bwire\s+fast_clk\s*=\s*osc_50m\s*;' -or
        $source -match '\bassign\s+fast_clk\s*=\s*osc_50m\s*;'
    $hasCsiReference = $source -match
        '\.clkin_50m\s*\(\s*osc_50m\s*\)'
    $hasSampleReference = $source -match
        '\.ref_clk_50m\s*\(\s*osc_50m\s*\)'
    if ($hasExternalInput -and $hasDirectFastClock -and $hasCsiReference -and
        $hasSampleReference) {
        $topSourceCount++
    }
    [void]$combinedSource.AppendLine($source)
}

if ($topSourceCount -ne 1) {
    throw "Expected exactly one top-level external-clock integration source, found $topSourceCount"
}

if ($cstPaths.Count -ne 1) {
    throw "Expected one enabled CST file, found $($cstPaths.Count)"
}
$cstText = Get-Content -LiteralPath $cstPaths[0] -Raw
if ($cstText -notmatch '(?m)^\s*IO_LOC\s+"osc_50m"\s+98\s*;') {
    throw "External osc_50m must be constrained to FPGA pin 98"
}

if ($sdcPaths.Count -ne 1) {
    throw "Expected one enabled SDC file, found $($sdcPaths.Count)"
}
$sdcText = Get-Content -LiteralPath $sdcPaths[0] -Raw
if ($sdcText -notmatch
    '(?im)^\s*create_clock\b[^\r\n]*-period\s+20(?:\.0+)?\b[^\r\n]*' +
    '\[get_ports\s+\{?osc_50m\}?\]') {
    throw "SDC must constrain external osc_50m as a 20 ns clock"
}

if (-not [string]::IsNullOrWhiteSpace($NetlistPath)) {
    $netlistFullPath = [System.IO.Path]::GetFullPath($NetlistPath)
    if (-not (Test-Path -LiteralPath $netlistFullPath -PathType Leaf)) {
        throw "Synthesis netlist not found: $netlistFullPath"
    }
    $latestInput = ($inputPaths | ForEach-Object {
        (Get-Item -LiteralPath $_).LastWriteTimeUtc
    } | Measure-Object -Maximum).Maximum
    if ((Get-Item -LiteralPath $netlistFullPath).LastWriteTimeUtc -lt
        $latestInput) {
        throw "Synthesis netlist is older than an enabled project input"
    }

    $netlistText = Get-CommentFreeVerilog -Path $netlistFullPath
    if ($oscillatorRegex.IsMatch($netlistText)) {
        throw "On-chip oscillator primitive found in synthesized netlist: $netlistFullPath"
    }

    $pllInstances = @(Get-PrimitiveInstances -Text $netlistText `
        -Primitive 'rPLL')
    $clkdivInstances = @(Get-PrimitiveInstances -Text $netlistText `
        -Primitive 'CLKDIV')
    $dcsInstances = @(Get-PrimitiveInstances -Text $netlistText `
        -Primitive 'DCS')
    $ibufInstances = @(Get-PrimitiveInstances -Text $netlistText `
        -Primitive 'IBUF')
    $externalClockNets = @($ibufInstances | ForEach-Object {
        $inputNet = Get-NamedPortNet -Ports $_.Groups['ports'].Value -Port 'I'
        if ($inputNet -ieq 'osc_50m') {
            Get-NamedPortNet -Ports $_.Groups['ports'].Value -Port 'O'
        }
    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique)
    if ($externalClockNets.Count -ne 1) {
        throw "Expected one osc_50m input buffer in synthesized netlist, found $($externalClockNets.Count)"
    }
    $externalPllInputs = @($pllInstances | Where-Object {
        (Get-NamedPortNet -Ports $_.Groups['ports'].Value -Port 'CLKIN') `
            -ieq $externalClockNets[0]
    }).Count
    if ($pllInstances.Count -ne 2 -or $clkdivInstances.Count -ne 1 -or
        $dcsInstances.Count -ne 2 -or $externalPllInputs -ne 2) {
        throw "Unexpected synthesized clock tree: rPLL=$($pllInstances.Count) CLKDIV=$($clkdivInstances.Count) DCS=$($dcsInstances.Count) external_PLL_inputs=$externalPllInputs"
    }
}

if (-not [string]::IsNullOrWhiteSpace($PnrReportPath)) {
    $pnrFullPath = [System.IO.Path]::GetFullPath($PnrReportPath)
    if (-not (Test-Path -LiteralPath $pnrFullPath -PathType Leaf)) {
        throw "PNR report not found: $pnrFullPath"
    }
    $latestInput = ($inputPaths | ForEach-Object {
        (Get-Item -LiteralPath $_).LastWriteTimeUtc
    } | Measure-Object -Maximum).Maximum
    if ((Get-Item -LiteralPath $pnrFullPath).LastWriteTimeUtc -lt
        $latestInput) {
        throw "PNR report is older than an enabled project input"
    }
    $pnrText = Get-Content -LiteralPath $pnrFullPath -Raw
    if ($pnrText -notmatch
        '(?m)^osc_50m\s*\|\s*-\s*\|\s*98/1\s*\|\s*Y\s*\|\s*in\s*\|') {
        throw "PNR pin report does not show osc_50m as the pin 98 input"
    }
}

Write-Host ("PASS external-clock audit: {0} listed/{1} expanded Verilog sources, pin98, no on-chip oscillator" -f
    $listedVerilogPaths.Count, $verilogPaths.Count)
