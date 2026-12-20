"""只读项目正本。伪造的行在内存中通过和同步按钮相同的编译入口。"""
from pathlib import Path
from unittest import TestCase, main
from unittest.mock import patch
import json
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from config import gen_equipment as equipment


def row(**changes):
    record = dict(zip(equipment.HEADERS, [
        "w_test", "试铍", "双手长杆", "单手长杆", "四向劈刺", "是", "否", "否",
        1.0, 1.0, "军用，重型、军用", "w_spear_t1", 2, 1.65, 220, 3,
    ]))
    return {**record, **changes}


class Table:
    sheetnames = ["武器表"]

    def __init__(self, *rows):
        self.rows = rows

    def __getitem__(self, name):
        assert name == "武器表"
        return self

    def iter_rows(self, values_only=True):
        yield equipment.HEADERS
        yield from (tuple(record[k] for k in equipment.HEADERS) for record in self.rows)

    def close(self):
        pass


class WeaponTableTest(TestCase):
    def test_current_data_matches_source(self):
        generated = json.loads(Path(equipment.DST).read_text(encoding="utf-8"))
        self.assertEqual(equipment.build_weapons(), [r for r in generated["items"] if r["kind"] == "weapon"])

    def test_hybrid(self):
        weapon = equipment.weapon_row(row(动作速度=1.22, 伤害倍率=1.45), 6)
        self.assertEqual(weapon["combat"], {
            "style": "polearm", "shield_style": "pole", "thrust": False,
            "ride": True, "brace": False, "couch": False,
            "rate": 1.22, "power": 1.45, "tags": ["军用", "重型"], "model": "w_spear_t1",
        })

    def test_thrust_changes_animation_set(self):
        combat = equipment.weapon_row(row(攻击方向="上下刺", 架矛="是", 骑枪冲刺="是"), 4)["combat"]
        self.assertEqual(combat["style"], "lance")
        self.assertTrue(combat["thrust"] and combat["couch"] and combat["brace"])

    def test_invalid_values_name_the_row(self):
        for errors in [
            {"主手动作":"不存在"}, {"配盾动作":"双手剑"}, {"骑乘":"允许"},
            {"主手动作":"单手长杆"}, {"骑枪冲刺":"是","骑乘":"否"},
            {"架矛":"是"}, {"动作速度":0}, {"伤害倍率":float("nan")},
            {"阶位":7}, {"负重":-1}, {"价格（钱）":12.5}, {"自定义标签":"限步战"},
            {"武器编号":"../escape"}, {"模型编号":"w_nosuchmodel"}, {"名称":" "},
            {"攻击方向":"上切"}, {"动作速度":"=1/0"},
        ]:
            with self.subTest(errors=errors), self.assertRaisesRegex(ValueError, "第27行"):
                equipment.weapon_row(row(**errors), 27)

    def test_duplicate_names_both_rows(self):
        with patch.object(equipment.openpyxl, "load_workbook", return_value=Table(row(), row())):
            with self.assertRaisesRegex(ValueError, "第3行.*第2行"):
                equipment.build_weapons()

    def test_model_reuse_does_not_lock_moves(self):
        with patch.object(equipment.openpyxl, "load_workbook", return_value=Table(
            row(), row(武器编号="w_variant", 主手动作="双手长枪", 攻击方向="上下刺")
        )):
            a, b = equipment.build_weapons()
        self.assertEqual(a["combat"]["model"], b["combat"]["model"])
        self.assertNotEqual(a["combat"]["style"], b["combat"]["style"])


if __name__ == "__main__":
    main()
