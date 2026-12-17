# T1 验收第 2 条：party.gd 的 headless 自检 + 两项体检
#   1) 跑 game/scripts/world/party_selftest.gd（人数 / 编制 / 平均士气 / 逃跑曲线 / 存档往返）
#   2) 核对 main.gd 的主存档版本、结构与写入
#   3) troops.json 必须和 docs\策划\兵种表.xlsx 一致（走 gen_troops.py --check）
# 跑法：powershell -NoProfile -ExecutionPolicy Bypass -File tools\test\party_selftest.ps1
# 本文件必须存 UTF-8 带 BOM（PowerShell 5.1 否则按 GBK 读，中文全乱）。

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$game = Join-Path $root 'game'

function Find-Godot {
    if ($env:GODOT_EXE -and (Test-Path $env:GODOT_EXE)) { return $env:GODOT_EXE }
    $cands = @(
        'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
        'C:\Program Files\Godot\godot.exe',
        'C:\Program Files (x86)\Godot\godot.exe'
    )
    foreach ($c in $cands) { if (Test-Path $c) { return $c } }
    return $null
}

function Find-Python {
    if ($env:FENGDI_PYTHON -and (Test-Path $env:FENGDI_PYTHON)) { return $env:FENGDI_PYTHON }
    $cands = @(
        'C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe')
    )
    foreach ($c in $cands) { if (Test-Path $c) { return $c } }
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$env:PYTHONIOENCODING = 'utf-8'

$fail = 0
$skipped = @()

# ---- 1) headless 自检 ----
$godot = Find-Godot
if (-not $godot) {
    Write-Host '[party] 找不到 Godot，可设 $env:GODOT_EXE' -ForegroundColor Red
    exit 2
}
$log = Join-Path $env:TEMP 'fengdi_party_selftest.log'
$errlog = "$log.err"
Remove-Item $log, $errlog -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $godot `
    -ArgumentList @('--headless', '--path', $game, '--script', 'res://scripts/world/party_selftest.gd') `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError $errlog
$out = @(Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue)

Write-Host '---- party.gd 自检 ----' -ForegroundColor Cyan
foreach ($line in $out) {
    if ($line -match '^\s+(ok|FAIL)\s' -or $line -match '全部通过|失败 \d+ /' -or $line -match '兵种表 .* 个兵种') {
        Write-Host $line
    }
}
if ($p.ExitCode -ne 0) {
    Write-Host "[party] 自检退出码 $($p.ExitCode)" -ForegroundColor Red
    Get-Content $errlog -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    $fail++
}

# ---- 2) 主存档版本、字段和写入 ----
try {
    & (Join-Path $PSScriptRoot 'check_main_save.ps1')
} catch {
    Write-Host "[save] $_" -ForegroundColor Red
    $fail++
}

# ---- 3) troops.json 与兵种表一致 ----
$py = Find-Python
if (-not $py) {
    Write-Host '[party] 找不到 Python，兵种表一致性检查跳过' -ForegroundColor Yellow
    $skipped += 'troops.json 与兵种表一致'
} else {
    $gen = Join-Path $root 'tools\test\gen_troops.py'
    $msg = & $py $gen --check 2>&1
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host ("[party] troops.json 与兵种表一致（{0}）" -f ($msg -join ' / ')) -ForegroundColor Green
    } else {
        Write-Host ("[party] troops.json 与兵种表不一致：{0}" -f ($msg -join ' / ')) -ForegroundColor Red
        $fail++
    }
}

Write-Host ''
if ($fail -gt 0) {
    Write-Host "[party] 未通过（$fail 项）—— 修完再推" -ForegroundColor Red
    exit 1
}
if ($skipped.Count -gt 0) {
    Write-Host ("[party] 全部通过；跳过：{0}" -f ($skipped -join '、')) -ForegroundColor Yellow
    exit 0
}
Write-Host '[party] 全部通过' -ForegroundColor Green
exit 0
