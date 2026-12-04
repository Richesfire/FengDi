# 秦末 209BC —— 开放世界原型（Godot 4.7）

秦末（公元前 209 年）题材的开放世界原型：程序化地形 + 2D 舆图 + 快速旅行。
地形和地貌全部由游戏自己的分类器从同一份高程数据求出（"一套数据"原则）。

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
godot --headless --path game --check-only --script res://scripts/main.gd
```

改了着色器必须真开一次图——着色器编译错误只在完整输出里报 `SHADER ERROR`。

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
| 同步动作系统 | `python tools\sync_action.py`（差异白名单见 `docs\动作系统差异.md`） |

**推送闸门**：`.git\hooks\pre-push` → `tools\test\push_gate.ps1` → `python tools\verify.py --gate`。
它在 `%TEMP%\fengdi_verify` 的副本里跑六项 headless 测试，**不会和你开着的编辑器抢 `.godot`**。

新机器要手动装钩子：

```bat
copy tools\test\pre-push .git\hooks\pre-push
```
