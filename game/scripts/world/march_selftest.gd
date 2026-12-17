extends SceneTree
## march.gd 的 headless 自检（T11 验收第 1 条：≥50 项）。
## 跑法：godot --headless --path game --script res://scripts/world/march_selftest.gd
##       （或 tools/test/march_selftest.ps1，它顺带跑 party 67 / equipment 117 / 主存档版本与字段）
## 退出码 0 = 全过。输出末尾一行必须是「全部通过」。

const March := preload("res://scripts/world/march.gd")
const Party := preload("res://scripts/world/party.gd")
const TROOPS := "res://data/generated/troops.json"

var fails := 0
var checks := 0


func _initialize() -> void:
	print("[march-selftest] 开始")

	_tiers()
	_capacity()
	_men_penalty()
	_cargo()
	_morale()
	_speed()
	_days()
	_party_bridge()
	_pending()

	print("")
	if fails == 0:
		print("[march-selftest] 全部通过（%d 项）" % checks)
		quit(0)
	else:
		printerr("[march-selftest] 失败 %d / %d" % [fails, checks])
		quit(1)


func ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)


func near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


# 1) 五档：00 §3 原文的五个数
func _tiers() -> void:
	var m := March.new()
	ok(m.tier_keys().size() == 5, "五档（实际 %d 档）" % m.tier_keys().size())
	for pair in [["solo_fast", 70.0], ["solo_plain", 50.0], ["mounted", 40.0], ["party", 30.0], ["cart", 22.0]]:
		ok(near(m.km_of(str(pair[0])), float(pair[1])), "%s = %.0f km/天" % [str(pair[0]), float(pair[1])])

	ok(m.tier_of({}) == "solo_fast", "什么都不给 = 单人快马轻装（单人默认）")
	ok(m.tier_of({"fast": false}) == "solo_plain", "fast=false = 单人常速")
	ok(m.tier_of({"mounted": true}) == "mounted", "骑马 = 骑马·少量随从")
	ok(m.tier_of({"mounted": true, "party": true}) == "party", "骑马又带部队 = 带部队步行（人多的说）")
	ok(m.tier_of({"party": true, "cart": true}) == "cart", "又带部队又带车 = 带辎重车")
	ok(m.tier_of({"mounted": true, "party": true, "cart": true}) == "cart", "三样都有 = 带辎重车（最慢）")
	ok(m.label_of("cart") == "带辎重车", "档位名字对得上 00 §3")
	ok(m.label_of("没有这档") == "", "没有的档位 → 空名")
	ok(near(m.base_speed({"cart": true}), 22.0), "base_speed 与档位一致")


# 2) 编制换算：01 §1 上限 = 10 + 统御×3 + 英雄×5（英雄上限 6）
func _capacity() -> void:
	var m := March.new()
	ok(m.roster_cap(0, 0) == 10, "白板 = 10 人")
	ok(m.roster_cap(3, 1) == 24, "统御 3 + 英雄 1 = 24（实际 %d）" % m.roster_cap(3, 1))
	ok(m.roster_cap(3, 6) == 49, "统御 3 + 英雄 6 = 49（实际 %d）" % m.roster_cap(3, 6))
	ok(m.roster_cap(3, 9) == 49, "英雄 9 个也只按 6 算（实际 %d）" % m.roster_cap(3, 9))
	ok(m.roster_cap(-5, -2) == 10, "负统御/负英雄不炸，等于白板")
	ok(m.roster_cap(1, 0) == 13, "统御 1 = 13")

	# 256 上限：10 + 3c + 30 = 256 → c = 72
	ok(m.command_for_cap(256, 6) == 72, "256 人需要统御 72（实际 %d）" % m.command_for_cap(256, 6))
	ok(m.roster_cap(72, 6) == 256, "统御 72 + 英雄 6 = 256 恰好")
	ok(m.roster_cap(71, 6) == 253, "统御 71 = 253，差 3 人")
	ok(m.command_for_cap(256, 0) == 82, "没英雄时要统御 82（10+246+0=256）")
	ok(m.roster_cap(82, 0) == 256, "验证：82 统御 + 0 英雄 = 256")
	ok(m.command_for_cap(10, 0) == 0, "目标就是 10 人时不需要统御")
	ok(m.command_for_cap(5, 0) == 0, "目标比白板还低 → 0")


