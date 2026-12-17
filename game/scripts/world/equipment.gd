extends RefCounted
## 兵 —— 装备数据层（T9，M2 换装备的地基，不接 UI）。
##
## 合同见 `Desktop\交办\任务板.md` T9「接口」；崔只准调这些：
##     load_tables / equip / unequip / get / armor_value / total_weight /
##     check_strength / durability_tick / sell_price / to_dict / from_dict
## 扩展（can_equip / modifiers / durability / set_strength）只碰本类自己的数据。
##
## 规格：Desktop\文工作区\机制\04_物品与装备_V0.1.md
## 数据：res://data/generated/equipment.json（tools/test/gen_equipment.py 生成，别手改）
##      原 30 件套表拆出 3 副披膊，来自 甘\作品\护甲属性表_秦.xlsx；武器 18 件来自 04 §2，另有 IAS 双手长剑
##
## 落在士兵身上的状态全在 soldier["equip"] 这个字典里（party.gd 原样保存它）：
##     equip = {
##         "头": "qin_helm_t4", "身": "...", "手": "...", "腿": "...", "内衬": "...",
##         "武1": "w_sword_t2", "武2": "...", "武3": "", "武4": "",
##         "_dur": { "qin_helm_t4": 87, ... },   # 每件自己的耐久（0–100）
##         "_str": 9                             # 青龙·力；不填就顺着 soldier 上找
##     }
## 下划线开头的键归装备系统管，别地方别写。

const DATA := "res://data/generated/equipment.json"

## 槽位：护甲六件（披膊独立）+ 武器四格（04 §2，可任意搭配，弓要另占一格放箭）
const ARMOR_SLOTS := ["头", "身", "肩", "手", "腿", "内衬"]
const WEAPON_SLOTS := ["武1", "武2", "武3", "武4"]
const SLOTS := ["头", "身", "肩", "手", "腿", "内衬", "武1", "武2", "武3", "武4"]
const PARTS := ["head", "body", "leg"]

const DUR_MAX := 100
const DUR_ZERO_ARMOR_MULT := 0.5      # 04 §4：耐久 0 → 防护 ×0.5
const STR_SHORT_ARMOR_MULT := 0.6     # 04 §6：力量不足 → 该部位 ×0.6
const STR_SHORT_MOVE_MULT := 0.9      # 04 §6：且移动 −10%
const DUR_LOSS_PER_ITEM_MAX := 3      # 04 §4：每场 −1~3

var _items: Dictionary = {}           # id -> item dict

const _ARMOR := "armor"
const _WEAPON := "weapon"


# ---------------------------------------------------------------- 合同（11 个）

## 读装备表。成功 true；失败 false 并打印原因（不动已有的表）。
## path 可给 "res://data/generated/equipment.json" 或 "generated/equipment.json"。
func load_tables(path: String = DATA) -> bool:
	if path.strip_edges() == "":
		printerr("[equip] load_tables: 路径为空")
		return false
	var p := _resolve(path)
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		printerr("[equip] load_tables: 打不开 %s（错误码 %d）" % [p, FileAccess.get_open_error()])
		return false
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if typeof(js) != TYPE_DICTIONARY or typeof(js.get("items")) != TYPE_ARRAY:
		printerr("[equip] load_tables: %s 里没有 items 数组" % p)
		return false

	var table := {}
	var bad := 0
	for r in js["items"]:
		if typeof(r) != TYPE_DICTIONARY:
			bad += 1
			continue
		var id := str(r.get("id", ""))
		var slot := str(r.get("slot", ""))
		var kind := str(r.get("kind", ""))
		if id == "" or str(r.get("name", "")) == "":
			bad += 1
			continue
		if kind == "":
			kind = _ARMOR if ARMOR_SLOTS.has(slot) else _WEAPON
		if kind == _ARMOR and not ARMOR_SLOTS.has(slot):
			printerr("[equip] load_tables: 护甲 %s 槽位「%s」 不认识" % [id, slot])
			bad += 1
			continue
		if kind != _ARMOR and kind != _WEAPON:
			printerr("[equip] load_tables: %s 的 kind=「%s」不认识" % [id, kind])
			bad += 1
			continue
		table[id] = {
			"id": id,
			"name": str(r.get("name", "")),
			"slot": slot,
			"kind": kind,
			"tier": int(r.get("tier", 1)),
			"head": int(r.get("head", 0)),
			"body": int(r.get("body", 0)),
			"leg": int(r.get("leg", 0)),
			"weight": float(r.get("weight", 0.0)),
			"price": int(r.get("price", 0)),
			"strength": int(r.get("strength", 0)),
		}
	if bad > 0:
		printerr("[equip] load_tables: %d 件不合法，整表拒收（保持旧表）" % bad)
		return false
	if table.is_empty():
		printerr("[equip] load_tables: %s 里一件装备都没有" % p)
		return false
	_items = table
	print("[equip] 装备表 %s：%d 件" % [p, _items.size()])
	return true


