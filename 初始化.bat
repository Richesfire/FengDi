@echo off
chcp 936 >nul
setlocal enabledelayedexpansion
cd /d "%~dp0"

echo ==========================================
echo  FengDi 初始化
echo ==========================================

if not exist "game\project.godot" (
  echo [错误] 这里不像是仓库根目录（找不到 game\project.godot）
  pause
  exit /b 1
)

set GODOT="C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
set PY=python

rem ---------- 1. 数据包 ----------
if exist "game\data\raw\dem2k.bin" (
  echo [1/4] 数据包已就位，跳过
) else (
  if "%~1"=="" (
    echo [1/4] 下载数据包（约 280 MB，需要能连 GitHub）...
    %PY% tools\get_data.py
  ) else (
    echo [1/4] 用已有数据目录建联接：%~1
    if exist "game\data" rmdir /s /q "game\data"
    mklink /J "game\data" "%~1"
  )
  if errorlevel 1 (
    echo [警告] 数据步骤失败，见 docs\交接\新仓库初始化.md
  )
)

rem ---------- 2. 导入资源 ----------
echo [2/4] Godot 导入资源（首次约 1-3 分钟）...
%GODOT% --headless --path game --import >nul 2>&1
echo       完成

rem ---------- 3. 清孤儿 .import ----------
echo [3/4] 清理孤儿 .import ...
%PY% tools\clean_orphan_imports.py 2>nul
if errorlevel 1 echo       跳过（脚本不存在或无需清理）

rem ---------- 4. 自检 ----------
echo [4/4] 跑自检...
call run_tests.bat
echo ==========================================
echo  初始化结束。世界：Play.bat   动作沙盒：
echo  %GODOT% --path game res://action/scenes/main.tscn
echo ==========================================
pause