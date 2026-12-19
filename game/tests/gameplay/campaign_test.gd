extends SceneTree
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Trade := preload("res://scripts/items/market_trade.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Growth := preload("res://scripts/world/world_growth.gd")
var _fails := 0
var _checks := 0
var _healed := 0.0
var clock := Clock.new()
var armies := Armies.new(clock)
var rules := Rules.new(clock, armies)
var region := Regions.new()
var game := Campaign.new(clock, armies, rules, region)
const HOME := "xianyang"


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("[城务] FAIL ", label)


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	region.load_world(clock, true)
	clock.set_country("秦")
	check(armies.load_catalog() and rules.setup() and game.setup(), "载入正式表")
	check(rules.choose("merchant") and game.growth.select("ziwei") and not game.growth.select("tianshi"), "一次选定根骨")
	_ground_stock()
	_arrow_stock()
	_trade()
	check(_gear() and _service() and _heroes() and _supply() and _growth() and _saves(), "完整流程")
	print("[城务] 核对 ", _checks, " 项，失败 ", _fails)
	print("[城务] ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _ground_stock() -> void:
	var before := game.snapshot()
	var gear := game.gear
	var arrows := "w_arrow_t1"
	var sword := "w_sword_t1"
	check(gear.add(arrows, 77, 9) and gear.put_on(arrows) and gear.add(arrows, 25, 4), "穿戴与备用箭袋")
	check(gear.add(sword, 94) and gear.put_on(sword) and gear.add(sword, 12), "穿戴与备用剑")
	check(not game.drop_piece(arrows, true, NAN, 0.0).ok and gear.worn(arrows), "坏坐标不移除物品")
	check(game.drop_piece(arrows, true, 108.7123456789, 34.330123456).ok and gear.arrow_count(arrows, false) == 4
			and not gear.worn(arrows), "丢掉穿戴箭袋保留备用件")
	check(game.drop_piece(sword, true, 108.71234, 34.33).ok and gear.condition(sword, false) == 12, "丢掉指定佩剑")
	check(not game.drop_piece(sword, true, 0.0, 0.0).ok and game.ground.pieces.size() == 2, "不重复丢弃")
	check(game.drop_piece(sword, false, -179.999999, 34.33).ok and game.ground.nearby(179.999999, 34.33).size() == 1, "跨经度边界索引")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(game.snapshot()))
	check(game.restore(saved) and game.ground.pieces.size() == 3, "地面实物存读档")
	var present := game.snapshot()
	for pair in [["id", "bad"], ["left", 0], ["left", 31], ["dur", -1], ["lon", 200], ["lat", "0"]]:
		var broken := present.duplicate(true)
		broken.drops[0][pair[0]] = pair[1]
		check(not game.restore(broken) and game.snapshot() == present, "坏掉落档整体拒绝 " + str(pair))
	var near := game.ground.nearby(108.71234, 34.33)
	check(near.size() == 2 and absf(game.ground.pieces[near[0]].lon - 108.7123456789) < 0.00000001, "脚边定位精度及远处分区")
	var a: int = near[0]
	var b: int = near[1]
	game.active_battle = true
	check(not game.collect_piece(a).ok and game.ground.pieces.has(a), "交战不拾取")
	game.active_battle = false
	check(game.collect_piece(a).ok and not game.collect_piece(a).ok and gear.loose_condition(arrows, 1) == 77
			and gear.arrow_count(arrows, false, 1) == 9 and gear.arrow_count(arrows, false, 0) == 4, "只取回一次且保留余箭与磨损")
	check(game.collect_piece(b).ok and gear.loose_condition(sword, 0) == 94, "原佩剑耐久")
	gear.bag.add_item(sword, 100)
	var remote: int = game.ground.pieces.keys()[0]
	check(not game.collect_piece(remote).ok and game.ground.pieces.size() == 1, "超重物品留在地面")
	check(game.restore(before) and game.ground.pieces.is_empty() and game.snapshot() == before, "兼容无地面物品的旧存档")


func _trade() -> void:
	var start := game.snapshot()
	var gold := game.money.gold
	var id := "qin_body_t2"
	check(game.gear.add(id,65) and game.gear.add(id,82),"同款两件散装")
	var draft := Trade.new(game,HOME,"market")
	check(draft.change(id,-1) and draft.quote().net>0 and game.gear.condition(id,false)==65,"卖出仅试算")
	check(not draft.complete("handan").ok and game.money.gold==gold,"禁止跨城结账")
	var net:int = draft.quote().net
	check(draft.complete(HOME).ok and game.money.gold==gold+net and game.gear.condition(id,false)==82,"按较低耐久售出")
	check(not draft.complete(HOME).ok and game.money.gold==gold+net,"完成不重扣")
	var invalid := Trade.new(game,HOME,"market")
	invalid.lines[id] = -2
	check(not invalid.complete(HOME).ok and game.gear.bag.count(id)==1,"超卖不部分成交")
	invalid.lines = {id:990}
	check(not invalid.complete(HOME).ok and game.gear.bag.count(id)==1,"超重超支整单撤回")
	var food := Trade.new(game,HOME,"produce")
	food.change(game.money.food_ids()[0],1)
	check(not food.complete(HOME).ok and game.food.is_empty(),"无车不能备粮")
	var horse := Trade.new(game,HOME,"horses")
	check(not horse.change(id,1) and horse.change(id,-1) and horse.change(id,1) and horse.lines.is_empty(),"马贩只可撤回旧货，不凭空出售行装")
	check(horse.change("cart",1) and horse.change(id,-1),"卖散件同单购车")
	var due := Campaign.CART_PRICE-game.gear.resale(id,game.effective("交易"))
	var money_before := game.money.gold
	check(horse.complete(HOME).ok and game.carts==1 and game.money.gold==money_before-due and game.gear.bag.count(id)==0,"马贩只结净款")
	check(game.gear.add(id,82),"向菜市出售散件")
	var produce := Trade.new(game,HOME,"produce")
	var grain: String = game.money.food_ids()[0]
	check(produce.change(grain,1) and produce.change(id,-1) and produce.complete(HOME).ok and game.food==[grain] and game.gear.bag.count(id)==0,"散件不会进入军粮")
	check(game.restore(start) and game.gear.add(id,82),"恢复原有行囊")
	var stale := Trade.new(game,HOME,"horses")
	stale.change("cart",1)
	game.money.gold = 1
	check(not stale.complete(HOME).ok and game.carts==0,"失效货单不能提交")
	var offset := Trade.new(game,HOME,"market")
	var cheap := "w_arrow_t1"
	game.money.gold = game.gear.price(cheap)-1
	offset = Trade.new(game,HOME,"market")
	check(offset.change(cheap,1) and not offset.quote().ok and offset.change(id,-1) and offset.complete(HOME).ok,"卖出抵扣购入")
	game.money.gold = gold
	check(game.restore(start),"恢复临时数据")


func _gear() -> bool:
	var key := "qin_body_t2"
	var bill := game.gear.price(key)
	check(not game.execute("", "buy", key).ok and game.money.gold == 3500, "野外不能买卖")
	check(game.execute(HOME, "buy", key).ok and game.money.gold == 3500 - bill, "价目和盘缠")
	check(game.execute("", "wear", key).ok and game.gear.incoming() < 1, "穿戴生效")
	check(not game.execute(HOME, "sell", key).ok and game.gear.worn(key), "身上只有一件不能出售")
	check(game.execute("", "take_off", key).ok and game.gear.incoming() == 1, "卸下归库")
	check(game.execute(HOME, "sell", key).ok and game.money.gold == 3500 - bill + roundi(0.5 * bill), "出售回款")
	check(game.gear.add(key, 78) and game.execute("", "wear", key).ok, "拾取已有磨损的物件")
	check(not game.execute("", "repair", key).ok and game.execute(HOME, "repair", key).ok
			and game.gear.condition(key) == 80, "必须入城修缮")
	return true


func _service() -> bool:
	var forks := armies.branches("qin_t1_01")
	check(forks == ["qin_t2_01","qin_t2_02","qin_t2_03"], "三条分支")
	for id in ["qin_t5_01","qin_t5_02","qin_t5_03","qin_t5_04"]:
		check("qin_t6_01" in armies.branches(id), "秦锐士四路合流")
	check(armies.branches("qin_t5_05").is_empty(), "旁支不串")
	check(armies.add_troops("player", "qin_t1_01", 4), "四人")
	var ticket := armies.begin_battle("player", {"qin_t1_01": 3})
	var before := game.money.gold
	for failed in [game.execute("", "upgrade", "qin_t1_01", "qin_t2_01"),
			game.execute(HOME, "upgrade", "qin_t1_01", "qin_t4_01"),
			game.execute(HOME, "upgrade", "qin_t1_01", "qin_t2_01", 2)]:
		check(not failed.ok and game.money.gold == before, "野外、跳级、调用在场兵均无效")
	check(not game.execute(HOME,"upgrade","qin_t1_01","qin_t2_01").ok,"无军装不能升级")
	check(game.execute(HOME,"craft","qin_t1_01","qin_t2_01").ok and game.money.gold == before-400,"打造付款")
	var saved := game.snapshot()
	check(game.restore(saved) and game.uniforms.get("qin_t2_01")==1,"军装存读")
	check(game.execute(HOME, "upgrade", "qin_t1_01", "qin_t2_01").ok and game.money.gold == before-400
			and game.uniforms.is_empty() and game.execute(HOME,"craft","qin_t2_01","qin_t3_02").ok
			and game.execute(HOME, "upgrade", "qin_t2_01", "qin_t3_02").ok, "逐级配发，只付一次")
	check(armies.soldier_count() == 4 and armies.available("qin_t3_02") == 1
			and (before - game.money.gold) * 2 == rules.cost(3), "总人数与直招累计双倍")
	check(armies.settle("player", ticket.serial, {}), "可正常结算")
	var routes := game.routes(HOME)
	check(routes.size() == 3 and routes[0].km < routes[1].km, "最近可落脚的三处驿站")
	if routes.is_empty():
		return false
	var dest: Dictionary = routes[0]
	print("[城务] 首条委托 ", dest.name, " ", dest.km, " 公里，酬金 ", dest.pay)
	before = game.money.gold
	check(game.execute(HOME, "accept", dest.id).ok and not game.execute(HOME, "deliver").ok
			and not game.execute(HOME, "accept", routes[1].id).ok, "未到驿站不可交信，不重接")
	var s := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(s, "", true, true))) and game.snapshot() == s, "在途存读")
	check(game.execute(dest.id, "deliver").ok and game.money.gold == before + dest.pay
			and not game.execute(dest.id, "deliver").ok and game.deliveries == 1, "仅结算一次")
	return true


