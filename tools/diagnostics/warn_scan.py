# -*- coding: utf-8 -*-
"""用 Godot 的 language-server 拉出全部 GDScript 诊断（警告/错误）。

为什么：`--check-only` 不打印警告，警告只进编辑器 Debugger 面板。
这个脚本起一个 headless LSP 服务，逐个 didOpen 脚本，收集 publishDiagnostics。

用法：
    python tools/diagnostics/warn_scan.py                # 全项目
    python tools/diagnostics/warn_scan.py --only action  # 只看某个目录
"""
import argparse
import io
import json
import os
import socket
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GAME = os.path.join(ROOT, "game")
PORT = 6099
GODOT_CANDIDATES = [
    r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Godot\godot.exe",
]


def godot_exe():
    exe = os.environ.get("GODOT_EXE")
    if exe and os.path.exists(exe):
        return exe
    for c in GODOT_CANDIDATES:
        if os.path.exists(c):
            return c
    sys.exit("找不到 Godot")


class LSP:
    def __init__(self, sock: socket.socket):
        self.s = sock
        self.buf = b""
        self.next_id = 1

    def send(self, obj: dict) -> None:
        data = json.dumps(obj).encode("utf-8")
        self.s.sendall(b"Content-Length: %d\r\n\r\n" % len(data) + data)

    def read_msg(self, timeout: float = 2.0):
        self.s.settimeout(timeout)
        try:
            while b"\r\n\r\n" not in self.buf:
                chunk = self.s.recv(65536)
                if not chunk:
                    return None
                self.buf += chunk
            head, rest = self.buf.split(b"\r\n\r\n", 1)
            length = 0
            for line in head.split(b"\r\n"):
                if line.lower().startswith(b"content-length:"):
                    length = int(line.split(b":")[1])
            while len(rest) < length:
                chunk = self.s.recv(65536)
                if not chunk:
                    return None
                rest += chunk
            body, self.buf = rest[:length], rest[length:]
            return json.loads(body.decode("utf-8"))
        except socket.timeout:
            return None

    def request(self, method: str, params: dict):
        rid = self.next_id
        self.next_id += 1
        self.send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        return rid


def collect_files(only: str) -> list:
    out = []
    for base, dirs, fs in os.walk(GAME):
        if ".godot" in base:
            continue
        rel_dir = os.path.relpath(base, GAME).replace("\\", "/")
        if only and not (rel_dir == only or rel_dir.startswith(only + "/")):
            continue
        for f in fs:
            if f.endswith(".gd"):
                out.append(os.path.join(base, f))
    return sorted(out)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--json", default="")
    a = ap.parse_args()

    files = collect_files(a.only)
    if not files:
        sys.exit("没找到 .gd 文件")

    proc = subprocess.Popen([godot_exe(), "--headless", "--editor", "--path", GAME,
                             "--lsp-port", str(PORT)],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        sock = None
        for _ in range(50):
            try:
                sock = socket.create_connection(("127.0.0.1", PORT), timeout=0.5)
                break
            except OSError:
                time.sleep(0.2)
        if sock is None:
            sys.exit("连不上 LSP（端口 %d）" % PORT)
        lsp = LSP(sock)
        lsp.request("initialize", {
            "processId": os.getpid(),
            "rootUri": "file:///" + GAME.replace("\\", "/"),
            "capabilities": {},
        })
        # 等 initialize 结果
        for _ in range(20):
            msg = lsp.read_msg(0.5)
            if msg and msg.get("id") == 1:
                break
        lsp.send({"jsonrpc": "2.0", "method": "initialized", "params": {}})

        opened = {}
        for p in files:
            uri = "file:///" + p.replace("\\", "/")
            text = open(p, encoding="utf-8", errors="replace").read()
            opened[uri] = p
            lsp.send({"jsonrpc": "2.0", "method": "textDocument/didOpen",
                      "params": {"textDocument": {"uri": uri, "languageId": "gdscript",
                                                  "version": 1, "text": text}}})

        diags = {}
        deadline = time.time() + 30.0
        while time.time() < deadline and len(diags) < len(opened):
            msg = lsp.read_msg(1.0)
            if not msg:
                continue
            if msg.get("method") == "textDocument/publishDiagnostics":
                params = msg.get("params", {})
                uri = params.get("uri", "")
                items = params.get("diagnostics", [])
                diags[opened.get(uri, uri)] = items
            elif msg.get("id") is not None:
                lsp.send({"jsonrpc": "2.0", "id": msg["id"], "result": None})

        total = 0
        by_file = []
        for path, items in diags.items():
            if not items:
                continue
            rel = os.path.relpath(path, ROOT).replace("\\", "/")
            by_file.append((len(items), rel))
            total += len(items)
        by_file.sort(reverse=True)
        print("扫描 %d 个脚本，诊断 %d 条" % (len(files), total))
        for n, rel in by_file[:25]:
            print("%4d  %s" % (n, rel))
        print()
        if a.json:
            out = []
            for path, items in diags.items():
                for d in items:
                    out.append({"file": os.path.relpath(path, ROOT).replace("\\", "/"),
                                "line": d.get("range", {}).get("start", {}).get("line", 0) + 1,
                                "sev": d.get("severity", 2),
                                "code": (d.get("code") or ""),
                                "msg": d.get("message", "")})
            io.open(a.json, "w", encoding="utf-8").write(json.dumps(out, ensure_ascii=False, indent=1))
            print("已写出", a.json)
            return
        print("=== 前 40 条明细 ===")
        shown = 0
        for path, items in diags.items():
            for d in items:
                if shown >= 40:
                    break
                rel = os.path.relpath(path, ROOT).replace("\\", "/")
                line = d.get("range", {}).get("start", {}).get("line", 0) + 1
                sev = {1: "ERR", 2: "WARN", 3: "INFO", 4: "HINT"}.get(d.get("severity", 2), "?")
                print("%-4s %s:%d  %s" % (sev, rel, line, d.get("message", "")))
                shown += 1
    finally:
        proc.kill()


if __name__ == "__main__":
    main()
