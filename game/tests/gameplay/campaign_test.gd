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
	_two_outfits()
	_ground_stock()
	_drop_grip()
	_arrow_stock()
	_throw_stock()
	_horse_outfit()
	_weapon_progress()
	_trade()
	_market_outfit()
	_stack_legacy()
	check(_gear() and _service() and _heroes() and _supply() and _growth() and _saves(), "完整流程")
	print("[城务] 核对 ", _checks, " 项，失败 ", _fails)
	print("[城务] ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _ground_stock() -> void:
	var before := game.snapshot()
	var gear := game.gear
	var arrows := "w_arrow_t1"
	var sword := "w_sword_t1"
	check(gear.add(arrows, 9) and gear.put_on(arrows) and gear.add(arrows, 4), "穿戴与备用箭袋")
	check(gear.add(sword) and gear.put_on(sword) and gear.add(sword), "穿戴与备用剑")
	check(not game.drop_piece(arrows, true, NAN, 0.0).ok and gear.worn(arrows), "坏坐标不移除物品")
	check(game.drop_piece(arrows, true, 108.7123456789, 34.330123456).ok and gear.arrow_count(arrows, false) == 4
			and not gear.worn(arrows), "丢掉穿戴箭袋保留备用件")
	check(game.drop_piece(sword, true, 108.71234, 34.33).ok and gear.bag.count(sword) == 1, "丢掉指定佩剑")
	check(not game.drop_piece(sword, true, 0.0, 0.0).ok and game.ground.pieces.size() == 2, "不重复丢弃")
	check(game.drop_piece(sword, false, -179.999999, 34.33).ok and game.ground.nearby(179.999999, 34.33).size() == 1, "跨经度边界索引")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(game.snapshot()))
	check(game.restore(saved) and game.ground.pieces.size() == 3, "地面实物存读档")
	var present := game.snapshot()
	for pair in [["id", "bad"], ["left", 0], ["left", 31], ["lon", 200], ["lat", "0"]]:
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
	check(game.collect_piece(a).ok and not game.collect_piece(a).ok and gear.bag.count(arrows) == 2
			and gear.arrow_count(arrows, false, 1) == 9 and gear.arrow_count(arrows, false, 0) == 4, "只取回一次且保留余箭")
	check(game.collect_piece(b).ok and gear.bag.count(sword) == 1, "原佩剑归库")
	gear.bag.add_item(sword, 100)
	var remote: int = game.ground.pieces.keys()[0]
	check(not game.collect_piece(remote).ok and game.ground.pieces.size() == 1, "超重物品留在地面")
	check(game.restore(before) and game.ground.pieces.is_empty() and game.snapshot() == before, "兼容无地面物品的旧存档")


func _drop_grip() -> void:
	var before := game.snapshot()
	var g := game.gear
	var main := "w_sword_t1"
	var backup := "w_greatsword_t1"
	var shield := "w_shield_t1"
	for id in [backup, main, shield]:
		check(g.add(id) and g.put_on(id), "丢弃前准备 " + id)
	check(game.drop_piece(main,true,108.7,34.3).ok and g.worn(backup) and g.drawn == "empty" and g.shield_ready(),
			"丢主手保留盾，备用双手剑不能凭空上手")
	var saved := g.snapshot()
	check(g.restore(saved) and g.drawn == "empty" and g.shield_ready() and g.next_main() == backup,
			"只持盾存档恢复，滚轮仍能切到备用主手")
	check(game.drop_piece(shield,true,108.7,34.3).ok and g.drawn == "empty" and not g.shield_ready() and g.worn(backup),
			"放下最后一面盾后保持空手")
	check(game.restore(before) and game.snapshot() == before, "还原试放兵器前的行囊与地面")