## 穿上。槽位/物品不存在 → false；同一件重复穿 → true（耐久不清零）。
## 力量不够**不拦**（04 §6：照穿，但该部位 ×0.6 且移动 −10%，见 check_strength）。
func equip(soldier: Dictionary, slot: String, item_id: String) -> bool:
	if not SLOTS.has(slot):
		printerr("[equip] equip: 没有槽位「%s」" % slot)
		return false
	if not _items.has(item_id):
		printerr("[equip] equip: 没有装备 %s" % item_id)
		return false
	var it: Dictionary = _items[item_id]
	if it["kind"] == _ARMOR and str(it["slot"]) != slot:
		printerr("[equip] equip: %s 是「%s」的，不能穿到「%s」" % [item_id, str(it["slot"]), slot])
		return false
	if it["kind"] == _WEAPON and not WEAPON_SLOTS.has(slot):
		printerr("[equip] equip: %s 是武器，只能进武1–武4（给了 %s）" % [item_id, slot])
		return false

	var eq := _equip_of(soldier, true)
	var dur: Dictionary = eq.get("_dur", {})
	var old := str(eq.get(slot, ""))
	if old != "" and old != item_id:
		dur.erase(old)          # 换下来那件不再留耐久（它不在身上了）
	eq[slot] = item_id
	if not dur.has(item_id):
		dur[item_id] = DUR_MAX
	eq["_dur"] = dur
	return true


## 脱掉。槽里本来就没东西 → false。
func unequip(soldier: Dictionary, slot: String) -> bool:
	if not SLOTS.has(slot):
		printerr("[equip] unequip: 没有槽位「%s」" % slot)
		return false
	var eq := _equip_of(soldier, false)
	if eq.is_empty():
		return false
	var old := str(eq.get(slot, ""))
	if old == "":
		return false
	var dur: Dictionary = eq.get("_dur", {})
	dur.erase(old)
	eq[slot] = ""
	return true


## 槽里那件装备的模板；空槽/没这槽返回 {}。
## 名字**不能叫 `get`**：Object 自带 `get(property)`，GDScript 不许同名覆盖（会 Parse Error）。
## 卡上写的是 `get`，落地成 `get_in_slot`，已回报文改卡。
func get_in_slot(soldier: Dictionary, slot: String) -> Dictionary:
	var eq := _equip_of(soldier, false)
	if eq.is_empty():
		return {}
	var id := str(eq.get(slot, ""))
	if id == "":
		return {}
	return _items.get(id, {})


