# Only run Python 3.9+ and ignore Windows Store launch aliases.
function Invoke-FengDiPython {
    $candidates = @()
    $probe = 'import sys; sys.exit(int(sys.version_info < (3, 9)))'
    if ($args[0] -match '(config_compile|gen_equipment|gen_troops)\.py$') { $probe = 'import sys, importlib.util; sys.exit(int(sys.version_info < (3, 9) or not importlib.util.find_spec(''openpyxl'')))' }
    if ($env:FENGDI_PYTHON) {
        $candidates += $env:FENGDI_PYTHON
    } else {
        if ($env:PYTHON_EXE) { $candidates += $env:PYTHON_EXE }
        foreach ($exeName in @('python.exe','py.exe','python3.exe')) {
            $cmd = Get-Command -Name $exeName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cmd -and $cmd.Source -notmatch '\\Microsoft\\WindowsApps\\') { $candidates += $cmd.Source }
        }
        # An installed Windows Python takes precedence over bundled interpreters.
        if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
            $packages = Get-AppxPackage -Name 'OpenAI.CodexPrimaryRuntime*' -ErrorAction SilentlyContinue
            foreach ($package in ($packages | Sort-Object Version -Descending)) {
                if ($package.InstallLocation) {
                    $candidates += Join-Path $package.InstallLocation 'dependencies\python\python.exe'
                }
            }
        }
        foreach ($pattern in @(
            "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe",
            "$env:ProgramFiles\Python3*\python.exe",
            "${env:ProgramFiles(x86)}\Steam\steamapps\common\Blender\*\python\bin\python.exe",
            "$env:ProgramFiles\Blender Foundation\Blender *\*\python\bin\python.exe"
        )) {
            $candidates += @(Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue | Sort-Object -Property FullName -Descending | ForEach-Object { $_.FullName })
        }
    }
    foreach ($exe in $candidates) {
        if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { continue }
        $launcher = @()
        if ((Split-Path -Leaf $exe) -ieq 'py.exe') { $launcher = @('-3') }
        & $exe @launcher -c $probe
        if ($LASTEXITCODE -eq 0) {
            & $exe @launcher -X utf8 @args
            return
        }
    }
    throw 'Set FENGDI_PYTHON to a Python 3.9+ executable. Spreadsheet tools also need openpyxl.'
}
