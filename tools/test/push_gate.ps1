# Manual runs and the pre-push hook use the same six checks in an isolated copy.
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'run_tests.ps1')
exit $LASTEXITCODE
