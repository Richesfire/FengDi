"""《锋镝》隔离验证。每次只导入一次副本，不复用工程缓存或玩家目录。

python tools/verify.py --gate                         # 六项，与双击、推送相同
python tools/verify.py --gate --only citytest,probe   # 本地筛选
python tools/verify.py --gameplay                     # 动作、界面、城务与随军
python tools/verify.py --units                        # 库存、编制、经济与存档单元测试
python tools/verify.py --world                        # 军队、招募与世界时间
python tools/verify.py --stream                       # 高程、河网、植被与衔接
python tools/verify.py --boot --smoke                 # 新局与动作实测
"""
import argparse
from contextlib import contextmanager
from dataclasses import dataclass
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

if __package__:
    from .check_export_data import build_plan
else:
    from check_export_data import build_plan

GAME = Path(__file__).resolve().parents[1] / "game"
# 这两份由仓库跟踪，分别保留战马的 60 Hz 步态和启动图的原文件模式。
IMPORT_SETTINGS = {"action/assets/models/horse.glb.import", "assets/ui/fengdi_boot.png.import"}
GODOT_CANDIDATES = [
    r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Godot\godot.exe",
    r"C:\Program Files (x86)\Godot\godot.exe",
]
GATE_TESTS = {
    "citytest": r"城内 \d+ 点.*起伏",
    "seamtest": r"最大相邻落差.*增量跳变",
    "probe": r"峰顶位置",
    "selftest": r"\[自测\] 结果：全部通过",
    "maptest": r"相关系数.*平均绝对差",
    "bugtest": r"\[回归\] 结果：全部通过",
}
FRESH = ("--fresh",)
START = ("--start", "--fresh")
CITY = START + ("--at=108.71,34.33",)
ORIGIN = CITY + ("--choose-origin",)
FIELD = START + ("--at=108.81,34.33",)
GROUPS = {
    "gameplay": [
        ("starting_gear_test", FRESH, "初装"),
        ("campaign_test", FRESH, "城务"),
        ("street_market_test", FRESH, "街市"),
        ("item_display_test", FRESH, "物品界面"),
        ("qin_weapons_test", FRESH, "秦地兵器"),
        ("qin_wardrobe_test", FRESH, "秦地衣甲"),
        ("qin_arsenal_test", FRESH, "秦地军市"),
        ("barding_motion_test", FRESH, "马甲摆动"),
        ("town_visits_test", FRESH, "舍馆"),
        ("wagon_train_test", FRESH, "马车"),
        ("outfit_test", FRESH, "衣装"),
        ("armor_motion_test", FRESH, "甲片"),
        ("loadout_test", FRESH, "剑盾"),
        ("loadout_transition_test", FRESH, "切换"),
        ("pole_style_test", FRESH, "长杆"),
        ("extra_motion_test", FRESH, "弓投空手"),
        ("combat_scene_test", FRESH, "战斗实测"),
        ("horse_guard_test", FRESH, "格挡骑乘"),
        ("horse_control_test", FRESH, "控马"),
        ("combat_cycle_test", FRESH, "战斗规则"),
        ("combat_contact_test", FRESH, "实物交锋"),
        ("shield_contact_test", FRESH, "盾面"),
        ("practice_trial_test", FRESH, "校场"),
        ("menu_layout_test", FRESH, "界面"),
        ("music_test", FRESH, "配乐"),
        ("sound_effects_test", FRESH, "音效"),
        ("save_menu_test", FRESH, "存读档"),
        ("celestial_chart_test", FRESH, "环视"),
        ("campaign_scene_test", ORIGIN, "城镇实测"),
        ("identity_scene_test", ORIGIN, "容貌旗帜"),
        ("navigation_scene_test", ORIGIN, "导航"),
        ("information_scene_test", ORIGIN, "信息"),
        ("ground_scene_test", ORIGIN, "拾取"),
        ("field_column_test", ORIGIN + ("--hour=11",), "随军"),
        ("wall_watch_scene_test", ORIGIN + ("--hour=11",), "城防巡行"),
        ("forge_scene_test", ORIGIN + ("--hour=11",), "铁匠铺"),
        ("town_room_scene_test", ORIGIN + ("--hour=11",), "入室"),
        ("town_talk_scene_test", START + ("--choose-origin", "--at=109.2,34.4"), "街头交谈"),
        ("field_battle_scene_test", START + ("--choose-origin", "--at=109.2,34.4"), "野战实测"),
    ],
    "world": [
        ("world_time_test", FRESH, "世界时钟"),
        ("world_view_test", FRESH, "世界显示"),
        ("world_material_test", FRESH, "环境材质"),
        ("world_armies_test", FRESH, "军队数据"),
        ("recruitment_test", FRESH, "招募数据"),
        ("faction_war_test", FRESH, "势力战局"),
        ("field_battle_test", FRESH, "遭遇结算"),
        ("campaign_loop_test", FRESH, "短期循环"),
        ("recruit_routes_test", FRESH, "募兵路线"),
        ("town_layout_test", FRESH, "街巷"),
        ("city_coverage_test", FRESH, "布城"),
        ("recruit_scene_test", ORIGIN, "招募实测"),
        ("world_life_test", CITY, "世界实测"),
        ("world_resume_test", START, "读档苏醒"),
        ("army_scene_test", START, "军队实测"),
    ],
    "units": [
        (name, FRESH, label) for name, label in [
            ("economy_selftest", "econ-selftest"), ("equipment_selftest", "equip-selftest"),
            ("inventory_selftest", "inv-selftest"), ("march_selftest", "march-selftest"),
            ("party_selftest", "party-selftest"), ("roster_selftest", "roster-selftest"),
            ("roster_flow_test", "flow"), ("save_snapshot_selftest", "snap-selftest"),
        ]
    ],
    "stream": [
        ("ground_detail_test", FRESH, "地表细节"),
        ("terrain_grid_test", FRESH, "地块回归"),
        ("world_relief_test", FRESH, "全球地貌"),
        ("river_window_test", FRESH, "河网索引"),
        ("water_wake_test", FRESH, "水纹"),
        ("grassland_test", FRESH, "草本"),
        ("outcrop_test", FRESH, "裸岩"),
        ("stream_field_test", FIELD, "野外分级"),
        ("stream_position_test", START, "坐标"),
        ("terrain_observer_test", CITY + ("--remote",), "观察"),
    ],
}
BAD = re.compile(r"^[ \t]*(?:SCRIPT ERROR|SHADER ERROR|ERROR:|FATAL|Parse Error|Compile Error)|\bFAIL(?:ED)?\b|有失败项", re.M)


