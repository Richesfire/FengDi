"""合成微型工程，覆盖复制、二次更新和异常路径。不会读取或改动正式游戏与发布包。"""
from contextlib import redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_export_data import build_plan, check_destination, excluded
from prepare_dist import export_path, prepare


class DistributionTest(unittest.TestCase):
    def setUp(self):
        work = TemporaryDirectory()
        self.addCleanup(work.cleanup)
        base = Path(work.name)
        self.game, self.dst = base / "game", base / "独立发布"
        self.source, self.out = self.game / "data", self.dst / "data"
        self.write("export_presets.cfg", (
            '[preset.0]\nexport_filter="all_resources"\n'
            'export_path="../独立发布/锋镝.exe"\nexclude_filter="data/*.bin, data/*.json"\n'))
        self.write("scripts/terrain/landform_db.gd", 'const PROFILES := {0: "hill", 1: "hill"}')
        self.write("scripts/world/sample.gd", (
            'var a := GP.d("raw/dem2k.bin")\nvar b := GP.d("generated/water_network.bin")\n'
            'var c := GP.d("generated/relief_fixes.json")\nvar d := GP.d("raw/overlay.json")\n'
            'const CITY := "res://data/generated/city_assets.json"\n'
            'const TREE := "res://data/generated/tree_assets.json"\n'
            'const m := preload("res://assets/trees/meadow.res")\n'
            'const n := preload("res://assets/rocks/granite.res")\n'
            '# var old := GP.d("raw/old.json")\n'))
        self.write("data/biomes/00_hill.tres", 'id = "hill"\n')
        self.write("data/raw/dem2k.bin", b"1234")
        self.write("data/generated/water_network.bin", struct.pack("<4s4I7f", b"WRN1", 1, 1, 2, 1, *range(7)))
        self.write("data/generated/region.bin", b"12345678")
        self.write("data/generated/region.bin.json", '{"w":2,"h":2}')
        self.write("data/generated/relief_fixes.json", json.dumps({
            "region.bin": {"sha256": hashlib.sha256(b"12345678").hexdigest()}}))
        self.write("data/generated/city_assets.json", '{"files":["city_old"]}')
        self.write("data/generated/tree_assets.json", '{"files":["oak.glb"]}')
        for f in ("city/city_old.glb", "city/city_new.glb", "trees/oak.glb", "trees/meadow.res", "rocks/granite.res"):
            self.write("assets/" + f, b"mesh")
        for f in ("textures/cn_city_atlas.png", "textures/bark_leaf_atlas.png",
                  "textures/ground_atlas.png", "generated/map_color.bin", "raw/mountain_features.json",
                  "starting_loadouts.json", "world_borders.json", "future/unlisted.dat"):
            self.write("data/" + f, b"{}")
        self.extras = ["generated/river_carve.bin", "generated/river_levels.bin", "generated/rivers.bin",
                       "generated/terrain_contours.bin", "generated/map_contour.bin", "raw/hydro.json",
                       "raw/HydroRIVERS_v10_shp/folder/input.shp", "raw/HydroRIVERS_v10_shp.zip",
                       "generated/map_color_preview.png", "generated/map_color_preview.png.import",
                       "generated/settlements.bak.json", "raw/old.bin.bak", "textures/ground_atlas.png.import"]
        for rel in self.extras:
            self.write("data/" + rel, b"dev only")

    def write(self, name, content):
        p = self.game / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(content.encode("utf-8") if isinstance(content, str) else content)

    def run_copy(self, dry=False):
        with redirect_stdout(io.StringIO()) as output:
            code = prepare(self.game, self.dst, dry)
        return code, output.getvalue()

    def test_copy_keeps_runtime_and_unknown_files_but_not_development_material(self):
        self.assertEqual(export_path(self.game), self.dst / "锋镝.exe")
        self.assertEqual(self.run_copy(True)[0], 0)
        self.assertFalse(self.dst.exists())
        self.assertEqual(self.run_copy()[0], 0)
        self.assertFalse(any((self.out / item).exists() for item in self.extras))
        self.assertEqual((self.out / "future/unlisted.dat").read_bytes(), b"{}")
        self.assertTrue((self.out / "biomes/00_hill.tres").is_file())
        self.assertTrue((self.out / "generated/map_color.bin").is_file())
        self.assertTrue((self.out / "generated/region.bin.json").is_file())
        self.assertTrue((self.out / "raw/mountain_features.json").is_file())
        self.assertTrue((self.out / "textures/ground_atlas.png").is_file())
        self.assertFalse((self.out / "assets").exists())
        self.assertEqual(build_plan(self.game).ignored_bytes, 8 * len(self.extras))

    def test_manifest_and_same_size_repair(self):
        self.assertEqual(self.run_copy()[0], 0)
        rel = "generated/city_assets.json"
        self.assertEqual(json.loads((self.out / rel).read_bytes())["files"], ["city_new", "city_old"])
        self.assertEqual(json.loads((self.source / rel).read_bytes())["files"], ["city_old"])
        self.assertIn("写入 0 个", self.run_copy()[1])
        target = self.out / "raw/dem2k.bin"
        target.write_bytes(b"x234")
        self.assertTrue(check_destination(build_plan(self.game), self.out))
        self.assertEqual(self.run_copy()[0], 0)
        self.assertEqual(target.read_bytes(), b"1234")
        self.assertEqual(check_destination(build_plan(self.game), self.out), [])

    def test_missing_or_damaged_inputs_stop_before_copy(self):
        for name in ("data/biomes/00_hill.tres", "data/raw/dem2k.bin", "data/generated/region.bin.json",
                     "data/generated/water_network.bin", "data/generated/tree_assets.json",
                     "assets/rocks/granite.res", "assets/trees/meadow.res", "assets/city/city_old.glb"):
            with self.subTest(name=name):
                p = self.game / name
                saved = p.read_bytes()
                p.unlink()
                try:
                    self.assertEqual(self.run_copy()[0], 1)
                    self.assertFalse(self.dst.exists())
                finally:
                    p.write_bytes(saved)
        self.write("data/generated/water_network.bin", b"WRN1")
        self.write("data/generated/region.bin", b"87654321")
        errors = "\n".join(build_plan(self.game).errors)
        self.assertIn("water_network.bin", errors)
        self.assertIn("region.bin", errors)
        self.assertEqual(self.run_copy()[0], 1)
        self.assertFalse(self.dst.exists())

    def test_preexisting_extras_and_source_overlap_are_safe(self):
        self.assertTrue(excluded("RAW\\HYDRORIVERS_V10_SHP\\input.shp"))
        with self.assertRaises(ValueError), redirect_stdout(io.StringIO()):
            prepare(self.game, self.game)
        self.out.mkdir(parents=True)
        old = self.out / "keep.bak"
        old.write_bytes(b"do not erase")
        with self.assertRaises(ValueError):
            self.run_copy()
        self.assertEqual(old.read_bytes(), b"do not erase")
        self.assertFalse((self.out / "raw/dem2k.bin").exists())

    def test_corrupt_gameplay_table(self):
        self.write("scripts/game.gd", 'var a := GP.d("starting_loadouts.json")')
        self.write("data/starting_loadouts.json", '{"invalid"')
        code, log = self.run_copy()
        self.assertEqual(code, 1)
        self.assertIn("starting_loadouts.json", log)
        self.assertFalse(self.dst.exists())

    def test_export_preset_cannot_drop_required_models(self):
        self.write("export_presets.cfg", 'export_filter="all_resources"\nexclude_filter="data/*.json, assets/rocks/*"')
        errors = "\n".join(build_plan(self.game).errors)
        self.assertIn("granite.res", errors)
        self.assertIn("dem2k.bin", errors)
        self.assertEqual(self.run_copy()[0], 1)


if __name__ == "__main__":
    unittest.main()
