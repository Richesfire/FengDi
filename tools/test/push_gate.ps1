# Git supplies all ref updates on stdin. Keep it open for the Python entry point.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'python.ps1')
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$gate = Join-Path (Split-Path -Parent $PSScriptRoot) 'push_gate.py'
Invoke-FengDiPython $gate
exit $LASTEXITCODE
