# 数据与仓库说明

仓库里**只放代码、配置、文档和贴图**；运行所需的高程数据放在 GitHub Release 附件里。

## 新机器拉下来怎么跑

```bash
git clone https://github.com/Richesfire/map.git
cd map
python tools/get_data.py          # 下载解压约 280 MB 数据包，并建 game/data 联接
```

然后双击 `game/Play.bat`（或 Godot 打开 `game/project.godot`）。

> ⚠️ 游戏读的是 `res://data/`，而数据放在 `game/data/raw/`，两者靠 `game/data` 这个**目录联接**
> 打通（Windows 用 `mklink /J`，不需要管理员；其它系统是 symlink）。`get_data.py` 会自动建，
> 数据已在别处时用 `python tools/get_data.py --link-only` 补。
> 没有联接时游戏不会报错，只会打印 `[地形] 没有高程数据，用平地` 并显示一片平地。

数据会解压到 `game/data/raw/`：

| 文件 | 大小 | 用途 |
|---|---|---|
| dem2k.bin | 256 MB | 全球 2.4 km 高程（地形唯一真源） |
| dem2k.json | — | 底图经纬范围 |
| dem_map_lo.bin | 16 MB | 地图着色器用高程纹理（半分辨率） |
| dem_map.bin | 64 MB | 地图用全分辨率高程（备用） |
| land_mask.bin | 8 MB | 海陆掩膜 |
| landform_id.bin | 32 MB | 预烘焙地貌编号图（8192×4096；不随数据包，用 `game/tools/bake_landform_id.gd` 现烘） |
| hydro.json | 1.4 MB | 江河湖泊（Natural Earth 抽稀）；湖已按 tools/filter_lakes.py 滤掉现代水库，425 -> 199 |
| settlements.json | 0.56 MB | GeoNames 现代聚落 10725 处（地图层已撤，留作 3D/调试） |
| sites_han.json | — | 秦汉史事点位 82 处（城邑坐标取 CHGIS） |
| counties_han.json | — | 汉书·地理志县治 1134 处（CHGIS V6，CC0） |
| mountain_features.json | — | 54 条山系特征 |
| cities.json | — | 手工城池 16 座 |
| world_settlements.json | — | 域外定居点 280 处 = 城 107 + 镇 114 + 邑 59（约前 209 年，只留有信史的；只做地图层，不进 3D） |
| places_west.json | 1.2 MB | **A 层**域外聚落 5317 处：Pleiades 转储，按 `settlement` + 时代 `H`（前 330–前 30）筛出；铺密度用。**许可 CC-BY 3.0，发行版必须署名 Pleiades**（见下文） |
| textures/ | 18 MB | 地表 / 法线 / 树皮 / 叶簇 / 草叶图集 |
| biomes/ | — | 29 个地貌 `.tres` 配置（文件名 `编号_配置id`，编号 = 地貌号） |

## 自检

双击 `run_tests.bat`（或 `powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1`）跑全部 6 项自检，约 70 秒。
Godot 不在默认路径时，先设置环境变量 `GODOT_EXE`。

## 为什么不用 LFS

GitHub 免费账号 LFS 是 1 GB 存储 + 1 GB/月流量。数据包 363 MB 放得下，
但每台机器 clone 一次就要拉一遍，一个月拉两三次就超额，且 LFS 上传在国内很慢。
Release 附件不占 LFS 配额，单独下载一次即可。

> **历史包袱**：`3ad3664`（第一个提交）曾经用 LFS 跟踪 `*.bin`，`4fb6bdb` 之后移出跟踪。
> 所以那几个老提交里的 `.bin` 是指针文件（约 130 字节），不是真数据；
> 本机的 LFS 缓存已经清掉（`git lfs prune` 不会清，因为指针还挂在历史里，只能手动删 `.git/lfs`）。
> 要还原：`git lfs fetch`（远端若还留着）或按 Release 重下。**当前工作区不受影响**，
> `game/data/raw/` 里都是真文件。

## 贴图

`game/data/raw/textures/` 里的图集随数据包一起分发，游戏中不存在从网络拉取贴图的脚本：

| 文件 | 用途 |
|---|---|
| `ground_atlas.png` + `ground_atlas.json` | 地表 4×4 图集（地形着色器按地貌混贴） |
| `ground_normal.png` | 地表法线 |
| `tree_atlas.png` | 树皮 / 叶簇图集 |
| `grass_sheet.png` | 草叶图集 |

换贴图直接替换同名文件即可（尺寸和图集切分见 `ground_atlas.json`）。
原始素材来自 ambientCG（CC0）。

## 提交约定

- 提交：代码、shader、`.tres`、文档、脚本、贴图；
- 不提交：`*.bin` 大文件、`.godot/`、`_tiles_cache/`、`_tiles_z6/`、备份目录、原始 zip；
- 每完成一个可验证功能提交一次，提交前跑 `tools/run_tests.ps1`（6 项 ≈ 70 秒）。

## 数据来源与许可

### 地形

- **DEM**：ETOPO / SRTM 派生，公有领域数据；经本仓库 tools/map/ 处理后生成
  dem2k.bin、dem_map.bin、map_color.bin、map_shade.bin。

