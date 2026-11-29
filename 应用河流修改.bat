@echo off
chcp 65001 >nul
setlocal
set PY=C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe
if not exist "%PY%" set PY=python

echo [0/3] sync geojson from QGIS folder ...
copy /Y "%~dp0artifacts\qgis\rivers.geojson" "%~dp0artifacts\rivers.geojson" >nul
if errorlevel 1 goto fail

echo [1/3] build rivers.bin ...
"%PY%" -X utf8 "%~dp0tools\map\rivers_geojson.py" import
if errorlevel 1 goto fail

echo.
echo [2/3] rebuild water table ...
"%PY%" -X utf8 "%~dp0tools\map\build_river_water.py"
if errorlevel 1 goto fail

echo.
echo [3/3] done. Press M in game to check.
pause
exit /b 0

:fail
echo.
echo FAILED - check the message above.
echo   - did you press Ctrl+S in QGIS?
echo   - is the file at artifacts\qgis\rivers.geojson ?
pause
exit /b 1