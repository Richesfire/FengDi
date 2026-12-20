# -*- coding: utf-8 -*-
"""生成 game/data/generated/equipment.json。

数据来源
  护甲 = FENGDI_ARMOR_XLSX 指定的护甲表，默认读取 config/护甲属性表_秦.xlsx（30 件，5 槽 × T1–T6）
  武器 = config/武器配置表.xlsx（每件武器一行，动作、标签和数值均可编辑）

字段映射（xlsx 表头 → JSON 键）：
  id / 名称 / 槽位 / 护头→head / 护身→body / 护腿→leg / 负重→weight / 价格→price /
  需求力量→strength / 阶位→tier

槽位：护甲 6 个（头/身/肩/手/腿/内衬），武器 4 个通用格（武1–武4，可任意搭配；
弓必须另占一格放箭 —— 04 §2 的用户决定）。

用法：
    python tools/config/gen_equipment.py            # 写 equipment.json
    python tools/config/gen_equipment.py --check    # 只校验（护甲、武器及动作）
"""
import argparse
import json
import os
import math
import re
from pathlib import Path
import sys

import openpyxl

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.environ.get("FENGDI_ARMOR_XLSX") or os.path.join(ROOT, "config", "护甲属性表_秦.xlsx")
SHEET = "护甲表"
DST = os.path.join(ROOT, "game", "data", "generated", "equipment.json")

BASE_SLOTS = ["头", "身", "手", "腿", "内衬"]
ARMOR_SLOTS = ["头", "身", "肩", "手", "腿", "内衬"]
WEAPON_SLOTS = ["武1", "武2", "武3", "武4"]
COLUMNS = [
    ("id", "id", str),
    ("名称", "name", str),
    ("槽位", "slot", str),
    ("护头", "head", int),
    ("护身", "body", int),
    ("护腿", "leg", int),
    ("负重", "weight", float),
    ("价格", "price", int),
    ("需求力量", "strength", int),
    ("阶位", "tier", int),
]

WEAPON_BOOK = Path(os.environ.get("FENGDI_WEAPON_XLSX") or Path(ROOT) / "config" / "武器配置表.xlsx")
MODELS = Path(ROOT) / "game" / "assets" / "carry"
STYLES = {"单手剑": "side", "双手剑": "back", "单手长杆": "pole", "双手长枪": "lance",
          "双手长杆": "polearm", "弓": "bow", "弩": "crossbow", "投掷": "throw", "盾": "shield", "箭袋": "arrows"}
HEADERS = ("武器编号", "名称", "主手动作", "配盾动作", "攻击方向", "骑乘", "架矛", "骑枪冲刺",
           "动作速度", "伤害倍率", "自定义标签", "模型编号", "阶位", "负重", "价格（钱）", "需求力量")


RULES = {
    "armor_durability_max": 100,
    "durability_battle_loss": "1–3 点/场（按被打中次数加权；本脚本不动，代码里做）",
    "durability_zero_armor_mult": 0.5,
    "strength_short_armor_mult": 0.6,
    "strength_short_move_mult": 0.9,
    "sell_price": "基础价 × 0.5 × (1 + 交易 × 0.03)",
    "cart_capacity": 150,
    "backpack_capacity": 25,
    "horse_bonus": 15,
}


def read_armor():
    if not os.path.exists(SRC):
        sys.exit("找不到护甲表: %s" % SRC)
    wb = openpyxl.load_workbook(SRC, data_only=True)
    if SHEET not in wb.sheetnames:
        sys.exit("护甲表里没有工作表「%s」，现有：%s" % (SHEET, wb.sheetnames))
    ws = wb[SHEET]
    rows = []
    for r in range(2, ws.max_row + 1):
        vals = [ws.cell(r, c).value for c in range(1, len(COLUMNS) + 1)]
        if vals[0] is None or str(vals[0]).strip() == "":
            continue
        item = {"kind": "armor"}
        for (src, key, conv), v in zip(COLUMNS, vals):
            if v is None:
                sys.exit("第 %d 行「%s」是空的" % (r, src))
            if conv is float:
                item[key] = round(float(v), 2)
            elif conv is int:
                item[key] = int(v)
            else:
                item[key] = str(v).strip()
        if item["slot"] not in ARMOR_SLOTS:
            sys.exit("第 %d 行槽位 %r 不认识（只认 %s）" % (r, item["slot"], ARMOR_SLOTS))
        rows.append(item)
    return rows


