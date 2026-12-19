# -*- coding: utf-8 -*-
"""生成 game/data/generated/equipment.json。

数据来源
  护甲 = FENGDI_ARMOR_XLSX 指定的护甲表，默认读取 config/护甲属性表_秦.xlsx（30 件，5 槽 × T1–T6）
  武器 = tools/config/gen_equipment.py 的 WEAPONS（六类 × T1–T3）及 IAS 双手剑、双手长杆与双手长枪试用款

字段映射（xlsx 表头 → JSON 键）：
  id / 名称 / 槽位 / 护头→head / 护身→body / 护腿→leg / 负重→weight / 价格→price /
  需求力量→strength / 阶位→tier

槽位：护甲 6 个（头/身/肩/手/腿/内衬），武器 4 个通用格（武1–武4，可任意搭配；
弓必须另占一格放箭 —— 04 §2 的用户决定）。

用法：
    python tools/config/gen_equipment.py            # 写 equipment.json
    python tools/config/gen_equipment.py --check    # 只校验（30×10 逐格 + 武器 21 件）
"""
import argparse
import json
import os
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

# 04 §2：类型 / 槽 / 负重 / 价格(T1–T3) / 三档名字
WEAPONS = [
    # key,   名称三档,                       负重,  价格三档
    # 原有 IAS 双手剑单独上架，首版按两把基础短剑定价。不会免费塞给任一出身。
    ("greatsword", ["双手长剑"],                     2.5, [160]),
    ("sword",   ["青铜短剑", "铁剑", "环首刀"],       1.5, [80, 240, 720]),
    ("shield",  ["木盾", "皮盾", "铁盾"],             2.0, [60, 180, 540]),
    ("spear",   ["木矛", "铁矛", "长铍"],             2.5, [90, 270, 810]),
    # 长杆动作试用款。独立装备 ID，数值暂定，三件一阶长杆合计 300 钱。
    ("polearm", ["双手戟"],                           3.2, [110]),
    ("lance",   ["双手长枪"],                         2.8, [100]),
    ("bow",     ["猎弓", "角弓", "强弓"],             0.8, [70, 210, 630]),
    ("arrow",   ["箭（30 支）", "精箭（30 支）", "铁镞箭（30 支）"], 1.0, [30, 30, 30]),
    ("javelin", ["掷矛", "铁掷矛", "重掷矛"],         1.2, [40, 40, 40]),
]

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


def build_weapons():
    out = []
    for key, names, weight, prices in WEAPONS:
        for i, (name, price) in enumerate(zip(names, prices), start=1):
            out.append({
                "id": "w_%s_t%d" % (key, i),
                "name": name,
                "slot": "武",
                "kind": "weapon",
                "tier": i,
                "head": 0,
                "body": 0,
                "leg": 0,
                "weight": weight,
                "price": price,
                "strength": 0,
            })
    return out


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
    if len(weapons) != 21:
        sys.exit("武器应为 21 件（六类 × 三档 + IAS 双手剑 + 两件长杆试用装备），生成 %d 件" % len(weapons))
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
            "weapon": "tools/config/gen_equipment.py 的 WEAPONS + IAS 双手剑 + 双手长杆与双手长枪试用款",
        },
        "note": "别手改本文件：整甲改 xlsx，肩甲分摊见 split_shoulders；武器改 gen_equipment.py 的 WEAPONS 表",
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
    """30×10 逐格 + 武器 21 件，和文件里现存的一致。"""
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

    doc = build()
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
