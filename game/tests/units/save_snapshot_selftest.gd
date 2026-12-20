extends SceneTree
## 存档测试 inventory 的两本账原子操作（equip_to / unequip_from）+ 五模块快照（save_snapshot）。
## 跑法：godot --headless --path game --script res://tests/units/save_snapshot_selftest.gd
## 全组验证见 python tools/verify.py --units
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const Inv := preload("res://scripts/items/inventory.gd")
const Equip := preload("res://scripts/items/equipment.gd")
const Party := preload("res://scripts/army/party.gd")
const March := preload("res://scripts/army/march.gd")
const Econ := preload("res://scripts/items/economy.gd")
const Snap := preload("res://scripts/core/save_snapshot.gd")

const TROOPS := "res://data/generated/troops.json"
const PRICES := "res://data/generated/prices.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[snap-selftest] 开始")

	_signature()
	_equip_success()
	_equip_duplicate()
	_equip_fail()
	_equip_rollback()
	_unequip()
	_snapshot_shape()
	_restore_roundtrip()
	_restore_bad()
	_march_state()

	print("")
	if fails == 0:
		print("[snap-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[snap-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func inv_fresh() -> RefCounted:
	var i := Inv.new()
	i.load_catalog()
	return i


func eq_fresh() -> RefCounted:
	var e := Equip.new()
	e.load_tables()
	return e


func soldier(id: String) -> Dictionary:
	return {"id": id, "name": "试兵" + id, "age": 20, "tier": 4, "morale": 60,
		"skills": {}, "equip": {}}


func j(v) -> String:
	return JSON.stringify(v)


# 1) 签名
func _signature() -> void:
	var i := Inv.new()
	ok(i.has_method("equip_to"), "inventory 有 equip_to（T16 新增）")
	ok(i.has_method("unequip_from"), "inventory 有 unequip_from（T16 新增）")
	var s := Snap.new()
	ok(s.has_method("snapshot"), "save_snapshot 有 snapshot")
	ok(s.has_method("restore"), "save_snapshot 有 restore")
	ok(s.is_snapshot({"v": 1, "party": {}, "economy": {}, "inventory": {}}), "is_snapshot 认三个模块的快照")
	ok(not s.is_snapshot({}), "空字典不算快照")


# 2) equip_to 成功：两本账一起变
func _equip_success() -> void:
	var inv = inv_fresh()
	var eq = eq_fresh()
	var s := soldier("s_1")
	inv.add_item("qin_body_t4", 1)
	ok(bool(inv.equip_to(s, "身", "qin_body_t4", eq)), "equip_to 成功")
	ok(str(eq.get_in_slot(s, "身").get("id", "")) == "qin_body_t4", "装备账：身上是札甲")
	ok(inv.count("qin_body_t4") == 0, "库存账：可分配数归 0")
	ok(inv.equipped_by("s_1").get("身", "") == "qin_body_t4", "库存账：记着 s_1 穿着")
	ok(int(s["equip"]["_dur"]["qin_body_t4"]) == 100, "耐久也是新装的 100")

	# 第二件给同一个人另一格？（甲只能进身，这里换成头盔 + 靴子）
	inv.add_item("qin_helm_t4", 1)
	ok(bool(inv.equip_to(s, "头", "qin_helm_t4", eq)), "再穿一顶头盔")
	ok(inv.equipped_by("s_1").size() == 2, "s_1 身上两格")
	ok(inv.total("qin_body_t4") == 1 and inv.count("qin_body_t4") == 0, "札甲总数 1、可分配 0")


# 3) 重复穿：幂等，不重复扣
func _equip_duplicate() -> void:
	var inv = inv_fresh()
	var eq = eq_fresh()
	var s := soldier("s_1")
	inv.add_item("qin_body_t4", 1)
	inv.equip_to(s, "身", "qin_body_t4", eq)
	eq.durability_tick(s, 5)
	var dur_before: int = eq.durability(s, "身")
	ok(bool(inv.equip_to(s, "身", "qin_body_t4", eq)), "同一件再穿一次 → 成功（幂等）")
	ok(inv.count("qin_body_t4") == 0, "没有把库存扣成负数")
	ok(inv.total("qin_body_t4") == 1, "总数还是 1")
	ok(eq.durability(s, "身") == dur_before, "耐久没被重置（%d）" % dur_before)


# 4) 失败：库存没货 → 两本账都不动
func _equip_fail() -> void:
	var inv = inv_fresh()
	var eq = eq_fresh()
	var a := soldier("s_1")
	var b := soldier("s_2")
	inv.add_item("qin_body_t4", 1)
	inv.equip_to(a, "身", "qin_body_t4", eq)
	ok(not bool(inv.equip_to(b, "身", "qin_body_t4", eq)), "B 抢同一件 → 失败")
	ok(b.get("equip", {}).is_empty(), "B 的装备账没被改（回滚干净）")
	ok(not b.has("equip") or not b["equip"].has("_dur"), "B 没有留下 _dur 残渣")
	ok(inv.count("qin_body_t4") == 0, "库存没多也没少")
	ok(str(eq.get_in_slot(a, "身").get("id", "")) == "qin_body_t4", "A 的那件还在")

	# 槽位不对
	inv.add_item("qin_helm_t4", 1)
	var c := soldier("s_3")
	ok(not bool(inv.equip_to(c, "身", "qin_helm_t4", eq)), "头盔穿到「身」→ 失败")
	ok(c["equip"].is_empty(), "C 的装备账不变")
	ok(inv.count("qin_helm_t4") == 1, "头盔还在库存（没被吃掉）")

	# 不认识的装备
	ok(not bool(inv.equip_to(c, "头", "没有这个", eq)), "不认识的装备 → 失败")
	ok(not bool(inv.equip_to(c, "", "qin_helm_t4", eq)), "槽位空 → 失败")
	ok(not bool(inv.equip_to(c, "头", "qin_helm_t4", null)), "没传 equipment → 失败")


# 5) 回滚：装备侧已经改了，库存侧失败 → 装备侧必须退回去
func _equip_rollback() -> void:
	var inv = inv_fresh()
	var eq = eq_fresh()

	# 5a 身上本来没有装备，库存没货 → 装备侧穿上了也要退回
	var s := soldier("s_1")
	ok(not bool(inv.equip_to(s, "身", "qin_body_t4", eq)), "库存没货 → 失败")
	ok(s["equip"].is_empty(), "回滚后装备账是空的（没有半成功）")
	ok(inv.stock.is_empty(), "库存账也是空的")

	# 5b 身上已有别的件（靴子），失败后不能把它弄丢
	var t := soldier("s_2")
	inv.add_item("qin_boot_t4", 1)
	ok(bool(inv.equip_to(t, "腿", "qin_boot_t4", eq)), "先正常穿靴子")
	var before := j(t["equip"])
	var stock_before := j(inv.stock)
	ok(not bool(inv.equip_to(t, "身", "qin_body_t4", eq)), "再穿没货的札甲 → 失败")
	ok(j(t["equip"]) == before, "靴子原封不动（装备账整体回滚）")
	ok(j(inv.stock) == stock_before, "库存账也原封不动")

	# 5c 换装中途失败：身上 T4，想换 T6 但库存没有 T6
	var u := soldier("s_3")
	inv.add_item("qin_body_t4", 1)
	inv.equip_to(u, "身", "qin_body_t4", eq)
	eq.durability_tick(u, 3)
	var before2 := j(u["equip"])
	ok(not bool(inv.equip_to(u, "身", "qin_body_t6", eq)), "换 T6（库存没有）→ 失败")
	ok(j(u["equip"]) == before2, "换装失败后身上还是原来那件 T4，耐久也还在（%s）" % j(u["equip"]))
	ok(inv.equipped_by("s_3").get("身", "") == "qin_body_t4", "库存账仍记着 T4")

	# 5d 两件都买了：换装成功，旧的回库
	var v := soldier("s_4")
	inv.add_item("qin_body_t4", 1)
	inv.add_item("qin_body_t6", 1)
	ok(bool(inv.equip_to(v, "身", "qin_body_t4", eq)), "v 先穿 T4")
	ok(bool(inv.equip_to(v, "身", "qin_body_t6", eq)), "v 换穿 T6")
	ok(inv.count("qin_body_t4") == 1, "T4 回库")
	ok(inv.count("qin_body_t6") == 0, "T6 从库存扣掉了")
	ok(inv.total("qin_body_t6") == 1, "T6 总数仍是 1（穿在身上）")


# 6) unequip_from
func _unequip() -> void:
	var inv = inv_fresh()
	var eq = eq_fresh()
	var s := soldier("s_1")
	inv.add_item("qin_body_t4", 1)
	inv.equip_to(s, "身", "qin_body_t4", eq)
	ok(bool(inv.unequip_from(s, "身", eq)), "unequip_from 成功")
	ok(eq.get_in_slot(s, "身").is_empty(), "装备账空了")
	ok(inv.count("qin_body_t4") == 1, "那件回到库存")
	ok(inv.equipped_by("s_1").is_empty(), "库存账也不记得了")
	ok(not bool(inv.unequip_from(s, "身", eq)), "再脱一次 → 失败")
	ok(not bool(inv.unequip_from(s, "头", eq)), "空槽 → 失败")

	# 只有装备账记着、库存账不知道 → 不硬来，也不动数据
	var t := soldier("s_2")
	eq.equip(t, "身", "qin_body_t4")
	var before := j(t["equip"])
	ok(not bool(inv.unequip_from(t, "身", eq)), "库存账上没有 → 失败")
	ok(j(t["equip"]) == before, "不硬来：装备账原样（两本账不一致时宁可报错）")
	ok(inv.count("qin_body_t4") == 1, "库存也没被平白加一件")


# 7) 快照形状
func _snapshot_shape() -> void:
	var snap := Snap.new()
	var p = Party.new()
	p.load_table(TROOPS)
	p.gold = 100
	p.command = 4
	p.add_soldier("qin_t1_01", 20)
	var e = eq_fresh()
	var i = inv_fresh()
	i.add_item("qin_helm_t1", 2)
	var m = March.new()
	var ec = Econ.new()
	ec.load_prices(PRICES)
	ec.gold = 777

	var d: Dictionary = snap.snapshot(p, e, i, m, ec)
	ok(d.has("v"), "快照有版本号")
	ok(snap.present(d) == ["party", "equipment", "inventory", "march", "economy"],
		"五个模块都在：%s" % str(snap.present(d)))
	for k in ["party", "equipment", "inventory", "march", "economy"]:
		ok(typeof(d[k]) == TYPE_DICTIONARY, "%s 段是纯数据字典" % k)
	ok(JSON.parse_string(JSON.stringify(d)) != null, "整个快照能 JSON 往返")
	ok(snap.is_snapshot(d), "is_snapshot 认得出来")
	ok(int(d["economy"]["gold"]) == 777, "经济段带着 777 钱")
	ok(int(d["inventory"]["stock"]["qin_helm_t1"]) == 2, "库存段带着 2 顶布巾")

	# null 模块跳过
	var d2: Dictionary = snap.snapshot(p, null, null, m, null)
	ok(snap.present(d2) == ["party", "march"], "传 null 的模块不出现：%s" % str(snap.present(d2)))


# 8) snapshot → 乱改 → restore，五个模块必须一字不差
func _restore_roundtrip() -> void:
	var snap := Snap.new()
	var p = Party.new()
	p.load_table(TROOPS)
	p.gold = 1000
	p.command = 5
	p.add_soldier("qin_t1_01", 20)     # −30
	p.add_soldier("qin_t3_02", 33)     # −50  → 920
	var e = eq_fresh()
	var i = inv_fresh()
	i.add_item("qin_body_t4", 2)
	i.add_item("w_sword_t1", 1)
	var m = March.new()
	var ec = Econ.new()
	ec.load_prices(PRICES)
	ec.gold = 500
	ec.buy("food_salt", 3)             # −120 → 380

	var s0: Dictionary = p.get_soldier("s_0001")
	i.equip_to(s0, "身", "qin_body_t4", e)

	var d: Dictionary = snap.snapshot(p, e, i, m, ec)
	var party_before := j(p.to_dict())
	var equip_before := j(e.to_dict())
	var inv_before := j(i.to_dict())
	var econ_before := j(ec.to_dict())
	var march_before := j(m.to_dict())
	ok(p.gold == 920, "（起点）party 钱 1000−30−50 = 920")
	ok(ec.gold == 380, "（起点）economy 钱 500−120 = 380")

	# 乱改一通
	p.add_soldier("qin_t6_01", 30)
	p.gold = 1
	s0["morale"] = 0
	i.add_item("qin_helm_t6", 9)
	i.mark_unequipped("s_0001", "身")
	ec.gold = 3
	ec.buy("food_grain", 1)
	ok(j(p.to_dict()) != party_before, "（已改乱：party 变了）")
	ok(j(i.to_dict()) != inv_before, "（已改乱：inventory 变了）")

	# A. 直接用内存里的快照还原 → 一字不差
	ok(bool(snap.restore(d, p, e, i, m, ec)), "restore（内存快照）成功")
	ok(j(p.to_dict()) == party_before, "party 一字不差")
	ok(j(e.to_dict()) == equip_before, "equipment 一字不差")
	var example := Equip.new()
	var copied: Dictionary = e.to_dict()
	var spear: Dictionary = copied.items["w_spear_t2"]
	spear.combat.tags.append("校场")
	example.from_dict(copied)
	spear.combat.tags.clear()
	ok("校场" in example.get_item("w_spear_t2").combat.tags and j(e.to_dict()) == equip_before, "武器动作与标签独立拷贝，互不污染")
	spear.erase("combat")
	example.from_dict(copied)
	ok(example.has_item("w_spear_t2") and not example.get_item("w_spear_t2").has("combat"), "仍能读取没有动作配置的旧装备快照")
	ok(j(i.to_dict()) == inv_before, "inventory 一字不差")
	ok(j(ec.to_dict()) == econ_before, "economy 一字不差")
	ok(j(m.to_dict()) == march_before, "march 一字不差")
	ok(p.count() == 2, "恢复成 2 个人（乱改加的第三个没了）")
	ok(p.gold == 920, "party 钱恢复 920")
	ok(ec.gold == 380, "economy 钱恢复 380")
	ok(i.count("qin_body_t4") == 1, "库存恢复：札甲可分配 1（另 1 件在 s_0001 身上）")
	ok(i.equipped_by("s_0001").get("身", "") == "qin_body_t4", "恢复后归属也回来了")
	ok(not i.stock.has("qin_helm_t6"), "乱加的 9 顶头盔没了")
	var s_new: Dictionary = p.get_soldier("s_0001")
	ok(bool(i.unequip_from(s_new, "身", e)), "恢复后还能正常脱下来（用恢复出来的那个兵）")
	ok(i.count("qin_body_t4") == 2, "脱下来后库存 2 件")

	# B. 再从 JSON 快照还原（模拟读档；JSON 会把整数读成浮点，所以按数值归一比较）
	i.equip_to(s_new, "身", "qin_body_t4", e)
	var parsed: Variant = JSON.parse_string(j(d))
	ok(typeof(parsed) == TYPE_DICTIONARY, "快照能 JSON.parse")
	ok(bool(snap.restore(parsed, p, e, i, m, ec)), "restore（JSON 快照）成功")
	ok(j_norm(p.to_dict()) == j_norm(JSON.parse_string(party_before)), "JSON 还原后 party 数值一致（整数/浮点归一）")
	ok(j_norm(i.to_dict()) == j_norm(JSON.parse_string(inv_before)), "JSON 还原后 inventory 一致")
	ok(j_norm(ec.to_dict()) == j_norm(JSON.parse_string(econ_before)), "JSON 还原后 economy 一致")
	ok(p.count() == 2 and i.equipped_by("s_0001").get("身", "") == "qin_body_t4", "JSON 还原后归属仍在")


## 数值归一：把所有整数当浮点比（JSON 读回来就是这样，不是数据错）。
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

# 9) restore 的坏输入
func _restore_bad() -> void:
	var snap := Snap.new()
	var p = Party.new()
	var e := Equip.new()
	var i := Inv.new()
	var m := March.new()
	var ec := Econ.new()
	ok(not snap.restore({}, p, e, i, m, ec), "空字典 → 失败")
	ok(not snap.restore({"v": 99, "party": {}}, p, e, i, m, ec), "版本太新 → 失败")
	ok(snap.restore({"v": 1}, p, e, i, m, ec), "只有版本号 → 各模块跳过（不炸）")
	ok(not snap.is_snapshot({"v": 1}), "只有版本号不算快照")


# 10) march 的存档段
func _march_state() -> void:
	var m := March.new()
	var d: Dictionary = m.to_dict()
	ok(d.has("v") and bool(d.get("stateless", false)), "march.to_dict 只有版本号 + stateless（它本来是纯计算）")
	m.from_dict({})
	ok(true, "march.from_dict({}) 不炸")
	ok(is_equal_approx(m.speed({"tier": "party", "men": 100, "morale": 60.0}), 21.0),
		"march 仍然是纯函数：100 人 = 21 km/天")
