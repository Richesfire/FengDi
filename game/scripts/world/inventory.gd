extends RefCounted
## 兵 —— 库存与归属（T14，M2 换装备的"买了才有、脱了还在"，不接 UI）。
##
## 卡上的做法：**按 item_id 计数 + 归属，不做实例 uid**（实例化等 M3 再议）。
## 所以"同一把刀同时占武1、武2"和"两个兵穿同一件甲"在**计数**这一层就被挡住了：
##   · 库存里 1 件甲，A 穿上 → 可分配数 0 → B 再穿 can_equip = false
##   · A 脱下 → 那 1 件回到可分配数 → B 才能穿
##
## 合同（9 个）：add_item / remove_item / count / can_equip / mark_equipped /
##               mark_unequipped / list / to_dict / from_dict
## 扩展：load_catalog / total / equipped_by / worn_by / add_many / import_counts / slot_of
##
## equipment.gd 一行没改：槽位合法性由本类读 `equipment.json` 自己判断（懒加载）。
## 崔那边的调用顺序：先 equipment.equip(soldier, slot, id)，成功后再 inventory.mark_equipped(...)；
## 脱下则顺序反过来。两本账要一起动，别只动一边。

const CATALOG := "res://data/generated/equipment.json"

## 槽位：护甲五件 + 武器四格（与 equipment.gd 一致；catalog 里也有一份，以 catalog 为准）
const DEFAULT_SLOTS := ["头", "身", "肩", "手", "腿", "内衬", "武1", "武2", "武3", "武4"]
const WEAPON_SLOTS := ["武1", "武2", "武3", "武4"]

var stock: Dictionary = {}       # item_id -> 可分配件数（不含穿在身上的）
var equipped: Dictionary = {}    # soldier_id -> { slot -> item_id }

var _items: Dictionary = {}      # item_id -> {slot, kind, name}
var _slots: Array = DEFAULT_SLOTS.duplicate()
var _catalog_tried := false


# ---------------------------------------------------------------- 合同（9 个）

## 加货。n ≤ 0 直接不动。返回加完后的可分配件数。
func add_item(item_id: String, n: int = 1) -> int:
	if item_id == "" or n <= 0:
		return count(item_id)
	stock[item_id] = int(stock.get(item_id, 0)) + n
	return int(stock[item_id])


## 从**可分配**库存里扣掉 n 件（卖货/上缴/丢失都走这里）。
## 不够 / n ≤ 0 → false，且什么都不改。**穿在身上的扣不到**（那是 remove 不掉的）。
func remove_item(item_id: String, n: int = 1) -> bool:
	if n <= 0:
		return false
	var have := count(item_id)
	if have < n:
		return false
	var left := have - n
	if left <= 0:
		stock.erase(item_id)
	else:
		stock[item_id] = left
	return true


## 可分配件数（不含穿在身上的）。要看"总共拥有多少"用 total()。
func count(item_id: String) -> int:
	return maxi(0, int(stock.get(item_id, 0)))


## 这个兵现在能不能穿这件。四个条件：槽位合法、物品属于这个槽、库里还有可分配的、
## 他自己这个槽里不是同一件（同一件重复穿算 true，不重复扣库存）。
func can_equip(soldier_id: String, slot: String, item_id: String) -> bool:
	_ensure_catalog()
	if soldier_id == "" or item_id == "":
		return false
	if not _slots.has(slot):
		return false
	var it: Dictionary = _items.get(item_id, {})
	if it.is_empty():
		printerr("[inv] can_equip: 不认识的装备 %s" % item_id)
		return false
	if str(it.get("kind", "")) == "weapon":
		if not WEAPON_SLOTS.has(slot):
			return false
	elif str(it.get("slot", "")) != slot:
		return false
	if _slot_of(soldier_id, slot) == item_id:
		return true
	return count(item_id) > 0


## 登记"这个兵穿上了"。成功才扣库存；槽里原来有别的件，先退回库存再换。
## 挡住"两个兵不能穿同一件"的关键就在扣库存这一步。
func mark_equipped(soldier_id: String, slot: String, item_id: String) -> bool:
	if not can_equip(soldier_id, slot, item_id):
		return false
	if _slot_of(soldier_id, slot) == item_id:
		return true          # 已经穿着，幂等，不重复扣
	var old := _slot_of(soldier_id, slot)
	if old != "":
		stock[old] = int(stock.get(old, 0)) + 1     # 旧件回库
	var left := count(item_id) - 1
	if left <= 0:
		stock.erase(item_id)
	else:
		stock[item_id] = left
	if not equipped.has(soldier_id):
		equipped[soldier_id] = {}
	equipped[soldier_id][slot] = item_id
	return true


