# 数据与发布

## 本地恢复

游戏在 `game/data/` 直接读取运行数据。仓库保留代码、配置、模型和贴图，但部分大型高程、地图及河网文件不随 Git 分发。迁移机器时先恢复与当前版本匹配的完整数据副本，再执行 `python tools/check_export_data.py --strict` 核对文件、图集、地貌表和导出预设。

| 位置 | 内容 |
| --- | --- |
| `game/data/raw/` | 全球高程 dem2k.bin、地图高程、海陆掩膜与基础地理数据 |
| `game/data/generated/` | 区域高程和元数据、地貌编号图、共享河网、聚落和装备等配置 |
| `game/data/textures/` | 地表颜色、法线、城市、树木与草本贴图 |
| `game/data/biomes/` | 地貌置换、尺度、纹理与生态参数 |
| `game/data/` | 出身装备、政权边界、水系覆盖配置 |

`python tools/get_data.py --zip <本地旧包>` 可恢复旧版基础资料，默认跳过已有文件。历史下载入口仅提供基础包，无法单独恢复完整的当前世界。无需创建目录联接。若已有完整工作区，请保留现有大文件。地图重建步骤见[工程首页](README.md#区域高程与河网)。

## 验证和发布

1. 运行 `run_tests.bat` 在独立临时目录核对六项基础功能。可用 `python tools/verify.py --stream` 额外检查地形、河网和旧档落点。
2. 使用 Godot 的 Windows Desktop 预设导出游戏，再执行 `python tools/prepare_dist.py --dry-run` 检查外置数据计划。
3. 用 `python tools/prepare_dist.py --dst <发布目录>` 写入可执行文件旁的 data，最后执行 `python tools/check_export_data.py --strict --dst <发布目录>`。外置数据按清单复制，开发用的原始河网、压缩包和备份不会随包分发。清单修正只写入发布副本。
4. 在独立发布目录试开新局，核对贴图、聚落、地图与地表。美术源文件留在独立的 model 仓库。发布前复查下面的数据署名及源库的授权记录。

## 离线源与恢复

- 重建河网时从工程同级的 `FengDi_资料库/地理源数据/HydroRIVERS_v10_shp.zip` 流式读取。也可设置 `FENGDI_HYDRORIVERS_ZIP` 指定其他位置。先运行 `python tools/water/hydro_inspect.py` 核对字段。游戏只读 `generated/water_network.bin`，不需要这份压缩包或解压目录。
- 两块区域高程为 `region_guanzhong_300m.bin` 和 `region_taihang_300m.bin`，另需对应的 `.bin.json` 与 `relief_fixes.json`。从旧工作区恢复时，太行栅格原名为 `test_taihang_300m.bin`，复制到新文件名后用严格检查核对摘要。
- `config/geography/hydro.json` 是历史湖泊加工素材，供 `tools/map/carve_all_dem.py` 使用。地图预览和备份放在工程同级资料库。旧的独立水位、河槽和实验轮廓文件不再随游戏分发。
- `game/data/textures/` 下的城市和树木图集也用于 Godot 导入模型。更换电脑时应保留完整数据目录。运行时路径由 `game/scripts/core/game_paths.gd` 统一解析。

## 历史说明

早期提交中的大文件可能是 Git LFS 指针。恢复数据时需核对实际文件大小与校验值，旧版交接文档中的目录联接和启动入口已停用。下列来源保留原项目记录，文件名和处理工具可能对应早期版本。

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
  处理脚本：tools/water/build_water_network.py → game/tools/bake_water_levels.gd → game/data/generated/water_network.bin

### 贴图

- 地表贴图：ambientCG（CC0）

### 聚落

- 城池/史事/汉县坐标：CHGIS V6（学术用途）、史书考据、手工校订
- 域外聚落（B 层，精选 131/280 处）：手工整理，实际聚落表见 `config/settlements.xlsx`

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
