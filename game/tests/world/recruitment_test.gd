extends SceneTree
## godot --headless --path game --script res://tests/world/recruitment_test.gd -- --fresh
## 只读正式兵种和价格表，样本聚落、模拟时间、钱袋和存档均在内存中。
const Armies := preload("res://scripts/world/world_armies.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
var _checks := 0
var _errors := 0
var _clock: Clock
var _army: Armies
var _recruits: Recruitment


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_errors += 1
		print("[招募数据] FAIL ", label)


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	for test in [_origins, _prices, _distribution, _pools, _rotation, _visits, _company, _over_limit, _bad_saves]:
		# 发生脚本异常的用例也不能记作通过。
		_check(_reset() and test.call() == true, str(test.get_method()))
	print("[招募数据] 核对 %d 项，失败 %d 项" % [_checks, _errors])
	print("[招募数据] PASS" if _errors == 0 else "[招募数据] FAIL")
	quit(0 if _errors == 0 else 1)


func _reset() -> bool:
	_clock = Clock.new()
	_clock.set_country("秦")
	_army = Armies.new(_clock)
	_recruits = Recruitment.new(_clock, _army)
	var state := Recruitment.empty_snapshot()
	state.seed = 209
	return _army.load_catalog() and _recruits.setup() and _recruits.restore(state)


func _reload() -> bool:
	var snap := {"t": _clock.minute, "world": _clock.snapshot(),
			"army": _army.snapshot(), "recruitment": _recruits.snapshot()}
	var data: Dictionary = JSON.parse_string(JSON.stringify(snap, "", true, true))
	if not _reset():
		return false
	_clock.restore(data.t, data.world)
	if not _army.restore(data.army) or not _recruits.restore(data.recruitment):
		return false
	data.recruitment.towns.clear()
	return _recruits.snapshot() == snap.recruitment


func _town(id: String, kind := "城", faction := "秦", points := 30) -> Dictionary:
	return {"id": id, "kind": kind, "faction": faction, "routes": range(points)}


func _origins() -> bool:
	for choice in [["poor", "寒门", 300], ["military", "军户", 1000], ["merchant", "商户", Recruitment.MERCHANT_START_GOLD]]:
		if not _reset():
			return false
		var offer: Dictionary = _recruits.visit(_town("a"))[0]
		_check(not _recruits.choose("?") and not _recruits.hire(offer)
				and _recruits.quote(offer).reason != "" and _army.soldier_count() == 0, "未选出身禁止交易")
		_check(_recruits.choose(choice[0]) and _recruits.origin_name() == choice[1]
				and _recruits.economy.gold == choice[2], choice[1] + " 初始钱袋")
		_recruits.economy.gold -= 1
		_check(not _recruits.choose(choice[0]) and _reload() and not _recruits.choose("merchant")
				and _recruits.origin == choice[0] and _recruits.economy.gold == choice[2] - 1, "重复选择与读档不再发钱")
		if choice[0] == "merchant":
			_check(_recruits.economy.wallet_weight() <= 3.5, "测试盘缠存读后不会超重")
			var old := _recruits.snapshot()
			old.erase("test_purse")
			old.gold = 12000
			_check(_recruits.restore(old) and _recruits.economy.gold == 12000
					and _recruits.economy.wallet_weight() == 12.0, "老商户不领测试金也不减重")
	return true


func _prices() -> bool:
	var town := _town("a")
	_recruits.choose("poor")
	var offers := _recruits.visit(town)
	var state := _recruits.snapshot()
	var prices := [30, 800, 2600, 5800]
	for i in 4:
		state.towns.a.slots[i].unit = "qin_t%d_01" % (i + 1)
	if not _recruits.restore(state):
		return false
	for i in 4:
		var quote := _recruits.quote(offers[i])
		_check(quote.cost == prices[i] and quote.tier == i + 1 and quote.premium == (i > 0),
				"%d 阶按真实兵种报价 %d 钱" % [i + 1, prices[i]])
	_check(_recruits.snapshot() == state and _army.soldier_count() == 0, "查看报价后取消不扣钱、不占名额")
	_check(_recruits.quote(offers[1]).reason.contains("500") and not _recruits.hire(offers[1])
			and _recruits.snapshot() == state and _army.soldier_count() == 0, "缺钱不能成交")
	_recruits.economy.gold = 30
	_check(_recruits.hire(offers[0]) and _recruits.economy.gold == 0 and _army.soldier_count() == 1
			and _army.snapshot().groups.player.units == {"qin_t1_01": 1}, "正好够钱时只增加一个兵种数量")
	_recruits.economy.gold = 10000
	_check(not _recruits.hire(offers[0]) and _recruits.quote(offers[0]).is_empty()
			and _recruits.economy.gold == 10000 and _army.soldier_count() == 1, "重复对话不重复入伍")
	return true


func _distribution() -> bool:
	_check(_recruits.visit(_town("empty", "城", "秦", 0)).is_empty()
			and _recruits.visit(_town("short", "城", "秦", 3)).size() == 3, "受实际可用点位限制")
	for small in [false, true]:
		var expected := [80, 20] if small else [60, 28, 10, 2]
		var capacity := 6 if small else 12
		var counts := [0, 0, 0, 0]
		var valid := true
		for i in 512:
			var kind := "县治" if small else ("都" if i % 2 == 0 else "城")
			var town := _town("%s%d" % [kind, i], kind)
			var offers := _recruits.visit(town)
			var routes := {}
			valid = valid and offers.size() == capacity
			for row in offers:
				if row.tier < 1 or row.tier > expected.size() or routes.has(row.route) or row.route not in town.routes:
					return false
				routes[row.route] = true
				counts[row.tier - 1] += 1
		_check(valid, "镇限六人，大城限十二人，每人独占一个可用位置")
		for i in expected.size():
			var pct := 100.0 * float(counts[i]) / (capacity * 512)
			_check(counts[i] > 0 and absf(pct - expected[i]) < 3.0 and (i == 0 or counts[i - 1] > counts[i]),
					"分阶抽样 %s 阶 %d 频率 %.2f%%" % ["镇" if small else "城", i + 1, pct])
		print("[招募数据] ", "镇" if small else "城", " 各阶人数 ", counts)
	return true


func _pools() -> bool:
	_recruits.choose("merchant")
	_recruits.economy.gold = 50000
	var home := _town("a", "都")
	var other := _town("b")
	var near := _town("c", "城", "赵")
	var far := _town("d", "县治", "齐")
	_clock.set_border("秦", "赵")
	var first := _recruits.visit(home)
	var original := _recruits.visit(other)
	var old: Dictionary = first[0]
	_check(_recruits.hire(old) and _recruits.visit(home).size() == 11 and _recruits.visit(other) == original,
			"一城成交不改另一座同国城市")
	_check(_recruits.hire(_recruits.visit(near)[0]) and _recruits.hire(_recruits.visit(far)[0]), "邻国与远国各招一人")
	_clock.advance(Clock.DAY - 1.0)
	_check(_reload() and _recruits.visit(home).size() == 11 and _recruits.visit(near).size() == 11
			and _recruits.visit(far).size() == 5 and not _recruits.hire(old), "冷启动保留已雇名额和补员进度")
	home.faction = "赵"
	_clock.advance(1.0)
	var next := _recruits.visit(home)
	_check(next.size() == 12 and next[0].gen == old.gen + 1 and _recruits.visit(near).size() == 12
			and _recruits.visit(other) == original, "一整天仅补已雇位置，邻国同步")
	_check(_recruits.quote(next[0]).faction.begins_with("秦") and not _recruits.hire(old)
			and _army.soldier_count() == 3, "易主后新兵保留本地文化，旧对话不可重放")
	_clock.advance(10.0 * Clock.DAY)
	_check(_recruits.visit(far).size() == 5, "远国未激活不补员")
	_clock.set_country("齐")
	_clock.advance(Clock.DAY - 1.0)
	_check(_recruits.visit(far).size() == 5, "激活远国不追补冻结期")
	_clock.advance(1.0)
	_check(_recruits.visit(far).size() == 6 and _reload() and _recruits.visit(home) != next, "本地满一天才补齐，活跃过十天的旧城已经轮换")
	var stable := _recruits.visit(home)
	_check(_reload() and _recruits.visit(home) == stable, "当天重载不重抽")
	return true


func _rotation() -> bool:
	var town := _town("seed", "城")
	_recruits.choose("merchant")
	var first := _recruits.visit(town)
	var legacy := _recruits.snapshot()
	for row: Dictionary in legacy.towns.seed.slots:
		row.unit = "qin_t2_01"
		row.erase("turn")
	_check(_recruits.restore(legacy), "旧名册自动排班")
	first = _recruits.visit(town)
	_clock.advance(3.0 * Clock.DAY - 1.0)
	_check(_recruits.visit(town) == first and _recruits.next_rotation("seed")==1, "未满三日不会赶走应募者")
	_clock.advance(1.0)
	_check(_recruits.quote(first[3]).is_empty() and not _recruits.hire(first[3]), "轮换时旧对话已失效")
	var next := _recruits.visit(town)
	_check(next.filter(func(q):return q.gen==1).size()==3 and next[0]==first[0], "按四批轮换，保留其余人选")
	var waiting := _recruits.next_rotation("seed")
	_recruits.transfer_clock("seed","齐")
	town.faction = "齐"
	_clock.advance(Clock.DAY*33)
	_check(_recruits.visit(town)==next and _recruits.next_rotation("seed")==waiting, "易主后剩余时间转移，冻结国家不补算")
	_clock.set_country("齐")
	_clock.advance(Clock.DAY*2000)
	var later := _recruits.visit(town)
	_check(later.size()==12 and later[3].gen==501 and later.any(func(q):return q.tier==1), "跨年限次换人，高阶满城也会恢复")
	_check(_reload() and _recruits.visit(town)==later and not _recruits.hire(next[0]), "读档保留轮次，旧票过期")
	return true


func _company() -> bool:
	var town := _town("ban","城","秦",16)
	town["gather_size"] = 4
	town["wards"] = range(16).map(func(i):return str(i/4))
	_recruits.choose("merchant")
	var offers := _recruits.visit(town)
	var first := offers.slice(0,4)
	var total := 0
	for o: Dictionary in first:
		total += int(_recruits.quote(o).cost)
	_recruits.economy.gold = total-1
	var before := _recruits.snapshot()
	_check(not _recruits.hire_group(first) and _army.soldier_count()==0 and before==_recruits.snapshot(),"整团差一钱一人也不扣")
	_recruits.economy.gold += 1
	for invalid: Array in [[],[offers[2],offers[2]],[offers[0],offers[4]],[offers[3],{}]]:
		_check(not _recruits.hire_group(invalid) and _army.soldier_count()==0 and _recruits.economy.gold==total,"空名单、重复、跨组或坏名额不能成交")
	var stale: Array = first.duplicate(true)
	stale[2].gen += 1
	_check(not _recruits.hire_group(stale) and _army.soldier_count()==0 and _recruits.economy.gold==total,"过期名单整单作废")
	_check(_recruits.hire_group(first) and _recruits.visit(town).size()==8 and _army.soldier_count()==4 and _recruits.economy.gold==0,"整组录入一次")
	_recruits.economy.gold = total
	_check(not _recruits.hire_group(first) and _reload() and _army.soldier_count()==4 and _recruits.visit(town).size()==8,"重载不重复领兵")
	_clock.advance(Clock.DAY)
	var next := _recruits.visit(town)
	_check(next.size()==12 and not _recruits.hire_group(first) and next[1].ward==first[1].ward,"补员只换本次空出的名额")
	_recruits.economy.gold = 100000
	_check(_recruits.hire_group([next[2],next[3]]) and _recruits.quote(next[0])!={} and _recruits.quote(next[1])!={} and _army.soldier_count()==6,"可只招同伴，原说话者留下")
	return true


func _visits() -> bool:
	var town := _town("trace","城","秦",24)
	town["wards"] = range(24)
	_recruits.choose("merchant")
	var state := _recruits.snapshot()
	state.gold = 80000
	var all_ok := true
	for seed_ in 12:
		state.seed = seed_
		if not _recruits.restore(state):
			return false
		var offers := _recruits.visit(town)
		for i in [9,6,3,0,1]:
			if i==3:
				_clock.advance(Clock.DAY/4.0)
			if not _recruits.hire(offers[i]):
				return false
		var aside := _recruits.snapshot()
		var later := []
		for i in 21:
			_clock.advance(Clock.DAY)
			later = _recruits.visit(town)
		var expected: Array = _recruits.snapshot().towns.trace.slots
		if not _recruits.restore(aside):
			return false
		var after_trip := _recruits.visit(town)
		all_ok = all_ok and after_trip==later and _recruits.snapshot().towns.trace.slots==expected
	_check(all_ok,"在外二十一日和每天回城，空缺补齐后的坊口、兵种与批次一致")
	return true


func _over_limit() -> bool:
	_recruits.choose("merchant")
	_recruits.command = 1
	_recruits.economy.gold = 20000
	var slot: Dictionary = _recruits.visit(_town("a"))[0]
	_check(_recruits.limit() == 13 and _army.add_troops("player", "qin_t1_01", 13)
			and _recruits.over() == 0 and _recruits.quote(slot).over == 1
			and _recruits.hire(slot) and _recruits.over() == 1, "软上限可突破，报价预告超编")
	var gold := _recruits.economy.gold
	_clock.advance(Clock.DAY * 0.5)
	_check(_reload() and _recruits.economy.gold == gold and _recruits.snapshot().expense == 0.5, "半钱余量读档保留")
	_army.add_troops("player", "qin_t1_01", 2)
	_clock.advance(Clock.DAY * 0.25)
	_check(_recruits.economy.gold == gold - 1 and _recruits.snapshot().expense == 0.25, "三人六小时与此前一人十二小时合计")
	_army.create_army("reserve")
	_army.transfer("player", "reserve", "qin_t1_01", 3)
	_clock.advance(Clock.DAY * 5.0)
	_check(_recruits.over() == 0 and _recruits.economy.gold == gold - 1
			and _recruits.snapshot().expense == 0.25, "调走人员立即停计且保留欠余")
	_army.transfer("reserve", "player", "qin_t1_01", 1)
	_clock.advance(Clock.DAY * 0.75)
	_check(_recruits.economy.gold == gold - 2 and _recruits.snapshot().expense == 0.0, "重回超编续计")
	for minute in 1440:
		_clock.advance(1.0)
	_check(_recruits.economy.gold == gold - 3 and is_zero_approx(_recruits.snapshot().expense),
			"逐分钟推进一天与整天等待收费一致")
	_clock.advance(50000.0 * Clock.DAY)
	_check(_recruits.economy.gold == 0 and _army.soldier_count() == 14, "没钱不扣成负数，不静默删除士兵")
	return true


func _reject(state: Variant, label: String) -> void:
	var before := _recruits.snapshot()
	_check(not _recruits.restore(state) and _recruits.snapshot() == before, "拒绝损坏存档且保留原状态 " + label)


func _bad_saves() -> bool:
	_recruits.choose("military")
	_recruits.visit(_town("a"))
	_recruits.visit(_town("b", "县治"))
	var good := _recruits.snapshot()
	for pair in [["v", 99], ["origin", "?"], ["origin", ""], ["gold", -1], ["gold", 3.2],
			["command", -1], ["expense", -0.2], ["expense", 1], ["expense", NAN], ["seed", null], ["towns", []]]:
		var bad := good.duplicate(true)
		bad[pair[0]] = pair[1]
		_reject(bad, pair[0])
	for pair in [["id", "b"], ["country", ""], ["small", 1], ["culture", "unknown"], ["slots", null]]:
		var bad := good.duplicate(true)
		bad.towns.a[pair[0]] = pair[1]
		_reject(bad, pair[0])
	for pair in [["unit", "?"], ["unit", "zhao_t1_01"], ["unit", "qin_t5_01"], ["ready", INF],
			["ready", -2], ["turn", -1], ["turn", NAN], ["turn", "坏"], ["route", -1], ["route", good.towns.a.slots[1].route], ["gen", 0.1]]:
		var bad := good.duplicate(true)
		bad.towns.a.slots[0][pair[0]] = pair[1]
		_reject(bad, pair[0])
	var damaged := good.duplicate(true)
	damaged.towns.b.slots[0].unit = "qin_t3_01"
	_reject(damaged, "三阶兵出现在镇")
	damaged = good.duplicate(true)
	damaged.towns.b.slots.append(damaged.towns.b.slots[0].duplicate())
	_reject(damaged, "镇名额超上限")
	damaged = good.duplicate(true)
	damaged.towns.a.culture = "demon"
	damaged.towns.a.slots.clear()
	_reject(damaged, "文化缺一至三阶，补员无法抽取")
	_check(_reload() and _recruits.snapshot() == good, "坏档后仍可恢复正确存档")
	return true