func _trade() -> void:
	var start := game.snapshot()
	var gold := game.money.gold
	var id := "qin_body_t2"
	check(game.gear.add(id) and game.gear.add(id),"同款两件散装")
	var draft := Trade.new(game,HOME,"market")
	check(draft.change(id,-1) and draft.quote().net>0 and game.gear.bag.count(id)==2,"卖出仅试算")
	check(not draft.complete("handan").ok and game.money.gold==gold,"禁止跨城结账")
	var net:int = draft.quote().net
	check(draft.complete(HOME).ok and game.money.gold==gold+net and game.gear.bag.count(id)==1,"按叠放数量卖一件")
	check(not draft.complete(HOME).ok and game.money.gold==gold+net,"完成不重扣")
	var invalid := Trade.new(game,HOME,"market")
	invalid.lines[id] = -2
	check(not invalid.complete(HOME).ok and game.gear.bag.count(id)==1,"超卖不部分成交")
	invalid.lines = {id:990}
	check(not invalid.complete(HOME).ok and game.gear.bag.count(id)==1,"超重超支整单撤回")
	var food := Trade.new(game,HOME,"market")
	food.change(game.money.food_ids()[0],1)
	check(not food.complete(HOME).ok and game.food.is_empty(),"无车不能备粮")
	check(food.change("cart",1) and food.change(id,1) and food.quote().ok, "车、粮、装备可同单")
	check(food.change("cart",-1) and not food.quote().ok, "撤回马车后不能留下无车军粮")
	var before_mix := game.snapshot()
	check(food.change("cart",1) and food.complete(HOME).ok and game.carts==1 and game.food==[game.money.food_ids()[0]] and game.gear.bag.count(id)==2,"同单结清后车、粮和衣甲分别入账")
	check(game.restore(before_mix),"恢复同单成交前的档案")
	var horse := Trade.new(game,HOME,"market")
	check(horse.change(id,-1) and horse.change(id,1) and horse.lines.is_empty(),"集市可撤回待售行装")
	check(horse.change("cart",1) and horse.change(id,-1),"卖散件同单购车")
	var due := game.money.price_of("cart")-game.gear.resale(id,game.effective("交易"))
	var money_before := game.money.gold
	check(horse.complete(HOME).ok and game.carts==1 and game.money.gold==money_before-due and game.gear.bag.count(id)==0,"集市只结净款")
	check(game.gear.add(id),"向集市出售散件")
	var produce := Trade.new(game,HOME,"market")
	var grain: String = game.money.food_ids()[0]
	check(produce.change(grain,1) and produce.change(id,-1) and produce.complete(HOME).ok and game.food==[grain] and game.gear.bag.count(id)==0,"散件不会进入军粮")
	check(game.restore(start) and game.gear.add(id),"恢复原有行囊")
	var stale := Trade.new(game,HOME,"market")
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


