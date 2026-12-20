extends SceneTree
## equipment.gd 的无界面测试。
## 跑法：godot --headless --path game --script res://tests/units/equipment_selftest.gd
## 全组验证见 python tools/verify.py --units
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const Equip := preload("res://scripts/items/equipment.gd")
const Party := preload("res://scripts/army/party.gd")
const DATA := "res://data/generated/equipment.json"
const TROOPS := "res://data/generated/troops.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[equip-selftest] 开始")

	_signature()
	_load()
	_slots()
	_full_t4()
	_armor_value()
	_durability()
	_strength()
	_sell()
	_weapons()
	_save_roundtrip()
	_party_integration()

	print("")
	if fails == 0:
		print("[equip-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[equip-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func near(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps


func fresh():
	var e := Equip.new()
	e.load_tables(DATA)
	return e


func item_in(e, s: Dictionary, slot: String) -> Dictionary:
	# 卡上叫 get，但 Object 自带 get() 不许覆盖 → 落地叫 get_in_slot
	var r: Variant = e.get_in_slot(s, slot)
	return r if typeof(r) == TYPE_DICTIONARY else {}


func soldier(str_: int = 0) -> Dictionary:
	var s := {"id": "s_x", "name": "试兵", "age": 20, "tier": 4, "morale": 60,
		"skills": {}, "equip": {}}
	if str_ > 0:
		s["strength"] = str_
	return s


# 1) 合同里的 11 个函数必须都在
func _signature() -> void:
	var e := Equip.new()
	for fn in ["load_tables", "equip", "unequip", "get_in_slot", "armor_value", "total_weight",
			"check_strength", "durability_tick", "sell_price", "to_dict", "from_dict"]:
		ok(e.has_method(fn), "有合同函数 %s" % fn)
	# 扩展
	for fn in ["can_equip", "modifiers", "durability", "set_strength"]:
		ok(e.has_method(fn), "有扩展函数 %s" % fn)


# 2) 读表：30 件护甲 + 21 件武器
func _load() -> void:
	var e := Equip.new()
	ok(e.load_tables(DATA), "load_tables(equipment.json) 成功")
	ok(e.item_count() == 55, "共 55 件（护甲 33 + 武器 22，实际 %d）" % e.item_count())
	ok(e.has_item("qin_body_t4"), "有 qin_body_t4（秦·札甲）")
	ok(e.has_item("w_sword_t1"), "有 w_sword_t1")
	ok(not e.has_item("没有这件"), "没有的 id → has_item false")
	ok(not e.load_tables("res://data/generated/没有这个表.json"), "读不存在的表返回 false")

	# 五个常规部位各六阶，独立肩甲从四阶开始
	for slot in ["头", "身", "肩", "手", "腿", "内衬"]:
		var n := 0
		var tiers := {}
		for id in e.to_dict()["items"].keys():
			var it: Dictionary = e.get_item(id)
			if str(it["slot"]) == slot:
				n += 1
				tiers[int(it["tier"])] = true
		var first := 4 if slot == "肩" else 1
		ok(n == 7 - first, "%s：%d 档（实际 %d）" % [slot, 7 - first, n])
		for tier in range(first, 7):
			ok(tiers.has(tier), "%s：T%d 存在" % [slot, tier])

	# 数值抽查（对甘的表）
	var h4: Dictionary = e.get_item("qin_helm_t4")
	ok(int(h4["head"]) == 20 and near(float(h4["weight"]), 0.65, 0.001) and int(h4["price"]) == 840,
		"qin_helm_t4 = 护头20 / 负重0.65 / 价840")
	var b6: Dictionary = e.get_item("qin_body_t6")
	var g6: Dictionary = e.get_item("qin_shoulder_t6")
	ok(int(b6["body"] + g6["body"]) == 92 and int(b6["strength"]) == 9 and int(g6["strength"]) == 9 and int(b6["price"] + g6["price"]) == 28800,
		"六阶身甲与肩甲合计护身92 / 需力9 / 价28800")


# 3) 槽位规则
func _slots() -> void:
	var e = fresh()
	var s := soldier(9)
	ok(e.equip(s, "身", "qin_body_t4"), "身甲穿到「身」")
	ok(str(item_in(e, s, "身")["id"]) == "qin_body_t4", "get(身) 取回 qin_body_t4")
	ok(not e.equip(s, "头", "qin_body_t4"), "身甲穿到「头」被拒")
	ok(not e.equip(s, "身", "没有这件"), "不存在的装备被拒")
	ok(not e.equip(s, "腰", "qin_body_t4"), "不存在的槽位被拒")
	ok(e.equip(s, "武1", "w_sword_t1"), "武器可以进武1")
	ok(not e.equip(s, "头", "w_sword_t1"), "武器不能进护甲槽")
	ok(e.equip(s, "武2", "w_sword_t1"), "同一把刀可以放武2（格子不排他）")

	ok(e.unequip(s, "身"), "unequip(身) 成功")
	ok(not e.equip(s, "身", ""), "空 id 被拒")
	ok(item_in(e, s, "身").is_empty(), "脱掉后 get 返回 {}")
	ok(not e.unequip(s, "身"), "空槽 unequip 返回 false")
	ok(e.can_equip(s, "腿", "qin_boot_t4"), "can_equip(腿, 靴) true")
	ok(not e.can_equip(s, "腿", "qin_helm_t4"), "can_equip(腿, 盔) false")


# 4) 满装 T4 负重 ≈ 6.8（04 §1 的参照）
func _full_t4() -> void:
	var e = fresh()
	var s := soldier(9)
	for pair in [["头", "qin_helm_t4"], ["身", "qin_body_t4"], ["肩", "qin_shoulder_t4"], ["手", "qin_arm_t4"],
			["腿", "qin_boot_t4"], ["内衬", "qin_cloth_t4"]]:
		ok(e.equip(s, pair[0], pair[1]), "穿 T4 %s" % pair[0])
	var w := e.total_weight(s)
	ok(near(w, 6.81, 0.02), "满装 T4 负重 = 6.81（≈6.8，实际 %s）" % snappedf(w, 0.01))
	ok(w > 6.7 and w < 6.9, "在 6.7–6.9 区间内")
	var st := e.check_strength(s)
	ok(bool(st["ok"]), "满装 T4 需力 5，力量 9 → 够")
	ok(near(float(st["need"]), 5.0, 0.01), "需求力量取最大 = 5（实际 %d）" % int(st["need"]))


# 5) 防护值：六件都算，含护臂/内衬的二级贡献
func _armor_value() -> void:
	var e = fresh()
	var s := soldier(9)
	e.equip(s, "头", "qin_helm_t4")     # head 20
	e.equip(s, "身", "qin_body_t4")     # body 32 / leg 11
	e.equip(s, "肩", "qin_shoulder_t4") # body 8
	e.equip(s, "手", "qin_arm_t4")      # body 2  / leg 1  / weight 0.31
	e.equip(s, "腿", "qin_boot_t4")     # leg 15
	e.equip(s, "内衬", "qin_cloth_t4")   # 0/0/0 / weight 1.3
	ok(near(e.armor_value(s, "头"), 20.0, 0.001), "护头 20（实际 %s）" % snappedf(e.armor_value(s, "头"), 0.01))
	ok(near(e.armor_value(s, "身"), 42.0, 0.001), "护身 40+2 = 42（实际 %s）" % snappedf(e.armor_value(s, "身"), 0.01))
	ok(near(e.armor_value(s, "腿"), 27.0, 0.001), "护腿 11+1+15 = 27（实际 %s）" % snappedf(e.armor_value(s, "腿"), 0.01))
	ok(near(e.armor_value(s, "head"), 20.0, 0.001), "也收英文 head")
	ok(near(e.armor_value(s, "腰"), 0.0, 0.001), "不认识的部位 → 0")

	var empty := soldier(9)
	ok(near(e.armor_value(empty, "身"), 0.0, 0.001), "什么都没穿 → 护身 0")
	ok(near(e.total_weight(empty), 0.0, 0.001), "什么都没穿 → 负重 0")


# 6) 耐久：0 时防护 ×0.5；挨打掉耐久；每件每场最多 −3
func _durability() -> void:
	var e = fresh()
	var s := soldier(9)
	e.equip(s, "身", "qin_body_t4")
	e.equip(s, "肩", "qin_shoulder_t4")
	e.equip(s, "手", "qin_arm_t4")
	ok(e.durability(s, "身") == 100, "新穿的耐久 100")
	ok(near(e.armor_value(s, "身"), 42.0, 0.001), "磨损前护身 42")

	var d: Dictionary = s["equip"]
	d["_dur"]["qin_body_t4"] = 0
	ok(near(e.armor_value(s, "身"), 26.0, 0.001),
		"耐久 0 → 身甲 32×0.5 + 完好肩甲 8 + 护臂 2 = 26（实际 %s）" % snappedf(e.armor_value(s, "身"), 0.01))
	ok(e.durability(s, "身") == 0, "durability(身) = 0")

	# 掉耐久：2 次命中 → 两件各 −1
	var t := soldier(9)
	e.equip(t, "身", "qin_body_t4")
	e.equip(t, "手", "qin_arm_t4")
	e.durability_tick(t, 2)
	ok(e.durability(t, "身") == 99 and e.durability(t, "手") == 99, "2 次命中 → 两件各 99")
	e.durability_tick(t, 30)
	ok(e.durability(t, "身") == 96 and e.durability(t, "手") == 96,
		"30 次命中 → 每件最多 −3（96 / 96）")
	e.durability_tick(t, 0)
	ok(e.durability(t, "身") == 96, "hits=0 不动")
	e.durability_tick(t, 999)
	ok(e.durability(t, "身") >= 93, "多次挨打不会变负（%d）" % e.durability(t, "身"))


# 7) 需求力量：不足 → 该部位 ×0.6 且移动 −10%
func _strength() -> void:
	var e = fresh()
	var s := soldier(2)          # 力 2：T4 身甲要 5，靴要 4
	e.equip(s, "头", "qin_helm_t4")   # 需 0
	e.equip(s, "身", "qin_body_t4")   # 需 5
	e.equip(s, "肩", "qin_shoulder_t4")
	e.equip(s, "手", "qin_arm_t4")    # 需 0
	e.equip(s, "腿", "qin_boot_t4")   # 需 4
	var st := e.check_strength(s)
	ok(not bool(st["ok"]), "力量 2 < 需求 5 → 不足")
	ok(int(st["need"]) == 5, "需求力量 5")
	ok(int(st["have"]) == 2, "现有力量 2")
	ok((st["short"] as Array).size() == 3, "不足的槽位 3 个（身/肩/腿）")
	ok(near(float(st["move_mult"]), 0.9, 0.001), "移动 −10%（0.9）")
	ok(near(e.armor_value(s, "身"), 26.0, 0.001),
		"护身 = 40×0.6 + 2 = 26（实际 %s）" % snappedf(e.armor_value(s, "身"), 0.01))
	ok(near(e.armor_value(s, "腿"), 16.6, 0.001),
		"护腿 = 11×0.6 + 1 + 15×0.6 = 16.6（实际 %s）" % snappedf(e.armor_value(s, "腿"), 0.01))
	ok(near(e.armor_value(s, "头"), 20.0, 0.001), "需求 0 的头盔不吃罚")

	# 耐久 0 与力量不足叠乘
	var d: Dictionary = s["equip"]
	d["_dur"]["qin_body_t4"] = 0
	d["_dur"]["qin_shoulder_t4"] = 0
	ok(near(e.armor_value(s, "身"), 12.0 + 2.0, 0.001),
		"耐久 0 + 力量不足 → 40×0.5×0.6 + 2 = 14（实际 %s）" % snappedf(e.armor_value(s, "身"), 0.01))

	# 力量来源：equip._str > soldier.strength > skills["力"]
	var q := {"equip": {}, "skills": {"力": 8}}
	ok(int(e.check_strength(q)["have"]) == 8, "从 skills[力] 取到 8")
	var q2 := {"equip": {"_str": 3}, "skills": {"力": 8}}
	ok(int(e.check_strength(q2)["have"]) == 3, "equip._str 优先于 skills")
	e.set_strength(q2, 11)
	ok(int(e.check_strength(q2)["have"]) == 11, "set_strength 生效")
	var q3 := {"equip": {}}
	ok(int(e.check_strength(q3)["have"]) == 0, "什么都没有 → 力 0（都会吃罚）")


# 8) 卖价 = 基础价 × 0.5 × (1 + 交易 × 0.03)
func _sell() -> void:
	var e = fresh()
	ok(e.sell_price("qin_helm_t1", 0) == 10, "布巾 20 → 交易 0 卖 10（实际 %d）" % e.sell_price("qin_helm_t1", 0))
	ok(e.sell_price("qin_helm_t1", 10) == 13, "交易 10 → 10×1.3 = 13（实际 %d）" % e.sell_price("qin_helm_t1", 10))
	ok((e.sell_price("qin_body_t6", 0) + e.sell_price("qin_shoulder_t6", 0)) == 14400, "精制札甲 28800 → 14400（实际 %d）" % (e.sell_price("qin_body_t6", 0) + e.sell_price("qin_shoulder_t6", 0)))
	ok((e.sell_price("qin_body_t6", 20) + e.sell_price("qin_shoulder_t6", 20)) == 23040, "交易 20 → 28800×0.5×1.6 = 23040（实际 %d）" % (e.sell_price("qin_body_t6", 20) + e.sell_price("qin_shoulder_t6", 20)))
	ok(e.sell_price("没有这件", 0) == 0, "没有的装备 → 0")


# 9) 武器：22 件、4 格、弓+箭占两格
func _weapons() -> void:
	var e = fresh()
	var n := 0
	for id in e.to_dict()["items"].keys():
		if str(e.get_item(id)["kind"]) == "weapon":
			n += 1
	ok(n == 22, "武器 22 件（六类 × 三档 + 双手剑 + 两件长杆 + 木弩，实际 %d）" % n)
	ok(e.has_item("w_crossbow_t1") and e.get_item("w_crossbow_t1").combat.style == "crossbow", "木弩读取动作表")
	ok(e.has_item("w_greatsword_t1"), "双手长剑单独计件")
	for id in ["w_polearm_t1", "w_lance_t1"]:
		ok(e.has_item(id) and e.get_item(id).tier == 1 and e.get_item(id).slot == "武", id + " 支持一阶武器格")
	ok(e.get_item("w_spear_t1").price + e.get_item("w_lance_t1").price + e.get_item("w_polearm_t1").price == 300, "三件一阶长杆试用价")
	for key in ["w_sword", "w_shield", "w_spear", "w_bow", "w_arrow", "w_javelin"]:
		var three := true
		for t in [1, 2, 3]:
			three = three and e.has_item("%s_t%d" % [key, t])
		ok(three, "%s 有 T1–T3 三档" % key)

	var s := soldier(9)
	ok(e.equip(s, "武1", "w_bow_t1"), "弓放武1")
	ok(e.equip(s, "武2", "w_arrow_t1"), "箭另占武2（04 §2：必须占一格）")
	ok(e.equip(s, "武3", "w_sword_t1"), "刀放武3")
	ok(not e.equip(s, "武5", "w_sword_t1"), "没有武5 这个槽")
	var w := e.total_weight(s)
	ok(near(w, 0.8 + 1.0 + 1.5, 0.001), "武器负重 0.8+1.0+1.5 = 3.3（实际 %s）" % snappedf(w, 0.01))


# 10) 存档往返
func _save_roundtrip() -> void:
	var e = fresh()
	var d: Dictionary = e.to_dict()
	ok(d.has("items") and typeof(d["items"]) == TYPE_DICTIONARY, "to_dict 里有 items 字典")
	ok(JSON.parse_string(JSON.stringify(d)) != null, "to_dict 能 JSON 往返")

	var q := Equip.new()
	q.from_dict(JSON.parse_string(JSON.stringify(d)))
	ok(q.item_count() == 55, "往返后 55 件（实际 %d）" % q.item_count())
	ok(q.get_item("qin_body_t6") == e.get_item("qin_body_t6"), "往返后 qin_body_t6 一字不差")

	var empty := Equip.new()
	empty.from_dict({})
	ok(empty.item_count() == 0, "空档 {} 不炸，恢复成空表")
	var s := soldier(9)
	ok(near(empty.armor_value(s, "身"), 0.0, 0.001), "空表上 armor_value 返回 0")


# 11) 和 party.gd 拼起来：士兵的 equip 字典能存档往返（不碰 party 的既有字段）
func _party_integration() -> void:
	var e = fresh()
	var p := Party.new()
	p.load_table(TROOPS)
	p.gold = 1000
	var s: Dictionary = p.add_soldier("qin_t1_01", 20)
	ok(not s.is_empty(), "party 里招到一个人")
	ok(e.equip(s, "身", "qin_body_t3"), "给他穿 T3 身甲（写 soldier.equip）")
	e.equip(s, "武1", "w_spear_t2")
	ok(int(s["equip"]["_dur"]["qin_body_t3"]) == 100, "耐久记在 equip._dur 里")

	# 耐久掉一点，走 party 的存档往返
	e.durability_tick(s, 5)
	var before: int = e.durability(s, "身")
	var dump: Variant = JSON.parse_string(JSON.stringify(p.to_dict()))
	var q := Party.new()
	q.load_table(TROOPS)
	q.from_dict(dump)
	ok(q.count() == 1, "party 存档往返 1 人")
	var s2: Dictionary = q.get_soldier(str(s["id"]))
	ok(not s2.is_empty(), "取回那个人")
	ok(str(item_in(e, s2, "身")["id"]) == "qin_body_t3", "装备还在身上（party 原样保存 equip）")
	ok(e.durability(s2, "身") == before, "耐久也保住了（%d）" % before)
	ok(near(e.total_weight(s2), 2.66 + 2.5, 0.01), "负重 2.66+2.5 = 5.16（实际 %s）" % snappedf(e.total_weight(s2), 0.01))

	# 脱掉再存
	e.unequip(s2, "武1")
	ok(item_in(e, s2, "武1").is_empty(), "武1 脱掉了")
	ok(not s2["equip"]["_dur"].has("w_spear_t2"), "脱下来的武器不再留耐久记录")
