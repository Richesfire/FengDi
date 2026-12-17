"""在"验证副本"里做导入/测试，绝不碰正在编辑的工程目录。

用法：
    python tools/verify.py                      # 同步副本 + 导入 + 启动检查
    python tools/verify.py --smoke              # 副本里跑动作冒烟
    python tools/verify.py --world              # 世界时钟、军队、主场景战败苏醒
    python tools/verify.py --gameplay           # 初装、行囊、动作、城务、随军与实体马车
    python tools/verify.py --stream             # 地形、河网、定位和旅行
    python tools/verify.py --gate               # 副本里跑六项功能测试（推送闸门用）
    python tools/verify.py --gate --only citytest,seamtest   # 只跑相关几项（本地自测用）

原理：
    - 代码镜像到 %TEMP%\\fengdi_verify（排除 .git / dist / .godot / game/data / artifacts）
    - game/data 用目录联接指向真实数据（不复制 1.15 GB）
    - **导入缓存复用**：上次的 `.godot` 在重建副本前先挪到 %TEMP%\\fengdi_verify_godot，
      拷完再放回去，省掉每次冷导入
    - 所有 godot --import / 场景运行都在副本里执行
    - 工程目录里不会出现第二个 Godot 实例，`.godot` 缓存不会被抢

2026-12-07 T8：加了 SKIP_DIRS(.git/dist)、导入缓存复用、--only 子集、
每次 Godot 调用带 --quit-after 且单项超时 120 s 判 FAIL（以前挂死会等到 900 s）。
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COPY = os.path.join(tempfile.gettempdir(), "fengdi_verify")
CACHE = os.path.join(tempfile.gettempdir(), "fengdi_verify_godot")   # 复用的 .godot
GODOT_CANDIDATES = [
    r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Godot\godot.exe",
    r"C:\Program Files (x86)\Godot\godot.exe",
]
# .git（数百 MB）和 dist（发布包）在验证里完全用不上，拷进来纯浪费时间
SKIP_DIRS = {".godot", "artifacts", "__pycache__", ".git", "dist"}
# 单项测试上限：以前 900 s，挂死一条就卡 15 分钟；现在 120 s 直接判 FAIL
TEST_TIMEOUT = 120

# 六项功能测试：名称 / 参数 / 成功标志 / 失败标志
GATE_TESTS = [
    ("citytest", "--citytest", "起伏"),
    ("seamtest", "--seamtest", "接缝"),
    ("probe", "--probe", "峰顶"),
    ("selftest", "--selftest", "全部通过"),
    ("maptest", "--maptest", "相关"),
    ("bugtest", "--bugtest", "全部通过"),
]


def godot_exe():
    env = os.environ.get("GODOT_EXE")
    if env and os.path.exists(env):
        return env
    for c in GODOT_CANDIDATES:
        if os.path.exists(c):
            return c
    sys.exit("找不到 Godot，可设环境变量 GODOT_EXE")


def _stash_cache() -> None:
    """把副本里的 .godot 挪到 CACHE，等副本重建完再放回去。"""
    cache = os.path.join(COPY, "game", ".godot")
    if not os.path.isdir(cache):
        return
    if os.path.isdir(CACHE):
        shutil.rmtree(CACHE, ignore_errors=True)
    try:
        os.replace(cache, CACHE)
    except OSError:
        pass   # 挪不动就算了，冷导入一次


def _restore_cache() -> None:
    cache = os.path.join(COPY, "game", ".godot")
    if not os.path.isdir(CACHE) or os.path.isdir(cache):
        return
    os.makedirs(os.path.join(COPY, "game"), exist_ok=True)
    try:
        os.replace(CACHE, cache)
        print("导入缓存: 复用（%s）" % cache)
    except OSError:
        print("导入缓存: 放不回去，这次冷导入")


def mirror():
    _stash_cache()
    if os.path.isdir(COPY):
        link = os.path.join(COPY, "game", "data")
        if os.path.isdir(link):
            subprocess.run(["cmd", "/c", "rmdir", link], capture_output=True)
        shutil.rmtree(COPY, ignore_errors=True)
        # .git 里的 pack 是只读的，rmtree 有时删不干净；兜底用 rd /s /q
        if os.path.isdir(COPY):
            subprocess.run(["cmd", "/c", "rd", "/s", "/q", COPY], capture_output=True)
            if os.path.isdir(COPY):
                sys.exit("副本清理失败：%s（可能有 Godot/编辑器占着文件）" % COPY)
    os.makedirs(COPY, exist_ok=True)
    for base, dirs, files in os.walk(ROOT):
        rel = os.path.relpath(base, ROOT)
        if rel == ".":
            rel = ""
        parts = set(rel.split(os.sep)) if rel else set()
        if parts & SKIP_DIRS:
            dirs[:] = []
            continue
        if rel.replace("\\", "/").endswith("game/data"):
            dirs[:] = []
            continue
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not (rel == "game" and d == "data")]
        for d in dirs:
            os.makedirs(os.path.join(COPY, rel, d), exist_ok=True)
        for f in files:
            src = os.path.join(base, f)
            dst = os.path.join(COPY, rel, f)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            try:
                shutil.copy2(src, dst)
            except OSError:
                pass
    real_data = os.path.join(ROOT, "game", "data")
    link = os.path.join(COPY, "game", "data")
    if os.path.isdir(real_data):
        # 目录联接可能因为上一个 Godot 进程还占着句柄而失败：重试一次，仍失败就明确报错
        for attempt in range(2):
            if os.path.isdir(link):
                break
            subprocess.run(["cmd", "/c", "mklink", "/J", link, real_data], capture_output=True)
            if not os.path.isdir(link):
                time.sleep(0.5)
        if not os.path.isdir(link):
            sys.exit("副本的 game/data 联接创建失败（可能有 Godot 进程还占着文件），关掉后再试")
    _restore_cache()
    n = 0
    size = 0
    game_dir = os.path.join(COPY, "game")
    for base, dirs, files in os.walk(COPY):
        if os.path.abspath(base) == os.path.abspath(game_dir):
            dirs[:] = [d for d in dirs if d != "data"]   # 联接指向 1.15 GB 真数据，不算镜像体积
        for f in files:
            n += 1
            try:
                size += os.path.getsize(os.path.join(base, f))
            except OSError:
                pass
    print("副本就绪: %s（%d 文件 / %.1f MB，不含 game/data 联接）" % (COPY, n, size / (1024.0 * 1024.0)))


def run(args, timeout=TEST_TIMEOUT, tag=""):
    """跑一次 Godot。超时不抛异常，返回带 [TIMEOUT] 的输出，由调用方判 FAIL。"""
    exe = godot_exe()
    cmd = [exe, "--headless", "--path", os.path.join(COPY, "game")] + args
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8",
                           errors="replace", timeout=timeout)
        output = (p.stdout or "") + (p.stderr or "")
        return output if not p.returncode else output + "\n[EXIT] %d" % p.returncode
    except subprocess.TimeoutExpired as e:
        got = ""
        for stream in (e.stdout, e.stderr):
            if not stream:
                continue
            got += stream if isinstance(stream, str) else stream.decode("utf-8", "replace")
        label = tag or " ".join(args)
        return got + "\n[TIMEOUT] %s 超过 %d 秒\n" % (label, timeout)


def run_gate(only=None) -> int:
    """功能测试，全部通过返回 0。only 给定时只跑其中的名字。"""
    t_all = time.time()
    tests = GATE_TESTS
    if only:
        names = {t[0] for t in GATE_TESTS}
        unknown = [n for n in only if n not in names]
        if unknown:
            sys.exit("--only 里有未知测试: %s（可选：%s）"
                     % (", ".join(unknown), ", ".join(t[0] for t in GATE_TESTS)))
        tests = [t for t in GATE_TESTS if t[0] in only]
        print("[闸门] 只跑: %s" % ", ".join(t[0] for t in tests))

    mirror()
    print("---- import ----")
    t0 = time.time()
    out = run(["--import"], timeout=600, tag="import")
    errs = [l for l in out.splitlines() if "ERROR" in l]
    print("导入错误: %d（%.1f s）" % (len(errs), time.time() - t0))
    for l in errs[:5]:
        print("  ", l.strip())
    if errs:
        print("[闸门] 导入有错，先修导入再推")
        return 1

    fails = []
    for name, arg, expect in tests:
        t0 = time.time()
        out = run(["--quit-after", "4000", "--", "--start", "--fresh", arg],
                  timeout=TEST_TIMEOUT, tag=name)
        secs = time.time() - t0
        ok = ((expect in out) and ("有失败项" not in out) and ("FAIL" not in out)
              and not any(term in out for term in ("[TIMEOUT]", "[EXIT]", "SCRIPT ERROR", "ERROR:")))
        print(("  {:<10} PASS {:6.1f}s" if ok else "  {:<10} FAIL {:6.1f}s").format(name, secs))
        if not ok:
            fails.append(name)
            tail = [l.strip() for l in out.splitlines()
                    if any(x in l for x in ("回归", "[自测]", "FAIL", "TIMEOUT", "ERROR", "[EXIT]"))][-8:]
            for l in tail:
                print("      ", l)
    total = time.time() - t_all
    if fails:
        print("[闸门] %d 项失败，拒绝推送：%s（总耗时 %.1f s）"
              % (len(fails), ", ".join(fails), total))
        return 1
    print("[闸门] %s全过（总耗时 %.1f s）"
          % ("六项" if len(tests) == 6 else "%d 项" % len(tests), total))
    return 0


def run_scenarios(world=False, gameplay=False) -> int:
    """单独在副本中验证世界规则或流式地形。长骑另用带渲染的窗口。"""
    group = "城务与动作" if gameplay else ("世界规则" if world else "流式地形")
    mirror()
    imported = run(["--import"], timeout=600, tag="import")
    if any(term in imported for term in ("ERROR", "[TIMEOUT]", "[EXIT]")):
        print(group + "验证导入失败", imported[-1500:])
        return 1
    common = ["--", "--start", "--fresh", "--stream=1"]
    checks = [
        ("starting_gear_test", ["--", "--fresh"], "[初装] PASS"),
        ("campaign_test", ["--", "--fresh"], "[城务] PASS"),
        ("wagon_train_test", ["--", "--fresh"], "[马车] PASS"),
        ("outfit_test", ["--", "--fresh"], "[衣装] PASS"),
        ("armor_motion_test", ["--", "--fresh"], "[甲片] PASS"),
        ("loadout_test", ["--", "--fresh"], "[剑盾] PASS"),
        ("campaign_scene_test", common + ["--choose-origin", "--at=108.71,34.33"], "[城镇实测] PASS"),
        ("navigation_scene_test", common + ["--choose-origin", "--at=108.71,34.33"], "[导航] PASS"),
        ("field_column_test", common + ["--choose-origin", "--at=108.71,34.33", "--hour=11"], "[随军] PASS"),
    ] if gameplay else [
        ("world_time_test", ["--", "--fresh"], "[世界时钟] PASS"),
        ("world_armies_test", ["--", "--fresh"], "[军队数据] PASS"),
        ("recruitment_test", ["--", "--fresh"], "[招募数据] PASS"),
        ("recruit_routes_test", ["--", "--fresh"], "[募兵路线] PASS"),
        ("recruit_scene_test", ["--", "--start", "--fresh", "--choose-origin", "--at=108.71,34.33"], "[招募实测] PASS"),
        ("world_life_test", ["--", "--start", "--fresh", "--at=108.71,34.33"], "[世界实测] PASS"),
        ("world_resume_test", ["--", "--start", "--fresh"], "[读档苏醒] PASS"),
        ("army_scene_test", ["--", "--start", "--fresh"], "[军队实测] PASS"),
    ] if world else [
        ("terrain_grid_test", [], "[地块回归] PASS"),
        ("river_window_test", [], "[河网索引] PASS"),
        ("stream_field_test", common + ["--at=108.81,34.33"], "[野外分级] PASS"),
        ("stream_position_test", common, "[坐标] PASS"),
        ("terrain_observer_test", common + ["--at=108.71,34.33", "--remote"], "[观察] PASS"),
    ]
    failed = []
    for script, flags, expected in checks:
        args = ["--script", "res://tests/" + script + ".gd", *flags]
        started = time.monotonic()
        out = run(args, timeout=180, tag=script)
        ok = expected in out and not any(term in out for term in (
            "SCRIPT ERROR", "ERROR:", "FAIL", "[TIMEOUT]", "[EXIT]"))
        print(script, "PASS" if ok else "FAIL", "%.1fs" % (time.monotonic() - started))
        for line in out.splitlines():
            if line.startswith(("[马车]", "[随军]", "[初装]", "[城务]", "[导航]", "[衣装]", "[剑盾]", "[城镇实测]", "[招募数据]", "[募兵路线]", "[招募实测]", "[军队数据]", "[军队实测]", "[读档苏醒]", "[世界时钟]", "[世界实测]", "[BENCH]", "[河网]", "[坐标]", "[地块接缝]", "[碰撞探针]")):
                print(" ", line)
        if not ok:
            failed.append(script)
            for line in out.splitlines():
                if "ERROR" in line or "FAIL" in line or "[TIMEOUT]" in line:
                    print(line)
            print(out[-1000:])
    print("[" + group + "]", "失败 " + ", ".join(failed) if failed else f"{len(checks)} 项通过")
    return int(bool(failed))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gameplay", action="store_true", help="出身、换装、剑盾、城务与随军马车回归")
    ap.add_argument("--world", action="store_true", help="区域时间、军队、招募、人物、旅行和主角苏醒回归")
    ap.add_argument("--stream", action="store_true", help="流式地形、河网、地图和存档回归")
    ap.add_argument("--boot", action="store_true")
    ap.add_argument("--smoke", action="store_true")
    ap.add_argument("--tests", action="store_true")
    ap.add_argument("--gate", action="store_true", help="六项功能测试（推送闸门）")
    ap.add_argument("--only", default="",
                    help="配合 --gate：只跑这些（逗号分隔，如 citytest,seamtest）")
    a = ap.parse_args()

    only = [s.strip() for s in a.only.split(",") if s.strip()]

    if a.stream or a.world or a.gameplay:
        if a.gate or a.boot or a.tests or a.smoke or only or sum((a.stream, a.world, a.gameplay)) > 1:
            ap.error("--stream、--world、--gameplay 各自单独运行")
        sys.exit(run_scenarios(world=a.world, gameplay=a.gameplay))
    if a.gate:
        sys.exit(run_gate(only))
    if only:
        sys.exit("--only 只能和 --gate 一起用")

    mirror()
    print("---- import ----")
    out = run(["--import"], timeout=600, tag="import")
    errs = [l for l in out.splitlines() if "ERROR" in l]
    print("导入错误:", len(errs))
    for l in errs[:5]:
        print("  ", l.strip())
    if errs or "[EXIT]" in out or "[TIMEOUT]" in out:
        sys.exit(1)
    if a.boot or not (a.smoke or a.tests):
        print("---- boot ----")
        out = run(["--quit-after", "1500", "--", "--start", "--fresh"], timeout=TEST_TIMEOUT, tag="boot")
        bad = [l for l in out.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l or "TIMEOUT" in l]
        print("启动错误:", len(bad))
        for l in bad[:5]:
            print("  ", l.strip())
        if bad or "[EXIT]" in out or "ERROR:" in out:
            sys.exit(1)
    if a.smoke:
        print("---- smoke ----")
        out = run(["--quit-after", "9000", "res://scenes/tests/action_smoke.tscn", "--", "--smoke"],
                  timeout=TEST_TIMEOUT, tag="smoke")
        lines = [l.strip() for l in out.splitlines() if "冒烟" in l]
        if not lines:
            print("  （没抓到冒烟输出，最后 15 行）")
            for l in out.splitlines()[-15:]:
                print("   ", l.strip())
        for l in lines:
            print(" ", l)
        if sum("PASS" in line for line in lines) < 8 or any(
                term in out for term in ("SCRIPT ERROR", "ERROR:", "[TIMEOUT]", "[EXIT]", "FAIL")):
            print(out[-1600:])
            sys.exit(1)


if __name__ == "__main__":
    main()