func _market_outfit() -> void:
	var original := game.snapshot()
	var saved_gold := game.money.gold
	game.money.gold = 3500  # 固定试穿预算，仍须覆盖超支拒付。
	var money := game.money.gold
	var gear := game.gear
	var coat := "qin_body_t2"
	var better := "qin_body_t3"
	var arrow := "w_arrow_t1"
	var spear := "w_javelin_t1"
	check(gear.add(coat) and gear.put_on(coat) and gear.add(coat), "同款身甲一穿一备")
	check(gear.add(arrow, 7) and gear.put_on(arrow, "武1") and gear.add(arrow, 3), "同款箭袋不同余量")
	var before := gear.snapshot()
	var t := Trade.new(game,HOME,"market")
	check(not t.move(better,"store","头") and not t.dirty(), "串槽不下单")
	check(t.owned_arrows(arrow)==3 and t.change(arrow,1) and t.owned_arrows(arrow)==33
			and t.owned(arrow)==2 and t.change(arrow,-1) and t.owned_arrows(arrow)==3
			and not t.dirty(), "箭数合计区分已穿戴、开封和待购满袋")
	t.reset()
	check(t.move(better,"store","身") and t.owned(coat)==2 and t.owned(better)==0, "商铺直穿，旧件与备用件合并")
	check(t.move(arrow,"武1","store") and t.sold(arrow)==1 and t.owned(arrow)==1, "卖出穿戴箭袋不误拿备用")
	check(t.unit_price(arrow,"store")==gear.resale_piece(arrow,game.effective("交易"),7) and t.move(arrow,"store","武4")
			and t.outfit.arrow_count(arrow)==7 and t.loose.arrow_count(arrow,false)==3, "撤回半袋按原件入格")
	check(t.move(spear,"store","武3") and t.move(arrow,"武4","武3")
			and t.outfit.equipped_slot(spear)=="武4" and t.outfit.arrow_count(arrow)==7, "格位互换保留余箭")
	check(gear.snapshot()==before and game.money.gold==money, "预览不改变真实行装")
	t.reset()
	check(not t.dirty() and t.owned(coat)==1 and t.outfit.worn(coat) and t.outfit.arrow_count(arrow)==7, "撤销全部还原衣甲和箭袋")
	check(t.move("qin_body_t6","store","身") and not t.complete(HOME).ok and gear.snapshot()==before
			and game.money.gold==money, "超支直穿不能覆盖人物")
	t.reset()
	check(t.move(arrow,"store","武1") and t.outfit.arrow_count(arrow)==30 and t.owned(arrow)==2, "购入满袋与两袋旧箭不串")
	check(t.move(arrow,"武1","store") and t.quote().net==0 and t.owned(arrow)==2, "新货拖回原价撤单")
	check(t.move(arrow,"bag","武1") and t.outfit.arrow_count(arrow)==3 and t.quote().ok, "不买卖也可单独换装")
	check(t.complete(HOME).ok and gear.arrow_count(arrow)==3 and gear.arrow_count(arrow,false)==7
			and game.money.gold==money, "仅换装确认不扣款")
	t = Trade.new(game,HOME,"market")
	check(t.move(better,"store","身") and t.change(coat,-1) and t.move(spear,"store","武2"), "买甲卖旧件并携带投矛")
	var net := gear.resale(coat, game.effective("交易"))-gear.price(better)-gear.price(spear)
	check(t.quote().net==net and t.complete(HOME).ok and gear.worn(better) and gear.bag.count(better)==0
			and gear.bag.count(coat)==1 and gear.worn(spear) and game.money.gold==money+net, "一次确认全部到账")
	check(not t.complete(HOME).ok and not t.change(coat,-1), "已结算货单失效")
	t = Trade.new(game,HOME,"market")
	check(t.move(better,"身","store") and t.move(better,"store","身") and t.in_store(better)
			and not t.dirty(), "撤销出售后集市仍有同款，不改变货单")
	t = Trade.new(game,HOME,"market")
	check(t.move(arrow,"store","武1") and t.change(arrow,-1) and t.lines.is_empty()
			and t.quote().net==gear.resale_piece(arrow,game.effective("交易"),3)-gear.price(arrow),
			"同款新旧箭袋件数相抵时仍按余量计价")
	check(t.complete(HOME).ok and gear.arrow_count(arrow)==30 and gear.arrow_count(arrow,false)==7,
			"换购后备用箭袋余量保留")
	game.money.gold = saved_gold
	check(game.restore(original),"恢复商铺测试前行装")


func _stack_legacy() -> void:
	var before := game.snapshot()
	var old := before.duplicate(true)
	var coat := "qin_body_t4"
	var arrow := "w_arrow_t1"
	old.gear.v = 3
	old.gear.stock = {coat:3,arrow:3}
	old.gear.used = {coat:[1,51],arrow:[22,35,41]}
	old.gear.dur = {coat:0}
	old.gear.equipped = {"身":coat}
	old.gear.loose_ammo = {arrow:[30,9,4]}
	old.carts = 1
	old.cargo = {"1":{coat:[0,40,100],arrow:[66,88]}}
	old.cargo_ammo = {"1":{arrow:[22,5]}}
	old.drops = [{"id":coat,"dur":0,"left":30,"lon":108.0,"lat":34.0}]
	check(game.restore(old) and game.gear.worn(coat) and game.gear.bag.count(coat)==3
			and game.train.quantity(1,coat)==3 and game.gear.bag.count("qin_shoulder_t4")==0, "三版行装和车货按数量迁移，不拆第二次披膊")
	var now := game.snapshot()
	check(not now.gear.has("used") and not now.gear.has("dur") and not now.drops[0].has("dur")
			and now.cargo["1"][coat]==3 and now.cargo_ammo["1"][arrow]==[5,22]
			and now.gear.loose_ammo[arrow]==[4,9], "只保留开封箭袋，迁移不补箭")
	check(game.gear.loose_arrows(arrow)==43 and game.gear.loose_arrows(coat)==0, "同类三袋按 4、9、30 计算总箭数")
	check(game.restore(JSON.parse_string(JSON.stringify(now))) and game.snapshot()==now, "新档往返不新增物品")
	check(game.restore(before),"恢复叠放测试前行装")


