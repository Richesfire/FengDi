# Push gate: run six headless tests in a TEMP COPY before allowing push.
# Installed at .git/hooks/pre-push; manual run: powershell -File tools\test\push_gate.ps1
#
# Why a temp copy: running headless inside the working tree fights the open editor
# over the same .godot cache. tools/verify.py mirrors code to %TEMP%\fengdi_verify
# (game/data is a junction) and runs everything there.
#
# History: 2026-12-02 reported 6/6 while 2 actually failed; 2026-12-03 a moved script
# left 29 .tres references dead and the editor cache hid it.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$verify = Join-Path $root 'tools\verify.py'

$py = $env:FENGDI_PYTHON
if (-not $py) {
    $candidates = @(
        'C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe')
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $py = $c; break }
    }
}
if (-not $py) { $py = 'python' }

if (-not (Test-Path $verify)) {
    Write-Host '[gate] tools\verify.py not found, skipping' -ForegroundColor Yellow
    exit 0
}

try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$env:PYTHONIOENCODING = 'utf-8'
Write-Host '[gate] running six tests in temp copy (working tree untouched)' -ForegroundColor Cyan
& $py $verify --gate
exit $LASTEXITCODE
