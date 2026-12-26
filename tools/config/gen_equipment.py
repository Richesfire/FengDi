# -*- coding: utf-8 -*-
"""从物品配置表生成装备、行囊杂物、车马和军粮数据。--check 只核对，不写文件。"""
import argparse
import json
import os
import math
import re
from pathlib import Path
import sys

import openpyxl

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CONFIG = Path(ROOT) / "config"
BOOK = Path(os.environ.get("FENGDI_ITEMS_XLSX") or CONFIG / "物品配置表.xlsx")
DST = Path(ROOT) / "game/data/generated/equipment.json"
PRICES = DST.with_name("prices.json")
ARMOR_SLOTS = ["头", "身", "肩", "手", "腿", "内衬", "马甲"]
BARDING = tuple(f"ma_bard_t{tier}" for tier in range(1, 7))
WEAPON_SLOTS = ["武1", "武2", "武3", "武4"]
ARMOR_HEADER = ("装备编号", "名称", "槽位", "护头", "护身", "护腿", "负重", "价格（钱）", "需求力量", "阶位")
FOOD_HEADER = ("食物编号", "名称", "价格（钱）")
GOODS_HEADER = ("物品编号", "名称", "用途", "价格（钱）", "负重", "说明")
MODELS = Path(ROOT) / "game" / "assets" / "carry"
STYLES = {"单手剑": "side", "双手剑": "back", "单手长杆": "pole", "双手长枪": "lance",
          "双手长杆": "polearm", "弓": "bow", "弩": "crossbow", "投掷": "throw", "盾": "shield", "箭袋": "arrows"}
HEADERS = ("武器编号", "名称", "主手动作", "配盾动作", "攻击方向", "骑乘", "架矛", "骑枪冲刺",
           "动作速度", "伤害倍率", "自定义标签", "模型编号", "阶位", "负重", "价格（钱）", "需求力量", "每袋支数")
EXTRA = {"武器表": ("供货地", "初速倍率", "说明"), "装备表": ("供货地", "说明"),
         "杂物表": ("供货地", "分类")}
KIT_HEADER = ("配发编号", "名称", "兵种编号", "主手", "盾", "远程", "箭袋", *ARMOR_SLOTS)


RULES = {
    "strength_short_armor_mult": 0.6,
    "strength_short_move_mult": 0.9,
    "sell_price": "基础价 × 0.5 × (1 + 交易 × 0.03)",
    "cart_capacity": 150,
    "backpack_capacity": 25,
    "horse_bonus": 15,
}


def read_rows(book, sheet, columns):
    if sheet not in book.sheetnames:
        raise ValueError(f"物品配置表缺少「{sheet}」")
    rows = book[sheet].iter_rows(values_only=True)
    titles = list(next(rows, ()))
    while titles and titles[-1] is None:
        titles.pop()
    # 兼容没有供货地和说明列的旧版工作簿，错写表头仍要报错。
    if len(titles) != len(set(titles)) or not set(columns) <= set(titles) or set(titles) - set(columns) - set(EXTRA.get(sheet, ())):
        raise ValueError(f"{sheet}表头重复或不匹配。应有 {'、'.join(columns)}")
    seen = {}
    for line, data in enumerate(rows, 2):
        if all(x is None or str(x).strip() == "" for x in data):
            continue
        if any(x is not None and str(x).strip() for x in data[len(titles):]):
            raise ValueError(f"{sheet} 第{line}行 有未命名的数据列，请检查表头")
        values = dict(zip(titles, data))
        key = str(values.get(columns[0]) or "").strip()
        if not re.fullmatch(r"[a-z][a-z0-9_]*", key):
            raise ValueError(f"{sheet} 第{line}行 编号只能用小写英文字母开头，后接小写字母、数字和下划线")
        if key in seen:
            raise ValueError(f"{sheet} 第{line}行 编号 {key} 与第{seen[key]}行重复")
        seen[key] = line
        if not isinstance(values.get("名称"), str) or not values["名称"].strip() or values["名称"].startswith("="):
            raise ValueError(f"{sheet} 第{line}行 请填写名称")
        values[columns[0]] = key
        values["名称"] = values["名称"].strip()
        yield line, values
    if not seen:
        raise ValueError(f"{sheet}为空")


