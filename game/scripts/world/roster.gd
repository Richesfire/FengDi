extends RefCounted
## 兵 —— 队伍面板门面（T18）。**UI 只调这一层**，不直接碰 party / equipment / inventory。
##
## 为什么要它：M2 面板一屏里要同时读三本账（队伍、装备、库存），还要写两本（穿/脱）。
## 直接调就会漏 `mark_equipped`，于是"装备穿了但库存没扣"。这一层把三个对象按住，
## 所有写操作只走 `inventory.equip_to / unequip_from`（T16 的原子接口）。
##
## 用法（崔接 M2 面板时）：
##     var roster = load("res://scripts/world/roster.gd").new()
##     roster.bind(party, equipment, inventory)      # 三个都已 new 好、表已 load
##     for row in roster.list_soldiers(): ...        # 列表行
##     roster.soldier_card("s_0001")                 # 单兵详情（槽位/防护/力量）
##     roster.equip("s_0001", "身", "qin_body_t4")   # 返回 bool
##     roster.available_items("身")                  # 库存里可穿的
##
## 本类**不改** party / equipment / inventory 的任何既有签名（只调它们已有的方法），
## 也不写存档：要存就调 T16 的 save_snapshot.gd。

const SLOTS := ["头", "身", "手", "腿", "内衬", "武1", "武2", "武3", "武4"]
const ARMOR_SLOTS := ["头", "身", "手", "腿", "内衬"]
const WEAPON_SLOTS := ["武1", "武2", "武3", "武4"]

var party = null
var equipment = null
var inventory = null


## 接管三本账。任一为空 → false（UI 应该先报错再禁用面板）。
func bind(p, e, i) -> bool:
	if p == null or e == null or i == null:
		printerr("[roster] bind: 三个模块都要给（party / equipment / inventory）")
		return false
	party = p
	equipment = e
	inventory = i
	return true


func is_bound() -> bool:
	return party != null and equipment != null and inventory != null


# ---------------------------------------------------------------- 读

## 队伍列表（轻量，给列表控件）：只带名字/年龄/阶位/士气/穿了几件/力量够不够。
func list_soldiers() -> Array:
	if not is_bound():
		printerr("[roster] list_soldiers: 还没 bind")
		return []
	var out: Array = []
	for s in party.soldiers:
		out.append({
			"id": str(s.get("id", "")),
			"name": str(s.get("name", "")),
			"age": int(s.get("age", 0)),
			"tier": int(s.get("tier", 1)),
			"morale": int(s.get("morale", 0)),
			"worn": _worn_count(s),
			"strength_ok": bool(equipment.check_strength(s).get("ok", true)),
		})
	return out


## 单个士兵的详情卡：五槽 + 四武位摘要、防护值、负重、力量需求是否满足。
func soldier_card(id: String) -> Dictionary:
	if not is_bound():
		printerr("[roster] soldier_card: 还没 bind")
		return {}
	var s := _find(id)
	if s.is_empty():
		printerr("[roster] soldier_card: 没有这个兵 %s" % id)
		return {}
	var have := int(equipment.check_strength(s).get("have", 0))

	var slots := {}
	for slot in SLOTS:
		var it: Dictionary = equipment.get_in_slot(s, slot)
		if it.is_empty():
			slots[slot] = {}
			continue
		var req := int(it.get("strength", 0))
		slots[slot] = {
			"id": str(it.get("id", "")),
			"name": str(it.get("name", "")),
			"need": req,
			"strength_ok": req <= have,
			"durability": int(equipment.durability(s, slot)),
		}

	var st: Dictionary = equipment.check_strength(s)
	return {
		"id": str(s.get("id", "")),
		"name": str(s.get("name", "")),
		"age": int(s.get("age", 0)),
		"tier": int(s.get("tier", 1)),
		"morale": int(s.get("morale", 0)),
		"slots": slots,
		"armor": {
			"head": equipment.armor_value(s, "头"),
			"body": equipment.armor_value(s, "身"),
			"leg": equipment.armor_value(s, "腿"),
		},
		"weight": equipment.total_weight(s),
		"worn": _worn_count(s),
		"strength": {
			"have": int(st.get("have", 0)),
			"need": int(st.get("need", 0)),
			"ok": bool(st.get("ok", true)),
			"short": st.get("short", []),
			"move_mult": float(st.get("move_mult", 1.0)),
		},
	}


