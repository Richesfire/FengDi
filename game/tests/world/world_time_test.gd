extends SceneTree
## godot --headless --path game --script res://tests/world/world_time_test.gd -- --fresh
## 只使用内存里的虚构政权和人物，不读写玩家存档。
const Clock := preload("res://scripts/world/world_time.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		print("[世界时钟] FAIL ", label)


func _round_trip(clock: Clock) -> Clock:
	var data: Dictionary = JSON.parse_string(JSON.stringify({"t": clock.minute, "world": clock.snapshot()}))
	var restored := Clock.new()
	restored.restore(data.t, data.world)
	return restored


func _run() -> void:
	_check(Clock.DAY == 1440.0 and Clock.YEAR == 360 * Clock.DAY, "一年 360 天")
	_check(is_equal_approx(3.0 * Clock.RATE, 1.0), "现实 3 秒过游戏 1 分钟")
	_check(Clock.year_text(0.0) == "公元前 209 年", "起始年份")
	_check(Clock.year_text(209 * Clock.YEAR - 1) == "公元前 1 年", "公元前末分钟")
	_check(Clock.year_text(209 * Clock.YEAR) == "公元 1 年", "跨纪元无零年")
	_countries()
	_regions()
	_people()
	_invalid()
	print("[世界时钟] PASS" if _failures == 0 else "[世界时钟] FAIL 共 %d 项" % _failures)
	quit(0 if _failures == 0 else 1)


func _countries() -> void:
	var clock := Clock.new()
	clock.set_border("甲", "乙")
	clock.set_border("乙", "丙")
	clock.set_country("甲")
	clock.advance(Clock.DAY)
	_check(clock.active_countries().size() == 2 and clock.country_minutes("甲") == Clock.DAY
			and clock.country_minutes("乙") == Clock.DAY and clock.country_minutes("丙") == 0, "只推进本国和直接邻国")
	clock = _round_trip(clock)
	clock.set_country("乙")
	clock.advance(Clock.DAY)
	_check(clock.country_minutes("甲") == 2 * Clock.DAY and clock.country_minutes("丙") == Clock.DAY,
			"接壤对称，远国恢复不补时")
	clock.set_border("丙", "乙", false)
	clock.advance(15)
	clock.set_border("乙", "丙")
	clock.set_border("乙", "丙")
	clock.advance(5)
	_check(clock.country_minutes("丙") == Clock.DAY + 5, "断开后冻结，重复接壤不重复计时")
	clock.set_country("")
	clock.advance(500)
	_check(clock.active_countries().is_empty() and clock.country_minutes("乙") == 2 * Clock.DAY + 20,
			"无归属时不推测国境")
	for i in range(100):
		clock.set_country("甲" if i % 2 == 0 else "丙")
		clock.advance(0.5)
		if i % 10 == 0:
			clock = _round_trip(clock)
	_check(clock.country_minutes("甲") == 2 * Clock.DAY + 45 and clock.country_minutes("乙") == 2 * Clock.DAY + 70
			and clock.country_minutes("丙") == Clock.DAY + 30, "反复换国和读档无重计")


func _people() -> void:
	var clock := Clock.new()
	clock.set_country("丙")
	_check(clock.meet("故人", 30), "首次相识")
	clock.set_country("甲")
	var first := clock.minute
	_check(clock.schedule("故人", first + 2 * Clock.YEAR, "death"), "登记死亡事件")
	clock.schedule("故人", first + 3 * Clock.YEAR, "well")
	clock.schedule("故人", first + 10, "ill")
	clock.schedule("故人", first + 10, "event", "迁居")
	clock.schedule("故人", first + 10, "well")
	clock.schedule("故人", first + Clock.YEAR, "ill")
	clock.advance(9)
	clock = _round_trip(clock)
	_check(clock.person("故人").history.is_empty(), "未来事件不提前执行")
	clock.advance(1)
	var p := clock.person("故人")
	_check(not p.ill and p.history.size() == 3 and p.history[0].kind == "ill"
			and p.history[1].detail == "迁居" and p.history[2].kind == "well", "同刻事件读档后维持登记顺序")
	clock.advance(Clock.YEAR - 10)
	p = clock.person("故人")
	_check(p.age == 31 and p.ill and p.alive and clock.country_minutes("丙") == 0, "远国冻结期间熟人照常老去、生病")
	clock.set_country("丙")
	_check(not clock.meet("故人", 18) and clock.person("故人").age == 31, "重逢不重置年龄")
	clock = _round_trip(clock)
	clock.advance(5 * Clock.YEAR)
	p = clock.person("故人")
	_check(not p.alive and not p.ill and p.age == 32 and p.died == first + 2 * Clock.YEAR
			and p.history.size() == 5, "大跨度推进，死亡后不再增长年龄或触发生前事件")
	clock = _round_trip(clock)
	_check(not clock.meet("故人", 0) and not clock.schedule("故人", clock.minute, "well")
			and clock.person("故人").history.size() == 5, "死者读档不复活、不重放事件")


func _invalid() -> void:
	var clock := Clock.new()
	clock.advance(-1)
	clock.advance(INF)
	clock.advance(NAN)
	clock.set_border("", "甲")
	clock.set_border("甲", "甲")
	_check(clock.minute == Clock.START and clock.snapshot().edges.is_empty(), "非法时长和边界无效")
	_check(not clock.meet("", 0) and not clock.meet("错", NAN) and not clock.meet("错", -1), "拒绝非法人物")
	_check(not clock.schedule("陌生人", clock.minute, "event") and clock.person("陌生人").is_empty(), "不创建陌生人")
	clock.meet("乙", 20)
	_check(not clock.schedule("乙", clock.minute - 1, "ill") and not clock.schedule("乙", INF, "event")
			and not clock.schedule("乙", clock.minute, "unknown"), "拒绝无效事件")
	_check(clock.schedule("乙", clock.minute, "ill") and clock.person("乙").ill, "当前事件立即结算")
	clock.restore(NAN, {"elapsed": {"甲": -10, "乙": "x"}, "edges": [null, []],
			"people": {"坏": {}}, "pending": [null, {"at": 500, "id": "坏", "kind": "ill"}]})
	_check(clock.minute == Clock.START and clock.country_minutes("甲") == 0 and clock.country_minutes("乙") == 0
			and clock.person("乙").is_empty() and clock.person("坏").is_empty() and clock.snapshot().pending.is_empty(),
			"无效存档字段不会污染时钟或遗留旧人物")


func _regions() -> void:
	var clock := Clock.new()
	var regions := preload("res://scripts/world/world_regions.gd").new()
	regions.index([{"id": "a", "name": "甲城", "lon": 110, "lat": 30, "kind": "城", "faction": "甲"},
			{"id": "b", "name": "空城", "lon": 111, "lat": 30, "kind": "城", "faction": null},
			{"id": "c", "name": "乙城", "lon": 112, "lat": 30, "kind": "都", "faction": "乙"}])
	clock.add_borders([["甲", "乙"], ["乙", "丙"], [], ["甲", null]])
	regions.visit(clock, Vector2(110, 30))
	clock.advance(20)
	regions.visit(clock, Vector2(110.95, 30))
	_check(clock.country == "甲" and clock.country_minutes("乙") == 20 and clock.country_minutes("丙") == 0,
			"连续野外保留已确认归属，最近城市不充当国界")
	regions.visit(clock, Vector2(111, 30))
	_check(clock.active_countries().is_empty(), "空归属不能变成名叫 null 的政权")
	regions.visit(clock, Vector2(112, 30))
	_check(clock.country == "乙" and clock.active_countries().size() == 3, "进入新聚落切换范围")
	regions.visit(clock, Vector2(110.95, 30), true)
	_check(clock.country.is_empty(), "跨区旅行落在野外，不延用出发地归属")