func _gear() -> bool:
	var key := "qin_body_t2"
	var bill := game.gear.price(key)
	check(not game.execute("", "buy", key).ok and game.money.gold == Rules.MERCHANT_START_GOLD, "野外不能买卖")
	check(game.execute(HOME, "buy", key).ok and game.money.gold == Rules.MERCHANT_START_GOLD - bill, "价目和盘缠")
	check(game.execute("", "wear", key).ok and game.gear.incoming() < 1, "穿戴生效")
	check(not game.execute(HOME, "sell", key).ok and game.gear.worn(key), "身上只有一件不能出售")
	check(game.execute("", "take_off", key).ok and game.gear.incoming() == 1, "卸下归库")
	check(game.execute(HOME, "sell", key).ok and game.money.gold == Rules.MERCHANT_START_GOLD - bill + roundi(0.5 * bill), "出售回款")
	check(game.gear.add(key) and game.execute("", "wear", key).ok, "拾取后可以直接穿上")
	var gold := game.money.gold
	check(not game.execute(HOME, "repair", key).ok and game.money.gold == gold, "旧维修指令不能扣钱")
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
	check(not game.execute(HOME,"upgrade","qin_t1_01","qin_t2_01").ok and armies.qualified("qin_t1_01")==0,"新兵有军装但无历练不能升阶")
	game.study("操练",12)
	check(armies.qualified("qin_t1_01")==1,"只训练可调士兵")
	var saved := game.snapshot()
	check(game.restore(saved) and game.uniforms.get("qin_t2_01")==1,"军装存读")
	check(game.execute(HOME, "upgrade", "qin_t1_01", "qin_t2_01").ok and game.money.gold == before-400
			and game.uniforms.is_empty() and game.execute(HOME,"craft","qin_t2_01","qin_t3_02").ok
			and not game.execute(HOME,"upgrade","qin_t2_01","qin_t3_02").ok, "二阶重新积累历练")
	game.study("操练",24)
	check(game.execute(HOME, "upgrade", "qin_t2_01", "qin_t3_02").ok, "逐级配发，只付一次")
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
	var disk: Dictionary = JSON.parse_string(JSON.stringify(s,"",true,true))
	# Godot 的十进制解析可能差最后一位。限于人物历练小数，回读必须严格等于磁盘值。
	for key in ["effort","xp"]:
		for id in s.growth[key]:
			check(absf(s.growth[key][id]-disk.growth[key][id])<1e-12,"人物历练精度 "+id)
			s.growth[key][id] = disk.growth[key][id]
	check(game.restore(disk) and game.snapshot() == s, "在途存读")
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
	game.money.test_purse = false  # 对照正常铜钱负重。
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
	check(g.add(b) and g.put_on(b) and g.add(a) and g.put_on(a), "领用满袋")
	check(g.arrow_count(a) == 30 and not g.consume_ranged(b, "w_arrow_t2"), "满袋 30，错袋拒扣")
	for i in 13:
		check(g.consume_ranged(b, a) and g.arrow_count(a) == 29 - i, "每次一支")
	check(g.add(a) and not g.put_on(a, "武4") and g.put_on(a, g.equipped_slot(a))
			and g.arrow_count(a)==30 and g.loose_arrows(a)==17, "原格可用满袋换回半袋，其他格不重复装备")
	check(g.put_on(a) and g.arrow_count(a)==17 and g.loose_arrows(a)==30, "换回半袋不补箭")
	check(g.add(a, 9) and g.remove(a), "两袋开封一袋完整")
	check(g.arrow_count(a, false) == 9 and g.arrow_count(a, false, 1) == 17 and g.bag.count(a) == 3, "同款三袋先取余量少的")
	game.train.count = 1
	for i in 2:
		check(game.train.move_item(g, 1, a, true, 300) == "", "两件装车")
	check(game.train.arrow_count(1, a) == 9 and g.arrow_count(a, false) == 30, "车上半袋，行囊满袋")
	var saved := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved))) and game.snapshot() == saved, "货单存读保留余箭")
	for bad in [0, 31, 2.5, "1", false]:
		var broken := saved.duplicate(true)
		broken.cargo_ammo["1"][a][0] = bad
		check(not game.restore(broken) and game.snapshot() == saved, "拒绝非法货单余箭")
	for i in 2:
		check(game.train.move_item(g, 1, a, false, 300) == "", "按原顺序取回")
	check(g.put_on(a) and g.arrow_count(a) == 9 and g.bag.count(a) == 2, "卸货不补箭")
	check(g.consume_ranged(b, a) and g.arrow_count(a) == 8, "继续消耗")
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
	check(order.complete(HOME).ok and game.money.gold == gold + first + second and g.arrow_count(a) == 8, "卖掉散件不动身上余量")
	for i in 8:
		check(g.consume_ranged(b, a), "继续逐支扣除")
	check(not g.has_arrows() and not g.consume_ranged(b, a) and g.bag.count(a) == 0 and g.drawn == "bow", "空袋移除，没有负数")
	check(g.add(a, 2) and g.put_on(a) and g.add(a, 8) and g.add(j, 1) and g.put_on(j, g.equipped_slot(a)), "替换开封箭袋")
	check(g.arrow_count(a, false) == 2 and g.consume_ranged(j, "") and not g.worn(j) and g.drawn == "empty", "投出最后一支后空手")
	check(g.draw(b) and g.put_on(a) and g.consume_ranged(b, a) and g.consume_ranged(b, a) and g.arrow_count(a, false) == 8, "耗尽没有误扣备用")
	game.money.gold = initial_gold
	check(game.restore(original), "还原试验现场")


