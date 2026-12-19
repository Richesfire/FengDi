param([string]$Godot = $env:GODOT_EXE)
$ErrorActionPreference = 'Stop'
$verify = Join-Path (Split-Path -Parent $PSScriptRoot) 'verify.py'
if (!(Test-Path -LiteralPath $verify -PathType Leaf)) { throw "Missing $verify" }
if ($Godot) { $env:GODOT_EXE = $Godot }
. (Join-Path $PSScriptRoot 'python.ps1')
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Invoke-FengDiPython $verify --gate
exit $LASTEXITCODE
