param(
    # Game folder containing desktop-1.0.jar. Leave empty to search your Steam libraries.
    [Parameter(Mandatory = $false)]
    [string]$GameDir = "",

    [Parameter(Mandatory = $false)]
    [string]$ShellIpa = "",

    [Parameter(Mandatory = $false)]
    [string]$OutputIpa = "",

    # Download the shell IPA from GitHub Actions first: a branch name or run ID. Needs the gh CLI.
    [Parameter(Mandatory = $false)]
    [string]$FromCi = $null,

    [switch]$FromCurrentBranch
)

# Windows wrapper: all packaging logic lives in package_local_ipa.py, shared with macOS and Linux.
$ErrorActionPreference = "Stop"

$PythonExe = $null
foreach ($cand in @(
    (Get-Command py -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    (Get-Command python3 -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike "*WindowsApps*" } | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    (Get-Command python -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike "*WindowsApps*" } | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue)
)) {
    if ($cand -and (Test-Path $cand)) {
        $PythonExe = $cand
        break
    }
}
if (-not $PythonExe) {
    throw "Python 3 not found. Install it from python.org (or 'winget install Python.Python.3.13') and make sure it is on PATH."
}

$PyArgs = @((Join-Path $PSScriptRoot "package_local_ipa.py"))
if ($PythonExe -like "*\py.exe") { $PyArgs = @("-3") + $PyArgs }
if ($GameDir)   { $PyArgs += @("--game-dir", $GameDir) }
if ($ShellIpa)  { $PyArgs += @("--shell-ipa", $ShellIpa) }
if ($OutputIpa) { $PyArgs += @("--output-ipa", $OutputIpa) }
if ($FromCi)    { $PyArgs += @("--from-ci", $FromCi) }
elseif ($FromCurrentBranch) { $PyArgs += @("--from-ci") }

& $PythonExe @PyArgs
exit $LASTEXITCODE