func _throw_stock() -> void:
	var original := game.snapshot()
	var gold := game.money.gold
	var g := game.gear
	var j := "w_javelin_t1"
	var other := "w_javelin_t2"
	var cloth := "misc_linen"
	var t := Trade.new(game, HOME, "market")
	check(g.price(j)==200 and is_equal_approx(g.piece_weight(j),6.0) and is_equal_approx(g.piece_weight(j,2),2.4),"整袋计价，按支减重")
	check(t.move(j,"store","武1") and t.move(j,"store","武3") and t.quote().net==-400 and t.outfit.ready_count()==10,"同款可分装两格，战斗数量合并")
	check(t.move(j,"武3","store") and t.quote().net==-200 and t.outfit.ready_count()==5,"撤一袋保留一袋")
	check(t.move(j,"store","武3") and t.change(cloth,1) and not t.can_move(cloth,"bag","武4") and t.quote().net==-418,"买入两袋与随身杂物")
	check(t.complete(HOME).ok and game.money.gold==gold-418 and g.ready_count()==10 and g.choices()==[j],"结算后只占一个滚轮选项")
	check(g.bag.count(cloth)==1 and not g.put_on(cloth) and not g.put_on(cloth,"武2"),"麻布不可穿戴")
	var mass := g.weight()
	check(g.consume_ranged(j,"") and g.consume_ranged(j,"") and g.ready_count()==8 and is_equal_approx(mass-g.weight(),2.4),"投两支只扣两支负重")
	check(g.slot_count("武1")==3 and g.slot_count("武3")==5 and g.ammo_caption(j,"武3").contains("8 / 10"),"逐袋扣，任一格显示合计")
	var mid := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(mid,"",true,true))) and game.snapshot()==mid and g.ready_count()==8,"双袋半开封存读一致")
	for invalid in [0,5,6,1.5,"3",true]:
		var bad := mid.duplicate(true)
		bad.gear.worn_ammo["武1"] = invalid
		check(not game.restore(bad) and game.snapshot()==mid,"非法余量不污染双袋 "+str(invalid))
	t = Trade.new(game,HOME,"market")
	var value := g.resale_piece(j,game.effective("交易"),3)
	check(value<g.resale_piece(j,game.effective("交易"),5) and t.move(j,"武1","store") and t.quote().net==value and t.outfit.slot_count("武3")==5,"只卖使用过的那袋")
	check(t.move(j,"store","武1") and t.quote().net==0 and t.outfit.slot_count("武1")==3,"撤回使用过的标枪袋")
	check(t.move(j,"武1","武3") and t.outfit.slot_count("武3")==3 and t.outfit.slot_count("武1")==5,"交换同款按格交接余量")
	check(t.move(j,"武3","store") and t.complete(HOME).ok and g.slot_count("武1")==5 and game.money.gold==gold-418+value,"按余量折卖，不动另一袋")
	check(game.restore(mid) and game.drop_piece(j,true,109.0,35.0,"武3").ok and g.ready_count()==3,"指定格丢弃不动主手")
	var key: int = game.ground.pieces.keys()[0]
	check(game.ground.pieces[key].left==5 and game.collect_piece(key).ok and g.loose_arrows(j)==5,"捡回整袋，不自动装备")
	check(g.remove(j,"武1") and g.loose_arrows(j)==8 and g.arrow_count(j,false)==3,"卸下后按余量排序")
	game.train.count = 1
	for id in [cloth,j]:
		check(game.train.move_item(g,1,id,true,300)=="" and game.train.quantity(1,id)==1,"装车 "+id)
	check(is_equal_approx(game.train.load_of(1),4.0) and game.train.arrow_count(1,j)==3,"车厢只计麻布和三支标枪")
	var cargo := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(cargo,"",true,true))) and game.snapshot()==cargo,"辎重分类与余量往返")
	for id in [cloth,j]:
		check(game.train.move_item(g,1,id,false,300)=="" and game.train.quantity(1,id)==0,"原件取回 "+id)
	check(g.loose_arrows(j)==8 and g.bag.count(cloth)==1,"卸车不补发")
	t = Trade.new(game,HOME,"market")
	check(t.change(cloth,-1) and t.quote().net==g.resale(cloth,game.effective("交易")) and t.complete(HOME).ok and g.bag.count(cloth)==0,"杂物整件出售")
	check(game.restore(mid) and g.add(other,4) and g.put_on(other,"武2") and g.ready_count()==4 and g.choices().size()==2,"不同型号不能合并")
	check(g.draw(j) and g.ready_count()==8 and g.next_main()==other,"轮换按型号，不按袋数")
	for n in range(7,-1,-1):
		check(g.consume_ranged(j,"") and g.ready_count()==n and g.equipped_units(other)==4,"耗尽前逐支消耗 "+str(n))
	check(g.drawn=="empty" and not g.consume_ranged(j,"") and g.worn(other),"不自动使用异型投矛")
	var old := original.duplicate(true)
	old.gear.v = 4
	old.gear.stock = {j:7}
	old.gear.equipped = {"武1":j}
	old.gear.main = j
	old.gear.stowed = false
	old.gear.quiver = "back"
	old.carts = 1
	old.cargo = {"1":{j:6}}
	old.drops = [{"id":j,"left":30,"lon":108.0,"lat":34.0}]
	check(game.restore(old) and g.ready_count()==1 and g.loose_arrows(j)==7 and g.bag.count(j)==2 and g.quiver=="rear","旧版单支按实有数量装袋，旧背挂变后腰")
	check(game.train.quantity(1,j)==2 and game.train.arrow_count(1,j)==1 and game.ground.pieces.values()[0].left==1,"旧车厢和地面按单支迁移")
	var changed := mid.duplicate(true)
	changed.gear.ammo_sizes[j] = 7
	changed.gear.stock[j] = 2
	check(game.restore(changed) and g.ready_count()==8 and g.loose_arrows(j)==16,"七支改五支时溢出入行囊，不丢不增")
	game.money.gold = gold
	check(game.restore(original),"还原标枪和杂物测试")


