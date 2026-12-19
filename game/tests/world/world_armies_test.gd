extends SceneTree
## godot --headless --path game --script res://tests/world/world_armies_test.gd -- --fresh
## 只加载正式兵种表。部队、人物、交战和读档样本都在测试内存里。
const Armies := preload("res://scripts/world/world_armies.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const HOME := Armies.PLAYER
const A := "qin_t1_01"
const B := "qin_t2_01"
var _checks := 0
var _failures := 0
var _clock: Clock
var _army: Armies


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("[军队数据] FAIL ", description)


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	_clock = Clock.new()
	_army = Armies.new(_clock)
	if not _army.load_catalog() or _army.catalog_size() != 527 + 16:
		print("[军队数据] FAIL 兵种表 ", _army.catalog_size())
		quit(1)
		return
	for test in [_stacks, _people, _battle, _bad_saves]:
		# 中途发生脚本错误的用例也不算通过。
		_check(test.call() == true, str(test.get_method()))
	print("[军队数据] 核对 %d 项，失败 %d 项" % [_checks, _failures])
	print("[军队数据] PASS" if _failures == 0 else "[军队数据] FAIL")
	quit(0 if _failures == 0 else 1)


func _reload() -> bool:
	var state := {"t": _clock.minute, "world": _clock.snapshot(), "armies": _army.snapshot()}
	var data: Dictionary = JSON.parse_string(JSON.stringify(state, "", true, true))
	var clock := Clock.new()
	clock.restore(data.t, data.world)
	var armies := Armies.new(clock)
	if not armies.load_catalog() or not armies.restore(data.armies):
		return false
	data.armies.groups.clear()
	_clock = clock
	_army = armies
	return _army.snapshot().groups.has(HOME)


func _stacks() -> bool:
	_check(not _army.has_companions() and _army.snapshot() == Armies.empty_snapshot(), "开局没有测试兵员")
	_check(_army.create_army("east", "乙") and _army.create_army("far", "丙"), "建队")
	_check(not _army.create_army(HOME) and not _army.create_army(" "), "拒绝重名或空编号")
	_check(_army.add_troops(HOME, A, 400) and _army.add_troops(HOME, A, 600), "同兵种合并")
	var snap := _army.snapshot()
	_check(_army.soldier_count() == 1000 and snap.groups[HOME].units == {A: 1000}
			and snap.people.is_empty() and _clock.snapshot().people.is_empty(), "千人仅一条数量，不创建个人")
	print("[军队数据] 模板=", _army.catalog_size(), " 士兵=", _army.soldier_count(),
			" 兵种记录=", snap.groups[HOME].units.size(), " 个人记录=", snap.people.size())
	snap.groups[HOME].units[A] = 1
	var rows := _army.roster()
	for id in _army.catalog():
		_check(_army.division(id) in [1,2,3,4],"兵种预设 "+id)
	_check(_army.division("qin_t2_02")==3 and _army.division("qin_t3_02")==2,"秦骑和弩士默认编组")
	_check(_army.assign_division(A,9) and _army.rename_division(9,"后营") and _army.division_counts().get(9)==1000,"自定义兵种组")
	var grouped:Dictionary = JSON.parse_string(JSON.stringify(_army.snapshot()))
	_check(_army.restore(grouped) and _army.division_name(9)=="后营" and _army.division(A)==9,"编组跨档")
	grouped.divisions.units[A] = 12
	_check(not _army.restore(grouped) and _army.division(A)==9,"坏编组被拒绝")
	_check(_army.assign_division(A,1) and _army.rename_division(9,"组9"),"恢复默认")
	rows.units[0].count = 2
	_check(_army.soldier_count() == 1000, "名册与快照的兵数均为副本")
	for n in [0, -1, 1.5, "2", INF, NAN, true, Armies.MAX_EXACT]:
		_check(not _army.add_troops(HOME, A, n), "无效增员 %s" % str(n))
	_check(not _army.add_troops(HOME, "?", 1) and not _army.add_troops("?", A, 1), "拒绝未知兵种和未知队伍")
	_check(_army.transfer(HOME, "east", A, 220) and _army.soldier_count() == 780
			and _army.soldier_count("east") == 220, "跨队调动守恒")
	snap = _army.snapshot()
	_check(not _army.transfer(HOME, "east", A, 781) and not _army.transfer(HOME, HOME, A, 1)
			and not _army.transfer(HOME, "?", A, 1) and not _army.transfer(HOME, "east", A, 0.5)
			and _army.snapshot() == snap, "无效调动整笔回滚")
	_check(_army.transfer("east", HOME, A, 220) and _army.roster("east").units.is_empty(), "调空后移除零数记录")
	_check(_army.add_troops("far", "greek_t3_02", 11) and _army.add_troops("far", "rome_t3_02", 17), "加载同名兵种")
	var units: Array = _army.roster("far").units
	_check(units.size() == 2 and units[0].name == units[1].name and units[0].id != units[1].id
			and units[0].label != units[1].label
			and _army.soldier_count("far") == 28, "同名但编号不同的兵种不可合并")
	return true


func _people() -> bool:
	_clock.set_border("甲", "乙")
	_clock.set_country("甲")
	_check(_army.register("g", "江宁", "general", 30, "far")
			and _army.register("h", "江宁", "hero", 20, HOME), "同名人物分开登记")
	_check(not _army.register("g", "他人", "hero", 18, HOME)
			and not _army.register(HOME, "主角", "general", 18, HOME)
			and not _army.register("s", "普通兵", "soldier", 18, HOME), "拒绝重复身份及普通兵个人档")
	_clock.advance(3 * Clock.YEAR)
	_check(_army.profile("g").age == 30 and not _clock.knows("g")
			and _army.profile("h").age == 23 and _clock.knows("h"), "远国未识将领冻结，同行英雄独立变老")
	_check(_army.assign("g", "east"), "未识将领转入活跃区")
	_clock.advance(1.5 * Clock.YEAR)
	_check(_army.assign("g", "far") and _army.profile("g").age == 31, "转队按原区域结清年龄")
	_clock.advance(2 * Clock.YEAR)
	_check(_reload() and _army.profile("g").age == 31 and _army.profile("h").age == 26, "远国冻结与熟人年龄读档")
	_check(_army.introduce("g") and not _army.introduce("g") and _clock.knows("g"), "结识只登记一次")
	_clock.advance(Clock.YEAR / 2.0)
	_check(_army.profile("g").age == 32 and not _army.snapshot().people.g.has("age_min"),
			"结识保留半岁余量，之后只走全球时钟")
	_check(_army.assign("g", HOME) and _army.roster("far").members.is_empty()
			and _army.roster().members.size() == 2 and not _army.assign("g", HOME), "将领唯一归属")
	_clock.schedule("g", _clock.minute, "ill")
	var view := _army.roster()
	view.members[0].name = "改名"
	_check(_army.profile("g").ill and not _army.profile("h").ill and _army.profile("g").name == "江宁",
			"同名人物病情互不影响，修改名册副本无效")
	_check(_army.register("other", "平", "general", 45, "far") and _army.assign("other", HOME)
			and _clock.knows("other") and _army.assign("other", ""), "入玩家队自动结识，离队记忆保留")
	return true


func _battle() -> bool:
	_check(_army.add_troops(HOME, B, 50), "补充第二兵种")
	var before := _army.snapshot()
	_check(_army.begin_battle(HOME, {A: 1001}).is_empty() and _army.begin_battle(HOME, {}, ["h", "h"]).is_empty()
			and _army.begin_battle(HOME, {}, ["other"]).is_empty() and _army.snapshot() == before, "出场校验整批生效")
	var ticket := _army.begin_battle(HOME, {A: 900, B: 50}, ["g", "h"])
	var serial: int = ticket.serial
	ticket.members.clear()
	ticket.units[A] = 0
	var copy := _army.pending_battle(HOME)
	copy.units.clear()
	_check(_army.pending_battle(HOME).units[A] == 900 and _army.pending_battle(HOME).members.size() == 2,
			"出场与待结算查询返回副本")
	_check(_army.begin_battle(HOME, {A: 1}).is_empty() and not _army.assign("g", "far")
			and not _army.transfer(HOME, "east", A, 101) and _army.transfer(HOME, "east", A, 100), "锁住出场者，余兵可调")
	_check(_reload() and _army.pending_battle(HOME).serial == serial, "读档保留出场批次")
	before = _army.snapshot()
	var life := _clock.snapshot()
	_check(not _army.settle(HOME, serial + 1, {A: 2}) and not _army.settle("east", serial, {A: 2})
			and not _army.settle(HOME, serial, {A: 5, B: 51}, ["g"])
			and not _army.settle(HOME, serial, {A: 5}, ["g", "other"])
			and not _army.settle(HOME, serial, {A: 5}, ["g", "g"])
			and not _army.settle(HOME, serial, {A: -1})
			and _army.snapshot() == before and _clock.snapshot() == life, "序号、战损或人物出错时整批拒收")
	_check(_army.settle(HOME, serial, {A: 25, B: 50}, ["g"]) and _army.soldier_count() == 875
			and _army.roster().units.size() == 1 and _army.roster().members.size() == 1, "正常结算，未损兵员与人物保留")
	_check(not _army.profile("g").alive and not _clock.living("g") and not _army.assign("g", HOME)
			and not _army.introduce("g") and not _army.register("g", "他人", "hero", 20, HOME), "死者离队且不可复活")
	_check(_reload() and not _army.settle(HOME, serial, {A: 25}, ["g"])
			and _clock.person("g").history.size() == 2 and _army.soldier_count() == 875, "重发战损不再扣人")
	var again := _army.begin_battle(HOME, {A: 1})
	_check(again.serial > serial and not _army.settle(HOME, serial, {A: 1})
			and _army.settle(HOME, again.serial, {}) and not _army.settle(HOME, again.serial, {})
			and _army.soldier_count() == 875, "无损退场只能结算一次，旧序号不影响新场次")
	var last := _army.begin_battle(HOME, {}, ["h"])
	_clock.schedule("h", _clock.minute + 1, "death")
	_clock.advance(2)
	_check(_reload() and _army.settle(HOME, last.serial, {}, ["h"])
			and _clock.person("h").history.size() == 1 and _army.roster().members.is_empty(),
			"出场中世界事件已致死，不重复结算")
	_check(_army.register("unmet", "沐", "general", 29, "far"), "远国未识将领")
	var away := _army.begin_battle("far", {}, ["unmet"])
	_check(_army.settle("far", away.serial, {}, ["unmet"]) and not _clock.meet("unmet", 18)
			and not _clock.knows("unmet") and _army.profile("unmet").age == 29, "未识将领阵亡后不能从时钟重新登记")
	_check(_reload() and not _army.profile("unmet").alive and _army.profile("unmet").age == 29
			and not _army.introduce("unmet") and not _clock.meet("unmet", 18)
			and not _army.assign("unmet", HOME) and not _clock.knows("unmet"), "未识将领阵亡读档仍不可结识")
	return true


func _bad_saves() -> bool:
	var one := _army.begin_battle(HOME, {A: 20})
	var two := _army.begin_battle("east", {A: 30})
	_check(not one.is_empty() and not two.is_empty() and _reload(), "不同队伍同时有待结算批次")
	var valid := _army.snapshot()
	var bad := []
	for n in [0, -3, 1.25, NAN, "50", Armies.MAX_EXACT + 1]:
		var broken := _army.snapshot()
		broken.groups[HOME].units[A] = n
		bad.append(broken)
	var missing := _army.snapshot()
	missing.groups.erase(HOME)
	bad.append(missing)
	var unknown := _army.snapshot()
	unknown.groups[HOME].units["unknown"] = 1
	bad.append(unknown)
	var wrong := _army.snapshot()
	wrong.people.other.army = "missing"
	bad.append(wrong)
	var revived := _army.snapshot()
	revived.people.g.army = HOME
	bad.append(revived)
	var duplicate := _army.snapshot()
	duplicate.groups.east.battle.serial = one.serial
	bad.append(duplicate)
	var dup_person := _army.snapshot()
	dup_person.groups.east.battle.members = ["g"]
	dup_person.groups[HOME].battle.members = ["g"]
	bad.append(dup_person)
	var over := _army.snapshot()
	over.groups.east.battle.units[A] = 101
	bad.append(over)
	var stale := _army.snapshot()
	stale.next_serial = two.serial
	bad.append(stale)
	bad.append_array([null, {}, {"v": 999}])
	for i in bad.size():
		_check(not _army.restore(bad[i]) and _army.snapshot() == valid, "拒收坏档且原状态不变 %d" % i)
	_check(_army.settle(HOME, one.serial, {}) and _army.settle("east", two.serial, {}), "拒收坏档后仍可正常结算")
	_check(_army.register("traveler", "程", "general", 41, "far"), "远方将领")
	_clock.advance(Clock.YEAR)
	_check(_army.set_country("far", "甲") and _army.profile("traveler").age == 41, "整队换国时不补冻结时间")
	_clock.advance(Clock.YEAR)
	_check(_army.set_country("far", "丙") and _reload(), "整队离开并读档")
	_clock.advance(Clock.YEAR)
	_check(_army.profile("traveler").age == 42, "未结识将领只推进活跃的一年")
	return true