# 3) 人数惩罚：每超 10 人 −1 km/天
func _men_penalty() -> void:
	var m := March.new()
	ok(near(m.size_penalty(0), 0.0), "0 人 −0")
	ok(near(m.size_penalty(10), 0.0), "10 人 −0")
	ok(near(m.size_penalty(11), 0.0), "11 人还是 −0（不满一档）")
	ok(near(m.size_penalty(20), 1.0), "20 人 −1")
	ok(near(m.size_penalty(30), 2.0), "30 人 −2")
	ok(near(m.size_penalty(100), 9.0), "100 人 −9（01 §1 点名的那两个数）")
	ok(near(m.size_penalty(256), 24.0), "256 人 −24")


# 4) 辎重 / 负重：01 §6 + 04 §1
func _cargo() -> void:
	var m := March.new()
	ok(near(m.cargo_capacity(0, 0, false), 0.0), "没车没马没背包 = 0")
	ok(near(m.cargo_capacity(0, 0, true), 25.0), "只有背包 = 25（04 §1）")
	ok(near(m.cargo_capacity(1, 0, true), 175.0), "1 辆车 + 背包 = 175")
	ok(near(m.cargo_capacity(2, 2, true), 355.0), "2 车 + 2 驮马 + 背包 = 355（300+30+25）")
	ok(near(m.cargo_capacity(-1, -1, true), 25.0), "负数当 0，不炸")

	ok(near(m.overload_ratio(100.0, 200.0), 0.5), "载重比 0.5")
	ok(near(m.overload_ratio(0.0, 0.0), 0.0), "0 载重 0 容量 → 0")
	ok(m.overload_ratio(10.0, 0.0) == INF, "有货没容量 → 无穷（装不下）")

	ok(near(m.overload_mult(0.0, 150.0), 1.0), "空车 → ×1.0")
	ok(near(m.overload_mult(150.0, 150.0), 1.0), "刚好装满（100%）→ ×1.0")
	ok(near(m.overload_mult(180.0, 150.0), 0.8), "超 20%（120%）→ ×0.8")
	ok(near(m.overload_mult(181.0, 150.0), 0.0), "超 20.6% → 拒绝出发（×0）")
	ok(m.can_depart(180.0, 150.0), "超 20% 仍然能走")
	ok(not m.can_depart(181.0, 150.0), "超 20% 以上不许走")
	ok(not m.can_depart(10.0, 0.0), "没车还带货 → 不许走")
	ok(m.overload_label(150.0, 150.0) == "正常", "标签：正常")
	ok(m.overload_label(180.0, 150.0) == "超重（速度 ×0.8）", "标签：超重 ×0.8")
	ok(m.overload_label(200.0, 150.0) == "超重 >20%，拒绝出发", "标签：拒绝出发")


# 5) 士气档位 → 速度系数（01 §4）
func _morale() -> void:
	var m := March.new()
	ok(near(m.morale_mult(100.0), 1.05), "士气 100 → ×1.05")
	ok(near(m.morale_mult(80.0), 1.05), "士气 80 → ×1.05（含边界）")
	ok(near(m.morale_mult(79.0), 1.0), "士气 79 → ×1.0")
	ok(near(m.morale_mult(40.0), 1.0), "士气 40 → ×1.0")
	ok(near(m.morale_mult(39.0), 0.85), "士气 39 → ×0.85")
	ok(near(m.morale_mult(15.0), 0.85), "士气 15 → ×0.85")
	ok(near(m.morale_mult(14.0), 0.85), "士气 14 → ×0.85（01 没给 0–14 的数，沿用低档）")
	ok(m.morale_band(85.0) == "high", "85 → high")
	ok(m.morale_band(50.0) == "normal", "50 → normal")
	ok(m.morale_band(20.0) == "low", "20 → low")
	ok(m.morale_band(5.0) == "rout", "5 → rout")


