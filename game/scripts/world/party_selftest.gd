extends SceneTree
## party.gd 的 headless 自检（T1 验收第 2 条）。
## 跑法：godot --headless --path game --script res://scripts/world/party_selftest.gd
##       （或 tools/test/party_selftest.ps1，它顺带查 main.gd 的存档字段数）
## 退出码 0 = 全过；1 = 有断言失败。输出末尾一行必须是「全部通过」。

const PartyScript := preload("res://scripts/world/party.gd")
const TROOPS := "res://data/generated/troops.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[party-selftest] 开始")

	_contract_signature()
	_load_table()
	_capacity()
	_recruit()
	_morale()
	_flee()
	_retire()
	_save_roundtrip()

	print("")
	if fails == 0:
		print("[party-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[party-selftest] 失败 %d / %d" % [fails, checks])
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


# 1) 合同里的 8 个函数必须都在
func _contract_signature() -> void:
	var p := PartyScript.new()
	for fn in ["load_table", "add_soldier", "remove_soldier", "count",
			"avg_morale", "get_soldier", "to_dict", "from_dict"]:
		ok(p.has_method(fn), "有合同函数 %s" % fn)


# 2) 读兵种表
func _load_table() -> void:
	var p := PartyScript.new()
	ok(p.load_table(TROOPS), "load_table(troops.json) 成功")
	ok(p.template_ids().size() >= 500, "兵种数 ≥ 500（实际 %d）" % p.template_ids().size())
	ok(p.has_template("qin_t1_01"), "有秦廷 T1 id qin_t1_01")
	var t: Dictionary = p.get_template("qin_t1_01")
	ok(str(t.get("name", "")) == "秦戍卒", "qin_t1_01 名字 = 秦戍卒（实际 %s）" % str(t.get("name", "")))
	ok(int(t.get("tier", 0)) == 1, "qin_t1_01 阶位 = 1")
	ok(int(t.get("cost", 0)) == 30, "qin_t1_01 价 = 30（01 §3 每人 30–80）")

	ok(not p.load_table("res://data/generated/没有这个表.json"), "读不存在的表返回 false")


# 3) 编制：01 §1 上限 = 10 + 统御×3 + 英雄×5
func _capacity() -> void:
	var p := PartyScript.new()
	ok(p.max_size() == 10, "无统御无英雄 = 10（实际 %d）" % p.max_size())
	p.command = 3
	p.heroes = ["h1"]
	ok(p.max_size() == 24, "统御 3 + 英雄 1 = 24（10+9+5，实际 %d）" % p.max_size())
	p.command = 0
	p.heroes = ["h1"]
	ok(p.max_size() == 15, "无统御 + 英雄 1 = 15（10+0+5，实际 %d）" % p.max_size())
	p.heroes = ["h1", "h2", "h3", "h4", "h5", "h6", "h7", "h8"]
	ok(p.max_size() == 40, "英雄按上限 6 计 = 40（实际 %d）" % p.max_size())


# 4) 招兵：扣钱、建字段、年龄、满了不招
func _recruit() -> void:
	var p := PartyScript.new()
	ok(p.load_table(TROOPS), "（招兵）载表")
	p.gold = 100
	p.rng.seed = 20261207
	var s: Dictionary = p.add_soldier("qin_t1_01", 20)
	ok(not s.is_empty(), "招到 qin_t1_01 @20 岁")
	ok(p.count() == 1, "人数 +1（实际 %d）" % p.count())
	ok(p.gold == 70, "钱 100 → 70（实际 %d）" % p.gold)
	for k in ["id", "name", "age", "tier", "morale", "skills", "equip"]:
		ok(s.has(k), "新兵字段 %s 在" % k)
	ok(str(s.get("name", "")) != "", "新兵有名字（%s）" % str(s.get("name", "")))
	ok(int(s.get("tier", 0)) == 1, "新兵阶位 1")

	ok(p.add_soldier("没有这个兵种", 20).is_empty(), "模板不存在 → 返回 {}")
	ok(p.add_soldier("qin_t1_01", 15).is_empty(), "15 岁 → 返回 {}（16 起）")
	p.gold = 10
	ok(p.add_soldier("qin_t1_01", 20).is_empty(), "钱不够 → 返回 {}")
	ok(p.count() == 1, "失败不写进队伍（人数仍 1）")

	# 16–25 随机
	var lo := 99
	var hi := 0
	for i in 500:
		var a := p.roll_age()
		lo = mini(lo, a)
		hi = maxi(hi, a)
	ok(lo == 16 and hi == 25, "roll_age 覆盖 16–25（实际 %d–%d）" % [lo, hi])

	# 满了不招：编制 10 人
	var full := PartyScript.new()
	full.load_table(TROOPS)
	full.gold = 10000
	for i in 10:
		full.add_soldier("qin_t1_01", 20)
	ok(full.count() == 10, "能招满 10 人")
	ok(full.is_full(), "第 10 人时 is_full")
	ok(full.add_soldier("qin_t1_01", 20).is_empty(), "第 11 人 → 拒绝")