## 这个槽位能穿什么（库存里有货的）。slot 给「头…内衬」只列护甲，给「武1…」只列武器。
func available_items(slot: String) -> Array:
	if not is_bound():
		printerr("[roster] available_items: 还没 bind")
		return []
	if not SLOTS.has(slot):
		printerr("[roster] available_items: 没有槽位 %s" % slot)
		return []
	var out: Array = []
	for row in inventory.list():
		var it: Dictionary = equipment.get_item(str(row["id"]))
		if it.is_empty():
			continue
		var kind := str(it.get("kind", ""))
		if WEAPON_SLOTS.has(slot):
			if kind != "weapon":
				continue
		else:
			if str(it.get("slot", "")) != slot:
				continue
		out.append({
			"id": str(row["id"]),
			"name": str(row.get("name", "")),
			"count": int(row.get("count", 0)),
			"weight": float(it.get("weight", 0.0)),
			"need": int(it.get("strength", 0)),
		})
	return out


## 库存概览：几类、几件能分配、几件在身上、总共几件。
func inventory_summary() -> Dictionary:
	if not is_bound():
		printerr("[roster] inventory_summary: 还没 bind")
		return {"kinds": 0, "free": 0, "worn": 0, "total": 0}
	var rows: Array = inventory.list()
	var free := 0
	for r in rows:
		free += int(r.get("count", 0))
	var worn := 0
	for sid in inventory.equipped.keys():
		worn += (inventory.equipped[sid] as Dictionary).size()
	return {"kinds": rows.size(), "free": free, "worn": worn, "total": free + worn}


func party_size() -> int:
	return 0 if party == null else int(party.count())


func max_size() -> int:
	return 0 if party == null else int(party.max_size())


func avg_morale() -> float:
	return 0.0 if party == null else float(party.avg_morale())


# ---------------------------------------------------------------- 写（只走原子接口）

## 穿。内部只调 `inventory.equip_to`（它自己会保证两本账一起改、失败一起回滚）。
func equip(id: String, slot: String, item_id: String) -> bool:
	if not is_bound():
		printerr("[roster] equip: 还没 bind")
		return false
	var s := _find(id)
	if s.is_empty():
		printerr("[roster] equip: 没有这个兵 %s" % id)
		return false
	if not SLOTS.has(slot):
		printerr("[roster] equip: 没有槽位 %s" % slot)
		return false
	return bool(inventory.equip_to(s, slot, item_id, equipment))


## 脱。内部只调 `inventory.unequip_from`。
func unequip(id: String, slot: String) -> bool:
	if not is_bound():
		printerr("[roster] unequip: 还没 bind")
		return false
	var s := _find(id)
	if s.is_empty():
		printerr("[roster] unequip: 没有这个兵 %s" % id)
		return false
	return bool(inventory.unequip_from(s, slot, equipment))


# ---------------------------------------------------------------- 内部

## 按 id 找队伍里那个人（队伍只有十几个到几百个，线性找够了）。
func _find(id: String) -> Dictionary:
	if party == null:
		return {}
	for s in party.soldiers:
		if str(s.get("id", "")) == id:
			return s
	return {}


func _worn_count(s: Dictionary) -> int:
	var n := 0
	var eq: Variant = s.get("equip", null)
	if typeof(eq) != TYPE_DICTIONARY:
		return 0
	for slot in SLOTS:
		if str((eq as Dictionary).get(slot, "")) != "":
			n += 1
	return n