func _weapon_progress() -> void:
	var learner := Growth.new()
	check(learner.select("taiwei"),"独立修习者")
	learner.weapon_practice("lance")
	learner.weapon_practice("polearm")
	check(learner.mastery.total("pole")==2.0 and learner.mastery.total("side")==0.0,"长杆共用，剑术独立")
	learner.levels["武器掌握"] = 2
	learner.weapon_practice("bow")
	check(is_equal_approx(learner.mastery.total("bow"),1.1) and learner.mastery.total("crossbow")==0.0,"武器掌握加速学习，弓弩独立")
	var saved := learner.snapshot()
	var fresh := Growth.new()
	check(fresh.restore(JSON.parse_string(JSON.stringify(saved))) and fresh.snapshot()==saved,"熟练度存读")
	for bad in [{"xyz":1},{"back":-1},{"side":9999999},{"throw":"1"},{"empty":true},[]]:
		var broken := saved.duplicate(true)
		broken.mastery = bad
		check(not fresh.restore(broken) and fresh.snapshot()==saved,"拒绝未知或非法的熟练度")
	saved.erase("mastery")
	check(fresh.restore(saved) and fresh.mastery.level("pole")==0 and fresh.level("武器掌握")==2,"兼容无熟练度老档，保留星宿等级")
	var roster := Armies.new(clock)
	check(roster.register("test-a","甲","hero",23,"player") and roster.register("test-b","乙","general",31,"player"),"英雄各自登记")
	var a := Growth.Mastery.new()
	a.points = roster.fighter_spec("test-a").mastery
	a.earn("side")
	var restored := Armies.new(clock)
	check(restored.restore(JSON.parse_string(JSON.stringify(roster.snapshot()))) and restored.fighter_spec("test-a").mastery.get("side")==1 and restored.fighter_spec("test-b").mastery.is_empty(),"将领和英雄熟练度独立存读")


