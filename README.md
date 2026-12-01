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

## 动作原型（已并入本工程，2026-11-30）

动作/战斗原型来自独立仓库 `IAS`，现在**并入同一个 Godot 工程**，放在 `game/action/`：

```
game/action/
  assets/models/   character.glb、horse.glb（人物/马，含骨骼动画）
  scenes/          player / enemy / horse / weapon / character_model / main（原型沙盒）
  scripts/         player.gd(73KB) / enemy.gd / horse.gd / weapon.gd / combat_manager.gd / plain_vegetation.gd
  shaders/         medieval_plain.gdshader
  materials/       medieval_plain_mat.tres
  blender_scripts/ 动作生成脚本
blender/           人物/马/剑盾的 .blend 源文件
```

- 路径已全部改写成 `res://action/...`，场景与脚本都能独立加载（7/7 场景实测可加载）
- 输入动作（`move_forward/back/left/right`、`jump`、`interact`）已合并进 `game/project.godot`
- **单独跑动作原型沙盒**：
  ```
  godot --path game res://action/scenes/main.tscn
  ```
- 世界观主场景仍是 `res://scenes/main.tscn`（不受影响）


---

## 新克隆之后第一件事

```
初始化.bat
```

自动完成：数据包就位（或从已有目录建联接）→ Godot 资源导入 → 清孤儿 `.import` → 跑自检（必须 6/6）。
细节与常见坑见 `docs/交接/新仓库初始化.md`。

> 已有数据目录时可省一次 280 MB 下载：`初始化.bat "D:\旧仓库\game\data"`


---

## 角色与骑马（已接入，2026-11-30）

世界里的玩家不再是胶囊，用的是动作原型的人物模型（`res://action/scenes/character_model.tscn`）：

| 按键 | 作用 |
| --- | --- |
| `W A S D` | 移动（相机朝向为前） |
| 鼠标 | 转视角 |
| `H` | 召唤马（在身边生成一匹） |
| `F` | 上马 / 下马（骑乘速度 22 m/s，相机抬高） |
| 鼠标左键 | 进/出灵魂模式（左右键切换观察） |

- 动画：走跑用 `run_forward_empty` / `idle_empty`；骑乘用 `ride_gallop` / `ride_trot`
- **已知**：`character.glb` / `horse.glb` 里**没有材质和贴图**（模型本身是纯网格），
  现在用中性色材质顶着（人 0.66/0.56/0.46、马 0.34/0.24/0.16）；
  人物和马身上的材质/纹理是后续资产任务（需要甘按 UV 出一张图集）
- 马的 `horse.gd` 脚本在世界上**被剥离**（它期待动作原型的 player 接口），只当模型+动画用；
  碰撞也剥掉了（否则会把玩家顶上天）

---

## 键位（唯一权威：`game/project.godot`）

| 键 | 作用 |
| --- | --- |
| W A S D | 移动 |
| Shift | 疾跑 |
| 鼠标 | 转视角（左键捕获鼠标） |
| H | 召唤马 |
| F | 上/下马 |
| Backspace | 灵魂观察模式 |
| Space / Ctrl | 灵魂模式升 / 降 |

细节与"为什么统一输入"见 `docs/交接/输入映射.md`。

---

## 战斗与骑乘（2026-12-01）

| 键 | 作用 |
| --- | --- |
| 左键 | 攻击（左挥→右挥→突刺→上劈 四连，带方向参数用于格挡匹配） |
| 右键按住 | 格挡（0.25 s 窗口，减伤 85%） |
| `G` | 召唤敌人（动作原型的 enemy.tscn，自带 AI/血条） |
| `H` | 召唤马 |
| `F` | 上/下马 |
| W / W+Shift | 骑乘：小跑 9 m/s / 疾驰 22 m/s（另有走 4、慢跑 15 的档位常量） |
| A / D（原地） | 骑乘原地转向 |

实现要点：
- 人物骨架用动作原型的 `player.tscn` 整棵子场景；**攻击/格挡期间临时关掉 AnimationTree**
  （它每帧覆写骨骼，不关的话 AnimationPlayer 播的动作根本不显示）
- 命中：**双通道** —— 骨骼上的 `WeaponHitbox` 做插值扫掠（打人 + 架刀两条查询分开、步数按刀尖位移自适应、
  `Dictionary` 保证每个敌人一刀只掉一次）+ 兜底"沿正前方胶囊"（骨骼异常时仍能打中）
- 骑乘：**用 `terrain.height_xyz(x, z, 6.0)` 采样贴地**，不用 `is_on_floor()`——
  主工程地形碰撞只覆盖玩家附近一块，马跑出去会掉
- 调试：`--ride` 开局上马、`--enemy` 开局召敌、`--attack` 开局挥一刀（截图验收用）
- 敌人：主工程保留 `scripts/enemy.gd`（简版，`bugtest` 用）；世界里用 `action/scenes/enemy.tscn`


### 动作系统接入现状（2026-12-01 21:10）

| 能力 | 状态 |
| --- | --- |
| 人物骨架 / 移动状态机 | ✅ 整棵 `action/player.tscn` 子场景 |
| 攻击 | ✅ 四方向连段（左挥→右挥→突刺→上劈），带 `attack_dir` |
| 格挡 | ✅ 方向匹配（按 A/D/W/S 决定挡哪边）+ **14 帧（0.23 s）成功窗口**，成功减伤 85% |
| 受击 | ✅ 硬直 0.35 s、掉血、播 `hit_empty` |
| 死亡/重生 | ✅ 播 `death`，3 秒后原地满血重生 |
| 玩家血条 | ✅ 左下角（锚定，任意分辨率都在画面内） |
| 命中判定 | ✅ 骨骼扫掠（打人/架刀分开）+ 前方胶囊兜底 |
| 敌人出手 | ✅ 近身 2.4 m 每 1.6 s 一击（动作原型 AI 在本工程不主动出手，用这个兜底） |
| 敌人贴地 | ✅ 每帧 `terrain.height_xyz` 采样 |
| 骑马 | ✅ 四档步态 + 原地转向 + 上马左右侧 + 骑乘攻击 + 采样贴地 |

**已知限制**（下一步）：
- 骑乘攻击复用步行攻击动画（姿态不完美，缺骑乘专用上身动作）
- 马没有碰撞（会穿墙/穿人）
- 敌人的原始 AI（绕圈/挡反）在本工程没跑起来，现用简化近身出手兜底
- 攻击时临时 `tree.active=false`，属权宜；正解是把攻击做成 AnimationTree 状态
