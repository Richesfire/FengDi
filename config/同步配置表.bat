@echo off
setlocal
chcp 65001 >nul
set "FD_LIB=%~dp0..\tools\test\python.ps1"
set "FD_SCRIPT=%~dp0..\tools\config\config_compile.py"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; . $env:FD_LIB; Invoke-FengDiPython $env:FD_SCRIPT; exit $LASTEXITCODE"
set "FD_RESULT=%ERRORLEVEL%"
pause
exit /b %FD_RESULT%