## 某个部位的防护值（"头"/"身"/"腿"，也收 "head"/"body"/"leg"）。
## 五件护甲**都算**（护臂也有护身/护腿），逐件乘耐久系数与力量系数。
func armor_value(soldier: Dictionary, part: String) -> float:
	var key := _part_key(part)
	if key == "":
		printerr("[equip] armor_value: 没有部位「%s」（只认 头/身/腿）" % part)
		return 0.0
	var have := _strength_of(soldier)
	var eq := _equip_of(soldier, false)
	var total := 0.0
	for slot in ARMOR_SLOTS:
		var id := str(eq.get(slot, ""))
		if id == "" or not _items.has(id):
			continue
		var it: Dictionary = _items[id]
		var v := float(int(it[key]))
		if v <= 0.0:
			continue
		if _durability_of(eq, id) <= 0:
			v *= DUR_ZERO_ARMOR_MULT
		if int(it["strength"]) > have:
			v *= STR_SHORT_ARMOR_MULT
		total += v
	return total


## 身上所有装备的负重合计（护甲 + 武器）。
func total_weight(soldier: Dictionary) -> float:
	var eq := _equip_of(soldier, false)
	var total := 0.0
	for slot in SLOTS:
		var id := str(eq.get(slot, ""))
		if id == "" or not _items.has(id):
			continue
		total += float(_items[id]["weight"])
	return total


## 力量够不够。返回 {ok, have, need, short:[槽位], move_mult, armor_mult_by_slot:{}}。
## 不足时：该部位防护 ×0.6（armor_value 里已乘），移动倍率 0.9（只罚一次，不叠加）。
func check_strength(soldier: Dictionary) -> Dictionary:
	var have := _strength_of(soldier)
	var eq := _equip_of(soldier, false)
	var need := 0
	var short: Array = []
	for slot in SLOTS:
		var id := str(eq.get(slot, ""))
		if id == "" or not _items.has(id):
			continue
		var req := int(_items[id]["strength"])
		need = maxi(need, req)
		if req > have:
			short.append(slot)
	return {
		"ok": short.is_empty(),
		"have": have,
		"need": need,
		"short": short,
		"move_mult": 1.0 if short.is_empty() else STR_SHORT_MOVE_MULT,
	}


## 挨打掉耐久：hits 次命中，轮流摊到身上的装备上，每件每次调用最多掉 3（04 §4 的 −1~3）。
func durability_tick(soldier: Dictionary, hits: int) -> void:
	if hits <= 0:
		return
	var eq := _equip_of(soldier, false)
	if eq.is_empty():
		return
	var worn: Array = []
	for slot in SLOTS:
		var id := str(eq.get(slot, ""))
		if id != "" and _items.has(id):
			worn.append(id)
	if worn.is_empty():
		return
	var dur: Dictionary = eq.get("_dur", {})
	var loss := {}
	for i in hits:
		var id: String = worn[i % worn.size()]
		loss[id] = mini(int(loss.get(id, 0)) + 1, DUR_LOSS_PER_ITEM_MAX)
	for id in loss.keys():
		var cur := int(dur.get(id, DUR_MAX))
		dur[id] = maxi(0, cur - int(loss[id]))
	eq["_dur"] = dur


## 卖价 = 基础价 × 0.5 × (1 + 交易 × 0.03)（04 §5）。四舍五入到整数。
func sell_price(item_id: String, trade: int) -> int:
	if not _items.has(item_id):
		printerr("[equip] sell_price: 没有装备 %s" % item_id)
		return 0
	var base := float(int(_items[item_id]["price"]))
	return roundi(base * 0.5 * (1.0 + float(trade) * 0.03))


## 存档用：把表原样吐出来（装备本身不随存档变，这一份是给"改了表也想存"的场合）。
func to_dict() -> Dictionary:
	return {"v": 1, "items": _items.duplicate(true)}


