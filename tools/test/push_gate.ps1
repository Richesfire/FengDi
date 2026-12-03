# 推送闸门：六项 headless 测试全过才允许 push
# 由 .git/hooks/pre-push 调用；也可以手动跑：powershell -File tools\test\push_gate.ps1
#
# 为什么需要：2026-12-02 出现过"报了 6/6，独立跑其实挂 2 项"；
# 2026-12-03 又出现"移了脚本，29 个 .tres 引用全断，编辑器里看不出来"。
# 编辑器缓存会掩盖死引用，只有 headless 真跑一遍才暴露。

$ErrorActionPreference = 'Stop'
$proj = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # tools/test -> 项目根
$proj = Join-Path $proj 'game'

$godot = $env:GODOT_EXE
if (-not $godot) {
    foreach ($c in @(
        'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
        'C:\Program Files\Godot\godot.exe',
        'C:\Program Files (x86)\Godot\godot.exe')) {
        if (Test-Path $c) { $godot = $c; break }
    }
}
if (-not $godot -or -not (Test-Path $godot)) {
    Write-Host '[闸门] 找不到 Godot，跳过检查（设 GODOT_EXE 可指定）' -ForegroundColor Yellow
    exit 0
}

$tests = @(
    @{ Name = 'citytest'; Arg = '--citytest'; Expect = '起伏' },
    @{ Name = 'seamtest'; Arg = '--seamtest'; Expect = '接缝' },
    @{ Name = 'probe';    Arg = '--probe';    Expect = '峰顶' },
    @{ Name = 'selftest'; Arg = '--selftest'; Expect = '全部通过' },
    @{ Name = 'maptest';  Arg = '--maptest';  Expect = '相关' },
    @{ Name = 'bugtest';  Arg = '--bugtest';  Expect = '全部通过' }
)

$fail = @()
foreach ($t in $tests) {
    $log = Join-Path $env:TEMP ("gate_" + $t.Name + ".log")
    Remove-Item $log -ErrorAction SilentlyContinue
    # 注意：-- 之后才是游戏参数；--quit-after 按帧数，4000 足够跑完世界+测试
    $argList = @('--path', $proj, '--headless', '--quit-after', '4000', '--', '--start', '--fresh', $t.Arg)
    $p = Start-Process -FilePath $godot -ArgumentList $argList -Wait -PassThru -NoNewWindow `
            -RedirectStandardOutput $log -RedirectStandardError ($log + '.err')
    $txt = Get-Content $log -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    $ok = $txt -and ($txt -match [regex]::Escape($t.Expect)) -and ($txt -notmatch '有失败项|FAIL')
    if ($ok) {
        Write-Host ("  {0,-10} PASS" -f $t.Name) -ForegroundColor Green
    } else {
        Write-Host ("  {0,-10} FAIL   ← {1}" -f $t.Name, $log) -ForegroundColor Red
        $fail += $t.Name
    }
}

if ($fail.Count -gt 0) {
    Write-Host ''
    Write-Host ("[闸门] {0} 项失败，拒绝推送：{1}" -f $fail.Count, ($fail -join ', ')) -ForegroundColor Red
    exit 1
}
Write-Host '[闸门] 六项全过' -ForegroundColor Green
exit 0
