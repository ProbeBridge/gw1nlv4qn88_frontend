$ErrorActionPreference = "Stop"

$SimDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $SimDir
$Iverilog = "C:\iverilog\bin\iverilog.exe"
$Vvp = "C:\iverilog\bin\vvp.exe"
$Packetizer = Join-Path $Root `
    "rtl\csi\pb_csi2_custom_packet_dphy_2lane_f7.v"

if (!(Test-Path -LiteralPath $Iverilog)) {
    $Iverilog = (Get-Command iverilog.exe -ErrorAction Stop).Source
}
if (!(Test-Path -LiteralPath $Vvp)) {
    $Vvp = (Get-Command vvp.exe -ErrorAction Stop).Source
}

$Tests = @(
    @{
        Top = "tb_pb_csi2_custom_packet_dphy_2lane_f7_fixed_gap0"
        Testbench = "tb_pb_csi2_custom_packet_dphy_2lane_f7_fixed_gap0.v"
        Pass = "PASS: F7 one-hot fixed-zero-packet-gap custom 2-lane CSI-2"
    },
    @{
        Top = "tb_pb_csi2_custom_packet_dphy_underflow_sideband_20260731"
        Testbench = "tb_pb_csi2_custom_packet_dphy_underflow_sideband_20260731.v"
        Pass = "PASS underflow sideband matches payload terminal semantics"
    }
)

foreach ($Test in $Tests) {
    $OutFile = Join-Path ([System.IO.Path]::GetTempPath()) `
        ("{0}_{1}.vvp" -f `
            $Test.Top,
            [System.Guid]::NewGuid().ToString("N"))
    try {
        & $Iverilog -g2012 -Wall -s $Test.Top -o $OutFile `
            $Packetizer `
            (Join-Path $SimDir $Test.Testbench)
        if ($LASTEXITCODE -ne 0) {
            throw "iverilog compile failed for $($Test.Top)"
        }

        $Output = & $Vvp $OutFile 2>&1
        $ExitCode = $LASTEXITCODE
        $Output | Write-Host
        $Text = $Output -join "`n"
        if ($ExitCode -ne 0 -or $Text -match "\bFAIL\b" -or
            $Text -notmatch [regex]::Escape($Test.Pass)) {
            throw "CSI packetizer simulation failed for $($Test.Top)"
        }
    } finally {
        if (Test-Path -LiteralPath $OutFile) {
            Remove-Item -LiteralPath $OutFile
        }
    }
}

Write-Host "PASS LV9 CSI packetizer protocol and underflow regression"
