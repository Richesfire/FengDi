extends SceneTree
## M2 面板调用序列演练 —— **假 UI**，headless 跑一遍崔画面板时会走的那条路。
##
## 目的：`roster.gd` 的接口在真面板之前先被按"列表 → 选人 → 换装 → 脱装 → 存档往返"用过一遍，
## 形状不对（缺字段 / 类型不是 int / 返回 null）就当场报错，而不是等崔画完才发现。
##
## 跑法：godot --headless --path game --script res://scripts/world/roster_flow_test.gd
##       （或 tools/test/roster_flow_test.ps1）
## 退出码 0 = 全过。**不改 roster.gd**，它只是被调用方。

const Roster := preload("res://scripts/world/roster.gd")
const Party := preload("res://scripts/world/party.gd")
const Equip := preload("res://scripts/world/equipment.gd")
const Inv := preload("res://scripts/world/inventory.gd")
const March := preload("res://scripts/world/march.gd")
const Econ := preload("res://scripts/world/economy.gd")
const Snap := preload("res://scripts/world/save_snapshot.gd")

const TROOPS := "res://data/generated/troops.json"
const PRICES := "res://data/generated/prices.json"

var fails := 0
var checks := 0

var party
var equip
var inv
var roster
var snap


func _initialize() -> void:
	print("[flow] 假 UI 演练开始")

	var ok_boot := _boot()
	if ok_boot:
		_step1_recruit()
		_step2_list()
		_step3_card()
		_step4_equip()
		_step5_unequip()
		_step6_snapshot()
		_step7_restore()
		_step8_list_again()
		_step9_rejections()

	print("")
	if fails == 0:
		print("[flow] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[flow] 失败 %d / %d" % [fails, checks])
		quit(1)


# ---------------------------------------------------------------- 断言工具

func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func fail(msg: String) -> void:
	checks += 1
	fails += 1
	printerr("  FAIL ", msg)


func tname(t: int) -> String:
	return type_string(t)


## 断言是字典、且带齐 keys；缺字段逐条报，不静默。
func need_dict(v: Variant, where: String, keys: Array) -> Dictionary:
	checks += 1
	if typeof(v) != TYPE_DICTIONARY:
		fails += 1
		printerr("  FAIL %s: 期望字典，实际 %s" % [where, tname(typeof(v))])
		return {}
	var d: Dictionary = v
	var missing: Array = []
	for k in keys:
		if not d.has(k):
			missing.append(str(k))
	if not missing.is_empty():
		fails += 1
		printerr("  FAIL %s: 缺字段 %s" % [where, ", ".join(missing)])
		return d
	print("  ok   ", where, " 字段齐全（", keys.size(), " 个）")
	return d


func need_array(v: Variant, where: String) -> Array:
	checks += 1
	if typeof(v) != TYPE_ARRAY:
		fails += 1
		printerr("  FAIL %s: 期望数组，实际 %s" % [where, tname(typeof(v))])
		return []
	print("  ok   ", where, " 是数组")
	return v


func need_type(v: Variant, t: int, where: String) -> bool:
	checks += 1
	if typeof(v) != t:
		fails += 1
		printerr("  FAIL %s: 期望 %s，实际 %s" % [where, tname(t), tname(typeof(v))])
		return false
	print("  ok   ", where, " 是 ", tname(t))
	return true


func need_int_range(v: Variant, lo: int, hi: int, where: String) -> bool:
	checks += 1
	if typeof(v) != TYPE_INT:
		fails += 1
		printerr("  FAIL %s: 期望 int，实际 %s" % [where, tname(typeof(v))])
		return false
	var n: int = v
	if n < lo or n > hi:
		fails += 1
		printerr("  FAIL %s: %d 不在 %d–%d" % [where, n, lo, hi])
		return false
	print("  ok   ", where, " = ", n, "（", lo, "–", hi, "）")
	return true


func need_str(v: Variant, where: String) -> bool:
	checks += 1
	if typeof(v) != TYPE_STRING or str(v).strip_edges() == "":
		fails += 1
		printerr("  FAIL %s: 期望非空字符串，实际 %s %s" % [where, tname(typeof(v)), str(v)])
		return false
	print("  ok   ", where, " 是非空字符串（", str(v), "）")
	return true


func need_bool(v: Variant, where: String) -> bool:
	checks += 1
	if typeof(v) != TYPE_BOOL:
		fails += 1
		printerr("  FAIL %s: 期望 bool，实际 %s" % [where, tname(typeof(v))])
		return false
	print("  ok   ", where, " 是 bool（", str(v), "）")
	return true