def details(row, label):
    fields = {}
    region = row.get("供货地")
    if region not in (None, "", "通用", "秦"):
        raise ValueError(f"{label}「供货地」请选通用或秦")
    if region == "秦":
        fields["origin"] = region
    note = row.get("说明")
    if note is not None:
        if not isinstance(note, str) or note.lstrip().startswith("=") or len(note.strip()) > 96:
            raise ValueError(f"{label} 说明须填写不超过 96 字的文字")
        if note.strip():
            fields["description"] = note.strip()
    return fields


def basic_row(sheet, line, row):
    label = f"{sheet} 第{line}行 {row['名称']}"

    def value(column, lo, hi, whole=True):
        n = row.get(column)
        if type(n) not in (int, float) or not math.isfinite(n) or not lo <= n <= hi or (whole and int(n) != n):
            raise ValueError(f"{label}「{column}」请填 {lo} 到 {hi} 之间的{'整数' if whole else '数值'}")
        return int(n) if whole else round(float(n), 4)

    key = row[{"装备表":"装备编号", "食物表":"食物编号", "杂物表":"物品编号"}[sheet]]
    item = {"id":key, "name":row["名称"], "price":value("价格（钱）", 0 if sheet == "装备表" else 1, 100000000)}
    if sheet == "食物表":
        if not re.fullmatch(r"food_[a-z0-9_]+", key):
            raise ValueError(f"{label} 编号须以 food_ 开头")
        return item
    item.update(details(row, label))
    if sheet == "杂物表":
        usage = row.get("用途")
        item.setdefault("description", "")
        category = row.get("分类")
        if key in ("cart", "pack"):
            if usage != {"cart":"马车", "pack":"驮具"}[key] or row.get("负重") is not None or category or "origin" in item:
                raise ValueError(f"{label} 请保留原车马用途，物品负重留空")
        elif usage == "随身杂物" and re.fullmatch(r"misc_[a-z0-9_]+", key):
            if category not in (None, "", "材料", "行囊与书籍"):
                raise ValueError(f"{label}「分类」请选材料或行囊与书籍")
            if category:
                item["category"] = "books" if category == "行囊与书籍" else "material"
            item.update(kind="misc", slot="杂", weight=value("负重", 0, 500, False), tier=1,
                        head=0, body=0, leg=0, strength=0)
        else:
            raise ValueError(f"{label} 随身杂物编号须以 misc_ 开头，用途选“随身杂物”")
        return item
    if row.get("槽位") not in ARMOR_SLOTS:
        raise ValueError(f"{label} 未知槽位，应选 {'、'.join(ARMOR_SLOTS)}")
    if row["槽位"] == "马甲":
        if key not in BARDING:
            raise ValueError(f"{label} 马甲编号没有对应的马身模型，请用 {'、'.join(BARDING)}")
        if key != f"ma_bard_t{value('阶位', 1, 6)}":
            raise ValueError(f"{label} 马甲编号须与阶位对应")
        if value("需求力量", 0, 1000) != 0:
            raise ValueError(f"{label} 马甲由坐骑负重，需求力量请填 0")
    elif key in BARDING:
        raise ValueError(f"{label} 马甲编号必须用于马甲槽位")
    return dict(kind="armor", id=key, name=item["name"], slot=row["槽位"], head=value("护头",0,1000),
                body=value("护身",0,1000), leg=value("护腿",0,1000), weight=value("负重",0,500,False),
                price=item["price"], strength=value("需求力量",0,1000), tier=value("阶位",1,6),
                **{k:item[k] for k in ("origin","description") if k in item})


