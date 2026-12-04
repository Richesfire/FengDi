# 推送闸门：六项 headless 测试全过才允许 push
# 由 .git/hooks/pre-push 调用；也可以手动跑：powershell -File tools\test\push_gate.ps1
#
# 重要：测试**跑在临时副本**里（tools/verify.py --gate 会把代码镜像到 %TEMP%\fengdi_verify，
# game/data 用目录联接），不再直接跑工作副本 —— 否则 headless 会和开着的编辑器抢 `.godot` 缓存。
#
# 历史原因：2026-12-02 出现过"报了 6/6，独立跑其实挂 2 项"；
# 2026-12-03 又出现"移了脚本，29 个 .tres 引用全断，编辑器里看不出来"。

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # tools/test -> 项目根
$verify = Join-Path $root 'tools\verify.py'

# 找 Python：环境变量 > 打包运行时的解释器 > PATH
$py = $env:FENGDI_PYTHON
if (-not $py) {
    foreach ($c in @(
        'C:\Users\12980\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe',
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'))) {
        if (Test-Path $c) { $py = $c; break }
    }
}
if (-not $py) { $py = 'python' }

if (-not (Test-Path $verify)) {
    Write-Host '[闸门] 找不到 tools\verify.py，跳过检查' -ForegroundColor Yellow
    exit 0
}

Write-Host '[闸门] 在临时副本里跑六项测试（不碰工作副本的 .godot）' -ForegroundColor Cyan
& $py $verify --gate
exit $LASTEXITCODE