def weapon_row(values, line, models=MODELS):
    def error(msg):
        raise ValueError(f"武器配置表 第{line}行 {values.get('名称', '')} {msg}")

    def text(column):
        raw = values.get(column)
        value = "" if raw is None else str(raw).strip()
        if not value and column != "自定义标签":
            error(f"「{column}」不能为空")
        return value

    def number(column, lo, hi, integer=False):
        value = values.get(column)
        if type(value) not in (int, float) or not math.isfinite(value) or not lo <= value <= hi:
            error(f"「{column}」请填 {lo:g} 到 {hi:g} 之间的数值")
        if integer and int(value) != value:
            error(f"「{column}」须填整数")
        return int(value) if integer else round(float(value), 4)

    def flag(column):
        if text(column) not in ("是", "否"):
            error(f"「{column}」只能选是或否")
        return text(column) == "是"

    item, model = text("武器编号"), text("模型编号")
    for key in (item, model):
        if not re.fullmatch(r"w_[a-z0-9_]+", key):
            error(f"编号 {key} 只能用小写英文、数字、下划线，且以 w_ 开头")
    if not (models / (model + ".res")).is_file():
        error(f"找不到模型 {model}.res。可填已有的模型编号")
    action = STYLES.get(text("主手动作"))
    if not action:
        error(f"未知主手动作「{text('主手动作')}」")
    off = "" if text("配盾动作") == "不可配盾" else STYLES.get(text("配盾动作"))
    allowed = {"side": "side", "back": "side", "pole": "pole", "lance": "pole", "polearm": "pole"}
    if off is None or (off and allowed.get(action) != off):
        error("配盾须选同类单手动作或不可配盾")
    direction = text("攻击方向")
    options = {"side": ("四向劈刺",), "back": ("四向劈刺",), "pole": ("上下刺",),
               "lance": ("上下刺",), "polearm": ("四向劈刺", "上下刺")}
    if direction not in options.get(action, ("无",)):
        error(f"「{text('主手动作')}」的攻击方向请选择 {' 或 '.join(options.get(action, ('无',)))}")
    # 纯刺长杆的上招必须使用真正的上刺片，不能只过滤掉横劈。
    if action == "polearm" and direction == "上下刺":
        action = "lance"
    ride, brace, couch = flag("骑乘"), flag("架矛"), flag("骑枪冲刺")
    if brace and action != "lance":
        error("架矛需要双手长枪动作")
    if couch and (not ride or action not in ("pole", "lance")):
        error("骑枪冲刺需要允许骑乘，且使用单手长杆或双手长枪")
    tags = list(dict.fromkeys(t.strip() for t in re.split(r"[,，、;；|]", text("自定义标签")) if t.strip()))
    if any(len(t) > 24 for t in tags) or len(tags) > 12:
        error("每个标签最多 24 字，每件最多 12 个标签")
    if set(tags) & {"架矛", "骑枪冲刺", "骑乘", "可骑乘", "限步战", "可配盾", "不可配盾",
                    "配盾换单手", "上下刺", "四向劈刺"}:
        error("能力请用对应的开关或配盾动作设置，避免标签与实际能力冲突")
    if action in {"arrows", "shield"} and (number("动作速度", .5, 2) != 1 or number("伤害倍率", .1, 5) != 1):
        error("盾和箭袋的动作速度、伤害倍率请保留 100%")
    return {
        "id": item, "name": text("名称"), "slot": "武", "kind": "weapon",
        "tier": number("阶位", 1, 6, True), "head": 0, "body": 0, "leg": 0,
        "weight": number("负重", 0, 500), "price": number("价格（钱）", 0, 100000000, True),
        "strength": number("需求力量", 0, 1000, True),
        "combat": {"style": action, "shield_style": off, "thrust": direction == "上下刺",
                   "ride": ride, "brace": brace, "couch": couch, "rate": number("动作速度", .5, 2),
                   "power": number("伤害倍率", .1, 5), "tags": tags, "model": model},
    }


