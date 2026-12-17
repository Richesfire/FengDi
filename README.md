# 锋镝（秦末 209BC）

秦末（公元前 209 年）题材的开放世界原型：程序化地形 + 2D 舆图 + 快速旅行。
地形和地貌全部由游戏自己的分类器从同一份高程数据求出（"一套数据"原则）。

> [世界地形与植被](docs/策划/世界地形与植被.md)
>
> [世界与军队核心设计](docs/策划/世界与军队核心设计.md)
>
> 技术交接（架构、数据链、分类规则、踩过的坑）：[docs/交接/交接_地图系统.md](docs/交接/交接_地图系统.md)
> 数据与仓库说明：[DATA.md](DATA.md)

## 目录结构

```
FengDi/
├─ Play.bat                启动游戏
├─ run_tests.bat           一键测试（6 项）
├─ config/                 配置表（人改的地方）
│   ├─ settlements.xlsx
│   ├─ schema.json         表结构 / 校验规则
│   └─ 同步配置表.bat       改完双击 → 生成 JSON
├─ game/                   Godot 工程
│   ├─ project.godot
│   ├─ scenes/ scripts/ shaders/ assets/
│   └─ data/
│      ├─ raw/             原始数据（高程、Hydro、城池源表）
│      ├─ generated/       工具生成（settlements.json、map_color.bin…）
│      ├─ textures/ biomes/
├─ tools/
│   ├─ map/                Python 数据工具（建图层、生成轮廓、编译配置表）
│   └─ test/               run_tests.ps1、map_pipeline.ps1
├─ artifacts/              截图 / 输出（不进 git）
└─ docs/                   策划、故事、模型、截图、交接
```

## 快速开始

环境：Godot **4.7**（Forward+）、Python **3.8+**（需要 openpyxl；装数据需要 numpy）。

```bash
python tools/get_data.py       # 下载约 280 MB 数据包到 game/data/raw/
```

然后任选一种：

- Windows：双击 `Play.bat`
- 或用 Godot 打开 `game/project.godot`

Godot 不在默认位置时，先设环境变量 `GODOT_EXE`。

## 改配置表

```
1. 打开 config\settlements.xlsx 改数据 → 保存 → 关闭
2. 双击 config\同步配置表.bat
3. 看到"已写出 settlements.json：1500 条" → 切回游戏，按 M 关掉地图再打开
```

- 表头三行固定：`##var`（字段名）/ `##type`（类型）/ `##`（说明），A 列只是指令列；
- 字段、类型、枚举、范围、唯一键、"每势力只能一个都城"等规则写在 `config/schema.json`；
- 校验不过会打印「第几行哪一列错」，**不写文件**，旧数据保持；
- 换图标/展示图：覆盖 `game/assets/map_icons/`、`game/assets/settle_images/` 里的同名 PNG，
  不用重新导入编辑器，开图即生效。

## 测试

```
双击 run_tests.bat
```

六项：`citytest`（城市场景）、`seamtest`（地形接缝）、`probe`（采样）、`selftest`（综合）、
`maptest`（2D 地图）、`bugtest`（窗口化交互，最慢约 40 s）。

改了 `main.gd` 先单独跑一次：

```
godot --headless --path game --check-only --script res://scripts/core/main.gd
```

改了着色器必须真开一次图——着色器编译错误只在完整输出里报 `SHADER ERROR`。

### 新局与交互

| 出身 | 初装 | 盘缠 |
|---|---|---:|
| 寒门 | 布衣 | 300 钱 |
| 军户 | 基础单手剑、盾、轻甲 | 1000 钱 |
| 商户 | 单手剑、布衣 | 3500 钱 |

