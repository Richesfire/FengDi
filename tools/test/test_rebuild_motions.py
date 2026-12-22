"""用临时目录模拟换机、重建、失败回滚和恢复，绝不打开用户的美术正本。"""
import io
import sys
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import rebuild_motions as motion


class MotionBuild(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / "新电脑 工作目录"
        self.output = self.home / "预览 01"
        self.model = self.home / "model"
        self.game = self.home / "FengDi" / "game"
        app = patch.object(motion, "GAME", self.game)
        app.start()
        self.addCleanup(app.stop)

    @staticmethod
    def put(path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def stage(self, full=False):
        old, new = {}, {}
        for i, rel in enumerate(motion.COMMON + (motion.COSTUME if full else ())):
            path = self.game / rel
            if i != 1:  # 兼容更新到带有新资源的版本。
                self.put(path, f"原文件 {i}".encode())
            item = self.output / "game" / rel
            self.put(item, f"新文件 {i}".encode() if i < 4 else path.read_bytes())
            old[rel], new[rel] = motion.sha(path), motion.sha(item)
        return {"format": motion.IDENTITY, "full": full, "prior": old, "files": new}

    def assert_matches(self, expected):
        self.assertEqual({rel: motion.sha(self.game / rel) for rel in expected}, expected)
        self.assertFalse(list(self.game.rglob(".fd-*.tmp")))

    def test_lookup_all_ias_and_optional_equipment(self):
        for code in motion.IAS:
            self.put(self.model / "动作/IAS" / (code + "_正式动作.blend"), b"official")
        self.put(self.model / "动作/控制台/02_空白起稿.blend", b"draft")
        self.put(self.model / "人物/09_低模.blend", b"body")
        self.assertEqual(set(motion.sources(self.model, False)), {*motion.IAS, "人物"})
        with self.assertRaises(ValueError):
            motion.sources(self.model, True)
        for folder in ("坐骑", "装备/甲衣"):
            self.put(self.model / folder / "12_分件.blend", b"clothes")
        self.assertEqual(set(motion.sources(self.model, True)), {*motion.IAS, "人物", "马甲", "甲衣"})
        self.put(self.model / "动作/IAS/16_副本.blend", b"copy")
        with self.assertRaisesRegex(ValueError, "16_"):
            motion.sources(self.model, False)

    def test_install_restore_and_skip_unchanged(self):
        manifest = self.stage(True)
        with redirect_stdout(io.StringIO()):
            motion.install(self.output, manifest)
            self.assert_matches(manifest["files"])
            self.assertFalse((self.output / "更新前" / motion.COMMON[4]).exists())
            self.assertEqual(motion.sha(self.output / "更新前" / motion.COMMON[0]), manifest["prior"][motion.COMMON[0]])
            motion.install(self.output, manifest, True)
        self.assert_matches(manifest["prior"])
        self.assertEqual(motion.sha(self.output / "恢复前" / motion.COMMON[1]), manifest["files"][motion.COMMON[1]])

    def test_corrupt_or_missing_preview_does_not_touch_game(self):
        manifest = self.stage()
        dest = self.output / "game" / motion.COMMON[2]
        for value in (b"broken", None):
            if value is None:
                dest.unlink()
            else:
                dest.write_bytes(value)
            with self.assertRaisesRegex(ValueError, "产物校验"):
                motion.install(self.output, manifest)
            self.assert_matches(manifest["prior"])
            self.assertFalse((self.output / "更新前").exists())

    def test_do_not_overwrite_later_edit(self):
        manifest = self.stage()
        with redirect_stdout(io.StringIO()):
            motion.install(self.output, manifest)
        rel = motion.COMMON[3]
        latest = self.game / rel
        self.put(latest, b"user edited")
        with self.assertRaisesRegex(ValueError, "已变化"):
            motion.install(self.output, manifest, True)
        self.assert_matches({**manifest["files"], rel: motion.sha(latest)})
        self.assertFalse((self.output / "恢复前").exists())

    def test_unexpected_paths_and_bad_digests(self):
        manifest = self.stage()
        for issue in ({"full": 1}, {"prior": {}}, {"format": "v0"},
                      {"files": {**manifest["files"], "../model/16.blend": "f" * 64}},
                      {"prior": {**manifest["prior"], motion.COMMON[0]: "?" * 64}}):
            with self.assertRaises(ValueError):
                motion.install(self.output, {**manifest, **issue}, True)
            self.assert_matches(manifest["prior"])

    def test_locked_destination_rolls_back_previous_and_new_files(self):
        manifest = self.stage()
        real_replace = Path.replace

        def locked(source, target):
            if target == self.game / motion.COMMON[3]:
                raise PermissionError("文件被占用")
            return real_replace(source, target)

        with patch.object(Path, "replace", locked), self.assertRaises(PermissionError):
            motion.install(self.output, manifest)
        self.assert_matches(manifest["prior"])
        for rel in motion.COMMON[:4]:
            self.assertEqual(motion.sha(self.output / "更新前" / rel), manifest["prior"][rel])

    def test_output_must_not_write_into_source(self):
        with self.assertRaisesRegex(ValueError, "输出目录"):
            motion.build(self.model, self.model / "动作/新预览", False)
        self.assertFalse(self.model.exists())

    def test_pose_report_rejects_missing_clip_finger_or_frame(self):
        self.output.mkdir(parents=True)
        body = [f"骨{i}" for i in range(20)]
        data = {k: {f"{k}_{i}": [1, 2] for i in range(v)} for k, v in motion.CLIPS.items()}
        other = {k: [1, 2] for k in motion.EXPECTED_COMBAT}
        names = [k for group in [*data.values(), other] for k in group] + ["switch_shield"]
        docs = {
            "refined": {"libraries": data, "bones": body, "sockets": {}, "fps": 24},
            "combat": {"bones": body, "fps": 24, "clips": other},
            "hands": {"rate": 24, "bones": [f"指{i}" for i in range(30)], "clips": {k: {"n": 2} for k in names}},
            "shield": {"frames": [1, 2]},
        }
        for name, doc in docs.items():
            motion.write_json(self.output / (name + ".json"), doc)
        self.assertEqual(motion.read_poses(self.output)["动作数"], 245)
        for name, changes in (("combat", {"fps": 30}), ("combat", {"clips": {}}),
                              ("hands", {"bones": ["指"] * 30}), ("shield", {"frames": [1]})):
            path = self.output / (name + ".json")
            motion.write_json(path, {**docs[name], **changes})
            with self.assertRaises(ValueError):
                motion.read_poses(self.output)
            motion.write_json(path, docs[name])


if __name__ == "__main__":
    main()
