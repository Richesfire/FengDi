"""使用临时 Git 仓库验证推送分流和待推送内容，不访问远端。"""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import push_gate


def ref(old, new, remote=b"refs/heads/main"):
    return b"refs/heads/main " + new + b" " + remote + b" " + old + b"\n"


class PushRangeTests(unittest.TestCase):
    def setUp(self):
        env = patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        for key in list(os.environ):
            if key.startswith("GIT_"):
                del os.environ[key]
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        self.git("init", "-q")
        self.zero = b"0" * len(self.git("hash-object", "--stdin", input=b""))

    def git(self, *args, **kwargs):
        return subprocess.check_output(
            ["git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
             "-c", "commit.gpgSign=false", "-c", "tag.gpgSign=false", "-c", "core.autocrlf=false",
             "-c", "core.hooksPath=disabled", *args], cwd=self.repo, **kwargs).strip()

    def commit(self, name, body):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(body)
        self.git("add", "--all")
        self.git("commit", "-qm", "test")
        return self.git("rev-parse", "HEAD")

    def test_real_ranges(self):
        start = self.commit("game/start.gd", b"original")
        docs = self.commit("docs/说明 文档.md", b"docs")
        more = self.commit("docs/设计/任务.md", b"second")
        code = self.commit("game/start.gd", b"changed")
        latest = self.commit("README.md", b"instructions")
        (self.repo / "game/start.gd").unlink()
        renamed = self.commit("docs/old.md", b"changed")
        data = self.commit("docs/sample.png", b"image")
        internal = self.commit("game/notes.md", b"game")
        for old, new, expected in [(start, more, "docs"), (code, latest, "docs"),
                                   (start, latest, "quick"), (latest, renamed, "quick"),
                                   (renamed, data, "quick"), (data, internal, "quick"),
                                   (docs, start, "full"), (self.zero, docs, "quick"),
                                   (b"1"*len(start), docs, "full")]:
            with self.subTest(old=old, new=new):
                self.assertEqual(push_gate.plan([ref(old, new)], self.repo), {new.decode(): expected})
        self.assertEqual(push_gate.plan([ref(code, self.zero)], self.repo), {})
        with self.assertRaises(ValueError):
            push_gate.plan([b"broken input"], self.repo)

    def test_release_beats_docs_and_quick_even_with_annotated_tag(self):
        start = self.commit("game/start.gd", b"original")
        new = self.commit("README.md", b"release notes")
        self.git("tag", "-a", "v1", "-m", "milestone")
        annotated = self.git("rev-parse", "v1")
        for remote, sha in [(b"refs/tags/v1", annotated), (b"refs/tags/v2", new),
                            (b"refs/heads/release", new), (b"refs/heads/release/1.0", new)]:
            lines = [ref(start, new), ref(self.zero, sha, remote), ref(self.zero, new, b"refs/heads/other")]
            self.assertEqual(push_gate.plan(lines, self.repo), {new.decode(): "full"})
        with patch.object(push_gate, "full", return_value=1) as full:
            self.assertEqual(push_gate.main(lines, self.repo), 1)
            full.assert_called_once()

    def test_pushed_snapshot_ignores_dirty_files_and_flags_broken_references(self):
        game = self.repo / "game"
        (game / "scripts/core").mkdir(parents=True)
        (game / "scenes").mkdir()
        (game / "scripts/core/main.gd.uid").write_bytes(b"uid://valid")
        (game / "scenes/main.tscn").write_bytes(b'[ext_resource path="res://scripts/core/main.gd"]')
        (game / "project.godot").write_bytes(b'run/main_scene="res://scenes/main.tscn"')
        src = "game/scripts/core/main.gd"
        good = self.commit(src, b'var m = load("res://assets/" + name)\n# preload("res://old.tscn")')
        bad = self.commit(src, b'var m = preload("res://missing.tscn")')
        (game / "missing.tscn").write_bytes(b"uncommitted")
        push_gate.quick(self.repo, push_gate.tree(self.repo, good.decode()))
        with self.assertRaisesRegex(ValueError, "missing.tscn"):
            push_gate.quick(self.repo, push_gate.tree(self.repo, bad.decode()))
        self.assertEqual(push_gate.main([ref(good, bad)], self.repo), 1)

    def test_invalid_content_blocks_quick_push(self):
        for name, bad in [("game/a.json", b"{oops"), ("tools/script.py", b"def broken("),
                          ("game/other.gd", b"<<<<<<< merge"), ("game/missing.gd.uid", b"uid://abc")]:
            with self.subTest(name=name):
                with patch.object(push_gate, "blobs", return_value=[(name, bad)]):
                    with self.assertRaisesRegex(ValueError, name):
                        push_gate.quick(self.repo, {})
