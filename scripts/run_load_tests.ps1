param(
    [switch]$InstallIfMissing
)
$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
Set-Location $RepoRoot

$VenvPy = Join-Path $RepoRoot ".venv\Scripts\python.exe"
if (-not (Test-Path $VenvPy)) {
    if ($InstallIfMissing) {
        python -m venv .venv
        & $VenvPy -m pip install --disable-pip-version-check locust selenium
    } else {
        throw "Test runner venv not found at $VenvPy. Re-run with -InstallIfMissing or install locust into .venv."
    }
}

& $VenvPy "qa_testing\load\run_load_tests.py"
