extends SceneTree
## economy.gd 的 headless 自检（T12 验收第 1 条：≥50 项）。
## 跑法：godot --headless --path game --script res://scripts/world/economy_selftest.gd
##       （或 tools/test/economy_selftest.ps1，它顺带跑 party 67 / equip 117 / march 100 / 主存档版本与字段）
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const Econ := preload("res://scripts/world/economy.gd")
const Equip := preload("res://scripts/world/equipment.gd")
const Party := preload("res://scripts/world/party.gd")
const PRICES := "res://data/generated/prices.json"
const TROOPS := "res://data/generated/troops.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[econ-selftest] 开始")

	_signature()
	_load()
	_prices()
	_recruit()
	_upgrade()
	_repair()
	_gift()
	_industry()
	_weight()
	_trade()
	_save()
	_crosscheck()
	_scope()

	print("")
	if fails == 0:
		print("[econ-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[econ-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func near(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func fresh() -> RefCounted:
	var e := Econ.new()
	e.load_prices(PRICES)
	return e


# 1) 合同里的 10 个函数必须都在
func _signature() -> void:
	var e := Econ.new()
	for fn in ["load_prices", "price_of", "recruit_cost", "upgrade_cost", "morale_gift_cost",
			"buy", "sell", "industry_income", "to_dict", "from_dict"]:
		ok(e.has_method(fn), "有合同函数 %s" % fn)
	for fn in ["sell_price_of", "money_weight", "wallet_weight", "can_afford", "add_gold"]:
		ok(e.has_method(fn), "有扩展函数 %s" % fn)


# 2) 读表
func _load() -> void:
	var e := Econ.new()
	ok(e.load_prices(PRICES), "load_prices(prices.json) 成功")
	ok(not e.load_prices("res://data/generated/没有这个表.json"), "读不存在的表返回 false")
	ok(e.food_ids().size() == 8, "粮 8 种（实际 %d）" % e.food_ids().size())
	ok(e.industry_ids().size() == 3, "产业 3 类（实际 %d）" % e.industry_ids().size())

	var naked := Econ.new()
	ok(naked.price_of("food_grain") == 0, "没 load 就问价 → 0，不炸")
	ok(naked.recruit_cost(1) == 0, "没 load 就算招募价 → 0")


# 3) 价格表：粮 10–40，装备价来自 equipment.json
func _prices() -> void:
	var e = fresh()
	ok(e.price_of("food_grain") == 10, "谷物 10 钱")
	ok(e.price_of("food_salt") == 40, "盐 40 钱（最贵）")
	var pr: Array = e.food_price_range()
	ok(int(pr[0]) == 10 and int(pr[1]) == 40,
		"粮价区间 10–40（实际 %d–%d）" % [int(pr[0]), int(pr[1])])
	var in_range := true
	for id in e.food_ids():
		var p: int = e.price_of(str(id))
		in_range = in_range and p >= 10 and p <= 40
	ok(in_range, "8 种粮全在 10–40 里（05 §2）")
	ok(e.food_name("food_salt") == "盐", "粮有中文名")

	ok(e.price_of("qin_helm_t1") == 20, "装备价走 equipment.json：布巾 20")
	ok(e.price_of("qin_body_t6") + e.price_of("qin_shoulder_t6") == 28800, "精制札甲含肩 28800")
	ok(e.price_of("w_sword_t1") == 80, "刀剑 T1 80")
	ok(e.price_of("没有这个货") == 0, "不认识的货 → 0（不瞎猜价）")


# 4) 招募价 30–80（05 §2）
func _recruit() -> void:
	var e = fresh()
	ok(e.recruit_cost(1) == 30, "T1 = 30")
	ok(e.recruit_cost(2) == 40, "T2 = 40")
	ok(e.recruit_cost(3) == 50, "T3 = 50")
	ok(e.recruit_cost(6) == 80, "T6 = 80（上限）")
	ok(e.recruit_cost(0) == 30, "T0 夹到 T1 = 30")
	ok(e.recruit_cost(9) == 80, "T9 夹到 T6 = 80")

	# 与 troops.json 的 cost 同一条公式（T1 时定的）
	var p := Party.new()
	p.load_table(TROOPS)
	var same := true
	for id in ["qin_t1_01", "qin_t3_01", "qin_t6_01", "chu_t2_01"]:
		var t: Dictionary = p.get_template(id)
		same = same and int(t.get("cost", -1)) == e.recruit_cost(int(t.get("tier", 0)))
	ok(same, "recruit_cost(tier) 与 troops.json 的 cost 全部一致")


# 5) 升级 100×n²（05 §2）
func _upgrade() -> void:
	var e = fresh()
	ok(e.upgrade_cost(1) == 100, "T1 = 100×1 = 100")
	ok(e.upgrade_cost(2) == 400, "T2 = 400（05 原例）")
	ok(e.upgrade_cost(3) == 900, "T3 = 900（05 §3 校验里那个数）")
	ok(e.upgrade_cost(4) == 1600, "T4 = 1600（05 原例）")
	ok(e.upgrade_cost(5) == 2500, "T5 = 2500")
	ok(e.upgrade_cost(6) == 3600, "T6 = 3600（05 原例）")
	ok(e.upgrade_cost(0) == 100, "T0 夹到 T1 = 100")
	ok(e.upgrade_cost(9) == 3600, "T9 夹到 T6 = 3600")


# 6) 修装备 价 × 5% / 点（05 §2；04 §4 一次最多 80 点）
func _repair() -> void:
	var e = fresh()
	ok(e.repair_cost("qin_helm_t1", 1) == 1, "布巾 20 → 1 点 = 1 钱（20×5%）")
	ok((e.repair_cost("qin_body_t6", 1) + e.repair_cost("qin_shoulder_t6", 1)) == 1440, "札甲 28800 → 1 点 = 1440 钱")
	ok((e.repair_cost("qin_body_t6", 10) + e.repair_cost("qin_shoulder_t6", 10)) == 14400, "札甲 10 点 = 14400 钱")
	ok(e.repair_cost("qin_body_t6", 0) == 0, "0 点 = 0 钱")
	ok(e.repair_cost("qin_body_t6", -5) == 0, "负点数 = 0 钱")
	ok((e.repair_cost("qin_body_t6", 200) + e.repair_cost("qin_shoulder_t6", 200)) == 115200,
		"一次最多按 80 点算（28800×5%%×80=115200，实际 %d）" % (e.repair_cost("qin_body_t6", 200) + e.repair_cost("qin_shoulder_t6", 200)))


# 7) 给钱提士气 20 钱 × 点 × 人（05 §2）
func _gift() -> void:
	var e = fresh()
	ok(e.morale_gift_cost(20, 40) == 16000, "40 人补 20 点 = 16000（05 那个例子）")
	ok(e.morale_gift_cost(1, 1) == 20, "1 人补 1 点 = 20")
	ok(e.morale_gift_cost(10, 100) == 20000, "100 人补 10 点 = 20000")
	ok(e.morale_gift_cost(0, 40) == 0, "0 点 = 0 钱")
	ok(e.morale_gift_cost(-5, 10) == 0, "负点数 = 0 钱")
	ok(e.morale_gift_cost(20, 0) == 0, "0 人 = 0 钱")


# 8) 产业：工坊 1500 / 田庄 900 / 商号 2200±40%，同种子可复现（05 §4）
func _industry() -> void:
	var e = fresh()
	ok(e.industry_income("workshop") == 1500, "工坊 1500/年")
	ok(e.industry_income("workshop", 7) == 1500, "工坊不带波动（种子 7 也是 1500）")
	ok(e.industry_income("farm") == 900, "田庄 900/年")
	ok(e.industry_income("田庄") == 900, "田庄也能用中文名调")
	ok(e.industry_income("工坊") == 1500, "工坊中文名同值")
	ok(e.industry_cost("workshop") == 5000, "工坊投入 5000")
	ok(e.industry_cost("farm") == 3000, "田庄投入 3000")
	ok(e.industry_cost("trading_house") == 8000, "商号投入 8000")
	ok(e.industry_cost("没有这个产业") == 0, "没有的产业 → 0")

	var s1: int = e.industry_income("trading_house", 1)
	var s1b: int = e.industry_income("trading_house", 1)
	var s1c: int = e.industry_income("商号", 1)
	ok(s1 == s1b and s1 == s1c, "商号同种子结果相同（%d）" % s1)
	ok(s1 >= 1320 and s1 <= 3080, "商号在 2200×[0.6,1.4] 内（实际 %d）" % s1)

	var lo := 99999
	var hi := 0
	var distinct := {}
	for sd in 50:
		var v: int = e.industry_income("trading_house", sd)
		lo = mini(lo, v)
		hi = maxi(hi, v)
		distinct[v] = true
	ok(lo >= 1320 and hi <= 3080, "50 个种子全在区间内（%d–%d）" % [lo, hi])
	ok(distinct.size() > 5, "不同种子有不同结果（%d 种）" % distinct.size())
	ok(hi > lo, "商号确实会波动")
	ok(e.industry_income("没有这个产业") == 0, "没有的产业年产出 → 0")


# 9) 1000 钱 = 1 负重（05 §1）
func _weight() -> void:
	var e = fresh()
	ok(near(e.money_weight(0), 0.0), "0 钱 = 0 负重")
	ok(near(e.money_weight(1000), 1.0), "1000 钱 = 1 负重")
	ok(near(e.money_weight(2500), 2.5), "2500 钱 = 2.5 负重")
	ok(near(e.money_weight(999), 0.999), "999 钱 = 0.999 负重")
	ok(near(e.money_weight(-100), 0.0), "负数按 0（不出现负负重）")
	e.gold = 4000
	ok(near(e.wallet_weight(), 4.0), "wallet_weight 跟着 gold 走")


# 10) 买卖：不出现负数
func _trade() -> void:
	var e = fresh()
	e.gold = 1000
	var r: Dictionary = e.buy("qin_helm_t1", 5)
	ok(bool(r["ok"]), "买 5 件布巾成功")
	ok(int(r["paid"]) == 100, "花了 100（5×20）")
	ok(e.gold == 900, "钱 1000 → 900")
	ok(int(e.inventory.get("qin_helm_t1", 0)) == 5, "背包 5 件")

	var poor: Dictionary = e.buy("qin_body_t6", 1)
	ok(not bool(poor["ok"]), "买不起 23040 的身甲 → 失败")
	ok(e.gold == 900, "失败不动钱")
	ok(int(poor["short"]) == 23040 - 900, "报出还差多少（%d）" % int(poor["short"]))

	ok(not bool(e.buy("qin_helm_t1", 0)["ok"]), "数量 0 → 失败")
	ok(not bool(e.buy("qin_helm_t1", -3)["ok"]), "数量负数 → 失败")
	ok(not bool(e.buy("没有这个货", 1)["ok"]), "不认识的货 → 失败")
	ok(e.gold == 900, "以上失败都没动钱")

	var s: Dictionary = e.sell("qin_helm_t1", 2)
	ok(bool(s["ok"]), "卖 2 件成功")
	ok(int(s["unit"]) == 10, "卖价 = 20×0.5 = 10（04 §5）")
	ok(int(s["earned"]) == 20, "进账 20")
	ok(e.gold == 920, "钱 900 → 920")
	ok(int(e.inventory.get("qin_helm_t1", 0)) == 3, "背包剩 3 件")

	var over: Dictionary = e.sell("qin_helm_t1", 99)
	ok(not bool(over["ok"]), "没有 99 件 → 卖失败")
	ok(e.gold == 920, "卖失败不动钱")
	ok(not bool(e.sell("qin_helm_t1", 0)["ok"]), "卖 0 件 → 失败")
	ok(not bool(e.sell("没有这个货", 1)["ok"]), "卖不认识的货 → 失败")

	ok(int(e.sell("qin_helm_t1", 3)["have"]) == 0, "全卖光 have = 0")
	ok(not e.inventory.has("qin_helm_t1"), "卖光的货从背包里消失（不留 0）")

	# 交易技能加价
	ok(e.sell_price_of("qin_helm_t1", 0) == 10, "交易 0 → 10")
	ok(e.sell_price_of("qin_helm_t1", 10) == 13, "交易 10 → 13（×1.3）")

	# 穷钱包：钱不会变负
	var broke = fresh()
	broke.gold = 5
	ok(not bool(broke.buy("qin_helm_t1", 1)["ok"]), "5 钱买 20 的东西 → 失败")
	ok(broke.gold == 5, "钱还是 5，没有变负")
	ok(broke.can_afford(5) and not broke.can_afford(6), "can_afford 边界对")
	ok(broke.add_gold(100) == 105, "add_gold 进账")
	ok(broke.add_gold(-50) == 105, "负数不进账（不会莫名扣钱）")


# 11) 存档往返
func _save() -> void:
	var e = fresh()
	e.gold = 1234
	e.buy("food_salt", 3)
	var d: Dictionary = e.to_dict()
	ok(JSON.parse_string(JSON.stringify(d)) != null, "to_dict 能 JSON 往返")
	var q := Econ.new()
	q.from_dict(JSON.parse_string(JSON.stringify(d)))
	ok(q.gold == e.gold, "往返钱一致（%d）" % q.gold)
	ok(int(q.inventory.get("food_salt", 0)) == 3, "往返背包一致")

	var empty := Econ.new()
	empty.from_dict({})
	ok(empty.gold == 0 and empty.inventory.is_empty(), "空档 {} 不炸")

	var bad := Econ.new()
	bad.from_dict({"gold": -5, "inventory": {"x": -2}})
	ok(bad.gold == 0 and bad.inventory.is_empty(), "负数存档夹到 0（不出现负钱）")


# 12) 和 equipment.gd 的卖价公式必须一条
func _crosscheck() -> void:
	var e = fresh()
	var eq := Equip.new()
	eq.load_tables()
	var same := true
	for id in ["qin_helm_t1", "qin_body_t4", "qin_shoulder_t4", "w_bow_t2"]:
		for trade in [0, 5, 10]:
			same = same and e.sell_price_of(id, trade) == eq.sell_price(id, trade)
	ok(same, "economy.sell_price_of 与 equipment.sell_price 逐项相同（4 件 × 3 档交易）")


# 13) 边界：05 §5 二十等爵是提案，不许实现
func _scope() -> void:
	var e := Econ.new()
	ok(not e.has_method("rank_discount"), "没有爵位折扣（05 §5 是提案）")
	ok(not e.has_method("industry_limit"), "没有爵位产业上限（05 §5 是提案）")
	ok(not e.has_method("ransom_price"), "没有赎人按爵位（05 §5 是提案）")
	var d: Dictionary = e.to_dict()
	ok(not d.has("rank") and not d.has("peerage"), "存档里没有爵位字段")
