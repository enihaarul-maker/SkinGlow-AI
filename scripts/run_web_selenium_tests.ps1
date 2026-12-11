param(
    [switch]$RebuildWeb
)
$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$VenvPy = Join-Path $RepoRoot ".venv\Scripts\python.exe"

if ($RebuildWeb) {
    Set-Location (Join-Path $RepoRoot "skinanalysis")
    flutter build web --no-pub
}

if (-not (Test-Path $VenvPy)) {
    throw "Selenium venv Python not found at $VenvPy."
}

Set-Location $RepoRoot
& $VenvPy "qa_testing\web_selenium\run_web_selenium_tests.py"