func need_float(v: Variant, where: String) -> bool:
	checks += 1
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		fails += 1
		printerr("  FAIL %s: 期望数值，实际 %s" % [where, tname(typeof(v))])
		return false
	print("  ok   ", where, " 是数值（", str(v), "）")
	return true


func j(v) -> String:
	return JSON.stringify(v)


## 数值归一：JSON 读回来的整数是浮点，逐字节比会假失败（T16 踩过）。
func _norm(v: Variant) -> Variant:
	var t := typeof(v)
	if t == TYPE_INT:
		return float(v)
	if t == TYPE_DICTIONARY:
		var src: Dictionary = v
		var out := {}
		for k in src.keys():
			out[k] = _norm(src[k])
		return out
	if t == TYPE_ARRAY:
		var arr: Array = v
		var out2: Array = []
		for x in arr:
			out2.append(_norm(x))
		return out2
	return v


func j_norm(v: Variant) -> String:
	return JSON.stringify(_norm(v))


# ---------------------------------------------------------------- 0. 起

func _boot() -> bool:
	party = Party.new()
	equip = Equip.new()
	inv = Inv.new()
	roster = Roster.new()
	snap = Snap.new()

	ok(bool(party.load_table(TROOPS)), "载入 troops.json")
	ok(bool(equip.load_tables()), "载入 equipment.json")
	ok(bool(inv.load_catalog()), "载入 inventory catalog")
	ok(bool(roster.bind(party, equip, inv)), "roster.bind(三本账)")
	if fails > 0:
		printerr("[flow] 起不来，后面没法演")
		return false
	return true


# ---------------------------------------------------------------- 1. 招 3 个兵

func _step1_recruit() -> void:
	print("")
	print("---- 1. 招 3 个兵 ----")
	party.gold = 2000
	party.command = 3          # 编制 10+9 = 19
	ok(roster.max_size() == 19, "编制 19（10 + 统御 3×3）")

	var a: Dictionary = party.add_soldier("qin_t1_01", 20)
	var b: Dictionary = party.add_soldier("qin_t3_02", 33)
	var c: Dictionary = party.add_soldier("qin_t1_02", 25)
	ok(not a.is_empty() and not b.is_empty() and not c.is_empty(), "三个人都招到了")
	ok(roster.party_size() == 3, "party_size = 3")
	ok(party.gold == 2000 - 30 - 50 - 30, "钱扣对：2000−30−50−30 = %d" % party.gold)
	ok(roster.avg_morale() > 0.0, "平均士气 %.1f" % roster.avg_morale())


# ---------------------------------------------------------------- 2. 列表

func _step2_list() -> void:
	print("")
	print("---- 2. 面板取列表 ----")
	var rows := need_array(roster.list_soldiers(), "list_soldiers()")
	ok(rows.size() == 3, "列表 3 行")
	var seen := {}
	for row in rows:
		var d := need_dict(row, "列表行", ["id", "name", "age", "tier", "morale", "worn", "strength_ok"])
		if d.is_empty():
			continue
		need_str(d["id"], "行.id")
		need_str(d["name"], "行.name")
		need_int_range(d["age"], 16, 70, "行.age")
		need_int_range(d["tier"], 1, 6, "行.tier")
		need_int_range(d["morale"], 0, 100, "行.morale")
		need_int_range(d["worn"], 0, 9, "行.worn")
		need_bool(d["strength_ok"], "行.strength_ok")
		seen[str(d["id"])] = true
	ok(seen.size() == 3, "三个 id 都不重复")
	ok(rows[0]["id"] != rows[1]["id"], "第 1、2 行不是同一个人")


# ---------------------------------------------------------------- 3. 选第 2 个

