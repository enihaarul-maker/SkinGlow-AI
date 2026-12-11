$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$BackendPy = Join-Path $RepoRoot "backend\venv\Scripts\python.exe"
$VenvPy = Join-Path $RepoRoot ".venv\Scripts\python.exe"

$RunnerPy = if (Test-Path $VenvPy) { $VenvPy } else { $BackendPy }
Set-Location $RepoRoot
& $RunnerPy "qa_testing\mobile_appium\run_mobile_appium_tests.py"
