"""对真实工程做只读引用检查，用微型源包验证离线读取。"""
from pathlib import Path
import os
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "game"
sys.path.insert(0, str(ROOT / "tools"))
from water.source import open_member


class ProjectLayoutTest(unittest.TestCase):
    def test_script_and_scene_references(self):
        ref = re.compile(r"""res://((?:scripts|action|tools|tests|scenes)/[\w./-]+\.(?:gd|tscn))\b""")
        files = [p for folder in ("scripts", "scenes", "action", "tests", "tools", "data/biomes")
                 for p in (GAME / folder).rglob("*") if p.suffix in (".tscn", ".gd", ".tres")]
        missing = []
        for p in files + [GAME / "project.godot"]:
            for name in ref.findall(p.read_text(encoding="utf-8-sig")):
                if not (GAME / name).is_file():
                    missing.append((p.relative_to(GAME).as_posix(), name))
        self.assertEqual(missing, [])

    def test_script_ids(self):
        ids = {}
        for folder in ("scripts", "action", "tests", "tools"):
            for p in (GAME / folder).rglob("*.gd"):
                uid = p.with_suffix(".gd.uid").read_text(encoding="utf-8-sig").strip()
                self.assertTrue(uid.startswith("uid://"), p)
                self.assertNotIn(uid, ids, (p, ids.get(uid)))
                ids[uid] = p
            for p in (GAME / folder).rglob("*.gd.uid"):
                self.assertTrue(p.with_suffix("").is_file(), p)

    def test_source_archive(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.zip"
            with patch.dict(os.environ, {"FENGDI_HYDRORIVERS_ZIP": str(path)}):
                with self.assertRaises(FileNotFoundError), open_member("dbf"):
                    pass
                with ZipFile(path, "w") as z:
                    z.writestr("folder/HydroRIVERS_v10.dbf", b"headerpayload")
                with open_member("dbf") as data:
                    data.seek(6)
                    self.assertEqual(data.read(), b"payload")
                with self.assertRaises(ValueError), open_member("shp"):
                    pass
                with ZipFile(path, "a") as z:
                    z.writestr("other/HydroRIVERS_v10.dbf", b"ambiguous")
                with self.assertRaises(ValueError), open_member("dbf"):
                    pass
                self.assertEqual(list(path.parent.iterdir()), [path])
