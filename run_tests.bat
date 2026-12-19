@echo off
rem One-click self test (tested with Godot 4.8). Set GODOT_EXE if not in a default path.
setlocal
set SCRIPT=%~dp0tools\test\run_tests.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "test_result=%errorlevel%"
if not "%test_result%"=="0" (
    echo.
    echo Some tests FAILED.
) else (
    echo.
    echo All tests passed.
)
pause
exit /b %test_result%
