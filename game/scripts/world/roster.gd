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

const SLOTS := ["头", "身", "肩", "手", "腿", "内衬", "武1", "武2", "武3", "武4"]
const ARMOR_SLOTS := ["头", "身", "肩", "手", "腿", "内衬"]
const WEAPON_SLOTS := ["武1", "武2", "武3", "武4"]

var last_reason: String = ""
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

## 预检：**只读，不改任何状态**（连 last_reason 都不碰）。
## UI 拿它决定置灰和 tooltip：
##     {ok: bool, reason: String, need: int, have: int, strength_ok: bool}
## 力量不足**不影响 ok**（04 §6：照穿，但该部位 ×0.6、移动 −10%），只把 strength_ok 置 false。
## reason 的码：ok="" / "not_bound" / "not_found" / "wrong_slot" / "no_stock" / "same_item"
func can_equip(soldier_id: String, slot: String, item_id: String) -> Dictionary:
	if not is_bound():
		return _pre(false, "not_bound", "还没 bind", 0, 0, false)
	var s := _find(soldier_id)
	if s.is_empty():
		return _pre(false, "not_found", "没有这个兵 %s" % soldier_id, 0, 0, false)
	var it: Dictionary = equipment.get_item(item_id)
	if it.is_empty():
		return _pre(false, "not_found", "没有这件装备 %s" % item_id, 0, 0, false)
	if not SLOTS.has(slot):
		return _pre(false, "wrong_slot", "没有这个槽 %s" % slot, 0, 0, false)

	var kind := str(it.get("kind", ""))
	var fits := false
	if WEAPON_SLOTS.has(slot):
		fits = kind == "weapon"
	else:
		fits = str(it.get("slot", "")) == slot
	if not fits:
		return _pre(false, "wrong_slot", "装备不能进这个槽（%s → %s）" % [item_id, slot], 0, 0, false)

	var have := int(equipment.check_strength(s).get("have", 0))
	var need := int(it.get("strength", 0))
	var strength_ok := have >= need

	# 已经穿着同一件：ok（幂等），但要告诉 UI 是"同一件"
	if str((equipment.get_in_slot(s, slot)).get("id", "")) == item_id:
		return _pre(true, "same_item", "该槽已穿这件", need, have, strength_ok)

	if int(inventory.count(item_id)) <= 0:
		return _pre(false, "no_stock", "库存没有这件", need, have, strength_ok)

	return _pre(true, "", "", need, have, strength_ok)


## 穿。先 `can_equip` 预检（为了给出稳定原因），再走 `inventory.equip_to`（原子，两本账一起改）。
## 失败时 `last_reason` = "码: 可读文本"；成功清空。
func equip(id: String, slot: String, item_id: String) -> bool:
	last_reason = ""
	var pre := can_equip(id, slot, item_id)
	if not bool(pre["ok"]):
		last_reason = str(pre["reason"])
		printerr("[roster] equip: %s" % last_reason)
		return false
	if str(pre["reason"]).begins_with("same_item"):
		return true          # 已经穿着，幂等成功
	var s := _find(id)
	if not bool(inventory.equip_to(s, slot, item_id, equipment)):
		last_reason = "internal: 库存侧失败（两本账已回滚）"
		return false
	return true


## 脱。失败时同样写 `last_reason`；成功清空。
func unequip(id: String, slot: String) -> bool:
	last_reason = ""
	if not is_bound():
		last_reason = _reason("not_bound", "还没 bind")
		printerr("[roster] unequip: %s" % last_reason)
		return false
	var s := _find(id)
	if s.is_empty():
		last_reason = _reason("not_found", "没有这个兵 %s" % id)
		printerr("[roster] unequip: %s" % last_reason)
		return false
	if not SLOTS.has(slot):
		last_reason = _reason("wrong_slot", "没有这个槽 %s" % slot)
		printerr("[roster] unequip: %s" % last_reason)
		return false
	if equipment.get_in_slot(s, slot).is_empty():
		last_reason = _reason("empty_slot", "这个槽没穿东西")
		printerr("[roster] unequip: %s" % last_reason)
		return false
	if not (inventory.equipped_by(id) as Dictionary).has(slot):
		last_reason = _reason("ledger_mismatch", "库存账上没有这件（两本账不一致，不硬来）")
		printerr("[roster] unequip: %s" % last_reason)
		return false
	if not bool(inventory.unequip_from(s, slot, equipment)):
		last_reason = _reason("internal", "库存侧失败（已回滚）")
		return false
	return true


# ---------------------------------------------------------------- 内部

func _reason(code: String, text: String) -> String:
	return "%s: %s" % [code, text]


## can_equip 的返回形状（统一在这里拼，UI 不用记字段顺序）。
func _pre(ok_: bool, code: String, text: String, need: int, have: int, strength_ok: bool) -> Dictionary:
	return {
		"ok": ok_,
		"reason": "" if code == "" else _reason(code, text),
		"code": code,
		"need": need,
		"have": have,
		"strength_ok": strength_ok,
	}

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
