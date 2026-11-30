"""清理孤儿 .import：源文件已不存在，但 .import 还在（会让 Godot 导入整批中断）"""
import os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
removed = 0
for base, dirs, files in os.walk(ROOT):
    if ".git" in dirs:
        dirs.remove(".git")
    if ".godot" in dirs:
        dirs.remove(".godot")
    for f in files:
        if not f.endswith(".import"):
            continue
        imp = os.path.join(base, f)
        src = imp[: -len(".import")]
        if not os.path.exists(src):
            os.remove(imp)
            removed += 1
print("清理孤儿 .import：%d 个" % removed)