## 脱下：那件回到可分配库存。空槽 → false。
func mark_unequipped(soldier_id: String, slot: String) -> bool:
	if not equipped.has(soldier_id):
		return false
	var rec: Dictionary = equipped[soldier_id]
	if not rec.has(slot):
		return false
	var id := str(rec[slot])
	rec.erase(slot)
	if rec.is_empty():
		equipped.erase(soldier_id)
	if id != "":
		stock[id] = int(stock.get(id, 0)) + 1
	return true


## 可分配清单（UI/卖货用）：[{id, count, name, slot}]，按 id 排序，稳定。
func list() -> Array:
	var ids: Array = []
	for k in stock.keys():
		if int(stock[k]) > 0:
			ids.append(str(k))
	ids.sort()
	var out: Array = []
	for id in ids:
		var it: Dictionary = _items.get(id, {})
		out.append({
			"id": id,
			"count": int(stock[id]),
			"name": str(it.get("name", "")),
			"slot": str(it.get("slot", "")),
		})
	return out


## 存档：只有"我有什么、谁穿着什么"。装备表是静态数据，不存。
func to_dict() -> Dictionary:
	return {"v": 1, "stock": stock.duplicate(true), "equipped": equipped.duplicate(true)}


## 读档。空档 {} 不炸；负数夹 0；坏数据跳过。
func from_dict(d: Dictionary) -> void:
	stock.clear()
	equipped.clear()
	var raw: Variant = d.get("stock", {})
	if typeof(raw) == TYPE_DICTIONARY:
		for k in raw.keys():
			var n := int(raw[k])
			if n > 0:
				stock[str(k)] = n
	var raw2: Variant = d.get("equipped", {})
	if typeof(raw2) != TYPE_DICTIONARY:
		return
	for sid in raw2.keys():
		var rec: Variant = raw2[sid]
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var clean := {}
		for slot in rec.keys():
			var id := str(rec[slot])
			if id != "" and _slots.has(str(slot)):
				clean[str(slot)] = id
		if not clean.is_empty():
			equipped[str(sid)] = clean


# ---------------------------------------------------------------- 扩展（可选）

## 读装备表（只为知道 id → 槽位/名字）。不读也能用，读不到就只按槽位名判断。
func load_catalog(path: String = CATALOG) -> bool:
	var f := FileAccess.open(_resolve(path), FileAccess.READ)
	if f == null:
		printerr("[inv] load_catalog: 打不开 %s" % path)
		return false
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if typeof(js) != TYPE_DICTIONARY:
		printerr("[inv] load_catalog: %s 不是 JSON 对象" % path)
		return false
	var items := {}
	if typeof(js.get("items")) == TYPE_ARRAY:
		for it in js["items"]:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var id := str(it.get("id", ""))
			if id == "":
				continue
			items[id] = {
				"slot": str(it.get("slot", "")),
				"kind": str(it.get("kind", "")),
				"name": str(it.get("name", "")),
			}
	var slots: Variant = js.get("slots", null)
	if typeof(slots) == TYPE_DICTIONARY:
		var all: Array = []
		for key in ["armor", "weapon"]:
			if typeof(slots.get(key)) == TYPE_ARRAY:
				for s in slots[key]:
					all.append(str(s))
		if not all.is_empty():
			_slots = all
	_items = items
	_catalog_tried = true
	return true


## 总共拥有多少（可分配 + 穿在身上）。
func total(item_id: String) -> int:
	var n := count(item_id)
	for sid in equipped.keys():
		for slot in equipped[sid].keys():
			if str(equipped[sid][slot]) == item_id:
				n += 1
	return n


## 这个兵身上穿的全部：{slot: item_id}
func equipped_by(soldier_id: String) -> Dictionary:
	var d: Dictionary = equipped.get(soldier_id, {})
	return d.duplicate()


## 谁穿着这件（可能多个兵各穿一件同类型的）：[soldier_id]
func worn_by(item_id: String) -> Array:
	var out: Array = []
	for sid in equipped.keys():
		for slot in equipped[sid].keys():
			if str(equipped[sid][slot]) == item_id:
				out.append(str(sid))
				break
	out.sort()
	return out


## 批量加货（战利品/进货）：{id: n}
func add_many(counts: Dictionary) -> void:
	for k in counts.keys():
		add_item(str(k), int(counts[k]))