@dataclass(frozen=True)
class Check:
    name: str
    args: tuple
    expected: str
    timeout: int = 180


def godot_exe() -> str:
    preferred = os.environ.get("GODOT_EXE")
    for name in ([preferred] if preferred else GODOT_CANDIDATES + ["godot", "godot4"]):
        found = shutil.which(name)
        if found:
            return str(Path(found).resolve())
    raise FileNotFoundError("找不到 Godot，请检查 GODOT_EXE（本项目已用 4.8 验证）")


def resource(game: Path, filename: str) -> str:
    matches = list((game / "tests").rglob(filename))
    if len(matches) != 1 or not matches[0].is_file():
        raise ValueError(f"测试缺失或路径不唯一 {filename}，找到 {len(matches)} 份")
    return "res://" + matches[0].relative_to(game).as_posix()


def checks(args, game: Path):
    selected = []
    if args.gate:
        selected.extend(Check(name, ("--max-fps", "120", "--quit-after", "15000", "--", *START, "--" + name), marker)
                        for name, marker in GATE_TESTS.items())
    if args.stream and (not args.only or "bakebench" in args.only):
        # 独立进程从空的地貌缓存起步，必须读入高程并完成所有分块。
        selected.append(Check("bakebench", ("--", *FRESH, "--bakebench", "--nocache"),
                              r"(?s)\[地形\] 真源就绪：底图 [1-9]\d* 字节.*\[bench\] [^\n]*tiles=([1-9]\d*)/\1\b"))
    for group, cases in GROUPS.items():
        if not getattr(args, group):
            continue
        for name, flags, label in cases:
            if args.only and name not in args.only:
                continue
            path = resource(game, name + ".gd")
            success = re.escape("[" + label + "]") + r"\s+(?:PASS\b|核对 [1-9]\d* 项，失败 0\s*$)"
            if group == "units":
                success = re.escape("[" + label + "]") + r"\s+全部通过（[1-9]\d* 项）"
            selected.append(Check(name, ("--script", path, "--", *flags), success,
                                  420 if name == "terrain_observer_test" else 180))
    if args.boot:
        selected.append(Check("boot", ("--quit-after", "1500", "--", *START), r"\[启动\] 世界就绪"))
    if args.smoke:
        skin = resource(game, "actor_skin_test.gd")
        selected.append(Check("actor_skin_test", ("--script", skin, "--", "--fresh"),
                              r"\[外观\] PASS .*人物=9 马匹=1"))
        scene = resource(game, "action_smoke.tscn")
        selected.append(Check("smoke", ("--quit-after", "9000", scene, "--", "--fresh", "--smoke"), ""))
    if args.only:
        bad = args.only - {check.name for check in selected}
        if bad:
            raise ValueError("--only 未找到测试 " + ", ".join(sorted(bad)))
        selected = [c for c in selected if c.name in args.only]
    return selected


