$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'python.ps1')
foreach ($name in @('config_compile.py','gen_equipment.py','gen_troops.py')) {
    Invoke-FengDiPython (Join-Path $PSScriptRoot "..\config\$name") --check
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
& (Join-Path $PSScriptRoot 'check_main_save.ps1')
exit $LASTEXITCODE
