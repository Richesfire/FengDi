# 静态检查主存档。用 -Source 可在内存中检查变体，正常运行时检查 world_save.gd 及主场景入口。
param([AllowEmptyString()][string] $Source)

$ErrorActionPreference = 'Stop'
if (-not $PSBoundParameters.ContainsKey('Source')) {
    $main = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\game\scripts\core\main.gd') -Raw -Encoding UTF8
    if ($main -cnotmatch '(?m)^func _save_game\(\) -> void:\s+_saves\._save_game\(\)' -or
        $main -cnotmatch 'const WorldSave := preload\("res://scripts/world/world_save.gd"\)' -or
        $main -cnotmatch 'var _saves := WorldSave.new\(self\)') {
        throw '主场景未接入主存档写入'
    }
    $Source = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\game\scripts\world\world_save.gd') -Raw -Encoding UTF8
}
$expectedVersion = 5
if ($Source -cnotmatch ('(?m)^const\s+SAVE_VERSION\s*:?=\s*{0}[ \t]*(?:#.*)?\r?$' -f $expectedVersion)) {
    throw "主存档版本应为 $expectedVersion"
}

# 只检查 _save_snapshot 返回的顶层字典，每个键单独一行。
$snapshot = [regex]::Match($Source, '(?ms)^func\s+_save_snapshot\(\)[^\n]*\n(.*?)(?=^\S|\z)').Groups[1].Value
$fields = [regex]::Match($snapshot, '(?ms)^[ \t]+return\s*\{(.*?)^[ \t]+\}').Groups[1].Value
$expected = @('v', 'lon', 'lat', 't', 'world_time', 'armies', 'recruitment', 'campaign', 'hero_health', 'defeated', 'x', 'y', 'z', 'yaw', 'soul')
$keys = @()
foreach ($line in ($fields -split '\r?\n')) {
    if ($line -match '^\s*(?:#|$)') { continue }
    if ($line -match ',\s*"[^"]+"\s*:' -or $line -cnotmatch '^\s*"([^"]+)"\s*:\s*(.+?)\s*,?\s*(?:#.*)?$') {
        throw "无法识别主存档字段 $line"
    }
    $key = $Matches[1]
    if ($key -ceq 'v' -and $Matches[2] -cne 'SAVE_VERSION') {
        throw '主存档 v 必须使用 SAVE_VERSION'
    }
    if ($key -ceq 'armies' -and $Matches[2] -cnotmatch '^armies\s*\.\s*snapshot\s*\(\s*\)$') {
        throw '主存档 armies 必须使用 armies.snapshot()'
    }
    if ($key -ceq 'recruitment' -and $Matches[2] -cnotmatch '^recruitment\s*\.\s*snapshot\s*\(\s*\)$') {
        throw '主存档 recruitment 必须使用 recruitment.snapshot()'
    }
    if ($key -ceq 'campaign' -and $Matches[2] -cnotmatch '^campaign\s*\.\s*snapshot\s*\(\s*\)$') {
        throw '主存档 campaign 必须使用 campaign.snapshot()'
    }
    $keys += $key
}
if ($keys.Count -ne $expected.Count -or (Compare-Object $expected $keys -CaseSensitive)) {
    throw ("主存档 v$expectedVersion 字段不一致，期望 {0}，实际 {1}" -f ($expected -join ','), ($keys -join ','))
}

# 快照变量必须原样传给主存档的 JSON 写入。
$writer = [regex]::Match($Source, '(?ms)^func\s+_save_game\(\)[^\n]*\n(.*?)(?=^\S|\z)').Groups[1].Value
$writePattern = '(?ms)^[ \t]+var\s+(\w+)\s*:?=\s*_save_snapshot\(\)[ \t]*\r?$' +
                '.*?^[ \t]+var\s+(\w+)\s*:?=\s*FileAccess\.open\(\s*SAVE_PATH\s*,\s*FileAccess\.WRITE\s*\)' +
                '.*?^[ \t]+\2\.store_string\(\s*JSON\.stringify\(\s*\1\s*[,)]'
if ($writer -cnotmatch $writePattern) {
    throw '未找到 _save_game 将 _save_snapshot 的结果写入主存档'
}
Write-Host ("[save] 主存档 v$expectedVersion 与写入路径通过，核对 {0} 个字段" -f $keys.Count) -ForegroundColor Green
