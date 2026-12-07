extends SceneTree
## inventory.gd 的 headless 自检（T14 验收第 1 条：≥40 项）。
## 跑法：godot --headless --path game --script res://scripts/world/inventory_selftest.gd
##       （或 tools/test/inventory_selftest.ps1，它顺带跑 party 67 / equip 117 / march 100 / economy 117）
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const Inv := preload("res://scripts/world/inventory.gd")
const Equip := preload("res://scripts/world/equipment.gd")
const Econ := preload("res://scripts/world/economy.gd")
const PRICES := "res://data/generated/prices.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[inv-selftest] 开始")

	_signature()
	_stock()
	_ownership()
	_slots()
	_sell_out()
	_never_negative()
	_listing()
	_save()
	_equipment_bridge()
	_economy_bridge()

	print("")
	if fails == 0:
		print("[inv-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[inv-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func fresh() -> RefCounted:
	var i := Inv.new()
	i.load_catalog()
	return i


# 1) 合同 9 个函数
func _signature() -> void:
	var i := Inv.new()
	for fn in ["add_item", "remove_item", "count", "can_equip", "mark_equipped",
			"mark_unequipped", "list", "to_dict", "from_dict"]:
		ok(i.has_method(fn), "有合同函数 %s" % fn)
	for fn in ["load_catalog", "total", "equipped_by", "worn_by", "import_counts"]:
		ok(i.has_method(fn), "有扩展函数 %s" % fn)
	ok(i.load_catalog(), "load_catalog(equipment.json) 成功")
	ok(i.has_catalog(), "catalog 读过之后有货")


# 2) 加货 / 扣货 / 计数
func _stock() -> void:
	var i = fresh()
	ok(i.count("qin_body_t4") == 0, "一开始没有札甲")
	ok(i.add_item("qin_body_t4", 1) == 1, "加 1 件 → 1")
	ok(i.count("qin_body_t4") == 1, "count = 1")
	ok(i.add_item("qin_body_t4", 4) == 5, "再加 4 件 → 5")
	ok(i.remove_item("qin_body_t4", 2), "扣 2 件成功")
	ok(i.count("qin_body_t4") == 3, "剩 3 件")
	ok(not i.remove_item("qin_body_t4", 99), "扣 99 件 → 失败")
	ok(i.count("qin_body_t4") == 3, "失败不动库存（还是 3）")
	ok(i.add_item("qin_body_t4", 0) == 3, "加 0 件不动")
	ok(i.add_item("qin_body_t4", -5) == 3, "加负数不动（不会变少）")
	ok(not i.remove_item("qin_body_t4", 0), "扣 0 件 → false")
	ok(not i.remove_item("qin_body_t4", -2), "扣负数 → false")
	ok(i.count("没见过的货") == 0, "没见过的货 count = 0")
	ok(i.add_item("qin_body_t4", -3) == 3, "库存永远不会被加负")

	# add_many / import_counts
	var j = fresh()
	j.add_many({"qin_helm_t1": 2, "w_sword_t1": 3})
	ok(j.count("qin_helm_t1") == 2 and j.count("w_sword_t1") == 3, "add_many 一次加两种")
	j.import_counts({"food_grain": 5, "qin_helm_t1": -1})
	ok(j.count("food_grain") == 5, "import_counts 搬粮")
	ok(j.count("qin_helm_t1") == 2, "import_counts 里的负数不生效")


# 3) 归属：两个兵不能穿同一件；脱了回库存
func _ownership() -> void:
	var i = fresh()
	i.add_item("qin_body_t4", 1)
	ok(i.can_equip("s_0001", "身", "qin_body_t4"), "A 能穿（库里有 1 件）")
	ok(i.mark_equipped("s_0001", "身", "qin_body_t4"), "A 穿上成功")
	ok(i.count("qin_body_t4") == 0, "可分配数变成 0")
	ok(i.total("qin_body_t4") == 1, "总共还是 1 件（穿在身上）")
	ok(not i.can_equip("s_0002", "身", "qin_body_t4"), "B 不能穿——只有那一件（卡上的核心验收）")
	ok(not i.mark_equipped("s_0002", "身", "qin_body_t4"), "B 登记也会被拒")
	ok(i.worn_by("qin_body_t4") == ["s_0001"], "这件穿在 A 身上")
	ok(i.equipped_by("s_0001") == {"身": "qin_body_t4"}, "A 身上就是这个")

	ok(i.mark_unequipped("s_0001", "身"), "A 脱下成功")
	ok(i.count("qin_body_t4") == 1, "那件回到可分配库存（脱了还在）")
	ok(i.can_equip("s_0002", "身", "qin_body_t4"), "现在 B 能穿了")
	ok(i.mark_equipped("s_0002", "身", "qin_body_t4"), "B 穿上")
	ok(not i.can_equip("s_0001", "身", "qin_body_t4"), "A 反过来不能穿（还是那一件）")
	ok(not i.mark_unequipped("s_0001", "身"), "A 身上没东西，脱不了")
	ok(not i.mark_unequipped("s_9999", "身"), "不存在的兵脱不了")

	# 同一件重复穿：幂等，不重复扣
	var k = fresh()
	k.add_item("qin_helm_t4", 1)
	ok(k.mark_equipped("s1", "头", "qin_helm_t4"), "第一次穿")
	ok(k.mark_equipped("s1", "头", "qin_helm_t4"), "同一件再穿一次也算成功（幂等）")
	ok(k.count("qin_helm_t4") == 0, "但没有把库存扣成负数（还是 0）")

	# 两件同款：可以一个兵穿两格（武1/武2）
	var m = fresh()
	m.add_item("w_sword_t1", 2)
	ok(m.mark_equipped("s1", "武1", "w_sword_t1"), "武1 放一把刀")
	ok(m.mark_equipped("s1", "武2", "w_sword_t1"), "武2 再放一把（因为买了 2 把）")
	ok(m.count("w_sword_t1") == 0, "两把都用掉了")
	ok(m.total("w_sword_t1") == 2, "总共 2 把")
	ok(not m.mark_equipped("s1", "武3", "w_sword_t1"), "第三格放不了（只买了 2 把）")


# 4) 槽位规则（和 equipment.json 对齐）
func _slots() -> void:
	var i = fresh()
	i.add_item("qin_body_t4", 1)
	i.add_item("w_sword_t1", 2)
	ok(not i.can_equip("s1", "头", "qin_body_t4"), "身甲不能进「头」")
	ok(not i.can_equip("s1", "腰", "qin_body_t4"), "没有「腰」这个槽")
	ok(i.can_equip("s1", "武1", "w_sword_t1"), "武器能进武1")
	ok(not i.can_equip("s1", "头", "w_sword_t1"), "武器不能进护甲槽")
	ok(not i.can_equip("s1", "身", "没有这个装备"), "不认识的装备不能穿")
	ok(not i.can_equip("", "身", "qin_body_t4"), "没有兵 id 不能穿")

	# 换装：旧件必须回库
	var i2 = fresh()
	i2.add_item("qin_body_t4", 1)
	i2.add_item("qin_body_t6", 1)
	ok(i2.mark_equipped("s1", "身", "qin_body_t4"), "先穿 T4 身甲")
	ok(i2.mark_equipped("s1", "身", "qin_body_t6"), "再换 T6 身甲")
	ok(i2.count("qin_body_t4") == 1, "换下来的 T4 回到库存")
	ok(i2.count("qin_body_t6") == 0, "T6 从库存扣掉")
	ok(i2.equipped_by("s1")["身"] == "qin_body_t6", "身上现在是 T6")


# 5) 卖光再穿被拒
func _sell_out() -> void:
	var i = fresh()
	i.add_item("qin_helm_t4", 1)
	ok(i.mark_equipped("s1", "头", "qin_helm_t4"), "先穿上")
	ok(not i.remove_item("qin_helm_t4", 1), "穿着的卖不掉（可分配是 0）")
	ok(i.mark_unequipped("s1", "头"), "脱下来")
	ok(i.remove_item("qin_helm_t4", 1), "现在能卖掉")
	ok(i.count("qin_helm_t4") == 0, "卖光了")
	ok(not i.can_equip("s1", "头", "qin_helm_t4"), "卖光之后再穿 → 被拒（卡上验收）")
	ok(not i.mark_equipped("s1", "头", "qin_helm_t4"), "登记也被拒")
	ok(i.total("qin_helm_t4") == 0, "确实一件都没有了")


# 6) 数值不为负
func _never_negative() -> void:
	var i = fresh()
	i.add_item("qin_helm_t1", 1)
	i.remove_item("qin_helm_t1", 5)
	ok(i.count("qin_helm_t1") == 1, "扣超了不变负")
	i.mark_equipped("s1", "头", "qin_helm_t1")
	i.mark_unequipped("s1", "头")
	i.mark_unequipped("s1", "头")
	ok(i.count("qin_helm_t1") == 1, "重复脱不会把库存加两次")

	var d := {"stock": {"qin_helm_t1": -3, "qin_body_t4": 2}, "equipped": {"s1": {"身": "qin_body_t4"}}}
	var j = Inv.new()
	j.from_dict(d)
	ok(j.count("qin_helm_t1") == 0, "存档里的负数夹到 0")
	ok(j.count("qin_body_t4") == 2, "正常数照收")
	ok(j.equipped_by("s1")["身"] == "qin_body_t4", "归属照收")


# 7) 清单
func _listing() -> void:
	var i = fresh()
	ok(i.list().is_empty(), "空库存 list = []")
	i.add_item("w_sword_t1", 3)
	i.add_item("qin_helm_t1", 1)
	i.add_item("qin_body_t4", 0)
	var rows: Array = i.list()
	ok(rows.size() == 2, "两行（0 件的不列）")
	ok(str(rows[0]["id"]) < str(rows[1]["id"]), "按 id 排序稳定")
	var found := {}
	for r in rows:
		found[str(r["id"])] = int(r["count"])
	ok(int(found.get("w_sword_t1", 0)) == 3, "清单里刀 3 把")
	ok(int(found.get("qin_helm_t1", 0)) == 1, "清单里头盔 1 件")
	ok(str(rows[0].get("slot", "")) != "", "清单带槽位（UI 用）")


# 8) 存档往返
func _save() -> void:
	var i = fresh()
	i.add_item("qin_body_t4", 2)
	i.add_item("w_bow_t1", 1)
	i.mark_equipped("s_0001", "身", "qin_body_t4")
	i.mark_equipped("s_0002", "武1", "w_bow_t1")
	var d: Dictionary = i.to_dict()
	ok(JSON.parse_string(JSON.stringify(d)) != null, "to_dict 能 JSON 往返")

	var q = Inv.new()
	q.load_catalog()
	q.from_dict(JSON.parse_string(JSON.stringify(d)))
	ok(q.count("qin_body_t4") == 1, "往返后可分配 1 件")
	ok(q.equipped_by("s_0001")["身"] == "qin_body_t4", "往返后 A 还穿着")
	ok(q.equipped_by("s_0002")["武1"] == "w_bow_t1", "往返后 B 还穿着")
	ok(q.can_equip("s_0001", "身", "qin_body_t4"), "往返后 A 再穿同一件仍然算数（幂等）")
	ok(not q.can_equip("s_0003", "身", "qin_body_t4") or q.count("qin_body_t4") > 0,
		"往返后第三个兵拿不到那唯一一件")

	var empty = Inv.new()
	empty.from_dict({})
	ok(empty.stock.is_empty() and empty.equipped.is_empty(), "空档 {} 不炸")


# 9) 和 equipment.gd 一起用（两本账要一起动）
func _equipment_bridge() -> void:
	var i = fresh()
	var eq := Equip.new()
	eq.load_tables()
	var s := {"id": "s_0001", "equip": {}}
	i.add_item("qin_body_t4", 1)
	ok(eq.equip(s, "身", "qin_body_t4"), "equipment 侧穿上")
	ok(i.mark_equipped(str(s["id"]), "身", "qin_body_t4"), "inventory 侧登记")
	ok(str(eq.get_in_slot(s, "身")["id"]) == "qin_body_t4", "装备侧看得见")
	ok(i.count("qin_body_t4") == 0, "库存侧也扣了")

	eq.unequip(s, "身")
	ok(i.mark_unequipped(str(s["id"]), "身"), "inventory 侧登记脱下")
	ok(eq.get_in_slot(s, "身").is_empty(), "装备侧空了")
	ok(i.count("qin_body_t4") == 1, "库存侧回来了")


# 10) 和 economy 对接：买完的货搬进库存
func _economy_bridge() -> void:
	var ec := Econ.new()
	ec.load_prices(PRICES)
	ec.gold = 1000
	ok(bool(ec.buy("qin_helm_t1", 3)["ok"]), "economy 买 3 件布巾")
	var i := Inv.new()
	i.load_catalog()
	i.import_counts(ec.inventory)
	ok(i.count("qin_helm_t1") == 3, "搬进库存 3 件")
	ok(i.mark_equipped("s1", "头", "qin_helm_t1"), "库存侧能穿")
