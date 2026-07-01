param(
    [int[]]$Groups = @(64, 128, 1024, 8192),
    [switch]$Candidates
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repo "reports\model\adaptive_codec"
$log = Join-Path $outDir "adaptive_codec_model.log"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if (Test-Path $log) {
    Remove-Item -Force $log
}

Push-Location $repo
try {
    foreach ($groupCount in $Groups) {
        "### groups=$groupCount samples=$($groupCount * 8)" | Tee-Object -FilePath $log -Append
        $args = @(
            "scripts\model_bpd2_codec.py",
            "--groups",
            $groupCount,
            "--mode",
            "adaptive",
            "--self-check"
        )
        if ($Candidates) {
            $args += "--candidates"
        }
        python @args | Tee-Object -FilePath $log -Append
        if ($LASTEXITCODE -ne 0) { throw "adaptive model failed for groups=$groupCount" }
    }
} finally {
    Pop-Location
}