- 长按 **F** 约 0.25 秒打开轮盘，向左选物品，向右选信息，向上选技能，向下选地图。松手确认，Esc 或鼠标右键取消。短按 F 与眼前的对象互动。
- 上滚轮换主手，下滚轮切盾，X 收起或拔出，R 切换取箭位置。同向连续拨动只切一次，停顿约 0.24 秒后可再次切换。随身四格在行囊里点选。矛按单手长杆配盾。双手占用时下滚，右手腾空、左手持盾，再上滚从原主手的下一件继续。射箭目前只演示取箭。
- 进城镇后左上出现城镇签。按 **Tab** 展开市集、铁匠铺、军务、客舍和驿站。用鼠标或方向键与回车选择。每个场所单独打开，退出后回到街道。
- **市集** 再选行装铺、马贩或菜市。左侧是商店，右侧是行囊。向右拖一件买入，向左拖一件卖出，拖回抵消。也可点击行尾箭头。穿戴中的装备要先卸下。底部红色负数为应付，绿色正数为实收。按「完成」结算整单，取消或 Esc 不成交。马贩出售含牵引马的马车和驮具，菜市供应军粮。
- **铁匠铺** 分为个人整修和军队打造。先为目标兵种打造军装，再配发升阶。每人消耗一套，暂按原升阶费用在打造时收费，换装不再收钱。支持按当前钱款和人数批量办理。
- 在民坊附近靠近应募者，步行时短按 F 对话招募。新兵成交后跑到城外。城内一至四阶，镇上一至二阶。高阶直招价为从一阶逐级升级费用总和的两倍。
- **P** 可查部队。普通兵按兵种列人数，将领和英雄分别列出。行军速度由队伍规模、坐骑、马车、士气及负重等决定。新局没有预置测试军队。

### 野外指挥

主键盘 **1、2、3、4** 选步兵、射手、骑兵、骑射手，**5–9** 选自定义组，**0** 或空组选择全军。只显示当前有兵的组。小键盘不参与。按 **P → 管理编组** 可给九组改名，按兵种整体分组。兵种表暂缺类别，默认组由名称推定，手动分配和名称随存档保存。

- **数字 → F1 → 鼠标瞄准地面 → F1** 指定位置，镜头可以转动。移动菜单内 F2 跟随、F6 立定。冲锋、推进、后退按附近敌人当时的位置下达一次移动，撤退只拉开距离。
- **数字 → F2** 选择线阵、盾墙、散阵、圆阵、方阵、楔阵、纵队或乱阵。**数字 → F3** 选择面向指定方向或敌人。Esc 返回上一级或取消指挥。进城、跨区旅行后恢复行军队列。
- 目前控制行军队列，普通兵尚无独立交战和复杂避障。钝器、停射、上下马、委派指挥只记录当前意向，F7、F8 两个快捷位尚未定义。

### 随军马车与辎重

进城时部队和车队都在城外等候。方位尺标注距离，P 页可以查看车辆数量和停靠位置。出城后继续远离城门，队伍会跟上。

在「市集 → 马贩」购车，沿方位尺出城找车。下马并靠近车厢，镜头对准车身，看到提示后短按 **F** 打开该车辎重。左栏装车，右栏取回。按 F 或 Esc 关货单。换车时走到另一辆车旁重新交互。进城、背对车辆或隔着障碍物时无法装卸。

没有车就没有辎重。行囊、穿戴中的装备和每辆车的货物分开存放。车上散件保留逐件耐久。队伍军粮按种类独立记录。市集只出售车马、军粮和行装，城务、物品轮盘和部队页均不提供远程取货。

在仓库根目录执行 `python tools/verify.py --gameplay` 复查初装、动作、界面、货单和随军交互。带画面检查可在已有导入缓存的工程运行以下临时新局，不读写玩家存档。

```text
godot --path game --resolution 1440x900 --script res://tests/field_column_test.gd -- --start --fresh --choose-origin --at=108.71,34.33 --hour=11
```

### 世界时间与战败

3D 世界中现实 3 秒经过游戏 1 分钟，等待和快速旅行另按所选时长和行程计时。主角战败后按回车或点击“苏醒”继续。当前暂定原地恢复 1 点生命。人物页显示生命值、步行或骑乘状态，以及最近确认的政权。

在仓库根目录运行 `python tools/verify.py --world` 验证换国、冻结、熟人事件、编制调动、战损、名册、旅行、战败与读档。用例使用内存样本。正式邻接表与熟人名册仍待补齐，详见[世界与军队核心设计](docs/策划/世界与军队核心设计.md)。

### 流式大地图