func _step3_card() -> void:
	print("")
	print("---- 3. 点第 2 行 ----")
	var rows: Array = roster.list_soldiers()
	var chosen := str(rows[1]["id"])
	ok(chosen == "s_0002", "选中的是 s_0002（%s）" % chosen)

	var card := need_dict(roster.soldier_card(chosen), "soldier_card(s_0002)",
		["id", "name", "age", "tier", "morale", "slots", "armor", "weight", "worn", "strength"])
	ok(str(card.get("id", "")) == chosen, "卡的 id 就是选中的那个")
	ok(int(card.get("age", 0)) == 33, "年龄 33")
	ok(int(card.get("tier", 0)) == 3, "阶位 3")

	var slots := need_dict(card.get("slots", null), "card.slots", ["头", "身", "肩", "手", "腿", "内衬", "武1", "武2", "武3", "武4"])
	for slot in slots.keys():
		var cell: Variant = slots[slot]
		ok(typeof(cell) == TYPE_DICTIONARY, "槽位 %s 是字典（空槽是 {}）" % str(slot))
		if typeof(cell) == TYPE_DICTIONARY and not (cell as Dictionary).is_empty():
			need_dict(cell, "槽位 %s 内容" % str(slot), ["id", "name", "need", "strength_ok", "durability"])

	var armor := need_dict(card.get("armor", null), "card.armor", ["head", "body", "leg"])
	for k in ["head", "body", "leg"]:
		need_float(armor[k], "armor.%s" % k)
	need_float(card.get("weight", null), "card.weight")
	need_int_range(card.get("worn", null), 0, 9, "card.worn")

	var st := need_dict(card.get("strength", null), "card.strength", ["have", "need", "ok", "short", "move_mult"])
	need_int_range(st.get("have", null), 0, 99, "strength.have")
	need_int_range(st.get("need", null), 0, 99, "strength.need")
	need_bool(st.get("ok", null), "strength.ok")
	need_array(st.get("short", null), "strength.short")
	need_float(st.get("move_mult", null), "strength.move_mult")


# ---------------------------------------------------------------- 4. 换装（头/身/武1）

func _step4_equip() -> void:
	print("")
	print("---- 4. 换头/身/武1 ----")
	var sid := "s_0002"
	inv.add_item("qin_helm_t1", 1)
	inv.add_item("qin_body_t4", 1)
	inv.add_item("w_sword_t1", 1)
	equip.set_strength(party.get_soldier(sid), 9)      # 面板上他"力 9"（札甲要 5）

	# UI 会先拿 can_equip 决定置灰 / tooltip
	var pre := need_dict(roster.can_equip(sid, "头", "qin_helm_t1"), "can_equip(头)",
		["ok", "reason", "need", "have", "strength_ok"])
	ok(bool(pre.get("ok", false)) and str(pre.get("reason", "x")) == "", "UI 预检：头能穿且 reason 空")
	ok(int(pre.get("need", -1)) == 0 and bool(pre.get("strength_ok", false)), "布巾不需力量")

	var r1: Variant = roster.equip(sid, "头", "qin_helm_t1")
	ok(typeof(r1) == TYPE_BOOL and bool(r1), "equip(头) 返回 bool true")
	var r2: Variant = roster.equip(sid, "身", "qin_body_t4")
	ok(typeof(r2) == TYPE_BOOL and bool(r2), "equip(身) 返回 bool true")
	var r3: Variant = roster.equip(sid, "武1", "w_sword_t1")
	ok(typeof(r3) == TYPE_BOOL and bool(r3), "equip(武1) 返回 bool true")
	ok(roster.last_reason == "", "三次成功之后 last_reason 清空")

	var same := need_dict(roster.can_equip(sid, "头", "qin_helm_t1"), "can_equip(已穿同一件)",
		["ok", "reason", "need", "have", "strength_ok"])
	ok(bool(same.get("ok", false)) and str(same.get("reason", "")).begins_with("same_item"),
		"已穿同一件再预检 → ok + same_item")

	var card := need_dict(roster.soldier_card(sid), "soldier_card（穿完之后）",
		["id", "name", "age", "tier", "morale", "slots", "armor", "weight", "worn", "strength"])
	var slots: Dictionary = card.get("slots", {})
	ok(str((slots.get("头", {}) as Dictionary).get("id", "")) == "qin_helm_t1", "槽位「头」= 布巾")
	ok(str((slots.get("身", {}) as Dictionary).get("id", "")) == "qin_body_t4", "槽位「身」= 札甲")
	ok(str((slots.get("武1", {}) as Dictionary).get("id", "")) == "w_sword_t1", "槽位「武1」= 刀")
	ok(str((slots.get("武2", {}) as Dictionary).get("id", "")) == "", "槽位「武2」还是空")
	ok(int(card.get("worn", 0)) == 3, "身上 3 件")

	var armor: Dictionary = card.get("armor", {})
	ok(absf(float(armor.get("head", 0.0)) - 4.0) < 0.001, "护头 4（布巾）")
	ok(absf(float(armor.get("body", 0.0)) - 32.0) < 0.001, "护身 32（不含肩甲，力 9 够）")
	ok(absf(float(card.get("weight", 0.0)) - (0.25 + 2.92 + 1.5)) < 0.01,
		"负重 0.25+2.92+1.5 = 4.67（实际 %s）" % str(card.get("weight")))
	var st: Dictionary = card.get("strength", {})
	ok(bool(st.get("ok", false)), "力量够（have 9 ≥ need 5）")
	ok(int(st.get("need", 0)) == 5, "需求力量 5")

	var summary := need_dict(roster.inventory_summary(), "inventory_summary", ["kinds", "free", "worn", "total"])
	ok(int(summary.get("worn", 0)) == 3, "库存概览：身上 3 件")
	ok(int(summary.get("free", 0)) == 0, "可分配 0（三件都用上了）")
	ok(int(summary.get("total", 0)) == 3, "总数 3")

	var avail := need_array(roster.available_items("头"), "available_items(头)")
	ok(avail.is_empty(), "「头」已经没有可穿的了（唯一一件在身上）")
	var avail_w := need_array(roster.available_items("武1"), "available_items(武1)")
	ok(avail_w.is_empty(), "「武1」也没有了")