def build_weapons():
    wb = openpyxl.load_workbook(WEAPON_BOOK, read_only=True, data_only=False)
    try:
        if "武器表" not in wb.sheetnames:
            raise ValueError("武器配置表缺少「武器表」")
        rows = wb["武器表"].iter_rows(values_only=True)
        titles = list(next(rows, ()))
        # 复制整行时 Excel 可能会在表格右侧写入带格式的空白列。
        while titles and titles[-1] is None:
            titles.pop()
        if len(set(titles)) != len(titles) or set(titles) != set(HEADERS):
            raise ValueError(f"武器配置表表头重复或不匹配。应有 {'、'.join(HEADERS)}")
        seen, out = {}, []
        for n, data in enumerate(rows, 2):
            if all(x is None or str(x).strip() == "" for x in data):
                continue
            if any(x is not None and str(x).strip() for x in data[len(titles):]):
                raise ValueError(f"武器配置表 第{n}行 有未命名的数据列，请检查表头")
            row = weapon_row(dict(zip(titles, data)), n)
            key = row["id"]
            if key in seen:
                raise ValueError(f"武器配置表 第{n}行 编号 {key} 与第{seen[key]}行重复")
            seen[key] = n
            out.append(row)
        if not out:
            raise ValueError("武器配置表为空")
        return out
    finally:
        wb.close()


def split_shoulders(armor):
    """旧表四至六阶身甲为整套。成对拆购时保持总价、护身、负重和力量要求。"""
    shares = {4: ("札披膊", 8, 0.72, 500), 5: ("加片披膊", 12, 0.9, 1680),
              6: ("精制披膊", 18, 1.06, 5760)}
    for tier, (label, defense, mass, price) in shares.items():
        body = next(row for row in armor if row["id"] == f"qin_body_t{tier}")
        armor.append(dict(body, id=f"qin_shoulder_t{tier}", name="秦·" + label, slot="肩",
                          body=defense, leg=0, weight=mass, price=price))
        body["body"] -= defense
        body["weight"] = round(body["weight"] - mass, 2)
        body["price"] -= price
        if min(body["body"], body["weight"], body["price"]) <= 0:
            raise ValueError("身甲整套数值不足，需复核肩甲分摊")


def build():
    armor = read_armor()
    weapons = build_weapons()
    if len(armor) != 30:
        sys.exit("护甲应为 30 件，读到 %d 件" % len(armor))
    counts = {}
    for it in armor:
        counts[it["slot"]] = counts.get(it["slot"], 0) + 1
    for s in BASE_SLOTS:
        if counts.get(s) != 6:
            sys.exit("槽位 %s 应有 6 档，实际 %d" % (s, counts.get(s, 0)))

    split_shoulders(armor)
    return {
        "schema": 1,
        "generated_by": "tools/config/gen_equipment.py",
        "sources": {
            "armor": os.path.basename(SRC) if os.environ.get("FENGDI_ARMOR_XLSX") else "config/护甲属性表_秦.xlsx",
            "weapon": "config/武器配置表.xlsx",
        },
        "note": "修改护甲或武器工作簿后，运行 config/同步配置表.bat。",
        "slots": {"armor": ARMOR_SLOTS, "weapon": WEAPON_SLOTS},
        "rules": RULES,
        "count": {"armor": len(armor), "weapon": len(weapons), "total": len(armor) + len(weapons)},
        "items": armor + weapons,
    }


def render(doc):
    head = {k: doc[k] for k in ("schema", "generated_by", "sources", "note", "slots", "rules", "count")}
    text = json.dumps(head, ensure_ascii=False, indent=2)
    text = text[:-2] + ',\n  "items": [\n'
    lines = ["    " + json.dumps(t, ensure_ascii=False) for t in doc["items"]]
    return text + ",\n".join(lines) + "\n  ]\n}\n"


def check(doc):
    """护甲、武器及动作，和文件里现存的一致。"""
    if not os.path.exists(DST):
        sys.exit("缺少 %s" % DST)
    with open(DST, encoding="utf-8") as f:
        old = json.load(f)
    if old.get("items") != doc["items"]:
        bad = []
        oldmap = {i["id"]: i for i in old.get("items", [])}
        for it in doc["items"]:
            if oldmap.get(it["id"]) != it:
                bad.append(it["id"])
        sys.exit("equipment.json 与真源不一致：%d 件不同（%s…）"
                 % (len(bad), "、".join(bad[:5])))
    print("装备 %d 件（护甲 %d + 武器 %d）与真源一致"
          % (doc["count"]["total"], doc["count"]["armor"], doc["count"]["weapon"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只校验，不写文件")
    args = ap.parse_args()

    try:
        doc = build()
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
    text = render(doc)
    json.loads(text)
    print("装备 %d 件（护甲 %d / 武器 %d），原 5 槽各 6 档，另有 3 副肩甲"
          % (doc["count"]["total"], doc["count"]["armor"], doc["count"]["weapon"]))

    if args.check:
        check(doc)
        return

    os.makedirs(os.path.dirname(DST), exist_ok=True)
    with open(DST, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("写入", DST, os.path.getsize(DST), "字节")


if __name__ == "__main__":
    main()
