"""验证器本身的回归，不启动引擎，不读取真实存档。"""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import verify
from check_export_data import Plan


class VerificationTests(unittest.TestCase):
    def setUp(self):
        workspace = TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.base = Path(workspace.name)
        self.game = self.base / "game"
        for name in ("project.godot", "scenes/main.tscn", "scripts/core/main.gd",
                     "data/raw/dem2k.bin", ".godot/cache", "assets/photo.png.import"):
            path = self.game / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(b"sample")
        self.plan = Plan(files={"raw/dem2k.bin": self.game / "data/raw/dem2k.bin"})
        mock = patch.object(verify, "build_plan", return_value=self.plan)
        mock.start()
        self.addCleanup(mock.stop)

    def test_simultaneous_jobs_are_private(self):
        with verify.isolated(self.game, self.base) as (outer, first):
            with verify.isolated(self.game, self.base) as (inner, second):
                self.assertNotEqual(first["APPDATA"], second["APPDATA"])
                self.assertNotEqual(outer, inner)
                self.assertFalse((inner / ".godot").exists())
                self.assertFalse((inner / "assets/photo.png.import").exists())
                (inner / "data/raw/dem2k.bin").write_bytes(b"edited")
                self.assertEqual((outer / "data/raw/dem2k.bin").read_bytes(), b"sample")
            self.assertFalse(inner.exists())
            self.assertTrue(outer.exists())
        self.assertFalse(outer.exists())
        self.assertEqual((self.game / "data/raw/dem2k.bin").read_bytes(), b"sample")

    def test_preserves_authored_import_settings(self):
        manual = ("action/assets/models/horse.glb.import", "assets/ui/fengdi_boot.png.import")
        for name in manual:
            path = self.game / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(b"settings")
        (self.game / "assets/horse.glb.import").write_bytes(b"cache")
        with verify.isolated(self.game, self.base) as (copy, _):
            for name in manual:
                self.assertEqual((copy / name).read_bytes(), b"settings")
            self.assertFalse((copy / "assets/horse.glb.import").exists())

    def test_only_baked_output_may_be_absent(self):
        self.plan.errors = ["运行时数据缺失或误排除 data/generated/landform_id.bin"]
        with self.assertRaises(ValueError), verify.isolated(self.game, self.base):
            pass
        with verify.isolated(self.game, self.base, bake_landform=True):
            pass
        self.plan.errors = ["运行时数据缺失或误排除 data/raw/other.bin"]
        with self.assertRaises(ValueError), verify.isolated(self.game, self.base, bake_landform=True):
            pass
        with self.assertRaises(ValueError), verify.isolated(self.game, self.game / "temp"):
            pass

    def test_pass_marker_alone_does_not_override_errors(self):
        check = verify.Check("sample", (), "PASS")
        self.assertTrue(verify.passed(check, 0, "PASS"))
        for text in ("PASS\nSCRIPT ERROR: broken", "PASS\nSHADER ERROR: broken",
                     "  ERROR: asset missing\nPASS", "PASS\nFAIL", "有失败项\nPASS", "partial"):
            self.assertFalse(verify.passed(check, 0, text))
        self.assertFalse(verify.passed(check, 1, "PASS"))
        where = verify.Check("stream_position_test", (), "PASS")
        self.assertFalse(verify.passed(where, 0, "[坐标] 旧地理存档 PASS"))
        self.assertTrue(verify.passed(where, 0, "[坐标] PASS 旅行预期天数=2"))

    def test_smoke_needs_eight_distinct_results(self):
        check = verify.Check("smoke", (), "")
        lines = ["[冒烟] " + n + " 操作 PASS" for n in "①②③④⑤⑥⑦⑧"]
        self.assertFalse(verify.passed(check, 0, "\n".join(lines[:-1]+lines[:1])))
        self.assertTrue(verify.passed(check, 0, "\n".join(lines)))

    def test_gate_and_test_selection(self):
        cases = verify.checks(verify.parse_args(["--tests"]), self.game)
        self.assertEqual([c.name for c in cases],
                         ["citytest", "seamtest", "probe", "selftest", "maptest", "bugtest"])
        with self.assertRaises(ValueError):
            verify.checks(verify.parse_args(["--gate", "--only", "missing"]), self.game)
        for group in verify.GROUPS:
            cases = verify.checks(verify.parse_args(["--"+group]), verify.GAME)
            self.assertTrue(cases)
            for check in cases:
                self.assertIn("--fresh", check.args)
                if check.name == "bakebench":
                    self.assertEqual(group, "stream")
                    self.assertEqual(check.args, ("--", "--fresh", "--bakebench", "--nocache"))
                else:
                    self.assertTrue(check.args[1].startswith("res://tests/"))

    def test_bakebench_requires_loaded_elevation_and_all_tiles(self):
        args = verify.parse_args(["--stream", "--only", "bakebench"])
        check, = verify.checks(args, self.game)
        height = "[地形] 真源就绪：底图 268435456 字节，山体特征 80 条\n"
        full = "[bench] bake_ms=12450  texel/s=42120  tiles=2088/2088"
        self.assertTrue(verify.passed(check, 0, height + full))
        self.assertFalse(verify.passed(check, 0, full))
        self.assertFalse(verify.passed(check, 0, height.replace("268435456", "0") + full))
        self.assertFalse(verify.passed(check, 0, height + full.replace("2088/", "208/")))
        self.assertFalse(verify.passed(check, 0, height + full.replace("2088", "0")))


if __name__ == "__main__":
    unittest.main()
