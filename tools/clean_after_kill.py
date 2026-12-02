"""清理 Godot 被强杀后留下的东西。
用法：python tools/clean_after_kill.py
做的事：
  1. 杀掉残留的 godot 进程
  2. 删掉导入过程中产生的 *.tmp / *~RF*.TMP / *.import*.tmp
  3. 删掉 .godot/editor 里的锁文件
  4. 汇报 user://logs 最近几条，便于看崩溃原因
"""
import glob
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")


def kill_godot():
    if sys.platform.startswith("win"):
        subprocess.run(["taskkill", "/F", "/IM", "godot*.exe"], capture_output=True)
    else:
        subprocess.run(["pkill", "-f", "godot"], capture_output=True)


def clean_tmp():
    n = 0
    patterns = ["**/*.tmp", "**/*.TMP", "**/*~RF*", "**/.godot/editor/*.lock"]
    for pat in patterns:
        for p in glob.glob(os.path.join(GAME, pat), recursive=True):
            try:
                os.remove(p)
                n += 1
            except OSError:
                pass
    return n


def show_logs():
    appdata = os.environ.get("APPDATA")
    if not appdata:
        return
    base = os.path.join(appdata, "Godot", "app_userdata")
    if not os.path.isdir(base):
        return
    for proj in os.listdir(base):
        logs = os.path.join(base, proj, "logs")
        if os.path.isdir(logs):
            for f in sorted(os.listdir(logs))[-3:]:
                print("  log:", os.path.join(logs, f))


if __name__ == "__main__":
    kill_godot()
    print("清理临时文件:", clean_tmp(), "个")
    show_logs()