双击 `Play.bat` 或从 Godot 运行，默认使用流式地形。仅在排查问题时用 `Play.bat --stream=0` 回退到旧地形。

在仓库根目录运行 `python tools/verify.py --stream`。测试在临时副本中检查粗细网格接缝、河网索引、野外加载、存档定位和旅行计时。存档用例只用内存样本。

完整骑行需先完成 Godot 导入。在仓库根目录执行下列命令，会以每秒 120 米向东骑行 10 分钟。测试只在运行时设置马速。

```text
godot --path game --resolution 1280x720 --max-fps 60 --script res://tests/stream_ride_test.gd -- --start --fresh --stream=1 --at=108.81,34.33 --mount
```

日志每分钟记录 50 和 100 毫秒两档慢帧、马匹定位点相对地表的最低高度、脚下缺块和粗地块次数。测试使用实际帧间隔，具体帧率受游戏设置和显示器影响。当前以每分钟不超过两次 100 毫秒及以上的帧为性能验收线。通过还要求向东至少推进 54 公里、没有脚下缺块、没有退到粗网格，定位点低于地面不超过 0.5 米。可加 `--ride-seconds=65` 快速复查，正式数据以完整测试为准。

## 区域高程与河网

全球底图约 2.4 公里一格。关中和太行额外使用项目内两份约 300 米间距的区域栅格，边缘在 10 公里内与底图过渡。地块、碰撞、远山与水位计算共用区域高程。两份原始栅格及同名 .bin.json 元数据须随外置数据一起提供。若校验失败则回退全球底图。可用 `--nooverlay` 对照。

舆图与三维世界共用 `game/data/generated/water_network.bin`。仅在源数据或地形算法变化时重建。更换区域栅格后先执行 `python tools/map/build_regional_relief.py`，它只生成带校验值的稀疏修正表。更新水系时依次执行下列命令，先生成河段，再用游戏实际地表重算共享端点水位。只改地形时可跳过第一步。

```text
python tools/build_water_network.py
godot --headless --path game --script res://tools/bake_water_levels.gd
python tools/verify.py --stream
```

验证包含区域边界、异常点、全网逆坡、共享端点高差、咸阳附近错误补线和局部索引。仍需实机检查山谷、河口、河岸和远近地形过渡。

## 重新生成地图底图

```bash
python tools/map/build_map_layers.py              # 配色 + 阴影（约 2 分钟）
python tools/map/build_map_layers.py --contours   # 等高线
```

数据固定时不用重跑；改高程或配色方案才需要。

## 烘焙地貌编号图

`game/data/generated/landform_id.bin`（32 MB）不在数据包里。缺它游戏仍能跑，但 3D 撒点会退回
实时分类（慢几十倍）。需要时现烘（约 5 分钟，中途别中断）：

```powershell
godot --headless --path game --script res://tools/bake_landform_id.gd
```

## 常用调试参数

- `--start --fresh`：跳过标题直接开局
- `--map --mapzoom=120 --mapcenter=118.3,36.9`：直接开图并定位
- `--at=lon,lat`：3D 传送到坐标
- `--shots=path@frame`：指定帧截图
- `--pinkwater`：把水染成品红，确认水域位置


---

## 独立测试场景（改动作不用等世界加载）

| 场景 | 用途 | 怎么跑 |
| --- | --- | --- |
| `scenes/sandbox/action_sandbox.tscn` | **纯动作**：平地 + 玩家 + 相机装置 + 8 敌 + 马，不含地形/河流/城池 | 编辑器按 **F6**，或 `godot --path game res://scenes/sandbox/action_sandbox.tscn` |
| `scenes/main.tscn` | 集成：世界 + 真实玩家 | F5 |

纪律：
1. **玩家只有一份定义** —— 两个场景都实例化同一个 `action/scenes/player.tscn`，不复制
2. 状态（时间/钱/部队）将来放 autoload，场景只负责"看见它"

沙盒自带截图助手：`godot --path game res://scenes/sandbox/action_sandbox.tscn -- --shot=C:\tmp\a.png@6`（6 秒后截图退出）。

### 动作能力自动验收（沙盒冒烟）

