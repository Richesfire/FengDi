# T9 验收（第 1/2/3 条一次跑完）：
#   1) equipment_selftest.gd  ≥60 项全过（30 件读入 / 5 槽 6 档 / 满装 T4 负重 / 耐久 / 力量 / 卖价 / 存档往返）
#   2) gen_equipment.py --check  与 甘 的 xlsx 30×10 逐格一致
#   3) _save_game 仍 9 字段；party_selftest.ps1 仍 67/67（没踩 T1）
# 跑法：powershell -NoProfile -ExecutionPolicy Bypass -File tools\test\equipment_selftest.ps1
# 本文件必须存 UTF-8 带 BOM。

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
$godot = Find-Godot
if (-not $godot) {
    Write-Host '[equip] 找不到 Godot，可设 $env:GODOT_EXE' -ForegroundColor Red
    exit 2
}

# ---- 1) headless 自检 ----
$log = Join-Path $env:TEMP 'fengdi_equip_selftest.log'
$errlog = "$log.err"
Remove-Item $log, $errlog -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $godot `
    -ArgumentList @('--headless', '--path', $game, '--script', 'res://scripts/world/equipment_selftest.gd') `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError $errlog
$out = @(Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue)

Write-Host '---- equipment.gd 自检 ----' -ForegroundColor Cyan
foreach ($line in $out) {
    if ($line -match '^\s+(ok|FAIL)\s' -or $line -match '全部通过|失败 \d+ /' -or $line -match '装备表 .* 件') {
        Write-Host $line
    }
}
$summary = $out | Where-Object { $_ -match '全部通过（(\d+) 项）' } | Select-Object -Last 1
if ($p.ExitCode -ne 0) {
    Write-Host "[equip] 自检退出码 $($p.ExitCode)" -ForegroundColor Red
    Get-Content $errlog -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    $fail++
} elseif (-not $summary) {
    Write-Host '[equip] 没看到「全部通过」汇总行' -ForegroundColor Red
    $fail++
} else {
    $n = [int]([regex]::Match($summary, '（(\d+) 项）').Groups[1].Value)
    if ($n -ge 60) {
        Write-Host ("[equip] 自检 {0} 项 ≥ 60" -f $n) -ForegroundColor Green
    } else {
        Write-Host ("[equip] 自检只有 {0} 项，卡上要求 ≥60" -f $n) -ForegroundColor Red
        $fail++
    }
}

# ---- 2) 与 xlsx 逐格一致 ----
$py = Find-Python
if (-not $py) {
    Write-Host '[equip] 找不到 Python，xlsx 一致性检查跳过' -ForegroundColor Yellow
    $skipped += 'gen_equipment --check'
} else {
    $gen = Join-Path $root 'tools\test\gen_equipment.py'
    $msg = & $py $gen --check 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host ("[equip] {0}" -f ($msg -join ' / ')) -ForegroundColor Green
    } else {
        Write-Host ("[equip] gen_equipment --check 失败：{0}" -f ($msg -join ' / ')) -ForegroundColor Red
        $fail++
    }
}

# ---- 3) 存档字段数（_save_game 必须仍 9 个）----
$mainPath = Join-Path $game 'scripts\core\main.gd'
$lines = @(Get-Content $mainPath -Encoding UTF8)
$start = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^func\s+_save_game\s*\(\s*\)') { $start = $i; break }
}
if ($start -lt 0) {
    Write-Host '[equip] 找不到 _save_game()，存档检查跳过' -ForegroundColor Yellow
    $skipped += '存档字段数'
} else {
    $end = $lines.Count
    for ($j = $start + 1; $j -lt $lines.Count; $j++) {
        if ($lines[$j] -match '^func\s') { $end = $j; break }
    }
    $keys = @()
    for ($k = $start; $k -lt $end; $k++) {
        if ($lines[$k] -match '^\s*"([A-Za-z_]+)"\s*:') { $keys += $Matches[1] }
    }
    if ($keys.Count -eq 9) {
        Write-Host ("[equip] 存档字段 {0} 个（{1}）" -f $keys.Count, ($keys -join ',')) -ForegroundColor Green
    } else {
        Write-Host ("[equip] 存档字段 {0} 个（{1}），期望 9" -f $keys.Count, ($keys -join ',')) -ForegroundColor Red
        $fail++
    }
}

# ---- 4) party 侧没被踩：67/67 ----
$partyPs = Join-Path $root 'tools\test\party_selftest.ps1'
$pout = & powershell -NoProfile -ExecutionPolicy Bypass -File $partyPs 2>&1
$pcode = $LASTEXITCODE
$plast = @($pout) | Where-Object { $_ -match 'party-selftest\] 全部通过|party-selftest\] 失败' } | Select-Object -Last 1
if ($pcode -eq 0) {
    Write-Host ("[equip] party 侧回归：{0}" -f ($plast -replace '^\s+', '')) -ForegroundColor Green
} else {
    Write-Host "[equip] party 侧回归挂了（退出码 $pcode）：$plast" -ForegroundColor Red
    $fail++
}

Write-Host ''
if ($fail -gt 0) {
    Write-Host "[equip] 未通过（$fail 项）—— 修完再交" -ForegroundColor Red
    exit 1
}
if ($skipped.Count -gt 0) {
    Write-Host ("[equip] 全部通过；跳过：{0}" -f ($skipped -join '、')) -ForegroundColor Yellow
    exit 0
}
Write-Host '[equip] 全部通过' -ForegroundColor Green
exit 0