# 6) 速度合成
func _speed() -> void:
	var m := March.new()
	ok(near(m.speed({"tier": "solo_fast"}), 70.0), "单人快马 70")
	ok(near(m.speed({"tier": "party", "men": 0, "morale": 60.0}), 30.0), "部队 0 人 → 30（按基准）")
	ok(near(m.speed({"tier": "party", "men": 20, "morale": 60.0}), 29.0), "部队 20 人 → 29")
	ok(near(m.speed({"tier": "party", "men": 100, "morale": 60.0}), 21.0), "部队 100 人 → 21")
	ok(near(m.speed({"tier": "party", "men": 256, "morale": 60.0}), 6.0), "部队 256 人 → 6（30−24）")
	ok(near(m.speed({"tier": "cart", "men": 256, "morale": 60.0}), 1.0), "256 人带车 → 夹到地板 1 km/天")
	ok(near(m.speed({"tier": "cart", "men": 20, "morale": 60.0}), 21.0), "20 人带车 22−1 = 21")
	ok(near(m.speed({"tier": "party", "men": 20, "morale": 90.0}), 29.0 * 1.05, 0.001),
		"20 人 + 高士气 = 29×1.05 = 30.45（实际 %s）" % snappedf(m.speed({"tier": "party", "men": 20, "morale": 90.0}), 0.01))
	ok(near(m.speed({"tier": "party", "men": 20, "morale": 30.0}), 29.0 * 0.85, 0.001),
		"20 人 + 低士气 = 29×0.85 = 24.65（实际 %s）" % snappedf(m.speed({"tier": "party", "men": 20, "morale": 30.0}), 0.01))
	ok(near(m.speed({"tier": "cart", "men": 0, "load": 180.0, "capacity": 150.0}), 22.0 * 0.8, 0.001),
		"带车 + 超重 20% = 22×0.8 = 17.6")
	ok(near(m.speed({"tier": "cart", "men": 0, "load": 200.0, "capacity": 150.0}), 0.0),
		"带车 + 超重 >20% → 0（拒绝出发）")
	ok(near(m.speed({"cart": true, "men": 0, "morale": 60.0}), 22.0), "自动选档：带车 22")
	ok(near(m.speed({"party": true, "men": 0, "morale": 60.0}), 30.0), "自动选档：带部队 30")
	ok(near(m.speed({"mounted": true, "men": 0, "morale": 60.0}), 40.0), "自动选档：骑马 40")
	ok(near(m.speed({"men": 0, "morale": 60.0}), 70.0), "自动选档：单人 70")

	var p := m.plan(100.0, {"tier": "party", "men": 40, "morale": 60.0})
	ok(near(float(p["km_per_day"]), 27.0), "plan：40 人部队 27 km/天")
	ok(near(float(p["days"]), 4.0), "plan：100 公里 / 27 = 3.70 → 4.0 天")
	ok(bool(p["can_depart"]), "plan：能出发")
	ok(str(p["tier"]) == "party", "plan：档位 = party")


# 7) 会和时间：距离 ÷ 速度，向上取整到 0.5 天
func _days() -> void:
	var m := March.new()
	ok(near(m.days_for(15.0, 30.0), 0.5), "15 km / 30 = 0.5 天")
	ok(near(m.days_for(16.0, 30.0), 1.0), "16 km / 30 = 0.53 → 1.0 天")
	ok(near(m.days_for(100.0, 30.0), 3.5), "100 km / 30 = 3.33 → 3.5 天")
	ok(near(m.days_for(1.0, 70.0), 0.5), "1 km / 70 → 最少 0.5 天")
	ok(near(m.days_for(0.0, 30.0), 0.5), "0 公里 → 0.5 天（00 §2 的下限）")
	ok(near(m.days_for(100.0, 0.0), -1.0), "走不了（速度 0）→ −1")
	ok(near(m.days_for(10.0, 22.0), 0.5), "10 km / 22 = 0.45 → 0.5 天")


# 8) 和 party.gd 对接：不改 party，只 duck typing
func _party_bridge() -> void:
	var m := March.new()
	var p := Party.new()
	ok(p.load_table(TROOPS), "载入兵种表")
	p.gold = 10000
	ok(p.max_size() == 10, "白板统御：编制 10 人")
	p.command = 4
	ok(p.max_size() == 22, "统御 4：编制 22 人")
	for i in 20:
		p.add_soldier("qin_t1_01", 20)
	ok(p.count() == 20, "招了 20 人")
	var km := m.speed_for_party(p, {})
	ok(near(km, 29.0), "20 人 + 默认士气 → 29 km/天（实际 %s）" % snappedf(km, 0.01))

	var low := m.speed_for_party(p, {"morale": 10.0})
	ok(near(low, 29.0 * 0.85, 0.001), "强制低士气 10 → 29×0.85 = 24.65（实际 %s）" % snappedf(low, 0.01))

	var plan := m.plan(300.0, {"tier": "party", "men": 20, "morale": 60.0})
	ok(near(float(plan["days"]), 10.5), "300 km / 29 = 10.34 → 10.5 天")

	# 256 人能不能到：统御 72 + 6 英雄
	ok(m.roster_cap(72, 6) == 256, "256 编制算得出来")
	ok(near(m.speed({"tier": "party", "men": 256, "morale": 60.0}), 6.0),
		"256 人部队只剩 6 km/天（这条进了待定，可能不是最终数值）")


# 9) 待定清单必须存在（文档没写的别自己编）
func _pending() -> void:
	var m := March.new()
	var n: int = (March.PENDING as Array).size()
	ok(n >= 4, "待定清单 %d 条" % n)
	print("  ---- 待定（01/00 没给数，按最保守解读实现了）----")
	for s in March.PENDING:
		print("    · ", str(s))