def _environment(root: Path):
    env = os.environ.copy()
    for key, directory in {
        "APPDATA": "roaming", "LOCALAPPDATA": "local", "HOME": "home", "USERPROFILE": "home",
        "XDG_CONFIG_HOME": "config", "XDG_DATA_HOME": "data", "XDG_CACHE_HOME": "cache",
        "TEMP": "temp", "TMP": "temp", "TMPDIR": "temp",
    }.items():
        path = root / "profile" / directory
        path.mkdir(parents=True, exist_ok=True)
        env[key] = str(path)
    return env


@contextmanager
def isolated(game: Path, base=None, *, bake_landform=False):
    """仅复制游戏，数据为独立文件。临时目录随机独占，退出由同一进程清理。"""
    game = game.resolve()
    base = Path(base or os.environ.get("FENGDI_VERIFY_TMP") or tempfile.gettempdir()).resolve()
    if game == base or game in base.parents:
        raise ValueError("验证工作目录必须位于游戏工程之外")
    if (game / "world_data" / "manifest.json").is_file():
        from world_data import restore
        restore(game)
    for rel in ("project.godot", "scenes/main.tscn", "scripts/core/main.gd", "data/raw/dem2k.bin"):
        if not (game / rel).is_file():
            raise FileNotFoundError("缺少关键文件 game/" + rel)
    plan = build_plan(game)
    if bake_landform:
        # 编号图是本次输出，首次生成时它本身可以缺失。其余数据仍须全量核对。
        plan.errors = [reason for reason in plan.errors if reason not in {
            "运行时数据缺失或误排除 data/generated/landform_id.bin",
            "运行时数据为空 data/generated/landform_id.bin",
        }]
    if plan.errors:
        raise ValueError("\n".join(plan.errors))
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="FengDi-verify-", dir=base) as folder:
        root = Path(folder)
        dest = root / "game"

        def ignore(path, names):
            skip = {".godot", ".import", ".git", "__pycache__"}
            skip.update(name for name in names if name.endswith(".import")
                        and (Path(path) / name).relative_to(game).as_posix() not in IMPORT_SETTINGS)
            if Path(path) == game:
                skip.update(("data", "world_data"))
            return skip.intersection(names)

        shutil.copytree(game, dest, ignore=ignore)
        for rel, source in plan.files.items():
            target = dest / "data" / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            if rel in plan.replacements:
                target.write_bytes(plan.replacements[rel])
            else:
                shutil.copyfile(source, target)
        print("[验证] 独立副本", dest, flush=True)
        yield dest, _environment(root)


def passed(check: Check, code: int, text: str) -> bool:
    if code or BAD.search(text):
        return False
    if check.name == "stream_position_test":
        return "[坐标] PASS 旅行预期天数=" in text
    if check.name == "smoke":
        hits = re.findall(r"^\[冒烟\]\s*([①-⑧]).*\bPASS\b", text, re.M)
        return len(set(hits)) == 8
    if check.name == "probe" and "不一致" in text:
        return False
    return bool(re.search(check.expected, text, re.M))


