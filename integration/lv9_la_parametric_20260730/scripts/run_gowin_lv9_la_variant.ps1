[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet(8, 12, 16)]
    [int] $ChannelCount,

    [ValidateSet("io", "capture", "pipeline")]
    [string] $Stage = "io",

    [ValidateSet(
        "validated", "baseline", "timing",
        "timing_p2"
    )]
    [string] $Strategy = "validated",

    [string] $ProjectPath,
    [ValidateRange(6.0, 10.0)]
    [double] $ByteclkPeriodNs = 7.915,
    [int] $LicenseRetryCount = 5,
    [int] $LicenseRetryDelaySeconds = 10
)

$ErrorActionPreference = "Stop"
$env:QT_OPENGL = "software"
Remove-Item Env:QT_QPA_PLATFORM -ErrorAction SilentlyContinue

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir "..")).Path
$topDate = if ($Stage -eq "pipeline") { "20260731" } else { "20260730" }
$topModule = "pb_lv9_la_${Stage}_${ChannelCount}ch_top_$topDate"
$constraintBase = "lv9_la_io_${ChannelCount}ch"
$cstPath = (Resolve-Path (Join-Path $root "constraints\$constraintBase.cst")).Path
$sdcPath = (Resolve-Path (Join-Path $root "constraints\$constraintBase.sdc")).Path