```
godot --path game res://scenes/sandbox/action_sandbox.tscn -- --smoke
```

| 项 | 做法 |
| --- | --- |
| ① 攻击命中 | 按住左键 → 松开，敌人掉血 |
| ② 格挡 | 按住右键，`is_blocking == true` |
| ③ 上马 | 走到马旁按 F，`riding == true` |
| ④ 骑乘移动 | 按前进 1 秒，位移 > 2 m |
| ⑤ 下马 | 再按 F，`riding == false` |
| ⑥ 四向攻击 | 鼠标向左甩 → `current_attack == "left"` |

六项全 PASS 才算动作层没退化。沙盒里马的 `MountArea` 也会在启动时放大（与主工程同一处理）。

### 动作怎么测（2026-12-03 修正）

**动作本身就在 IAS 的测试场里测** —— `game/action/scenes/main.tscn`（平地 + 玩家 + 8 敌 + 马），
编辑器里打开按 **F6**。不要再另建一份"动作沙盒"（我之前建过，已删，属于重复内容）。

| 目的 | 用什么 |
| --- | --- |
| 手动试动作（原版手感） | `action/scenes/main.tscn`，F6 |
| 自动冒烟（①攻击 ②格挡 ③上马 ④骑乘移动 ⑤下马 ⑥四向） | `scenes/tests/action_smoke.tscn` + `--smoke`（只实例化 IAS 场景，无重复内容） |
| 世界内新机制（收剑→举剑中段） | `godot --path game -- --start --fresh --quickraise-test` |

> 新机制（收剑打断）只存在于世界侧玩家壳 `scenes/player/world_player.tscn`；
> IAS 原版场景里的玩家是原版脚本，**不带**这条机制，所以在那边测 ⑦ 会 SKIP。

### 验证不再碰你的编辑器（2026-12-03）

以前我为了验证会在**同一个工程目录**里启动第二个 Godot 跑 `--import`，会和编辑器抢 `.godot` 缓存，
逼你关编辑器。现在改用验证副本：

```bat
python tools\verify.py            :: 同步副本 + 导入 + 启动检查
python tools\verify.py --smoke    :: 副本里跑动作冒烟
```

- 副本在 `%TEMP%\fengdi_verify`，只镜像代码（排除 `.godot`），`game/data` 用目录联接（不复制 1.18 GB）
- 所有 `--import` / 场景运行都在副本里，**你的工程目录不会有第二个 Godot 实例**
- 编辑器可以一直开着

---

## 工程结构

按系统分目录、按用途命名，详见 **[docs/工程结构.md](docs/工程结构.md)**。

```
game/scenes/    集成场景 + tests/ 测试场景
game/scripts/   core/（流程） world/（世界与定居点） tests/（测试驱动）
game/action/    IAS 原版动作系统（改动即视为改动作）
game/assets/    模型与贴图        game/data/  运行数据（不入库）
game/tools/     probe_* 查询 / bake_* 生成
tools/          仓库级工具：get_data.py、verify.py、clean_after_kill.py
```

验证只在副本里跑：`python tools\verify.py --smoke`（不抢你编辑器的 `.godot`）。

---

## 流程与工具（2026-12-04 整理）

| 场景 | 用什么 |
| --- | --- |
| 开游戏（默认） | `Play.bat` 或 `tools\play_default.bat` |
| 开游戏（关雾，排查用） | `tools\play_nofog.bat` |
| 分析骑乘/抖动数据 | `tools\analyze_ridelog.bat` |
| 本机验证（不碰你的 `.godot`） | `python tools\verify.py`、`--smoke`、`--gate` |
| 同步动作系统 | 以 Richesfire/IAS 的指定提交做三方合并，见 [动作系统与 IAS](docs/动作系统差异.md) |

**推送闸门**：`.git\hooks\pre-push` → `tools\test\push_gate.ps1` → `python tools\verify.py --gate`。
它在 `%TEMP%\fengdi_verify` 的副本里跑六项 headless 测试，**不会和你开着的编辑器抢 `.godot`**。

新机器要手动装钩子：

```bat
copy tools\test\pre-push .git\hooks\pre-push
```
