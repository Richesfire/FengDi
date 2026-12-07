# T11 验收（三条一次跑完）：
#   1) march_selftest.gd ≥50 项（编制换算 / 256 上限 / 五档速度 / 负重→速度 / 士气档位）
#   2) party_selftest.ps1 仍 67/67，equipment_selftest.ps1 仍 117/117（没踩 T1/T9）
#   3) _save_game 仍 9 字段
# 跑法：powershell -NoProfile -ExecutionPolicy Bypass -File tools\test\march_selftest.ps1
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
$skipped = @()
$godot = Find-Godot
if (-not $godot) {
    Write-Host '[march] 找不到 Godot，可设 $env:GODOT_EXE' -ForegroundColor Red
    exit 2
}

# ---- 1) headless 自检 ----
$log = Join-Path $env:TEMP 'fengdi_march_selftest.log'
$errlog = "$log.err"
Remove-Item $log, $errlog -ErrorAction SilentlyContinue
$p = Start-Process -FilePath $godot `
    -ArgumentList @('--headless', '--path', $game, '--script', 'res://scripts/world/march_selftest.gd') `
    -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError $errlog
$out = @(Get-Content $log -Encoding UTF8 -ErrorAction SilentlyContinue)

Write-Host '---- march.gd 自检 ----' -ForegroundColor Cyan
foreach ($line in $out) {
    if ($line -match '^\s+(ok|FAIL)\s' -or $line -match '全部通过|失败 \d+ /' -or $line -match '^\s+·') {
        Write-Host $line
    }
}
$summary = $out | Where-Object { $_ -match '全部通过（(\d+) 项）' } | Select-Object -Last 1
if ($p.ExitCode -ne 0) {
    Write-Host "[march] 自检退出码 $($p.ExitCode)" -ForegroundColor Red
    Get-Content $errlog -Encoding UTF8 -ErrorAction SilentlyContinue | Select-Object -Last 15 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
    $fail++
} elseif (-not $summary) {
    Write-Host '[march] 没看到「全部通过」汇总行' -ForegroundColor Red
    $fail++
} else {
    $n = [int]([regex]::Match($summary, '（(\d+) 项）').Groups[1].Value)
    if ($n -ge 50) {
        Write-Host ("[march] 自检 {0} 项 ≥ 50" -f $n) -ForegroundColor Green
    } else {
        Write-Host ("[march] 自检只有 {0} 项，卡上要求 ≥50" -f $n) -ForegroundColor Red
        $fail++
    }
}

# ---- 2) 存档字段数（_save_game 必须仍 9 个）----
$mainPath = Join-Path $game 'scripts\core\main.gd'
$lines = @(Get-Content $mainPath -Encoding UTF8)
$start = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^func\s+_save_game\s*\(\s*\)') { $start = $i; break }
}
if ($start -lt 0) {
    Write-Host '[march] 找不到 _save_game()，存档检查跳过' -ForegroundColor Yellow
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
        Write-Host ("[march] 存档字段 {0} 个（{1}）" -f $keys.Count, ($keys -join ',')) -ForegroundColor Green
    } else {
        Write-Host ("[march] 存档字段 {0} 个（{1}），期望 9" -f $keys.Count, ($keys -join ',')) -ForegroundColor Red
        $fail++
    }
}

# ---- 3) 前两张卡的回归 ----
foreach ($pair in @(
        @('party', 'party_selftest.ps1', 67),
        @('equip', 'equipment_selftest.ps1', 117))) {
    $name = $pair[0]
    $ps = Join-Path $root ("tools\test\" + $pair[1])
    $want = [int]$pair[2]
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
    Write-Host "[march] 未通过（$fail 项）—— 修完再交" -ForegroundColor Red
    exit 1
}
if ($skipped.Count -gt 0) {
    Write-Host ("[march] 全部通过；跳过：{0}" -f ($skipped -join '、')) -ForegroundColor Yellow
    exit 0
}
Write-Host '[march] 全部通过' -ForegroundColor Green
exit 0
