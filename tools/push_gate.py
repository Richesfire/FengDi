"""按远端引用和待推送的提交分流，不把未提交的工作树当成发布版本。"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

REPO = Path(__file__).resolve().parents[1]
OID = re.compile(rb"(?:[0-9a-f]{40}|[0-9a-f]{64})")
GIT = ["git", "--no-replace-objects"]
TEXT = (".gd", ".gd.uid", ".tscn", ".tres", ".godot", ".json", ".gdshader", ".gdshaderinc", ".py")
SCRIPT_REF = re.compile(r"""\b(?:preload|load)\(\s*["']res://([^"'\n]+)["']\s*[,)]""")
SCENE_REF = re.compile(r'^(?:\[ext_resource [^\n]*?path=|run/main_scene=)"res://([^"\n]+)"', re.M)
MARKERS = re.compile(r"^(?:<<<<<<< |=======\s*$|>>>>>>> )", re.M)


def git(repo, *args):
    return subprocess.check_output([*GIT, *args], cwd=repo, stdin=subprocess.DEVNULL,
                                   stderr=subprocess.PIPE)


def plan(lines, repo=REPO):
    """逐个提交目标判定。同一版本同时推送分支和标签时只执行一次较严的检查。"""
    result = {}
    for line in lines:
        fields = line.split()
        if len(fields) != 4:
            raise ValueError("无法读取 Git 推送范围")
        _, new, remote, old = fields
        if len(new) != len(old) or not OID.fullmatch(new) or not OID.fullmatch(old):
            raise ValueError("无效的推送版本号")
        if not new.strip(b"0"):
            continue  # 仅删除远端引用，不发布内容。
        tip = git(repo, "rev-parse", "--verify", new.decode() + "^{commit}").strip().decode()
        level = "full"
        if (remote.startswith(b"refs/heads/") and remote != b"refs/heads/release"
                and not remote.startswith(b"refs/heads/release/")):
            if not old.strip(b"0"):
                level = "quick"
            else:
                try:
                    git(repo, "merge-base", "--is-ancestor", old.decode(), tip)
                    changes = git(repo, "log", "--format=", "--name-only", "-z", "--root",
                                  "--diff-merges=separate", "--no-renames", "--no-ext-diff",
                                  "--no-textconv", old.decode() + ".." + tip, "--")
                except subprocess.CalledProcessError:
                    pass  # 远端基线未知或非快进时保持完整检查。
                else:
                    names = changes.rstrip(b"\0").split(b"\0")
                    docs = all(n.endswith(b".md") and (b"/" not in n or n.startswith(b"docs/"))
                               for n in names)
                    level = "docs" if docs else "quick"
        order = ("docs", "quick", "full")
        result[tip] = max(result.get(tip, "docs"), level, key=order.index)
    return result


def tree(repo, tip):
    files = {}
    for entry in git(repo, "ls-tree", "-rz", tip, "--", "game", "tools", "config").split(b"\0"):
        if not entry:
            continue
        meta, name = entry.split(b"\t", 1)
        mode, _, oid = meta.split()
        path = name.decode("utf-8")
        if mode not in (b"100644", b"100755") or any(
                part in ("", ".", "..") or ":" in part or "\\" in part for part in path.split("/")):
            raise ValueError("不支持的项目路径或文件类型 " + path)
        files[path] = oid
    return files


def blobs(repo, files):
    """批量读取 Git 对象，不切换分支，也不在工作树解包。"""
    with tempfile.TemporaryFile() as requests:
        for oid in files.values():
            requests.write(oid + b"\n")
        requests.seek(0)
        with subprocess.Popen([*GIT, "cat-file", "--batch"], cwd=repo, stdin=requests,
                              stdout=subprocess.PIPE) as proc:
            for name, oid in files.items():
                header = proc.stdout.readline().split()
                if len(header) != 3 or header[:2] != [oid, b"blob"]:
                    raise ValueError("读取对象失败 " + name)
                body = proc.stdout.read(int(header[2]))
                if proc.stdout.read(1) != b"\n":
                    raise ValueError("对象不完整 " + name)
                yield name, body
        if proc.returncode:
            raise ValueError("读取 Git 对象失败")


def quick(repo, files):
    needed = ("game/project.godot", "game/scenes/main.tscn", "game/scripts/core/main.gd")
    problems = ["缺少入口 " + p for p in needed if p not in files]
    scripts = {}
    text_files = {n: oid for n, oid in files.items() if n.endswith(TEXT)}
    for name, data in blobs(repo, text_files):
        try:
            text = data.decode("utf-8-sig")
            if MARKERS.search(text):
                problems.append(name + " 含合并冲突标记")
            if name.endswith(".json"):
                json.loads(text)
            if name.endswith(".py"):
                compile(data, name, "exec")
            if name.endswith(".gd") and name + ".uid" not in files:
                problems.append(name + " 缺少 .uid")
            if name.endswith(".gd.uid"):
                uid = text.strip()
                if name[:-4] not in files or not uid.startswith("uid://"):
                    problems.append(name + " 无对应脚本或标识无效")
                if uid in scripts:
                    problems.append(name + " 与 " + scripts[uid] + " 标识重复")
                scripts[uid] = name
            if name.endswith((".gd", ".tscn", ".tres", ".godot")):
                # 仅核对完整字面量，动态拼接和格式化路径交由完整检查。
                if name.endswith(".gd"):
                    refs = SCRIPT_REF.findall("\n".join(line.partition("#")[0] for line in text.splitlines()))
                else:
                    refs = SCENE_REF.findall(text)
                for ref in refs:
                    if "game/" + ref not in files:
                        problems.append(name + " 缺少资源 res://" + ref)
        except (SyntaxError, ValueError) as exc:
            problems.append(f"{name} {exc}")
    if problems:
        raise ValueError("\n".join(problems[:15]))
    print(f"[推送] 快速检查通过，核对了 {len(text_files)} 个文本文件。", flush=True)


def full(repo, files):
    """发布检查用待推送版本的游戏文件，运行本机已有验证器。"""
    with tempfile.TemporaryDirectory(prefix="FengDi-release-", dir=os.getenv("FENGDI_VERIFY_TMP")) as tmp:
        root = Path(tmp)
        game = {n: oid for n, oid in files.items() if n.startswith("game/")}
        for name, data in blobs(repo, game):
            dest = root / name
            dest.parent.mkdir(exist_ok=True, parents=True)
            with dest.open("xb") as output:
                output.write(data)
        tools = root / "tools"
        tools.mkdir()
        for name in ("verify.py", "check_export_data.py", "world_data.py"):
            shutil.copyfile(REPO / "tools" / name, tools / name)
        return subprocess.call([sys.executable, "-B", "-X", "utf8", str(tools / "verify.py"), "--gate"],
                               cwd=root, stdin=subprocess.DEVNULL)


def main(lines=None, repo=REPO):
    try:
        jobs = plan(sys.stdin.buffer if lines is None else lines, repo)
        for tip, level in jobs.items():
            if level == "docs":
                print(f"[推送] {tip[:8]} 仅 Markdown 文档，免测。", flush=True)
                continue
            files = tree(repo, tip)
            if level == "quick":
                print(f"[推送] {tip[:8]} 日常快速检查", flush=True)
                quick(repo, files)
            else:
                print(f"[推送] {tip[:8]} 完整六项检查", flush=True)
                if full(repo, files):
                    return 1
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print("[推送] 检查失败", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