def weapon_row(values, line, models=MODELS):
    def error(msg):
        raise ValueError(f"武器表 第{line}行 {values.get('名称', '')} {msg}")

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
    if action in {"arrows", "shield"} and number("动作速度", .5, 2) != 1:
        error("盾和箭袋的动作速度请保留 100%")
    if action == "shield" and number("伤害倍率", .1, 5) != 1:
        error("盾的伤害倍率请保留 100%")
    ammo = {}
    if values.get("初速倍率") is not None:
        if action not in ("bow", "crossbow", "arrows", "throw"):
            error("仅弓、弩、箭袋与投掷武器填写初速倍率")
        ammo["velocity"] = number("初速倍率", .75, 1.25)
    if action in ("arrows", "throw"):
        ammo["capacity"] = number("每袋支数", 1, 999, True)
    elif values.get("每袋支数") is not None:
        error("仅箭袋与投掷武器填写每袋支数，其他物品请留空")
    return {
        "id": item, "name": text("名称"), "slot": "武", "kind": "weapon",
        **details(values, f"武器表 第{line}行 {item}"),
        "tier": number("阶位", 1, 6, True), "head": 0, "body": 0, "leg": 0,
        "weight": number("负重", 0, 500), "price": number("价格（钱）", 0, 100000000, True),
        "strength": number("需求力量", 0, 1000, True),
        "combat": {"style": action, "shield_style": off, "thrust": direction == "上下刺",
                   "ride": ride, "brace": brace, "couch": couch, "rate": number("动作速度", .5, 2),
                   "power": number("伤害倍率", .1, 5), "tags": tags, "model": model, **ammo},
    }


def build_weapons():
    wb = openpyxl.load_workbook(BOOK, read_only=True, data_only=False)
    try:
        return [weapon_row(row, line) for line, row in read_rows(wb, "武器表", HEADERS)]
    finally:
        wb.close()


def validate_references(items):
    """仅检查实际引用与装备用途，动作和模型仍可在表中更换。"""
    base = Path(ROOT) / "game" / "data"
    by_id = {item["id"]: item for item in items}
    if len(by_id) != len(items):
        raise ValueError("装备编号重复，请检查护甲和武器表")
    styles = {key: it["combat"]["style"] for key, it in by_id.items() if it["kind"] == "weapon"}
    ranged = {"bow", "throw", "crossbow"}
    primary = set(STYLES.values()) - {"shield", "arrows"}
    origins = json.loads((base / "starting_loadouts.json").read_text(encoding="utf-8-sig"))["origins"]
    troops = json.loads((base / "field_troops.json").read_text(encoding="utf-8-sig"))["troops"]
    for origin, gear in origins.items():
        for key in gear.get("wear", []):
            if key not in by_id or by_id[key]["kind"] == "misc":
                raise ValueError(f"starting_loadouts.json 出身 {origin} 引用了不存在的初装 {key}，请核对编号")
    for unit in troops:
        for field, allowed, usage in (("weapon", primary, "主手兵器"), ("ranged", ranged, "弓、弩或投掷"), ("shield", {"shield"}, "盾")):
            key = unit.get(field, "")
            if key and styles.get(key) not in allowed:
                raise ValueError(f"field_troops.json {unit['name']}（{unit['id']}）的 {field} 引用 {key}，请填写存在的{usage}")
    if set(styles.values()) & {"bow", "crossbow"} and "arrows" not in styles.values():
        raise ValueError("统一物品配置表中有弓或弩，需要至少一款箭袋供角色携带")


