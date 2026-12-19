# 地图管线一键脚本
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\map\map_pipeline.ps1 -Test
#   ... -Rebake                          改分类器后重烘 8192 编号图（约 6-8 分钟）
#   ... -Preview -Region 118,122,30,34 -Step 1 -Out $env:TEMP\p.png
#   ... -Shot -Zoom 500 -Lon 118.3 -Lat 36.9 -Out $env:TEMP\s.png
#   ... -Contours                          生成供检查用的全球矢量轮廓（4.9km，约 10 分钟）
param(
    [switch]$Test,
    [switch]$Rebake,
    [switch]$Preview,
    [switch]$Shot,
    [switch]$Contours,
    [string]$Region = "117,122,30,34",
    [int]$Step = 1,
    [double]$Zoom = 120,
    [double]$Lon = 118.3,
    [double]$Lat = 36.9,
    [string]$Out = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))
. (Join-Path $PSScriptRoot '..\test\python.ps1')
$verify = Join-Path $root 'tools\verify.py'
$contourTool = Join-Path $root 'tools\map\build_terrain_contours.py'
if ($Test) {
    & (Join-Path $PSScriptRoot '..\test\run_tests.ps1')
} elseif ($Contours) {
    $previewDir = Join-Path (Split-Path -Parent $root) 'FengDi_资料库\预览'
    $null = New-Item -ItemType Directory -Path $previewDir -Force
    $bin = Join-Path $previewDir 'terrain_contours.bin'
    Invoke-FengDiPython $contourTool --step 1 --out "$env:TEMP\contours_world.png" --bin $bin --preview 1600 --eps 0.8 --smooth 2
} elseif ($Rebake) {
    Invoke-FengDiPython $verify --bake-landform
} elseif ($Preview) {
    if (!$Out) { $Out = "$env:TEMP\terrain_preview.png" }
    Invoke-FengDiPython $contourTool --region $Region --step $Step --out $Out --preview 1200 --eps 0.8 --smooth 2
} elseif ($Shot) {
    if (!$Out) { $Out = "$env:TEMP\map_shot.png" }
    $center = '{0},{1}' -f $Lon.ToString([cultureinfo]::InvariantCulture), $Lat.ToString([cultureinfo]::InvariantCulture)
    Invoke-FengDiPython $verify --map-shot $Out "--map-center=$center" --map-zoom $Zoom
} else {
    throw '请选择 -Test / -Rebake / -Preview / -Shot / -Contours'
}
exit $LASTEXITCODE