func _horse_outfit() -> void:
	var initial := game.snapshot()
	var g := game.gear
	var money := game.money.gold
	var cost := g.price("ma_bard_t4")
	var defense := g.incoming()
	var slots := g.rack()
	var pedestrian := Trade.new(game, HOME, "market")
	check(not pedestrian.can_move("ma_bard_t4","store","马甲") and pedestrian.change("ma_bard_t4",1),"步行只能买入行囊")
	var order := Trade.new(game, HOME, "market",true)
	var heavy := "ma_bard_t4"
	var light := "ma_bard_t2"
	check(order.goods().has(heavy) and not order.can_move(heavy,"store","武1")
			and not order.can_move(light,"store","身"),"马甲不占人物身甲和兵器位")
	check(order.move(heavy,"store","马甲") and order.quote().net == -cost,"马甲列入穿戴货单")
	var before_kg: float = order.quote().weight
	check(order.complete(HOME).ok and is_equal_approx(g.weight(),before_kg),"马甲直接购入穿戴，预估与结算重量一致")
	var draft := Trade.new(game, HOME, "market",true)
	check(draft.move(heavy,"马甲","bag") and is_equal_approx(draft.quote().weight,g.weight()+g.piece_weight(heavy)),
			"试卸马甲进入随身行囊计重")
	check(draft.move(heavy,"bag","马甲") and is_equal_approx(draft.quote().weight,g.weight()),"试穿原件重量还原")
	var resale := draft.price(heavy,false)
	check(draft.move(heavy,"马甲","store") and is_equal_approx(draft.quote().weight,
			g.weight()-game.money.wallet_weight()+game.money.wallet_weight(game.money.gold+resale)),"直接卖掉马甲不扣人物负重")
	check(g.worn(heavy) and g.rack()==slots and is_equal_approx(g.incoming(), defense)
			and game.money.gold==money-cost,"马甲独立结算和防护")
	var point := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(point,"",true,true))) and g.barding().get("id")==heavy,"带甲存读档")
	var wrong := g.snapshot()
	wrong.equipped["身"]=heavy
	wrong.equipped.erase("马甲")
	check(not g.restore(wrong) and g.worn(heavy),"拒收马甲占用人甲格的坏档")
	check(g.add(light) and g.put_on(light) and g.bag.count(heavy)==1,"替换马甲，旧件能出售")
	check(game.drop_piece(light,true,108.71234,34.33,"马甲").ok and not g.worn(light), "装备马甲可以丢在脚边")
	var nearby := game.ground.nearby(108.71234,34.33)
	check(g.sell(heavy, 0), "替换下的马甲可以出售")
	check(nearby.size()==1 and game.collect_piece(nearby[0]).ok and not game.collect_piece(nearby[0]).ok
			and g.bag.count(light)==1 and g.barding().is_empty(),"马甲落地后可捡回行囊一次")
	game.money.gold = money
	check(game.restore(initial) and g.barding().is_empty(),"恢复不含马甲的旧记录")