def build_kits(records, items):
    """按编号核对军装，不依赖工作簿当前的排序。一个兵种可配发多套同阶装备。"""
    by_id = {it["id"]: it for it in items}
    src = json.loads((DST.parent / "troops.json").read_text(encoding="utf-8-sig"))
    troops = {row["id"]: row for row in src["troops"]}
    result = {}
    for line, row in records:
        unit = row["兵种编号"]
        label = f"军装表 第{line}行 {row['名称']}"
        if unit not in troops or row["名称"] != troops[unit]["name"]:
            raise ValueError(f"{label} 请核对兵种编号 {unit} 与名称")
        record = {"key": row["配发编号"], "wear": {}}
        for slot in ARMOR_SLOTS:
            key = row[slot]
            if not key and slot not in ("身", "腿"):
                continue
            if key not in by_id or by_id[key]["slot"] != slot:
                raise ValueError(f"{label}「{slot}」需对应槽位的装备，当前为 {key}")
            if slot == "马甲":
                record["barding"] = key
            else:
                record["wear"][slot] = key
        for col, field, styles in (
                ("主手", "weapon", {"side", "back", "pole", "polearm", "lance"}),
                ("盾", "shield", {"shield"}), ("远程", "ranged", {"bow", "crossbow", "throw"}),
                ("箭袋", "quiver", {"arrows"})):
            key = row[col] or ""
            record[field] = key
            if not key and field != "weapon":
                continue
            if by_id.get(key, {}).get("combat", {}).get("style") not in styles:
                raise ValueError(f"{label}「{col}」装备不存在或用途不符 {key}")
        weapon = by_id[record["weapon"]]["combat"]
        ranged = by_id.get(record["ranged"], {}).get("combat", {})
        if record["shield"] and not weapon["shield_style"]:
            raise ValueError(f"{label} 主手不能配盾")
        if (ranged.get("style") in ("bow", "crossbow")) != bool(record["quiver"]):
            raise ValueError(f"{label} 弓弩必须配一袋箭，其他远程不填箭袋")
        division = troops[unit].get("division")
        mounted = division in (3, 4) if division is not None else any(x in row["名称"] for x in ("骑", "战象"))
        if mounted:
            if not weapon["ride"] or (ranged and not ranged["ride"]):
                raise ValueError(f"{label} 骑兵需使用可骑乘的武器")
        elif "barding" in record:
            raise ValueError(f"{label} 步兵不能配发马甲")
        result.setdefault(unit, []).append(record)
    return {unit: sorted(rows, key=lambda r: r["key"]) for unit, rows in sorted(result.items())}


def build_catalog(book_path=None):
    wb = openpyxl.load_workbook(book_path or BOOK, read_only=True, data_only=False)
    try:
        weapons = [weapon_row(row, n) for n, row in read_rows(wb, "武器表", HEADERS)]
        armor, food, goods = (
            [basic_row(label, n, row) for n, row in read_rows(wb, label, headers)]
            for label, headers in [("装备表",ARMOR_HEADER), ("食物表",FOOD_HEADER), ("杂物表",GOODS_HEADER)]
        )
        records = list(read_rows(wb, "军装表", KIT_HEADER)) if "军装表" in wb.sheetnames else []
    finally:
        wb.close()
    seen = {}
    for label, rows in [("武器表",weapons), ("装备表",armor), ("食物表",food), ("杂物表",goods)]:
        for item in rows:
            key = item["id"]
            if key in seen:
                raise ValueError(f"编号 {key} 同时出现在{label}和{seen[key]}")
            seen[key] = label
    misc = [row for row in goods if row.get("kind") == "misc"]
    vehicles = [row for row in goods if row["id"] in ("cart","pack")]
    if len(vehicles) != 2:
        raise ValueError("杂物表需保留马车 cart 与驮具 pack 两行")
    items = armor + weapons + misc
    validate_references(items)
    # 旧档会将整套身甲拆为身甲和披膊，缺少任意一件都会使该档无法恢复。
    by_slot = {row["id"]:row["slot"] for row in armor}
    for key in (BARDING if records else ("ma_bard_t2", "ma_bard_t4")):
        if by_slot.get(key) != "马甲":
            raise ValueError(f"装备表请保留 {key} 的「马甲」槽位，供野战骑兵与存档使用")
    for tier in (4,5,6):
        for part, slot in (("body","身"),("shoulder","肩")):
            key = f"qin_{part}_t{tier}"
            if by_slot.get(key) != slot:
                raise ValueError(f"装备表请保留 {key} 的「{slot}」槽位，以便读取旧档")
    doc = {
        "schema": 1, "generated_by":"tools/config/gen_equipment.py",
        "sources":{"items":"config/物品配置表.xlsx"},
        "note":"改动物品配置表后运行 config/同步配置表.bat。",
        "slots":{"armor":ARMOR_SLOTS, "weapon":WEAPON_SLOTS}, "rules":RULES,
        "count":{"armor":len(armor), "weapon":len(weapons), "misc":len(misc), "total":len(items)},
        "uniforms": build_kits(records, items) if records else {},
        "items":items,
    }
    rules = json.loads((CONFIG / "经济规则.json").read_text(encoding="utf-8-sig"))
    expected = {"currency","recruit","upgrade","gift_morale","industry","loot","bounty"}
    if not isinstance(rules, dict) or set(rules) != expected:
        raise ValueError("经济规则.json 缺少规则或含重复的物品定义")
    prices = {"schema":1, "generated_by":doc["generated_by"], "source":"config/物品配置表.xlsx、config/经济规则.json",
              **rules, "food":food, "vehicles":vehicles}
    return doc, prices