# ---------------------------------------------------------------- 5. 脱一件

func _step5_unequip() -> void:
	print("")
	print("---- 5. 脱掉身甲 ----")
	var sid := "s_0002"
	var r: Variant = roster.unequip(sid, "身")
	ok(typeof(r) == TYPE_BOOL and bool(r), "unequip(身) 返回 bool true")

	var card := need_dict(roster.soldier_card(sid), "soldier_card（脱完）",
		["id", "name", "age", "tier", "morale", "slots", "armor", "weight", "worn", "strength"])
	var slots: Dictionary = card.get("slots", {})
	ok(str((slots.get("身", {}) as Dictionary).get("id", "")) == "", "「身」空了")
	ok(int(card.get("worn", 0)) == 2, "身上还剩 2 件")
	ok(absf(float((card.get("armor", {}) as Dictionary).get("body", 0.0))) < 0.001, "护身回到 0")
	ok(absf(float(card.get("weight", 0.0)) - (0.25 + 1.5)) < 0.01, "负重 0.25+1.5 = 1.75")

	var summary := need_dict(roster.inventory_summary(), "inventory_summary（脱完）", ["kinds", "free", "worn", "total"])
	ok(int(summary.get("free", 0)) == 1, "可分配 1 件（札甲回库）")
	ok(int(summary.get("worn", 0)) == 2, "身上 2 件")
	ok(int(summary.get("total", 0)) == 3, "总数仍 3")

	var avail := need_array(roster.available_items("身"), "available_items(身)（脱完）")
	ok(avail.size() == 1, "「身」又能看到 1 种可穿")
	if avail.size() == 1:
		var row := need_dict(avail[0], "可穿行", ["id", "name", "count", "weight", "need"])
		ok(str(row.get("id", "")) == "qin_body_t4", "就是那件札甲")
		ok(int(row.get("count", 0)) == 1, "有 1 件")


# ---------------------------------------------------------------- 6. 存档快照

func _step6_snapshot() -> void:
	print("")
	print("---- 6. 存档快照 ----")
	var m := March.new()
	var ec := Econ.new()
	ec.load_prices(PRICES)
	ec.gold = 777
	var d: Variant = snap.snapshot(party, equip, inv, m, ec)
	var s := need_dict(d, "snapshot()", ["v", "party", "equipment", "inventory", "march", "economy"])
	need_int_range(s.get("v", null), 1, 99, "snapshot.v")
	for k in ["party", "equipment", "inventory", "march", "economy"]:
		ok(typeof(s.get(k, null)) == TYPE_DICTIONARY, "snapshot.%s 是字典" % k)
	var txt := j(d)
	ok(JSON.parse_string(txt) != null, "整个快照能 JSON 往返")

	# 记下"存档前"的界面数据，restore 后要逐字节对上
	_party_before = j(party.to_dict())
	_list_before = j(roster.list_soldiers())
	_card_before = j(roster.soldier_card("s_0002"))
	_sum_before = j(roster.inventory_summary())
	_snap_json = txt
	ok(_list_before.length() > 10, "记下列表快照（%d 字节）" % _list_before.length())


var _party_before := ""
var _list_before := ""
var _card_before := ""
var _sum_before := ""
var _snap_json := ""


# ---------------------------------------------------------------- 7. 乱改，再 restore

