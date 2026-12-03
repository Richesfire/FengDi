@echo off
setlocal
cd /d "%~dp0"
set PY=C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe
if not exist "%PY%" set PY=python
echo ============================================
echo  ridelog analyzer
echo ============================================
"%PY%" "%~dp0tools\analyze_ridelog.py"
echo.
pause