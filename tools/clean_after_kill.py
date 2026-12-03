"""清理 Godot 被强杀后留下的东西（**绝不碰你开着的编辑器**）。

用法：python tools/clean_after_kill.py

只处理两类实例：
  - 命令行含 `--headless` 的（自动化 / 测试）
  - 命令行路径含 `fengdi_verify` 的（验证副本）

编辑器实例（`godot --editor`、项目管理器）一律跳过。
早期版本用 `taskkill /IM godot*.exe`，会把用户正在编辑的窗口一起杀掉 —— 已修正。
"""
import glob
import os
import subprocess


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")


def _ps(cmd: str) -> str:
    p = subprocess.run(
        ["powershell", "-NoProfile", "-Command", cmd],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    return p.stdout or ""


def kill_our_instances() -> int:
    """只杀 headless / 验证副本 的 godot，不碰编辑器"""
    ps = (
        "Get-CimInstance Win32_Process -Filter \"Name like 'godot%'\" | "
        "Where-Object { $_.CommandLine -match '--headless' -or $_.CommandLine -match 'fengdi_verify' } | "
        "ForEach-Object { $_.ProcessId }"
    )
    killed = 0
    for line in _ps(ps).splitlines():
        pid = line.strip()
        if pid.isdigit():
            subprocess.run(["taskkill", "/F", "/PID", pid], capture_output=True)
            killed += 1
    return killed


def clean_tmp() -> int:
    n = 0
    patterns = ["**/*.tmp", "**/*.TMP", "**/*~RF*", "**/.godot/editor/*.lock"]
    for pat in patterns:
        for f in glob.glob(os.path.join(GAME, pat), recursive=True):
            try:
                os.remove(f)
                n += 1
            except OSError:
                pass
    return n


def show_logs() -> None:
    appdata = os.environ.get("APPDATA")
    if not appdata:
        return
    base = os.path.join(appdata, "Godot", "app_userdata")
    if not os.path.isdir(base):
        return
    for proj in os.listdir(base):
        logs = os.path.join(base, proj, "logs")
        if os.path.isdir(logs):
            for f in sorted(os.listdir(logs))[-2:]:
                print("  log:", os.path.join(logs, f))


if __name__ == "__main__":
    print("清理 headless/验证副本 实例:", kill_our_instances(), "个（编辑器不动）")
    print("清理临时文件:", clean_tmp(), "个")
    show_logs()