func _two_outfits() -> void:
	var before := game.snapshot()
	var cash := game.money.gold
	var g := game.gear
	check(g.issue_civilian("qin_body_t1") and not g.issue_civilian("qin_body_t1"),"备用布衣仅初始化一次")
	var axe := "w_sword_t1"
	var j := "w_javelin_t1"
	var start := g.weight()
	check(g.add(axe) and g.put_on(axe) and g.add(j,2) and g.put_on(j) and g.add(j) and g.put_on(j),"战装剑及两袋标枪")
	var war := g.snapshot()
	var mass := g.weight()
	check(game.cross_gate(HOME,false) and g.active_set=="civil" and not game.cross_gate(HOME,true),"和平进城换装、城内起冲突不重换")
	check(g.change_outfit("civil") and g.worn("qin_body_t1") and not g.worn(axe) and not g.put_on(axe)
			and is_equal_approx(g.weight(),start+g.piece_weight("qin_body_t1")),"平民装单计且不能冒用战时实物")
	check(game.cross_gate("",false) and not game.cross_gate(HOME,true) and not game.cross_gate(HOME,false) and g.active_set=="war","出城战装、追兵入城不卸甲、不因追兵散去补换")
	check(g.change_outfit("war") and g.snapshot()==war and is_equal_approx(mass,g.weight()) and g.ready_count()==7,"两套轮换不补弹、不错位")
	var t := Trade.new(game,HOME,"market")
	check(t.show_set("civil") and not t.dirty() and t.quote().net==0 and is_equal_approx(t.quote().weight,mass),"只切页不计成交，不切实装")
	check(t.move(j,"store","武2") and t.move(axe,"store","武1") and t.show_set("war")
			and t.move(j,"store","武4") and t.pending_loose(j)==0 and t.outfit.ready_count()==12,"两套同格及同款待购独立")
	check(t.show_set("civil") and t.move(j,"武2","store") and t.bought(j)==1 and t.pending_loose(j)==0,"只撤销平民待购标枪")
	check(t.show_set("war") and t.move(j,"武4","store") and t.show_set("civil") and t.bought(j)==0,"战装另一袋独立撤回")
	var planned := t.quote()
	check(planned.net==-g.price(axe) and g.snapshot()==war and t.complete(HOME).ok and g.active_set=="war"
			and g.ready_count()==7 and is_equal_approx(planned.weight,g.weight()),"成交后保持战装，备用装备未计重")
	var saved := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved,"",true,true))) and g.change_outfit("civil") and g.worn(axe) and
			g.remove(axe) and g.bag.count(axe)==1 and g.change_outfit("war") and g.worn(axe),"跨读档两把剑可独立卸下")
	var good := g.snapshot()
	for field in ["equipped","worn_ammo","stock","side"]:
		var bad := good.duplicate(true)
		bad.other[field] = {"身":"missing"} if field!="side" else "war"
		check(not g.restore(bad) and g.snapshot()==good,"备用装坏档原子拒绝 "+field)
	var old := saved.duplicate(true)
	old.gear.v = 5
	old.gear.erase("other")
	old.gear.erase("side")
	check(game.restore(old) and g.change_outfit("civil") and g.worn("qin_body_t1") and g.remove("qin_body_t1"),"旧档另发一件便服")
	var changed := game.snapshot()
	check(game.restore(changed) and g.bag.count("qin_body_t1")==1 and not g.worn("qin_body_t1"),"新档不补已卸下的便服")
	game.money.gold = cash
	check(game.restore(before) and game.snapshot()==before,"还原两套衣装前的世界")
