@echo off
rem Launch the game with vegetation disabled (--noveg), for A/B testing judder.
rem   Play_noveg.bat          - start the game without vegetation
rem   Play_noveg.bat --check  - only print the resolved Godot path
rem Messages are ASCII on purpose (cmd on zh-CN runs in GBK).
setlocal enableextensions

if not exist "%~dp0game\data\raw\dem2k.bin" (
    echo [Play_noveg] %~dp0game\data\raw\dem2k.bin not found.
    echo               Run from the repo root first:  python tools\get_data.py
    pause
    exit /b 1
)

if not "%GODOT_EXE%"=="" if exist "%GODOT_EXE%" goto run
set "GODOT_EXE="
call :try "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
call :try "C:\Program Files\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
call :try "C:\Program Files\Godot\godot.exe"
call :try "C:\Program Files (x86)\Godot\godot.exe"
if "%GODOT_EXE%"=="" goto nogodot

:run
if /i "%~1"=="--check" goto check
echo [Play_noveg] vegetation OFF (--noveg)
start "" "%GODOT_EXE%" --path "%~dp0game" --resolution 1600x900 -- --noveg
exit /b 0

:check
echo Godot: %GODOT_EXE%
echo Mode : --noveg (no vegetation)
exit /b 0

:nogodot
echo [Play_noveg] Godot 4.7 not found. Set GODOT_EXE to your godot.exe path.
pause
exit /b 1

:try
if "%GODOT_EXE%"=="" if exist %1 set "GODOT_EXE=%~1"
goto :eof