### 河流

- **HydroRIVERS v10**（WWF / HydroSHEDS）
  许可：**CC-BY 4.0**（可商用，需署名）
  署名文字（发行版必须包含）：
  > River network derived from HydroRIVERS v10 (WWF / HydroSHEDS), licensed under CC BY 4.0.
  > https://www.hydrosheds.org/
  处理脚本：tools/map/import_shp_rivers.py → game/data/generated/rivers.bin

### 贴图

- 地表贴图：ambientCG（CC0）

### 聚落

- 城池/史事/汉县坐标：CHGIS V6（学术用途）、史书考据、手工校订
- 域外聚落（B 层，精选 131/280 处）：手工整理，势力/答法/玩法角色在 `交办\定居点表_V0.3.xlsx`

### 域外聚落（A 层，`places_west.json`）

- **Pleiades**（https://pleiades.stoa.org）places dump 2026-11-27
  许可：**CC-BY 3.0**（可商用，需署名）
  署名文字（发行版必须包含）：
  > Place data derived from Pleiades (https://pleiades.stoa.org), licensed under CC BY 3.0.
  > https://creativecommons.org/licenses/by/3.0/
  处理：只按 `settlement` 类型 + 时代 `H`（前 330–前 30）筛选，**坐标与名称原样保留、未改写**；
  产物 `game/data/raw/places_west.json`（字段 `id/name/mark/lon/lat/region/precision/periods/types`）。

> A 层（5317 点，铺密度）与 B 层（131 个精选，带势力/答法/玩法角色）是两层，不要混用：
> 地图上"有没有东西"看 A 层，"这座城归谁、有什么玩法"看 B 层。

---

## 重装 / 换机器检查清单（2026-12-02 补，血的教训）

checkout 之后 `game/data` **不会自动存在**，缺它的表现是：**地形全平、HUD 海拔 0 米**，日志里
`[地形] 2.4km 底图 0 字节`。

```bat
:: 二选一
python tools\get_data.py                    :: 下载并建联接（约 280 MB）
mklink /J "game\data" "D:\已有数据\game\data"   :: 复用已有数据（本机就是指向 Desktop\map\game\data）
```

**开图先看日志这两行，数字对才算数据就位：**

```
[地形] 2.4km 底图 268435456 字节（等距圆柱 16384x8192）
[地形] 海陆掩膜 8388608 字节
```

- `game/data` 已加到 `.gitignore`，**不入库**（里面的 dem2k/掩膜共 718 MB）
- `game/assets/**/*.glb` **必须入库**：甘的城池构件曾经只存在于工作区、没进 git，
  换一次干净底座就丢了 3 个（`cn_market` / `cn_granary` / `cn_yamen_s`）—— 现在已补回并纳入版本控制

### 关于 `game/data` 是"真目录"还是"联接"（2026-12-03）

现在 `game/data` 是**真目录**（91 文件 / 约 1.18 GB，含 `dem2k.bin` 256 MB、`dem_map.bin`、`land_mask.bin`）。
以前的目录联接（`mklink /J`）在资源管理器里会带**快捷方式小箭头**，而且一旦挪走源目录，数据立刻失效 —— 已改为真实复制。

> 想省磁盘也可以继续用联接：`mklink /J game\data <已有数据目录>`，
> 但要接受两个后果：资源管理器有角标；源目录不能删/挪。

---

## 导出 exe（2026-12-04 补）

**为什么导出的 exe 地图是白的**：导出预设是 `export_filter="all_resources"`，它只导出**导入资源**
（`.png/.tres/.tscn/.gd`）。地图数据（`data/**/*.bin`、`*.json`）是运行时用 `FileAccess` 读的，
不在 `include_filter` 里就**不会进 exe** → 编辑器里正常、导出后读不到。

`game/export_presets.cfg` 现在包含：

```
include_filter="data/raw/*.bin, data/raw/*.json, data/generated/*.bin,
                data/generated/*.json, data/*.json, data/*.bin"
```

### 导出前自检

```bat
python tools\check_export_data.py          :: 列出"脚本引用了但不会被打包"的文件
python tools\check_export_data.py --strict :: 有缺失时退出码 1
```

### 体积预期

`binary_format/embed_pck=true`（单 exe，数据全塞进去），导出后约 **560 MB**：

| 文件 | 大小 |
| --- | --- |
| `dem2k.bin`（2.4 km 底图） | 256 MB |
| `map_color.bin` | 96 MB |
| `dem_map.bin` | 64 MB |
| `map_contour.bin` | 57 MB |
| `map_shade.bin` / `landform_id.bin` | 各 32 MB |
| `dem_map_lo.bin` | 16 MB |
| json / rivers | ~5 MB |

想要小体积，需要改成「数据放 exe 同级目录、用 `OS.get_executable_path()` 读」的方案（未做）。

### 导出模板

本机 `%APPDATA%\Godot\export_templates` **尚未安装** → 编辑器里点"导出"会提示下载。
在 Godot 编辑器：`编辑器 → 管理导出模板 → 下载并安装`（版本必须与 4.7.2 一致）。