def build():
    return build_catalog()[0]


def render(doc):
    head = {k: doc[k] for k in ("schema", "generated_by", "sources", "note", "slots", "rules", "count")}
    text = json.dumps(head, ensure_ascii=False, indent=2)
    text = text[:-2] + ',\n  "uniforms": {\n'
    text += ",\n".join(f'    "{key}": ' + json.dumps(rows,ensure_ascii=False) for key,rows in doc["uniforms"].items())
    text += '\n  },\n  "items": [\n'
    lines = ["    " + json.dumps(t, ensure_ascii=False) for t in doc["items"]]
    return text + ",\n".join(lines) + "\n  ]\n}\n"


def check(doc):
    """护甲、武器及动作，和文件里现存的一致。"""
    if not os.path.exists(DST):
        sys.exit("缺少 %s" % DST)
    with open(DST, encoding="utf-8") as f:
        old = json.load(f)
    if old.get("items") != doc["items"]:
        oldmap = {i["id"]: i for i in old.get("items", [])}
        current = {i["id"]: i for i in doc["items"]}
        bad = [key for key in current if oldmap.get(key) != current[key]]
        bad.extend(f"{key}（表中已删除）" for key in oldmap if key not in current)
        if not bad:
            sys.exit("equipment.json 的装备顺序或重复项与配置表不同，请重新同步")
        detail = "、".join(bad[:5]) + ("…" if len(bad) > 5 else "")
        sys.exit(f"equipment.json 与配置表不一致，共 {len(bad)} 件不同（{detail}）")
    if old.get("uniforms", {}) != doc.get("uniforms", {}):
        sys.exit("equipment.json 与军装表不一致，请重新同步")
    if old.get("count") != doc.get("count"):
        sys.exit("equipment.json 件数与物品表不一致，请重新同步")
    print("行囊物品 %(total)d 件（护甲 %(armor)d、武器 %(weapon)d、杂物 %(misc)d）与物品表一致" % doc["count"])


def check_prices(doc):
    if not PRICES.exists() or json.loads(PRICES.read_text(encoding="utf-8-sig")) != doc:
        raise ValueError("prices.json 与食物表、杂物表或经济规则不一致，请重新同步")
    print(f"军粮 {len(doc['food'])} 种、车马 {len(doc['vehicles'])} 种与物品表一致")


def write_catalog(equipment, prices, backups=None):
    """先完成两份输出，再替换运行数据。任何一份被占用都回退到原版本。"""
    from tempfile import TemporaryDirectory
    outputs = {DST: render(equipment), PRICES: json.dumps(prices, ensure_ascii=False, indent=2) + "\n"}
    DST.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=DST.parent) as tmp:
        temp = Path(tmp)
        before = {}
        for target, text in outputs.items():
            before[target] = target.read_bytes() if target.exists() else None
            (temp / target.name).write_bytes(text.encode("utf-8"))
            if backups is not None and before[target] is not None:
                backups.mkdir(parents=True, exist_ok=True)
                (backups / target.with_suffix(".bak.json").name).write_bytes(before[target])
        changed = []
        try:
            for target in outputs:
                (temp / target.name).replace(target)
                changed.append(target)
        except OSError:
            for target in changed:
                if before[target] is None:
                    target.unlink()
                else:
                    target.write_bytes(before[target])
            raise


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="只校验，不写文件")
    args = parser.parse_args()
    try:
        doc, prices = build_catalog()
        if args.check:
            check(doc)
            check_prices(prices)
        else:
            write_catalog(doc, prices)
            print("已同步物品与价格", doc["count"])
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))


if __name__ == "__main__":
    main()