def run(exe: str, game: Path, env, check: Check, window=False) -> bool:
    start = time.monotonic()
    cmd = [exe] + ([] if window else ["--headless"]) + ["--path", str(game), *check.args]
    try:
        result = subprocess.run(cmd, cwd=game, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
                                timeout=check.timeout)
    except subprocess.TimeoutExpired:
        print(f"[验证] {check.name} FAIL 超过 {check.timeout} 秒", flush=True)
        return False
    text = result.stdout or ""
    ok = passed(check, result.returncode, text)
    print(f"[验证] {check.name} {'PASS' if ok else 'FAIL'} {time.monotonic()-start:.1f}s", flush=True)
    if not ok:
        errors = [line for line in text.splitlines() if BAD.search(line)]
        print("退出码", result.returncode, "日志摘要")
        print("\n".join(errors[:12] or text.splitlines()[-12:]))
    return ok


def map_action(args, exe, dest, env) -> bool:
    """地图工具只在明确选择时输出指定产物，其余编辑器和用户数据随副本回收。"""
    if args.bake_landform:
        rel = "data/generated/landform_id.bin"
        output = GAME / rel
        staged = dest / rel
        staged.unlink(missing_ok=True)
        task = Check("landform", ("--script", "res://tools/bake_landform_id.gd"), r"\[烘焙\] 地貌编号", 1800)
        ready = run(exe, dest, env, task) and staged.is_file() and staged.stat().st_size == 8192 * 4096
    else:
        output = Path(args.map_shot).resolve()
        staged = dest.parent / "map.png"
        task = Check("map-shot", ("--", *START, "--map", "--mapcenter=" + args.map_center,
                                 "--mapzoom=" + str(args.map_zoom), "--shots=" + str(staged) + "@40"),
                     r"\[启动\] 世界就绪")
        ready = run(exe, dest, env, task, window=True) and staged.is_file() and staged.stat().st_size > 0
    if not ready:
        print("[地图] 未生成完整输出，保留原文件")
        return False
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=output.parent, suffix=".tmp", delete=False) as tmp:
        pending = Path(tmp.name)
    try:
        shutil.copyfile(staged, pending)
        os.replace(pending, output)
    finally:
        pending.unlink(missing_ok=True)
    print("[地图] 已生成", output)
    return True


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    for name in GROUPS:
        group.add_argument("--" + name, action="store_true")
    group.add_argument("--gate", "--tests", action="store_true", help="隔离运行六项验证")
    group.add_argument("--bake-landform", action="store_true", help="重烘地貌编号图")
    group.add_argument("--map-shot", metavar="PNG", help="在隔离工程中开窗拍地图")
    parser.add_argument("--map-center", default="118.3,36.9")
    parser.add_argument("--map-zoom", type=float, default=120.0)
    parser.add_argument("--boot", action="store_true")
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--only", help="在选定测试组内筛选名称，以逗号分隔")
    args = parser.parse_args(argv)
    suite = args.gate or any(getattr(args, name) for name in GROUPS)
    if (suite or args.bake_landform or args.map_shot) and (args.boot or args.smoke):
        parser.error("测试组与地图工具需单独运行")
    if args.only is not None:
        args.only = {name.strip() for name in args.only.split(",") if name.strip()}
        if not suite or not args.only:
            parser.error("--only 需要选定测试组及非空名称")
    if not (suite or args.smoke or args.map_shot or args.bake_landform):
        args.boot = True
    return args


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        tasks = checks(args, GAME)
        exe = godot_exe()
        with isolated(GAME, bake_landform=args.bake_landform) as (dest, env):
            if not run(exe, dest, env, Check("import", ("--import",), r"Godot Engine", 600)):
                return 1
            if args.bake_landform or args.map_shot:
                return int(not map_action(args, exe, dest, env))
            failures = [c.name for c in tasks if not run(exe, dest, env, c)]
            print(f"[验证] {len(tasks)-len(failures)}/{len(tasks)} 通过", " ".join(failures))
            return int(not tasks or bool(failures))
    except (ValueError, OSError) as exc:
        print("[验证] FAIL", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