## 从存档/缓存恢复表。空档 {} 不炸（保持空表，调用方记得 load_tables）。
func from_dict(d: Dictionary) -> void:
	_items.clear()
	var raw: Variant = d.get("items", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	for id in raw.keys():
		var it: Variant = raw[id]
		if typeof(it) != TYPE_DICTIONARY:
			continue
		_items[str(id)] = {
			"id": str(it.get("id", id)),
			"name": str(it.get("name", "")),
			"slot": str(it.get("slot", "")),
			"kind": str(it.get("kind", "")),
			"tier": int(it.get("tier", 1)),
			"head": int(it.get("head", 0)),
			"body": int(it.get("body", 0)),
			"leg": int(it.get("leg", 0)),
			"weight": float(it.get("weight", 0.0)),
			"price": int(it.get("price", 0)),
			"strength": int(it.get("strength", 0)),
		}


# ---------------------------------------------------------------- 扩展（可选）

## 能不能穿（不报错版，UI 用）。
func can_equip(soldier: Dictionary, slot: String, item_id: String) -> bool:
	if not SLOTS.has(slot) or not _items.has(item_id):
		return false
	var it: Dictionary = _items[item_id]
	if it["kind"] == _ARMOR:
		return str(it["slot"]) == slot
	return WEAPON_SLOTS.has(slot)


## T1 事实.md 里约过的旧接口，保留：{armor:{head,body,leg}, damage, weight, durability:{id:耐久}}。
func modifiers(soldier: Dictionary) -> Dictionary:
	var eq := _equip_of(soldier, false)
	var dur := {}
	for slot in SLOTS:
		var id := str(eq.get(slot, ""))
		if id != "" and _items.has(id):
			dur[id] = _durability_of(eq, id)
	return {
		"armor": {
			"head": armor_value(soldier, "头"),
			"body": armor_value(soldier, "身"),
			"leg": armor_value(soldier, "腿"),
		},
		"damage": 0.0,          # 04 没定武器伤害，等战斗侧（03）给；别在这里编
		"weight": total_weight(soldier),
		"durability": dur,
	}



## 某槽位的耐久（空槽 −1）。
func durability(soldier: Dictionary, slot: String) -> int:
	var eq := _equip_of(soldier, false)
	var id := str(eq.get(slot, ""))
	if id == "" or not _items.has(id):
		return -1
	return _durability_of(eq, id)


## 设青龙·力（不设就顺着 soldier["strength"] / soldier.skills["力"] 找，都没有算 0）。
func set_strength(soldier: Dictionary, value: int) -> void:
	_equip_of(soldier, true)["_str"] = maxi(0, value)


func item_count() -> int:
	return _items.size()


func has_item(item_id: String) -> bool:
	return _items.has(item_id)


func get_item(item_id: String) -> Dictionary:
	return _items.get(item_id, {})


# ---------------------------------------------------------------- 内部

func _resolve(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p.is_absolute_path() or p.begins_with("res://") or p.begins_with("user://"):
		return p
	if p.begins_with("data/"):
		p = p.substr(5)
	return "res://data".path_join(p)


## 拿（必要时建）士兵的 equip 字典。create=false 时没有就返回 {}。
func _equip_of(soldier: Dictionary, create: bool) -> Dictionary:
	var raw: Variant = soldier.get("equip", null)
	if typeof(raw) == TYPE_DICTIONARY:
		return raw
	if create:
		soldier["equip"] = {}
		return soldier["equip"]
	return {}


func _durability_of(eq: Dictionary, item_id: String) -> int:
	var dur: Variant = eq.get("_dur", {})
	if typeof(dur) != TYPE_DICTIONARY:
		return DUR_MAX
	return clampi(int(dur.get(item_id, DUR_MAX)), 0, DUR_MAX)


func _part_key(part: String) -> String:
	match part:
		"头", "head":
			return "head"
		"身", "body":
			return "body"
		"腿", "leg":
			return "leg"
	return ""


## 青龙·力：equip["_str"] > soldier["strength"] > soldier.skills["力"] > 0
func _strength_of(soldier: Dictionary) -> int:
	var eq := _equip_of(soldier, false)
	if eq.has("_str"):
		return maxi(0, int(eq["_str"]))
	if soldier.has("strength"):
		return maxi(0, int(soldier["strength"]))
	var sk: Variant = soldier.get("skills", null)
	if typeof(sk) == TYPE_DICTIONARY and sk.has("力"):
		return maxi(0, int(sk["力"]))
	return 0