## 从 economy 的背包字段搬过来（T12 的 economy.inventory 就是这个形状）。
func import_counts(counts: Dictionary) -> void:
	for k in counts.keys():
		var n := int(counts[k])
		if n > 0:
			add_item(str(k), n)


func slot_of(item_id: String) -> String:
	_ensure_catalog()
	var it: Dictionary = _items.get(item_id, {})
	return str(it.get("slot", ""))


func has_catalog() -> bool:
	return not _items.is_empty()


# ---------------------------------------------------------------- 原子两本账（T16）

## 穿上：**两本账一起改**（equipment 的 soldier.equip + 本类 stock/equipped）。
## 任何一步失败 → 两边一起回滚，返回 false，绝不留下"装备穿了但库存没扣"的半成功。
## 调用方：inventory.equip_to(soldier, slot, id, equipment)，**不要再单独调 equipment.equip**。
func equip_to(soldier: Dictionary, slot: String, item_id: String, equipment) -> bool:
	var sid := str(soldier.get("id", ""))
	if sid == "" or slot == "" or item_id == "":
		printerr("[inv] equip_to: 参数不全（id=%s slot=%s item=%s）" % [sid, slot, item_id])
		return false
	if equipment == null:
		printerr("[inv] equip_to: 没有传 equipment")
		return false

	var had_equip := soldier.has("equip") and typeof(soldier["equip"]) == TYPE_DICTIONARY
	var equip_before: Dictionary = (soldier["equip"] as Dictionary).duplicate(true) if had_equip else {}
	var stock_before: Dictionary = stock.duplicate(true)
	var worn_before: Dictionary = equipped.duplicate(true)

	# 第一本账：装备侧（可能把槽里原来的件换下来）
	if not equipment.equip(soldier, slot, item_id):
		_restore_books(stock_before, worn_before)
		return false
	# 第二本账：库存侧（没货 / 槽位不符 → 这里会失败）
	if not mark_equipped(sid, slot, item_id):
		_rollback_soldier(soldier, had_equip, equip_before)
		_restore_books(stock_before, worn_before)
		printerr("[inv] equip_to: 库存侧失败，已回滚（%s / %s）" % [sid, item_id])
		return false
	return true


## 脱下：同样两本账一起改、失败一起回滚。
func unequip_from(soldier: Dictionary, slot: String, equipment) -> bool:
	var sid := str(soldier.get("id", ""))
	if sid == "" or slot == "":
		printerr("[inv] unequip_from: 参数不全")
		return false
	if equipment == null:
		printerr("[inv] unequip_from: 没有传 equipment")
		return false
	if _slot_of(sid, slot) == "":
		printerr("[inv] unequip_from: 库存账上没有 %s 的 %s（两本账已经不一致，不硬来）" % [sid, slot])
		return false

	var had_equip := soldier.has("equip") and typeof(soldier["equip"]) == TYPE_DICTIONARY
	var equip_before: Dictionary = (soldier["equip"] as Dictionary).duplicate(true) if had_equip else {}
	var stock_before: Dictionary = stock.duplicate(true)
	var worn_before: Dictionary = equipped.duplicate(true)

	if not equipment.unequip(soldier, slot):
		_restore_books(stock_before, worn_before)
		return false
	if not mark_unequipped(sid, slot):
		_rollback_soldier(soldier, had_equip, equip_before)
		_restore_books(stock_before, worn_before)
		printerr("[inv] unequip_from: 库存侧失败，已回滚（%s / %s）" % [sid, slot])
		return false
	return true


# ---------------------------------------------------------------- 内部

func _resolve(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p.is_absolute_path() or p.begins_with("res://") or p.begins_with("user://"):
		return p
	return "res://data".path_join(p)


func _slot_of(soldier_id: String, slot: String) -> String:
	if not equipped.has(soldier_id):
		return ""
	return str((equipped[soldier_id] as Dictionary).get(slot, ""))


## 第一次用到时懒加载装备表；读不到不报死（只是不知道槽位细节）。
## 两本账的库存侧整体还原。
func _restore_books(stock_before: Dictionary, worn_before: Dictionary) -> void:
	stock = stock_before.duplicate(true)
	equipped = worn_before.duplicate(true)


## 士兵身上的 equip 字典整体还原（原来没有这个键就删掉）。
func _rollback_soldier(soldier: Dictionary, had_equip: bool, equip_before: Dictionary) -> void:
	if had_equip:
		soldier["equip"] = equip_before.duplicate(true)
	else:
		soldier.erase("equip")


func _ensure_catalog() -> void:
	if _catalog_tried:
		return
	_catalog_tried = true
	load_catalog(CATALOG)
