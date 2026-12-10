# M2 接口演练（假 UI）：跑 game/scripts/world/roster_flow_test.gd。
#   序列：载表 → 招 3 个兵 → 取列表 3 行 → 选第 2 个 → 换头/身/武1 → 查槽位与库存 → 脱一件
#         → snapshot → 乱改 → restore → 再取列表，逐字节对回。
#   形状：列表行 / 详情卡 / 槽位 / 库存概览 / 可穿清单 / 快照 都按字段+类型断言，缺字段或类型不对直接 FAIL。
# 另外跑：存档 9 字段 + 六个回归（party / equip / march / econ / inv / roster）。
#   （snap 回归不单跑：本演练的第 6–7 步就是 snapshot→restore 的完整用法）
# 跑法：powershell -NoProfile -ExecutionPolicy Bypass -File tools\test\roster_flow_test.ps1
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

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$fail = 0
$godot = Find-Godot
if (-not $godot) {
    Write-Host '[flow] 找不到 Godot，可设 $env:GODOT_EXE' -ForegroundColor Red
    exit 2
}

# ---- 1) 假 UI 演练 ----
$log = Join-Path $env:TEMP 'fengdi_roster_flow.log'
$errlog = "$log.err"
Remove-Item $log, $errlog -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $godot `
    -ArgumentList @('--headless', '--path', $game, '--script', 'res://scripts/world/roster_flow_test.gd') `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError $errlog
$out = @(Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue)
$err = @(Get-Content $errlog -Encoding UTF8 -ErrorAction SilentlyContinue)

foreach ($line in $out) { Write-Host $line }

$summary = $out | Where-Object { $_ -match '全部通过（(\d+) 项）' } | Select-Object -Last 1
if ($p.ExitCode -ne 0) {
    Write-Host "[flow] 演练退出码 $($p.ExitCode)" -ForegroundColor Red
    $err | Select-Object -Last 15 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    $fail++
} elseif (-not $summary) {
    Write-Host '[flow] 没看到「全部通过」汇总行' -ForegroundColor Red
    $fail++
} else {
    $n = [int]([regex]::Match($summary, '（(\d+) 项）').Groups[1].Value)
    Write-Host ("[flow] 演练 {0} 项通过" -f $n) -ForegroundColor Green
}

$scriptErrs = @($err | Where-Object { $_ -match 'SCRIPT ERROR' })
if ($scriptErrs.Count -gt 0) {
    Write-Host ("[flow] stderr 里有 {0} 条 SCRIPT ERROR（断言可能没真跑）" -f $scriptErrs.Count) -ForegroundColor Red
    $scriptErrs | Select-Object -First 5 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    $fail++
} else {
    Write-Host '[flow] stderr 无 SCRIPT ERROR' -ForegroundColor Green
}

# ---- 2) 存档字段数（_save_game 必须仍 9 个）----
$mainPath = Join-Path $game 'scripts\core\main.gd'
$lines = @(Get-Content $mainPath -Encoding UTF8)
$start = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^func\s+_save_game\s*\(\s*\)') { $start = $i; break }
}
if ($start -lt 0) {
    Write-Host '[flow] 找不到 _save_game()，存档检查跳过' -ForegroundColor Yellow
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
        Write-Host ("[flow] 存档字段 {0} 个（{1}）" -f $keys.Count, ($keys -join ',')) -ForegroundColor Green
    } else {
        Write-Host ("[flow] 存档字段 {0} 个（{1}），期望 9" -f $keys.Count, ($keys -join ',')) -ForegroundColor Red
        $fail++
    }
}

# ---- 3) 六个回归 ----
foreach ($pair in @(
        @('party', 'party_selftest.ps1'),
        @('equip', 'equipment_selftest.ps1'),
        @('march', 'march_selftest.ps1'),
        @('econ', 'economy_selftest.ps1'),
        @('inv', 'inventory_selftest.ps1'),
        @('roster', 'roster_selftest.ps1'))) {
    $name = $pair[0]
    $ps = Join-Path $root ("tools\test\" + $pair[1])
    $pout = & powershell -NoProfile -ExecutionPolicy Bypass -File $ps 2>&1
    $pcode = $LASTEXITCODE
    $last = @($pout) | Where-Object { $_ -match '全部通过|失败' } | Select-Object -Last 1
    if ($pcode -eq 0) {
        Write-Host ("[{0}] 回归通过：{1}" -f $name, ($last -replace '^\s+', '')) -ForegroundColor Green
    } else {
        Write-Host ("[{0}] 回归挂了（退出码 {1}）：{2}" -f $name, $pcode, $last) -ForegroundColor Red
        $fail++
    }
}

Write-Host ''
if ($fail -gt 0) {
    Write-Host "[flow] 未通过（$fail 项）" -ForegroundColor Red
    exit 1
}
Write-Host '[flow] 全部通过' -ForegroundColor Green
exit 0