func _step7_restore() -> void:
	print("")
	print("---- 7. 乱改一气，再 restore ----")
	party.add_soldier("qin_t6_01", 30)        # 多一个人
	inv.add_item("qin_helm_t6", 5)            # 多五顶头盔
	roster.equip("s_0001", "头", "qin_helm_t1")   # 抢走 s_0002 之外那件？库存没有，会被拒
	ok(roster.party_size() == 4, "（已改乱：4 个人）")
	ok(j(roster.list_soldiers()) != _list_before, "（已改乱：列表变了）")

	var m := March.new()
	var ec := Econ.new()
	ec.load_prices(PRICES)
	var ok_restore: Variant = snap.restore(JSON.parse_string(_snap_json), party, equip, inv, m, ec)
	ok(typeof(ok_restore) == TYPE_BOOL and bool(ok_restore), "restore 返回 bool true")

	ok(roster.party_size() == 3, "人数恢复成 3")
	ok(j_norm(party.to_dict()) == j_norm(JSON.parse_string(_party_before)), "party 数据一致（JSON 读回整数变浮点，按数值归一比）")
	ok(j(roster.list_soldiers()) == _list_before, "列表恢复后一字不差")
	ok(j(roster.soldier_card("s_0002")) == _card_before, "s_0002 的卡恢复后一字不差")
	ok(j(roster.inventory_summary()) == _sum_before, "库存概览恢复后一字不差")


# ---------------------------------------------------------------- 8. 再取列表

func _step8_list_again() -> void:
	print("")
	print("---- 8. 面板再取一次列表 ----")
	var rows := need_array(roster.list_soldiers(), "list_soldiers()（restore 之后）")
	ok(rows.size() == 3, "还是 3 行")
	ok(j(rows) == _list_before, "逐字节和 restore 之前一样")
	for row in rows:
		var d := need_dict(row, "列表行（恢复后）", ["id", "name", "age", "tier", "morale", "worn", "strength_ok"])
		need_int_range(d.get("worn", null), 0, 9, "恢复后 worn")

	var card := need_dict(roster.soldier_card("s_0002"), "soldier_card（恢复后）",
		["id", "name", "age", "tier", "morale", "slots", "armor", "weight", "worn", "strength"])
	var slots: Dictionary = card.get("slots", {})
	ok(str((slots.get("头", {}) as Dictionary).get("id", "")) == "qin_helm_t1", "恢复后「头」还穿着")
	ok(str((slots.get("武1", {}) as Dictionary).get("id", "")) == "w_sword_t1", "恢复后「武1」还穿着")
	ok(int(card.get("worn", 0)) == 2, "恢复后身上 2 件（身甲已脱）")


# ---------------------------------------------------------------- 9. 拒绝路径

func _step9_rejections() -> void:
	print("")
	print("---- 9. 错误输入不能静默 ----")
	var sid := "s_0002"
	var pre_ns := need_dict(roster.can_equip(sid, "身", "qin_body_t6"), "can_equip(没货)",
		["ok", "reason", "need", "have", "strength_ok"])
	ok(not bool(pre_ns.get("ok", true)) and str(pre_ns.get("reason", "")).begins_with("no_stock"),
		"预检没货 → no_stock")

	var r1: Variant = roster.equip(sid, "腰", "qin_helm_t1")
	ok(typeof(r1) == TYPE_BOOL and not bool(r1), "坏槽位 → bool false（不是 null）")
	ok(roster.last_reason.begins_with("wrong_slot: "), "last_reason = wrong_slot（%s）" % roster.last_reason)
	var r2: Variant = roster.equip("s_9999", "头", "qin_helm_t1")
	ok(typeof(r2) == TYPE_BOOL and not bool(r2), "坏兵 id → bool false")
	ok(roster.last_reason.begins_with("not_found: "), "last_reason = not_found（%s）" % roster.last_reason)
	var r3: Variant = roster.equip(sid, "头", "没有这件")
	ok(typeof(r3) == TYPE_BOOL and not bool(r3), "坏装备 id → bool false")
	var r4: Variant = roster.unequip(sid, "腿")
	ok(typeof(r4) == TYPE_BOOL and not bool(r4), "空槽 → bool false")
	ok(roster.last_reason.begins_with("empty_slot: "), "last_reason = empty_slot（%s）" % roster.last_reason)
	var card: Variant = roster.soldier_card("s_9999")
	ok(typeof(card) == TYPE_DICTIONARY and (card as Dictionary).is_empty(), "坏兵 id 的卡 → 空字典（不是 null）")
	var avail: Variant = roster.available_items("腰")
	ok(typeof(avail) == TYPE_ARRAY and (avail as Array).is_empty(), "坏槽位的可穿 → 空数组")
	ok(roster.party_size() == 3, "以上失败都没动人（还是 3 个）")
	ok(j(roster.list_soldiers()) == _list_before, "以上失败都没动列表")