func _heroes() -> bool:
	var guest := game.visitor(HOME)
	check(not game.execute(HOME, "hero").ok and game.execute(HOME, "meet").ok and clock.knows(guest.id), "先结识再邀约")
	clock.set_country("魏")
	clock.advance(Clock.YEAR * 2)
	check(game.visitor(HOME).age == guest.age + 2, "结识后不随远国冻结")
	clock.set_country("秦")
	check(game.execute(HOME, "hero").ok and not game.execute(HOME, "hero").ok and game.effective("医术") == 2, "独立英雄与队伍技能")
	clock.schedule(guest.id, clock.minute, "ill")
	check(game.effective("医术") == 0, "生病时暂停队伍技能")
	clock.schedule(guest.id, clock.minute, "well")
	check(game.effective("医术") == 2, "康复后生效")
	game.morale = 60
	return true


func _supply() -> bool:
	check(game.speed() == 30.0 and game.speed(true) == 40.0, "带队和少量骑行")
	check(not game.execute(HOME, "food", "food_grain").ok, "食物要有车")
	game.money.gold = 10000
	check(game.execute(HOME, "pack").ok and not game.execute(HOME, "pack").ok and game.capacity() == 40.0, "驮具")
	check(game.execute(HOME, "cart").ok and game.capacity() == 190.0 and game.speed() == 22.0, "带车")
	for id in game.money.food_ids().slice(0, 5):
		check(game.execute(HOME, "food", id).ok and not game.execute(HOME, "food", id).ok, "食物买种类")
	check(game.daily_morale() == 2 and game.gear.bag.count("food_grain") == 0, "食物独立")
	var amount := game.money.gold
	check(game.execute("", "gift", "", "", 1).ok and game.money.gold == amount - 100, "四兵一英雄犒赏")
	clock.advance(Clock.DAY)
	check(game.morale == 63, "过一天增加士气")
	game.money.gold = 200000
	check(is_equal_approx(game.speed(), 17.6), "轻度超载减速")
	game.money.gold = 230000
	check(game.speed() == 0.0, "重度超载不快旅")
	game.money.gold = 5000
	return true


