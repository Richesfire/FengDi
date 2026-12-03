@echo off
chcp 936 >nul
cd /d "%~dp0"
set PY=C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe
if not exist "%PY%" set PY=python
echo ============================================
echo  分析 ridelog.csv（抖动 / 相机 / 骑乘挂接）
echo ============================================
"%PY%" tools\analyze_ridelog.py
echo.
pause