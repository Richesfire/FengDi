# -*- coding: utf-8 -*-
"""从《兵种表.xlsx》的「01 兵种表」生成 game/data/generated/troops.json。

兵种表是唯一真源（树区 H–M 决定谁接谁），这里只读 A–F 的详情段：
    A 势力（合并单元格，向下继承） / C 阶位 / D 兵种名 / E 上级兵种

兵种表**没有数值列**，所以 cost / morale 是按 机制\\01 的区间推的 ★初值：
    cost   = 30 + (tier-1)*10   → T1 30 … T6 80（01 §3：每人 30–80 钱）
    morale = 55 + tier*3        → T1 58 … T6 73（01 §4：0–100）
改数值只改这里的 RULES，然后重跑本脚本；不要手改 JSON。

用法：
    python tools/test/gen_troops.py            # 写 troops.json
    python tools/test/gen_troops.py --check    # 只校验，不写（闸门/CI 用）
"""
import argparse
import json
import os
import sys

import openpyxl

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "docs", "策划", "兵种表.xlsx")
DST = os.path.join(ROOT, "game", "data", "generated", "troops.json")
SHEET = "01 兵种表"

# 势力 → id 前缀（顺序即表内顺序；不在表里的势力会报错，避免静默漏兵）
FACTION_KEY = {
    "秦廷（咸阳）": "qin",
    "项梁/项羽军": "chu",
    "韩（韩成/张良）": "han",
    "赵（赵歇/张耳/陈余）": "zhao",
    "魏（魏咎/周市）": "wei",
    "燕（韩广）": "yan",
    "齐（田儋→田荣→田市）": "qi",
    "匈奴（冒顿）": "xiongnu",
    "月氏": "yuezhi",
    "羌": "qiang",
    "大宛": "dawan",
    "滇": "dian",
    "夜郎": "yelang",
    "百越": "baiyue",
    "南越（赵佗）": "nanyue",
    "日本": "wa",
    "箕氏朝鲜": "joseon",
    "希腊城邦": "greek",
    "罗马": "rome",
    "迦太基": "carthage",
    "马其顿": "macedon",
    "塞琉古": "seleucid",
    "托勒密埃及": "ptolemy",
    "帕提亚": "parthia",
    "大夏": "bactria",
    "印度": "india",
    "凯尔特": "celtic",
    "日耳曼": "germanic",
    "库施": "kush",
    "徐福": "xufu",
    "班图": "bantu",
    "昆仑西王母": "kunlun",
    "塔万廷": "tawantin",
    "恶魔": "demon",
    "巴蜀巫": "bashu",
    "霜歌": "frostsong",
    "第二圣殿": "temple",
}

RULES = {
    "cost": "30 + (tier-1)*10",
    "morale": "55 + tier*3",
}


def cost_of(tier):
    return 30 + (tier - 1) * 10


def morale_of(tier):
    return 55 + tier * 3


def read_rows():
    if not os.path.exists(SRC):
        sys.exit("找不到兵种表: %s" % SRC)
    wb = openpyxl.load_workbook(SRC, data_only=True)
    if SHEET not in wb.sheetnames:
        sys.exit("兵种表里没有工作表「%s」，现有：%s" % (SHEET, wb.sheetnames))
    ws = wb[SHEET]
    rows = []
    faction = None
    for r in range(2, ws.max_row + 1):
        a = ws.cell(r, 1).value
        if a is not None and str(a).strip():
            faction = str(a).strip()
        tier = ws.cell(r, 3).value
        name = ws.cell(r, 4).value
        if name is None or not str(name).strip():
            continue
        tier = int(tier) if tier is not None else 0
        parent = ws.cell(r, 5).value
        parent = str(parent).strip() if parent is not None else ""
        rows.append({"faction": faction, "tier": tier,
                     "name": str(name).strip(), "parent": parent})
    return rows


def build(rows):
    unknown = sorted({r["faction"] for r in rows if r["faction"] not in FACTION_KEY})
    if unknown:
        sys.exit("这些势力没有 id 前缀，先补 FACTION_KEY: %s" % "、".join(unknown))

    seq = {}
    troops = []
    for r in rows:
        key = FACTION_KEY[r["faction"]]
        if not (1 <= r["tier"] <= 6):
            sys.exit("阶位越界: %r" % r)
        k = (key, r["tier"])
        seq[k] = seq.get(k, 0) + 1
        troops.append({
            "id": "%s_t%d_%02d" % (key, r["tier"], seq[k]),
            "name": r["name"],
            "tier": r["tier"],
            "faction": r["faction"],
            "up_from": r["parent"],
            "cost": cost_of(r["tier"]),
            "morale": morale_of(r["tier"]),
        })

    ids = [t["id"] for t in troops]
    if len(ids) != len(set(ids)):
        sys.exit("id 撞车：兵种表里有重复行，先人工核对")

    doc = {
        "schema": 1,
        "generated_by": "tools/test/gen_troops.py",
        "source": "docs/策划/兵种表.xlsx / " + SHEET,
        "note": "cost / morale 是 ★初值（兵种表无数值列），规则见 rules；不要手改本文件",
        "rules": RULES,
        "count": len(troops),
        "factions": len({t["faction"] for t in troops}),
        "troops": troops,
    }
    return doc


def render(doc):
    head = {
        k: doc[k] for k in ("schema", "generated_by", "source", "note", "rules", "count", "factions")
    }
    text = json.dumps(head, ensure_ascii=False, indent=2)
    text = text[:-2] + ',\n  "troops": [\n'
    lines = ["    " + json.dumps(t, ensure_ascii=False) for t in doc["troops"]]
    text += ",\n".join(lines) + "\n  ]\n}\n"
    return text


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只校验，不写文件")
    args = ap.parse_args()

    doc = build(read_rows())
    text = render(doc)
    json.loads(text)  # 自校验：拼出来的东西必须是合法 JSON

    print("兵种 %d 个 / 势力 %d 个 / 最大 id 长度 %d"
          % (doc["count"], doc["factions"], max(len(t["id"]) for t in doc["troops"])))

    if args.check:
        if not os.path.exists(DST):
            sys.exit("缺少 %s" % DST)
        with open(DST, encoding="utf-8") as f:
            old = json.load(f)
        if old.get("count") != doc["count"] or old.get("troops") != doc["troops"]:
            sys.exit("troops.json 与兵种表不一致，重跑本脚本（不带 --check）")
        print("一致")
        return

    os.makedirs(os.path.dirname(DST), exist_ok=True)
    with open(DST, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("写入", DST, os.path.getsize(DST), "字节")


if __name__ == "__main__":
    main()