# 5) 士气：按人数加权（01 §4）
func _morale() -> void:
	var p := PartyScript.new()
	p.load_table(TROOPS)
	p.gold = 1000
	ok(near(p.avg_morale(), 0.0, 0.0001), "空队伍平均士气 0")
	p.add_soldier("qin_t1_01", 20)   # 58
	p.add_soldier("qin_t6_01", 30)   # 73
	var expect := (58.0 + 73.0) / 2.0
	ok(near(p.avg_morale(), expect, 0.0001),
		"平均士气 (58+73)/2 = %.1f（实际 %.1f）" % [expect, p.avg_morale()])
	var s: Dictionary = p.get_soldier("s_0001")
	ok(not s.is_empty(), "get_soldier(s_0001) 取得到")
	s["morale"] = 100
	ok(near(p.avg_morale(), (100.0 + 73.0) / 2.0, 0.0001), "get_soldier 返回的是真身（改了立刻生效）")

	# 01 §4 区间
	p.soldiers.clear()
	p.add_soldier("qin_t6_01", 30)
	p.soldiers[0]["morale"] = 85
	ok(p.morale_band()["key"] == "high", "士气 85 → high（行军 +5%）")
	p.soldiers[0]["morale"] = 50
	ok(p.morale_band()["key"] == "normal", "士气 50 → normal")
	p.soldiers[0]["morale"] = 20
	ok(p.morale_band()["key"] == "low", "士气 20 → low（行军 −15%）")
	p.soldiers[0]["morale"] = 5
	ok(p.morale_band()["key"] == "rout", "士气 5 → rout")


# 6) 01 §4.2 逃跑曲线：三个给定点 + 高士气豁免
func _flee() -> void:
	var p := PartyScript.new()
	ok(near(p.flee_chance(80), 0.0, 0.0001), "士气 80 → 0%（高士气绝对不跑）")
	ok(near(p.flee_chance(59), 0.20, 0.005), "士气 59 → 20%%（实际 %s）" % snappedf(p.flee_chance(59), 0.001))
	ok(near(p.flee_chance(49), 0.39, 0.01), "士气 49 → 39%%（实际 %s）" % snappedf(p.flee_chance(49), 0.001))
	ok(near(p.flee_chance(39), 0.887, 0.01), "士气 39 → 90%%（实际 %s）" % snappedf(p.flee_chance(39), 0.001))
	ok(near(p.flee_chance(29), 1.0, 0.0001), "士气 29 → 100%（截到 1）")
	ok(near(p.flee_chance(5), 1.0, 0.0001), "士气 <10 → 无条件 100%")


# 7) 退役 / 走人
func _retire() -> void:
	var p := PartyScript.new()
	p.load_table(TROOPS)
	p.gold = 1000
	var s: Dictionary = p.add_soldier("qin_t1_01", 59)
	ok(p.remove_soldier(str(s["id"])), "remove_soldier 返回 true")
	ok(p.count() == 0, "走掉了（人数 0）")
	ok(not p.remove_soldier("s_9999"), "走不存在的人返回 false")
	ok(p.get_soldier(str(s["id"])).is_empty(), "get_soldier 找不到 → {}")
	ok(p.add_soldier("qin_t1_01", 71).is_empty(), "71 岁不让进队（70 必走）")


# 8) 存档往返
func _save_roundtrip() -> void:
	var p := PartyScript.new()
	p.load_table(TROOPS)
	p.gold = 500
	p.command = 4
	p.heroes = ["h1", "h2"]
	p.food = ["谷物", "盐"]
	p.add_soldier("qin_t1_01", 20)
	p.add_soldier("qin_t3_02", 33)
	var d: Dictionary = p.to_dict()
	ok(JSON.stringify(d).length() > 10, "to_dict 能 JSON.stringify")
	ok(JSON.parse_string(JSON.stringify(d)) != null, "to_dict 往返 JSON 合法")

	var q := PartyScript.new()
	q.from_dict(JSON.parse_string(JSON.stringify(d)))
	ok(q.count() == p.count(), "存档往返人数一致（%d）" % q.count())
	ok(q.gold == p.gold and q.command == 4, "存档往返钱/统御一致（钱 %d）" % q.gold)
	ok(q.heroes.size() == 2 and q.food.size() == 2, "存档往返英雄/食物一致")
	ok(near(q.avg_morale(), p.avg_morale(), 0.0001),
		"存档往返平均士气 %.1f = %.1f" % [q.avg_morale(), p.avg_morale()])
	ok(str(q.get_soldier("s_0001").get("name", "")) == str(p.get_soldier("s_0001").get("name", "")),
		"存档往返名字一致")

	var empty := PartyScript.new()
	empty.from_dict({})
	ok(empty.count() == 0 and empty.gold == 0, "空档 {} 不炸，恢复成空队伍")
