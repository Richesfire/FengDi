"""Offline package tests use tiny synthetic rasters, never the working game data."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import world_data


class WorldDataTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.game = Path(folder.name)
        self.package = self.game / "world_data"
        self.targets = {}
        for i, name in enumerate(world_data.FILES):
            path = self.game / "data" / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(bytes([i]) * 31)
            self.targets[path] = path.read_bytes()
        with patch.object(world_data, "BLOCK", 10):
            world_data.pack(self.game)
        for path in self.targets:
            path.unlink()

    def test_clean_checkout_and_local_edits(self):
        world_data.restore(self.game)
        for path, expected in self.targets.items():
            self.assertEqual(path.read_bytes(), expected)
        changed = next(iter(self.targets))
        changed.write_bytes(b"local terrain")
        world_data.restore(self.game)
        self.assertEqual(changed.read_bytes(), b"local terrain")
        with self.assertRaisesRegex(ValueError, "Local data differs"):
            world_data.restore(self.game, verify=True)

    def test_bad_chunk_is_not_published(self):
        (self.package / "dem.01.gz").write_bytes((self.package / "dem2k.01.gz").read_bytes())
        with self.assertRaisesRegex(ValueError, "Damaged world data"):
            world_data.restore(self.game)
        self.assertEqual(list((self.game / "data/raw").iterdir()), [])

    def test_outside_paths_are_rejected(self):
        path = self.package / "manifest.json"
        manifest = json.loads(path.read_text("utf8"))
        manifest["raw/dem.bin"]["parts"][0]["file"] = "../other.gz"
        path.write_text(json.dumps(manifest), encoding="utf8")
        with self.assertRaises(ValueError):
            world_data.restore(self.game)
        self.assertEqual(list((self.game / "data/raw").iterdir()), [])
