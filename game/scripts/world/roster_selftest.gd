extends SceneTree
## roster.gd 的 headless 自检（T18 验收第 1 条：≥40 项）。
## 跑法：godot --headless --path game --script res://scripts/world/roster_selftest.gd
##       （或 tools/test/roster_selftest.ps1，它顺带跑六个回归 + 主存档版本与字段）
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const Roster := preload("res://scripts/world/roster.gd")
const Party := preload("res://scripts/world/party.gd")
const Equip := preload("res://scripts/world/equipment.gd")
const Inv := preload("res://scripts/world/inventory.gd")
const TROOPS := "res://data/generated/troops.json"

## 假库存：只为逼出 roster 的 "internal" 码（防御分支）。只实现 roster 用到的那几个方法。
class DeadInventory extends RefCounted:
	func count(_item_id: String) -> int:
		return 1

	func equipped_by(_soldier_id: String) -> Dictionary:
		return {}

	func equip_to(_soldier, _slot: String, _item_id: String, _equipment) -> bool:
		return false

	func unequip_from(_soldier, _slot: String, _equipment) -> bool:
		return false

	func list() -> Array:
		return []


var fails := 0
var checks := 0

var party
var equip
var inv
var roster


func _initialize() -> void:
	print("[roster-selftest] 开始")

	_signature()
	_bind()
	_lists()
	_cards()
	_equip_flow()
	_share_and_block()
	_unequip_flow()
	_available()
	_summary()
	_no_side_effects()
	_precheck()
	_reasons()

	print("")
	if fails == 0:
		print("[roster-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[roster-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func world() -> void:
	party = Party.new()
	party.load_table(TROOPS)
	party.gold = 5000
	party.command = 5           # 编制 25
	party.add_soldier("qin_t1_01", 20)
	party.add_soldier("qin_t3_02", 33)
	equip = Equip.new()
	equip.load_tables()
	inv = Inv.new()
	inv.load_catalog()
	roster = Roster.new()


# 1) 接口
func _signature() -> void:
	var r := Roster.new()
	for fn in ["list_soldiers", "soldier_card", "equip", "unequip", "available_items",
			"inventory_summary", "party_size", "max_size", "avg_morale"]:
		ok(r.has_method(fn), "有接口 %s" % fn)
	ok(r.has_method("bind"), "有 bind（扩展，给 UI 接管三本账）")
	ok(not bool(r.bind(null, null, null)), "bind 传空 → false")


# 2) bind 之前不炸
func _bind() -> void:
	var r := Roster.new()
	ok(r.party_size() == 0 and r.max_size() == 0 and near_zero(r.avg_morale()), "没 bind 时数字是 0，不炸")
	ok(r.list_soldiers().is_empty(), "没 bind 时列表是空")
	ok(r.soldier_card("s_0001").is_empty(), "没 bind 时详情是空")
	ok(not bool(r.equip("s_0001", "身", "qin_body_t4")), "没 bind 时穿不上")

	world()
	ok(bool(roster.bind(party, equip, inv)), "bind 三本账成功")
	ok(roster.is_bound(), "is_bound = true")


func near_zero(f: float) -> bool:
	return absf(f) < 0.0001


func j(v) -> String:
	return JSON.stringify(v)


# 3) 列表
func _lists() -> void:
	ok(roster.party_size() == 2, "party_size = 2")
	ok(roster.max_size() == 25, "max_size = 25（10+统御 5×3）")
	ok(roster.avg_morale() > 0.0, "avg_morale > 0（%.1f）" % roster.avg_morale())

	var rows: Array = roster.list_soldiers()
	ok(rows.size() == 2, "列表 2 行")
	var r0: Dictionary = rows[0]
	for k in ["id", "name", "age", "tier", "morale", "worn", "strength_ok"]:
		ok(r0.has(k), "列表行有 %s" % k)
	ok(str(r0["name"]) != "", "列表行有名字（%s）" % str(r0["name"]))
	ok(int(r0["age"]) == 20, "年龄 20")
	ok(int(r0["tier"]) == 1, "阶位 1")
	ok(int(r0["worn"]) == 0, "还没穿东西")
	ok(bool(r0["strength_ok"]), "没穿东西时力量算够")
	ok(int(rows[1]["tier"]) == 3, "第二个是 T3")


# 4) 详情卡
func _cards() -> void:
	var c: Dictionary = roster.soldier_card("s_0001")
	ok(not c.is_empty(), "取得到 s_0001 的卡")
	for k in ["id", "name", "age", "tier", "morale", "slots", "armor", "weight", "worn", "strength"]:
		ok(c.has(k), "卡上有 %s" % k)
	ok((c["slots"] as Dictionary).size() == 10, "十个槽位（六护甲 + 四武器）")
	for slot in ["头", "身", "肩", "手", "腿", "内衬", "武1", "武2", "武3", "武4"]:
		ok((c["slots"] as Dictionary).has(slot), "槽位 %s 在" % slot)
	ok(float(c["weight"]) == 0.0, "没穿东西负重 0")
	ok(float((c["armor"] as Dictionary)["body"]) == 0.0, "没穿东西护身 0")
	ok(int((c["strength"] as Dictionary)["have"]) == 0, "青龙·力 0（还没接属性系统）")
	ok(bool((c["strength"] as Dictionary)["ok"]), "没需求时力量算满足")
	ok(roster.soldier_card("不在队伍里").is_empty(), "不存在的兵 → {}")


# 5) 换装：穿
func _equip_flow() -> void:
	inv.add_item("qin_helm_t1", 1)
	inv.add_item("qin_body_t4", 1)
	ok(bool(roster.equip("s_0001", "头", "qin_helm_t1")), "穿布巾成功")
	ok(inv.count("qin_helm_t1") == 0, "库存扣了（1 → 0）")

	var c: Dictionary = roster.soldier_card("s_0001")
	ok(str((c["slots"] as Dictionary)["头"].get("id", "")) == "qin_helm_t1", "卡上「头」有布巾")
	ok(float((c["armor"] as Dictionary)["head"]) == 4.0, "护头变成 4（布巾）")
	ok(absf(float(c["weight"]) - 0.25) < 0.001, "负重 0.25")
	ok(int(c["worn"]) == 1, "穿了 1 件")

	# 力量不足：s_0002 的力是 0，札甲要 5
	ok(bool(roster.equip("s_0002", "身", "qin_body_t4")), "力量不足**也让你穿**（04 §6：照穿但吃罚）")
	var c2: Dictionary = roster.soldier_card("s_0002")
	ok(not bool((c2["strength"] as Dictionary)["ok"]), "卡上标了「力量不足」")
	ok((c2["strength"] as Dictionary)["short"] == ["身"], "标出哪个槽不够：%s" % str((c2["strength"] as Dictionary)["short"]))
	ok(absf(float((c2["strength"] as Dictionary)["move_mult"]) - 0.9) < 0.001, "移动 −10%（0.9）")
	ok(absf(float((c2["armor"] as Dictionary)["body"]) - 19.2) < 0.001,
		"护身受罚 32×0.6 = 19.2（实际 %s）" % str((c2["armor"] as Dictionary)["body"]))

	# 接上力量之后应该恢复正常
	equip.set_strength(party.get_soldier("s_0002"), 9)
	var c3: Dictionary = roster.soldier_card("s_0002")
	ok(bool((c3["strength"] as Dictionary)["ok"]), "给了力量 9 之后 ok")
	ok(absf(float((c3["armor"] as Dictionary)["body"]) - 32.0) < 0.001, "护身恢复 32（实际 %s）" % str((c3["armor"] as Dictionary)["body"]))


# 6) 两个兵不能穿同一件 + 没货被拒
func _share_and_block() -> void:
	ok(not bool(roster.equip("s_0001", "身", "qin_body_t4")), "s_0001 抢 s_0002 身上那件 → 被拒")
	var c: Dictionary = roster.soldier_card("s_0001")
	ok(str((c["slots"] as Dictionary)["身"].get("id", "")) == "", "s_0001 的「身」还是空的")

	ok(not bool(roster.equip("s_0001", "身", "qin_body_t6")), "库存没有 T6 → 被拒")
	ok(inv.count("qin_body_t6") == 0, "库存没变负")
	ok(not bool(roster.equip("s_0001", "腰", "qin_helm_t1")), "没有的槽位 → 被拒")
	ok(not bool(roster.equip("s_0001", "身", "没有这个装备")), "不认识的装备 → 被拒")
	ok(not bool(roster.equip("不存在的兵", "身", "qin_body_t4")), "不存在的兵 → 被拒")
	ok(not bool(roster.equip("s_0001", "头", "qin_body_t4")), "身甲进头 → 被拒")


# 7) 脱装
func _unequip_flow() -> void:
	ok(bool(roster.unequip("s_0002", "身")), "s_0002 脱掉札甲")
	ok(inv.count("qin_body_t4") == 1, "札甲回到库存 1 件")
	var c: Dictionary = roster.soldier_card("s_0002")
	ok(str((c["slots"] as Dictionary)["身"].get("id", "")) == "", "卡上「身」空了")
	ok(float((c["armor"] as Dictionary)["body"]) == 0.0, "护身回到 0")
	ok(not bool(roster.unequip("s_0002", "身")), "再脱一次 → 失败")
	ok(not bool(roster.unequip("s_0001", "腿")), "空槽 → 失败")
	ok(not bool(roster.unequip("不存在的兵", "身")), "不存在的兵 → 失败")

	# 脱完还能被别人穿（库存真的回来了）
	ok(bool(roster.equip("s_0001", "身", "qin_body_t4")), "s_0001 现在能穿那件札甲")
	ok(inv.count("qin_body_t4") == 0, "又回到 0")


# 8) available_items
func _available() -> void:
	inv.add_item("qin_helm_t4", 2)
	inv.add_item("qin_boot_t4", 1)
	inv.add_item("w_sword_t1", 3)
	inv.add_item("w_bow_t1", 1)

	var heads: Array = roster.available_items("头")
	ok(heads.size() == 1, "「头」可穿 1 种（T4 头盔，T1 那顶穿在 s_0001 身上了）")
	ok(str(heads[0]["id"]) == "qin_helm_t4", "就是 qin_helm_t4")
	ok(int(heads[0]["count"]) == 2, "有 2 件")
	ok(int(heads[0]["need"]) == 0, "需求力量 0")

	var bodies: Array = roster.available_items("身")
	ok(bodies.is_empty(), "「身」的可穿清单是空的（唯一那件穿在 s_0001 身上）")

	var legs: Array = roster.available_items("腿")
	ok(legs.size() == 1 and str(legs[0]["id"]) == "qin_boot_t4", "「腿」只有靴子")

	var w1: Array = roster.available_items("武1")
	ok(w1.size() == 2, "「武1」可穿 2 种武器")
	var ids := {}
	for row in w1:
		ids[str(row["id"])] = true
	ok(ids.has("w_sword_t1") and ids.has("w_bow_t1"), "刀和弓都在")
	ok(not ids.has("qin_helm_t4"), "护甲不会出现在武器位")

	ok(roster.available_items("腰").is_empty(), "没有的槽位 → 空清单")


# 9) 库存概览
func _summary() -> void:
	var s: Dictionary = roster.inventory_summary()
	for k in ["kinds", "free", "worn", "total"]:
		ok(s.has(k), "概览有 %s" % k)
	ok(int(s["worn"]) == 2, "身上穿着 2 件（s_0001 头 + 身）")
	ok(int(s["free"]) == 2 + 1 + 3 + 1, "能分配 7 件（头盔2+靴1+刀3+弓1）")
	ok(int(s["total"]) == int(s["free"]) + int(s["worn"]), "总数 = 可分配 + 身上")

	roster.unequip("s_0001", "身")
	var s2: Dictionary = roster.inventory_summary()
	ok(int(s2["worn"]) == 1, "脱一件后身上 1 件")
	ok(int(s2["free"]) == int(s["free"]) + 1, "可分配 +1")
	ok(int(s2["total"]) == int(s["total"]), "总数不变（东西没凭空多/少）")


# 10) 门面不该动队伍本身
func _no_side_effects() -> void:
	ok(roster.party_size() == 2, "人数没变（穿脱不增减人）")
	ok(roster.max_size() == 25, "编制没变")
	ok(roster.avg_morale() > 0.0, "士气没被清零")
	ok(party.count() == 2, "party.count() 一致")
	ok(party.max_size() == 25, "party.max_size() 一致")

# 11) can_equip 预检：只读、给 UI 置灰用
func _precheck() -> void:
	print("")
	print("---- can_equip 预检 ----")
	var unbound := Roster.new()
	var p0: Dictionary = unbound.can_equip("s_0001", "头", "qin_helm_t1")
	ok(not bool(p0["ok"]) and str(p0["reason"]).begins_with("not_bound"), "没 bind → not_bound")

	world()
	ok(bool(roster.bind(party, equip, inv)), "（这一段重新 bind）")
	inv.add_item("qin_helm_t1", 1)
	var pre: Dictionary = roster.can_equip("s_0001", "头", "qin_helm_t1")
	for k in ["ok", "reason", "need", "have", "strength_ok"]:
		ok(pre.has(k), "can_equip 返回有 %s" % k)
	ok(typeof(pre["ok"]) == TYPE_BOOL, "ok 是 bool")
	ok(typeof(pre["reason"]) == TYPE_STRING, "reason 是 String")
	ok(typeof(pre["need"]) == TYPE_INT, "need 是 int")
	ok(typeof(pre["have"]) == TYPE_INT, "have 是 int")
	ok(typeof(pre["strength_ok"]) == TYPE_BOOL, "strength_ok 是 bool")
	ok(bool(pre["ok"]) and str(pre["reason"]) == "", "有货 + 空槽 → ok，reason 空")
	ok(int(pre["need"]) == 0 and bool(pre["strength_ok"]), "布巾不需力量，strength_ok true")

	# 预检是只读的：调完什么都不许变
	var stock_before := j(inv.to_dict())
	var party_before := j(party.to_dict())
	for i in 3:
		roster.can_equip("s_0001", "头", "qin_helm_t1")
	ok(j(inv.to_dict()) == stock_before and j(party.to_dict()) == party_before, "预检不改库存、不改队伍")
	ok(roster.last_reason == "", "预检也不碰 last_reason")

	var pre_no: Dictionary = roster.can_equip("s_0001", "身", "qin_body_t6")
	ok(not bool(pre_no["ok"]) and str(pre_no["reason"]).begins_with("no_stock"), "没货 → no_stock")
	ok(int(pre_no["need"]) == 9 and not bool(pre_no["strength_ok"]),
		"顺便报 need 9（T6 札甲）/ strength_ok false（力 0）")

	var pre_ws: Dictionary = roster.can_equip("s_0001", "头", "qin_body_t4")
	ok(not bool(pre_ws["ok"]) and str(pre_ws["reason"]).begins_with("wrong_slot"), "身甲进头 → wrong_slot")
	var pre_ws2: Dictionary = roster.can_equip("s_0001", "腰", "qin_body_t4")
	ok(not bool(pre_ws2["ok"]) and str(pre_ws2["reason"]).begins_with("wrong_slot"), "没有的槽 → wrong_slot")
	var pre_nf: Dictionary = roster.can_equip("s_9999", "头", "qin_helm_t1")
	ok(not bool(pre_nf["ok"]) and str(pre_nf["reason"]).begins_with("not_found"), "坏兵 → not_found")
	var pre_nf2: Dictionary = roster.can_equip("s_0001", "头", "没有这件")
	ok(not bool(pre_nf2["ok"]) and str(pre_nf2["reason"]).begins_with("not_found"), "坏装备 → not_found")

	# 已穿同一件：ok（幂等），但 reason 告诉 UI 是"同一件"
	ok(bool(roster.equip("s_0001", "头", "qin_helm_t1")), "先穿上")
	var pre_same: Dictionary = roster.can_equip("s_0001", "头", "qin_helm_t1")
	ok(bool(pre_same["ok"]) and str(pre_same["reason"]).begins_with("same_item"), "已穿这件 → ok + same_item")

	# 力量不足：ok 仍 true（04 §6 照穿打折），strength_ok false
	inv.add_item("qin_body_t4", 1)
	var pre_str: Dictionary = roster.can_equip("s_0001", "身", "qin_body_t4")
	ok(bool(pre_str["ok"]), "力量不足也 ok（照穿）")
	ok(not bool(pre_str["strength_ok"]), "但 strength_ok = false")
	ok(int(pre_str["need"]) == 5 and int(pre_str["have"]) == 0, "need 5 / have 0")

	# 武器：武位可以，护甲槽不行
	inv.add_item("w_sword_t1", 1)
	var pre_w: Dictionary = roster.can_equip("s_0001", "武1", "w_sword_t1")
	ok(bool(pre_w["ok"]), "武器进武1 → ok")
	var pre_w2: Dictionary = roster.can_equip("s_0001", "头", "w_sword_t1")
	ok(not bool(pre_w2["ok"]) and str(pre_w2["reason"]).begins_with("wrong_slot"), "武器进头 → wrong_slot")


# 12) last_reason：每个码都要出现过
func _reasons() -> void:
	print("")
	print("---- last_reason 代码 ----")
	world()
	ok(bool(roster.bind(party, equip, inv)), "（这一段重新 bind）")
	inv.add_item("qin_helm_t1", 1)
	inv.add_item("qin_body_t4", 1)

	ok(roster.last_reason == "", "一开始是空的")
	ok(typeof(roster.last_reason) == TYPE_STRING, "last_reason 是 String")

	ok(bool(roster.equip("s_0001", "头", "qin_helm_t1")), "成功穿一件")
	ok(roster.last_reason == "", "成功后 last_reason 清空")

	ok(not bool(roster.equip("s_0001", "身", "qin_body_t6")), "穿没货的 T6 → 失败")
	ok(roster.last_reason.begins_with("no_stock: "), "码是 no_stock（%s）" % roster.last_reason)

	ok(not bool(roster.equip("s_9999", "头", "qin_helm_t1")), "坏兵 → 失败")
	ok(roster.last_reason.begins_with("not_found: "), "码是 not_found（%s）" % roster.last_reason)

	ok(not bool(roster.equip("s_0001", "头", "没有这件")), "坏装备 → 失败")
	ok(roster.last_reason.begins_with("not_found: "), "码还是 not_found（%s）" % roster.last_reason)

	ok(not bool(roster.equip("s_0001", "头", "qin_body_t4")), "身甲进头 → 失败")
	ok(roster.last_reason.begins_with("wrong_slot: "), "码是 wrong_slot（%s）" % roster.last_reason)

	ok(not bool(roster.equip("s_0001", "腰", "qin_body_t4")), "没有的槽 → 失败")
	ok(roster.last_reason.begins_with("wrong_slot: "), "码还是 wrong_slot（%s）" % roster.last_reason)

	ok(not bool(roster.unequip("s_0001", "腿")), "脱空槽 → 失败")
	ok(roster.last_reason.begins_with("empty_slot: "), "码是 empty_slot（%s）" % roster.last_reason)

	ok(not bool(roster.unequip("s_9999", "头")), "脱坏兵 → 失败")
	ok(roster.last_reason.begins_with("not_found: "), "码是 not_found（%s）" % roster.last_reason)

	ok(not bool(roster.unequip("s_0001", "腰")), "脱坏槽 → 失败")
	ok(roster.last_reason.begins_with("wrong_slot: "), "码是 wrong_slot（%s）" % roster.last_reason)

	# 两本账不一致：绕过 roster 直接把装备穿上，库存账不知道
	var s2: Dictionary = party.get_soldier("s_0002")
	equip.equip(s2, "身", "qin_body_t4")
	var stock_before := j(inv.to_dict())
	ok(not bool(roster.unequip("s_0002", "身")), "库存账没有这件 → 不硬来")
	ok(roster.last_reason.begins_with("ledger_mismatch: "), "码是 ledger_mismatch（%s）" % roster.last_reason)
	ok(j(inv.to_dict()) == stock_before, "失败不动库存账")
	ok(str(equip.get_in_slot(s2, "身").get("id", "")) == "qin_body_t4", "也不脱装备（宁可报错）")

	# 失败之后再成功，要清空
	ok(bool(roster.equip("s_0002", "身", "qin_body_t4")), "同一个兵走正规路径穿同一件（已穿 → 幂等成功）")
	ok(roster.last_reason == "", "成功后 last_reason 再次清空")

	# internal 码：库存侧"预检过了但写入失败"（防御分支），用假库存逼出来
	var dead := Roster.new()
	dead.bind(party, equip, DeadInventory.new())
	inv.add_item("qin_helm_t4", 1)
	var r3: bool = dead.equip("s_0001", "头", "qin_helm_t4")
	ok(not r3, "假库存写入失败 → equip 返回 false")
	ok(dead.last_reason.begins_with("internal: "), "码是 internal（%s）" % dead.last_reason)