if (-not $ProjectPath) {
    $expectedProject = Join-Path $root `
        "fpga_lv9_la_${Stage}_${ChannelCount}ch.gprj"
    if (Test-Path $expectedProject) {
        $ProjectPath = $expectedProject
    } else {
        $matches = @(Get-ChildItem -Path $root -File -Filter "*.gprj" |
            Where-Object { $_.BaseName -match "(^|_)${ChannelCount}ch($|_)" })
        if ($matches.Count -ne 1) {
            throw "Expected $expectedProject or exactly one ${ChannelCount}ch .gprj under $root; found $($matches.Count)"
        }
        $ProjectPath = $matches[0].FullName
    }
}
$ProjectPath = (Resolve-Path $ProjectPath).Path
$sourceProjectDir = Split-Path -Parent $ProjectPath

$strategyOptions = @{
    validated = @{
        PlaceOption = 2
        RouteOption = 1
        RouteMaxfan = 5
        ReplicateResources = 0
        ClockRouteOrder = 0
        CorrectHold = 0
    }
    baseline = @{
        PlaceOption = 0
        RouteOption = 1
        RouteMaxfan = 6
        ReplicateResources = 1
        ClockRouteOrder = 0
        CorrectHold = 0
    }
    timing = @{
        PlaceOption = 1
        RouteOption = 1
        RouteMaxfan = 4
        ReplicateResources = 1
        ClockRouteOrder = 1
        CorrectHold = 0
    }
    timing_p2 = @{
        PlaceOption = 2
        RouteOption = 1
        RouteMaxfan = 4
        ReplicateResources = 1
        ClockRouteOrder = 1
        CorrectHold = 0
    }
}
$options = $strategyOptions[$Strategy]

$gowinCandidates = @(
    "C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe",
    "D:\Gowin\Gowin_V1.9.11.02_x64\IDE\bin\gw_sh.exe"
)
$gowin = $gowinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gowin) {
    $gowinCommand = Get-Command gw_sh.exe -ErrorAction SilentlyContinue
    if (-not $gowinCommand) {
        throw "gw_sh.exe not found"
    }
    $gowin = $gowinCommand.Source
}

function Set-ProjectFilePath {
    param(
        [System.Xml.XmlElement] $Node,
        [string] $Path
    )
    $Node.SetAttribute("path", $Path.Replace("\", "/"))
    $Node.SetAttribute("enable", "1")
}

function Add-ProjectFile {
    param(
        [xml] $ProjectXml,
        [string] $Path,
        [string] $Type
    )
    $node = $ProjectXml.CreateElement("File")
    $node.SetAttribute("path", $Path.Replace("\", "/"))
    $node.SetAttribute("type", $Type)
    $node.SetAttribute("enable", "1")
    [void]$ProjectXml.Project.FileList.AppendChild($node)
}

function New-IsolatedProject {
    param(
        [string] $SourceProject,
        [string] $DestinationProject
    )

    [xml]$projectXml = Get-Content -Path $SourceProject -Raw
    $projectFiles = @($projectXml.Project.FileList.File)
    $seenCst = $false
    $seenSdc = $false

    foreach ($fileNode in $projectFiles) {
        $fileType = $fileNode.GetAttribute("type")
        if ($fileType -eq "file.cst") {
            if ($seenCst) {
                [void]$fileNode.ParentNode.RemoveChild($fileNode)
            } else {
                Set-ProjectFilePath -Node $fileNode -Path $cstPath
                $seenCst = $true
            }
            continue
        }
        if ($fileType -eq "file.sdc") {
            if ($seenSdc) {
                [void]$fileNode.ParentNode.RemoveChild($fileNode)
            } else {
                Set-ProjectFilePath -Node $fileNode -Path $sdcPath
                $seenSdc = $true
            }
            continue
        }

        $sourcePath = $fileNode.GetAttribute("path")
        if (-not [System.IO.Path]::IsPathRooted($sourcePath)) {
            $sourcePath = Join-Path $sourceProjectDir $sourcePath
        }
        $resolvedSource = (Resolve-Path $sourcePath).Path
        Set-ProjectFilePath -Node $fileNode -Path $resolvedSource
    }

    if (-not $seenCst) {
        Add-ProjectFile -ProjectXml $projectXml -Path $cstPath -Type "file.cst"
    }
    if (-not $seenSdc) {
        Add-ProjectFile -ProjectXml $projectXml -Path $sdcPath -Type "file.sdc"
    }

    $projectXml.Save($DestinationProject)
}

function Test-GowinLicenseFailure {
    param([string] $Path)
    if (-not (Test-Path $Path)) {
        return $false
    }
    $text = Get-Content -Path $Path -Raw -ErrorAction SilentlyContinue
    return $text -match "License verification failed|Server not responding|license.*failed|FlexNet|lmgrd"
}

function Invoke-GowinWithLicenseRetry {
    param(
        [string] $Exe,
        [string] $TclPath,
        [string] $LogPath
    )

    for ($attempt = 1; ; $attempt++) {
        Write-Host "gw_sh $Stage/${ChannelCount}ch/$Strategy attempt $attempt"
        $previousPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & $Exe $TclPath 2>&1 | Tee-Object -FilePath $LogPath
        $gowinExit = $LASTEXITCODE
        $ErrorActionPreference = $previousPreference

        if ($gowinExit -eq 0) {
            return
        }
        $licenseFailure = Test-GowinLicenseFailure -Path $LogPath
        if ($licenseFailure -and $attempt -le $LicenseRetryCount) {
            Write-Warning "Gowin license failure; retrying in $LicenseRetryDelaySeconds seconds"
            Start-Sleep -Seconds $LicenseRetryDelaySeconds
            continue
        }
        if ($licenseFailure) {
            throw "Gowin license failure persisted after $attempt attempts"
        }
        throw "gw_sh failed with exit code $gowinExit"
    }
}

$periodText = $ByteclkPeriodNs.ToString(
    "0.000",
    [System.Globalization.CultureInfo]::InvariantCulture
)
$periodTag = $periodText.Replace(".", "p")
$timestamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$stageReportRoot = if ($Stage -eq "io") {
    "reports\${ChannelCount}ch"
} else {
    "reports\$Stage\${ChannelCount}ch"
}
$runDir = Join-Path $root `
    "$stageReportRoot\$Strategy\${timestamp}_t$periodTag"
New-Item -ItemType Directory -Force -Path $runDir | Out-Null

$halfPeriodText = ($ByteclkPeriodNs / 2.0).ToString(
    "0.000",
    [System.Globalization.CultureInfo]::InvariantCulture
)
$sourceSdcText = Get-Content -Path $sdcPath -Raw
$byteclkPattern = '(?m)^create_clock -name byteclk_125 -period [0-9.]+ -waveform \{0\.000 [0-9.]+\} \[get_pins .+\]$'
$byteclkReplacement = "create_clock -name byteclk_125 -period $periodText -waveform {0.000 $halfPeriodText} [get_pins {u_product/u_tx_pll/rpll_inst/CLKOUTD}]"
$runSdcText = [regex]::Replace(
    $sourceSdcText,
    $byteclkPattern,
    $byteclkReplacement
)
if ($runSdcText -eq $sourceSdcText -and
    $sourceSdcText -notmatch "-period $([regex]::Escape($periodText)) ") {
    throw "Could not override byteclk_125 in $sdcPath"
}
$runSdcPath = Join-Path $runDir `
    "lv9_la_${Stage}_${ChannelCount}ch_t${periodText}.sdc"
[System.IO.File]::WriteAllText(
    $runSdcPath,
    $runSdcText,
    [System.Text.Encoding]::ASCII
)
$sdcPath = $runSdcPath

$isolatedProject = Join-Path $runDir `
    "fpga_lv9_la_${Stage}_${ChannelCount}ch.gprj"
$tclPath = Join-Path $runDir "run.tcl"
$logPath = Join-Path $runDir "gw_sh.log"
$outputBase = "fpga_lv9_la_${Stage}_${ChannelCount}ch_$Strategy"

New-IsolatedProject -SourceProject $ProjectPath -DestinationProject $isolatedProject

$projectForTcl = $isolatedProject.Replace("\", "/")
$tcl = @"
open_project {$projectForTcl}
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
set_option -top_module $topModule
set_option -output_base_name $outputBase
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order $($options.ClockRouteOrder)
set_option -replicate_resources $($options.ReplicateResources)
set_option -place_option $($options.PlaceOption)
set_option -route_option $($options.RouteOption)
set_option -route_maxfan $($options.RouteMaxfan)
set_option -correct_hold_violation $($options.CorrectHold)
set_option -gen_text_timing_rpt 1
run all
exit
"@
[System.IO.File]::WriteAllText($tclPath, $tcl, [System.Text.Encoding]::ASCII)

Push-Location $runDir
try {
    Invoke-GowinWithLicenseRetry -Exe $gowin -TclPath $tclPath -LogPath $logPath
} finally {
    Pop-Location
}

$pnrDir = Join-Path $runDir "impl\pnr"
$bitstream = Get-ChildItem -Path $pnrDir -File -Filter "*.fs" -ErrorAction SilentlyContinue |
    Select-Object -First 1
if (-not $bitstream) {
    throw "gw_sh returned success but no bitstream was found under $pnrDir"
}

Write-Host "PASS build $Stage/${ChannelCount}ch/$Strategy"
Write-Host "byteclk_period_ns=$periodText"
Write-Host "run_dir=$runDir"
Write-Host "bitstream=$($bitstream.FullName)"