func _growth() -> bool:
	game.recovery_due.connect(func(amount): _healed += amount)
	clock.advance(Clock.DAY * 7)
	check(is_equal_approx(_healed, 55.0), "七天与医术加成")
	game.active_battle = true
	clock.advance(Clock.DAY)
	check(is_equal_approx(_healed, 55.0) and not game.execute("", "take_off", "qin_body_t2").ok, "交战不恢复、不换装")
	game.active_battle = false
	game.study("操练", 24 * 7)
	check(game.rules.command == 1 and game.rules.limit() == 13, "统御提升常规编制")
	game.study("读书", 24 * 7)
	check(game.growth.attributes["智"] >= 11, "读书提升智")
	game.study("养伤", 24)
	check(_healed > 55.0, "养伤额外恢复")
	var traveler := Growth.new()
	traveler.select("tianshi")
	traveler.practice("统御")
	check(traveler.xp["统御"] == 0.8 and traveler.level("统御") == 0, "根骨速度")
	return true


func _saves() -> bool:
	var before := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(before, "", true, true))) and game.snapshot() == before, "全量存档")
	for pair in [["food", ["food_grain","food_grain"]], ["gear", {}], ["growth", {}], ["field",-1],
			["morale", 200], ["carts", -3], ["pack", "true"], ["job", {"pay": 3000}]]:
		var bad := before.duplicate(true)
		bad[pair[0]] = pair[1]
		check(not game.restore(bad) and game.snapshot() == before, "坏档不部分恢复 %s" % pair[0])
	return true


