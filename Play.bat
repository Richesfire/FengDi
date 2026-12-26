@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Use ASCII for Windows consoles. No Python or Godot editor window is needed.
set "GAME=%~dp0game"
if defined GODOT_EXE if exist "%GODOT_EXE%" goto found
set "GODOT_EXE="
for %%G in ("%~dp0godot.exe" "%~dp0Godot_v4*.exe" "%~dp0godot.windows*.exe") do if not defined GODOT_EXE if exist "%%~fG" set "GODOT_EXE=%%~fG"
for %%G in (godot.exe godot4.exe godot.windows.opt.tools.64.exe) do if not defined GODOT_EXE if not "%%~$PATH:G"=="" set "GODOT_EXE=%%~$PATH:G"
call :try "%ProgramFiles(x86)%\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
call :try "%ProgramFiles%\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
call :try "%~d0\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
call :try "%ProgramFiles%\Godot\godot.exe"
call :try "%ProgramFiles(x86)%\Godot\godot.exe"
if not defined GODOT_EXE goto missing
:found
if /i "%~1"=="--check" goto check
if not exist "%GAME%\project.godot" goto failed
for %%F in (raw\dem raw\dem2k raw\dem_map raw\dem_map_lo raw\land_mask generated\landform_id generated\map_color generated\map_shade generated\region_guanzhong_300m generated\region_taihang_300m) do if not exist "%GAME%\data\%%F.bin" goto restore
goto cache
:restore
echo [Play] Preparing offline world data...
"%GODOT_EXE%" --headless --path "%GAME%" --script res://tools/restore_world.gd
if errorlevel 1 goto failed
:cache
if /i "%~1"=="--prepare" goto import
if not exist "%GAME%\.godot\fengdi-world-v5.ready" goto import
call :assets_ready
if errorlevel 1 goto import
goto launch
:import
echo [Play] Importing game assets on first run...
"%GODOT_EXE%" --headless --path "%GAME%" --import
if errorlevel 1 goto failed
call :assets_ready
if errorlevel 1 goto failed
>"%GAME%\.godot\fengdi-world-v5.ready" echo imported
if /i "%~1"=="--prepare" exit /b 0
:launch
start "" "%GODOT_EXE%" --path "%GAME%" --resolution 1600x900 -- %*
exit /b %errorlevel%
:assets_ready
if not exist "%GAME%\.godot\global_script_class_cache.cfg" exit /b 1
if not exist "%GAME%\.godot\imported\character.glb-*.scn" exit /b 1
if not exist "%GAME%\.godot\imported\horse.glb-*.scn" exit /b 1
for %%F in (city\cartway trees\meadow_floor trees\meadow_sprays) do (
    if not exist "%GAME%\assets\%%F.png.import" exit /b 1
    if not exist "%GAME%\.godot\imported\%%~nxF.png-*.ctex" exit /b 1
)
exit /b 0
:check
echo Godot: "%GODOT_EXE%"
echo Data : "%GAME%\data"
if not exist "%GAME%\world_data\manifest.json" if not exist "%GAME%\data\raw\dem2k.bin" exit /b 1
exit /b 0
:try
if not defined GODOT_EXE if exist "%~1" set "GODOT_EXE=%~1"
exit /b 0
:missing
echo [Play] Godot not found (tested with 4.8). Put the Godot executable beside Play.bat or set GODOT_EXE.
goto error
:failed
echo [Play] Preparation failed. Check game\world_data, free disk space and your Godot version.
:error
if "%~1"=="" pause
exit /b 1