func _arrow_stock() -> void:
	var initial_gold := game.money.gold
	var original := game.snapshot()
	var g := game.gear
	var a := "w_arrow_t1"
	var b := "w_bow_t1"
	var j := "w_javelin_t1"
	check(g.add(b) and g.put_on(b) and g.add(a, 75) and g.put_on(a), "领用满袋")
	check(g.arrow_count(a) == 30 and not g.consume_ranged(b, "w_arrow_t2"), "满袋 30，错袋拒扣")
	for i in 13:
		check(g.consume_ranged(b, a) and g.arrow_count(a) == 29 - i, "每次一支")
	check(g.add(a, 95, 9) and g.add(a) and g.remove(a), "两袋开封一袋完整")
	check(g.arrow_count(a, false) == 17 and g.loose_condition(a, 0) == 75 and g.arrow_count(a, false, 1) == 9, "耐久和余箭对应")
	game.train.count = 1
	for i in 2:
		check(game.train.move_item(g, 1, a, true, 300) == "", "两件装车")
	check(game.train.arrow_count(1, a) == 17 and g.arrow_count(a, false) == 30, "车上半袋，行囊满袋")
	var saved := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved))) and game.snapshot() == saved, "货单存读保留余箭")
	for bad in [0, 31, 2.5, "1", false]:
		var broken := saved.duplicate(true)
		broken.cargo_ammo["1"][a][0] = bad
		check(not game.restore(broken) and game.snapshot() == saved, "拒绝非法货单余箭")
	for i in 2:
		check(game.train.move_item(g, 1, a, false, 300) == "", "按原顺序取回")
	check(g.put_on(a) and g.arrow_count(a) == 17 and g.condition(a) == 75, "卸货不补箭不修复")
	check(g.consume_ranged(b, a) and g.arrow_count(a) == 16, "继续消耗")
	saved = game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved))) and game.snapshot() == saved, "身上与散件分别存读")
	for key in ["worn_ammo", "loose_ammo"]:
		var broken := saved.duplicate(true)
		broken.gear[key][a] = 99 if key == "worn_ammo" else [1, 2, 3]
		check(not game.restore(broken) and game.snapshot() == saved, "异常余量拒读 " + key)
	var order := Trade.new(game, HOME, "market")
	var gold := game.money.gold
	var first := order.price(a, false)
	var second := order.price(a, false, 1)
	check(first < second and order.change(a,-1) and order.change(a,-1) and order.quote().net == first + second, "半袋整袋分别折价")
	check(order.complete(HOME).ok and game.money.gold == gold + first + second and g.arrow_count(a) == 16, "卖掉散件不动身上余量")
	for i in 16:
		check(g.consume_ranged(b, a), "继续逐支扣除")
	check(not g.has_arrows() and not g.consume_ranged(b, a) and g.bag.count(a) == 0 and g.drawn == "bow", "空袋移除，没有负数")
	check(g.add(a, 77, 2) and g.put_on(a) and g.add(a, 85, 8) and g.add(j) and g.put_on(j, g.equipped_slot(a)), "替换开封箭袋")
	check(g.arrow_count(a, false) == 2 and g.consume_ranged(j, "") and not g.worn(j) and g.drawn == "empty", "投出一件后空手")
	check(g.draw(b) and g.put_on(a) and g.consume_ranged(b, a) and g.consume_ranged(b, a) and g.arrow_count(a, false) == 8, "耗尽没有误扣备用")
	game.money.gold = initial_gold
	check(game.restore(original), "还原试验现场")
