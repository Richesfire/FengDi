extends SceneTree
## 走正式招募、出阵、结算、拾取、市集和存档接口。仅用内存新局指定伤亡，实战另有主场景检查。
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Recruits := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Trade := preload("res://scripts/items/market_trade.gd")
const Spoils := preload("res://scripts/world/battle_salvage.gd")
const Kit := preload("res://scripts/army/unit_kit.gd")
const HERE := Vector2(108.71,34.33)
const CITY := "xianyang"
const THIEF := "outlaw_t1_01"
var clock: Clock
var army: Armies
var rules: Recruits
var game: Campaign
var checks := 0
var failures := 0


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		print("[短期循环] FAIL ",label)
		failures += 1
	return ok


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	for test in [_march,_ranks,_recover,_drops,_muster,_siege,_defend,_envoys,_full_siege,_withdraw]:
		check(_setup() and test.call()==true,str(test.get_method()))
	print("[短期循环] 核对 %d 项，失败 %d" % [checks,failures])
	print("[短期循环] PASS" if failures==0 else "[短期循环] FAIL")
	quit(0 if failures==0 else 1)


func _setup(saved := {}) -> bool:
	clock = Clock.new()
	army = Armies.new(clock)
	rules = Recruits.new(clock,army)
	var region := Regions.new()
	game = Campaign.new(clock,army,rules,region)
	if not saved.is_empty():
		clock.restore(saved.t,saved.clock)
	region.load_world(clock,saved.is_empty())
	if not army.load_catalog() or not rules.setup() or not game.setup():
		return false
	if not saved.is_empty():
		return army.restore(saved.army) and rules.restore(saved.rules) and game.restore(saved.game)
	clock.set_country("秦")
	var initial := Recruits.empty_snapshot()
	initial.seed = 209
	return rules.restore(initial) and game.choose_origin("poor","ziwei")


func _reload() -> bool:
	var data := {"t":clock.minute,"clock":clock.snapshot(),"army":army.snapshot(),"rules":rules.snapshot(),"game":game.snapshot()}
	return _setup(JSON.parse_string(JSON.stringify(data,"",true,true)))


func _hire(n: int, place := CITY) -> Array:
	var names := []
	var site := game.region.place(place)
	site["routes"] = range(12)
	site["wards"] = range(12)
	for ticket: Dictionary in rules.visit(site):
		var quote := rules.quote(ticket)
		if quote.tier == 1 and rules.hire(ticket):
			names.append(quote.unit)
			if names.size() >= n:
				break
	return names


func _begin(key: String, units: Dictionary) -> bool:
	var group := game.parties.ensure(key,"outlaw","秦","",HERE)
	if group.is_empty() or group.units.is_empty():
		return false
	group.units = units.duplicate()
	if not game.battle.begin(key,{},HERE):
		return false
	game.active_battle = true
	return true


func _sell() -> int:
	var before := game.money.gold
	var picked := []
	for key: int in game.ground.pieces.keys():
		var row: Dictionary = game.ground.pieces[key]
		check(game.collect_piece(key).ok and not game.collect_piece(key).ok,"拾取一件仅入账一次")
		picked.append(row.id)
	var trade := Trade.new(game,CITY,"market")
	for id: String in picked:
		check(trade.change(id,-1),"战利品可拖到店内")
	var net: int = trade.quote().net
	check(net>0 and before==game.money.gold and trade.complete(CITY).ok,"完成前不发卖价")
	check(not trade.complete(CITY).ok and game.money.gold==before+net,"同一货单不能兑现两次")
	return net


func _march() -> bool:
	if not check(game.money.gold==300 and _hire(4).size()==4 and game.money.gold==180,"寒门开局募四人"):
		return false
	var total_paid := 0
	var total_sold := 0
	var total_ransomed := 0
	var replacements := 0
	for turn in 8:
		var budget := game.money.gold
		if not check(_begin("road",{THIEF:3}),"清剿后的当地时钟允许下次遭遇"):
			return false
		var row := game.battle.current
		var down := []
		for id: String in row.deployed:
			for n in row.deployed[id]:
				down.append(id)
		check(down.size()==4,"在队四人全数上阵")
		for n in 2:
			check(game.battle.fallen("player",down[n]),"战线扣员")
		for n in 3:
			check(game.battle.fallen("road",THIEF,false,n==0,[n,0,false]),"敌方伤亡和俘虏登记")
		if turn == 0:
			check(_reload() and game.active_battle and game.battle.current.salvage.road[THIEF].size()==3,"战中读档保留落装来源")
		var win := game.battle.finish(game,"victory",HERE)
		if not check(not win.is_empty() and win.lost==1 and win.wounded==1 and win.captured==1,"区分亡、伤、俘与历练"):
			return false
		if win.xp==0:
			for id: String in down.slice(2):
				check(army.qualified(id)==army.available(id) and army.experience(id)>=army.requirement(id),"满历练的参战兵不再溢出")
		else:
			check(win.xp<=28,"只发给两名仍站立的参战兵")
		if turn==0:
			check(win.xp==28,"首战兵种历练")
		check(win.money==132 and win.refit==30 and game.money.gold==budget+win.money,"先发军资，未出售的物品不入钱袋")
		check(game.battle.finish(game,"victory",HERE).is_empty() and game.money.gold==budget+win.money,"结算幂等")
		check(army.soldier_count()==3 and army.wounded()==1 and army.recovery_eta()==720,"伤者仍计编制，暂离战线十二时")
		var eligible := army.promotion_count()
		if turn==0:
			check(_reload() and army.wounded()==1 and army.promotion_count()==eligible and game.ground.pieces.size()==1,"伤兵、历练、地上缴获读档")
		var net := _sell()
		check(net==win.value and game.execute(CITY,"ransom",THIEF).ok,"估价与成交一致，俘虏另行交付")
		check(not game.execute(CITY,"ransom",THIEF).ok,"同一俘虏只收赎一次")
		clock.advance(Clock.DAY)
		check(army.wounded()==0 and game.parties.ensure("road","outlaw","秦","",HERE).units.is_empty(),"伤愈后山贼尚未重组")
		check(_hire(1).size()==1 and army.soldier_count()==4,"回坊补齐下一战")
		total_paid += win.money
		total_sold += net
		total_ransomed += 65
		replacements += 30
		check(game.money.gold==budget+win.money+net+65-30,"当轮收支闭合")
		clock.advance(Clock.DAY)
	check(game.battle.victories==8 and game.money.gold==180+total_paid+total_sold+total_ransomed-replacements,"八轮实物、钱款和兵数守恒")
	print("[短期循环] 寒门 300 · 初募 120 · 八轮军资 ",total_paid," · 售货 ",total_sold," · 收赎 ",total_ransomed," · 补兵 ",replacements," · 结余 ",game.money.gold)
	return true


func _muster() -> bool:
	var a := "qin_t1_01"
	var b := "qin_t1_02"
	var coming := {a:2,b:1}
	var alone := game.parties.player_power(game.morale)
	check(army.add_troops("player",a,2) and army.add_troops("player",b,1),"新兵入账")
	check(game.parties.player_power(game.morale,coming)==alone and game.parties.player_power(game.morale)>alone,"未到场的新兵不虚报战力")
	var foe := game.parties.ensure("rally","outlaw","秦","",HERE)
	if not check(not foe.is_empty() and game.battle.begin("rally",coming,HERE),"主角先接敌"):
		return false
	game.active_battle = true
	check(game.battle.current.serial==0 and game.battle.muster(coming)==0,"跑出城前不能生成第二份实体")
	check(game.battle.muster({a:1,b:1})==1 and game.battle.call_reserves().size()==1,"第一人建队增援")
	var serial: int = game.battle.current.serial
	check(serial>0 and game.battle.muster({a:1,b:1})==0 and army.join_battle(serial+1,{a:1})==0,"不能重复到场或串场")
	var state := game.snapshot()
	state.battle.current.marching[a] = 3
	check(not game.restore(state),"拒绝超出名册的在途新兵")
	check(_reload() and game.battle.current.get("marching",{})=={a:1,b:1},"读档仍保留正在出城的人数")
	check(game.battle.muster({})==2 and game.battle.current.serial==serial and game.battle.call_reserves().size()==2,"第二批沿用序号并补位")
	check(game.battle.muster({})==0 and army.available(a)==0 and army.available(b)==0,"人数只锁定一次")
	check(game.battle.fallen("player",a,false,true) and not game.battle.finish(game,"retreat",HERE).is_empty(),"迟到的援军也按实际战损结算")
	check(army.soldier_count()==3 and army.wounded()==1 and army.pending_battle("player").is_empty(),"阵后名册守恒")
	return true


func _ranks() -> bool:
	clock.advance(0.375) # 实战不会恰好结束在整分钟。
	var a := "qin_t1_01"
	var b := "qin_t2_01"
	check(army.add_troops("player",a,5) and _begin("w",{THIEF:2}),"伤兵样本入场")
	check(game.battle.fallen("player",a,false,true) and game.battle.fallen("player",a),"一人被击晕，一人普通倒地")
	check(game.battle.fallen("w",THIEF) and game.battle.fallen("w",THIEF),"击败对手")
	var result := game.battle.finish(game,"victory",HERE)
	check(army.recovery_eta()==720,"分钟内结束战斗也只休养十二小时")
	check(result.lost==1 and result.wounded==1 and result.xp>0 and army.available(a)==3,"钝击伤者幸存")
	check(army.begin_battle("player",{a:4}).is_empty() and army.create_army("camp") and not army.transfer("player","camp",a,4),"不能将伤兵出阵或调走")
	var gold := game.money.gold
	check(game.execute(CITY,"craft",a,b).ok==false and game.money.gold==gold,"钱不足绝不赊账")
	var ticket := army.begin_battle("player",{a:3})
	check(not ticket.is_empty() and army.available(a)==0,"伤兵留营")
	var old := army.experience(a)
	game.study("操练",24)
	check(old==army.experience(a) and army.settle("player",ticket.serial,{}),"在场和在养者都不参与操练")
	var good := army.snapshot()
	for bad in ["overlap","time","training","carry","unit","negative"]:
		var damaged := good.duplicate(true)
		match bad:
			"overlap": damaged.care.wards[a][0].n = 5
			"time": damaged.care.wards[a][0].at = INF
			"training": damaged.groups.player.training[a] = 1000000
			"carry": damaged.care.carry = 100
			"unit": damaged.care.wards["fake"] = []
			"negative": damaged.care.wards[a][0].n = -1
		check(not army.restore(damaged) and army.snapshot()==good,"坏名册无副作用 "+bad)
	check(_reload() and army.wounded()==1 and army.available(a)==3,"继续养伤")
	game.study("养伤",5)
	clock.advance(300.0)
	check(army.recovery_eta()==120 and army.wounded()==1,"专心养伤五时抵十时")
	game.study("养伤",1)
	clock.advance(60.0)
	check(army.wounded()==0 and army.available(a)==4 and army.recovery_eta()==-1,"六小时全部归队")
	game.study("操练",24)
	check(army.qualified(a)==4 and army.experience(a)==96,"不可囤积超过当前人数的晋升名额")
	check(army.transfer("player","camp",a,2) and army.experience(a)==48 and army.transfer("camp","player",a,2) and army.experience(a)==96,"调动历练守恒")
	var trip: Dictionary = game.routes(CITY)[0]
	check(game.execute(CITY,"accept",trip.id).ok and game.execute(trip.id,"deliver").ok,"赚取军装费用")
	var money := game.money.gold
	check(game.execute(CITY,"craft",a,b).ok and _reload() and game.execute(CITY,"upgrade",a,b).ok,"按历练与军装升阶")
	check(army.qualified(a)==3 and army.experience(b)==0 and game.money.gold==money-400 and army.soldier_count()==4,"每次消耗一套和一份历练")
	return true


func _recover() -> bool:
	var hired := _hire(1)
	if not check(hired.size()==1 and game.execute(CITY,"buy","w_spear_t2").ok and game.money.gold==0,"寒门用完盘缠"):
		return false
	check(_begin("empty",{THIEF:3}) and game.battle.fallen("player",hired[0]),"最后一名士兵倒下")
	var broken := game.battle.finish(game,"defeat",HERE)
	check(not broken.won and army.soldier_count()==0 and game.money.gold==0 and game.speed()>0 and broken.detail.contains("驿站"),"破产后保留重新起步的办法")
	check(_reload() and game.battle.grace_until>clock.minute and game.money.gold==0 and game.ground.pieces.is_empty(),"败局读档不多发军资或遗物")
	var dest: Dictionary = game.routes(CITY)[0]
	check(game.execute(CITY,"accept",dest.id).ok and _reload() and game.execute(dest.id,"deliver").ok,"身无分文仍可接信和交差")
	check(_hire(2,dest.id).size()==2 and game.money.gold==dest.pay-60 and army.soldier_count()==2,"交信后两人入伍")
	print("[短期循环] 零钱败局 · 驿书 ",dest.name," ",dest.pay," 钱 · 再募二人 ",game.money.gold)
	return true


func _drops() -> bool:
	var foot := {"name":"试投手","tier":2,"division":2,"weapon":"w_javelin_t1"}
	var found := false
	var empty_bag := false
	for i in 32:
		var choice := Spoils._choice(game.gear,foot,[0,2,false],i)
		if choice.id=="w_javelin_t1":
			found = true
			check(choice.left==2,"标枪袋保留余量")
		if Spoils._choice(game.gear,foot,[0,0,false],i).id=="w_javelin_t1":
			empty_bag=true
	check(found and not empty_bag,"用尽的标枪不掉落满袋")
	var foe := "raider_t2_01"
	var rated := game.battle.estimate({foe:5},0)
	check(rated>game.battle.estimate({THIEF:5},0) and game.battle.estimate({foe:5},2)>rated,"规模相同按阶位、掠夺估值")
	check(_begin("rider",{foe:5}),"骑队出场")
	for i in 5:
		check(game.battle.fallen("rider",foe,false,false,[i,0,true]),"记录敌军落装")
	var snap := game.snapshot()
	for k in ["ammo","slots","side"]:
		var bad := snap.duplicate(true)
		var history: Dictionary = bad.battle.current.salvage
		match k:
			"ammo": history.rider[foe][0][1] = -1
			"slots": history.rider[foe][0][0] = 5
			"side": history["player"] = {}
		check(not game.restore(bad) and game.active_battle,"拒绝落装坏档 "+k)
	check(_reload(),"落装冷启动")
	var win := game.battle.finish(game,"victory",HERE)
	var valid := Kit.arms(Kit.issue(army.template(foe),false,0),true)+Kit.uniform(2).values()
	check(win.money==rated and win.loot.size()==2 and game.ground.pieces.size()==2,"骑兵军资与军情估算一致，多个拾取点")
	for piece: Dictionary in win.loot:
		check(piece.id in valid and game.ground.pieces.has(piece.key),"缴获只来自本场配装")
	check(_sell()==win.value,"整批出售与估价一致")
	return true


func _army_ready() -> bool:
	game.money.gold = 3600
	return game.execute(CITY,"serve").ok and army.add_troops(Armies.PLAYER,"qin_t1_01",12)


func _siege() -> bool:
	if not check(_army_ready(),"投效秦并编军"): return false
	var target := "chen"
	var w = game.war
	check(w.council.destinations(game,CITY).any(func(row):return row.id==target),"行军簿列出可攻击的楚城")
	var funds: int = game.money.gold
	var pool: int = w.states["秦"].army
	check(not game.execute(CITY,"war_order","invest").ok and funds==game.money.gold,"不准围本国城")
	if not check(game.execute(target,"war_order","invest").ok,"对敌城起围"): return false
	var s: Dictionary = w.council.camps[target]
	check(pool==w.states["秦"].army+s.men and game.money.gold==funds-120,"机动兵进入围营且扣费一次")
	check(not game.execute(target,"war_order","invest").ok and not game.execute(target,"war_order","sortie").ok,"不可重复发兵或替守方出击")
	check(game.execute(target,"war_order","sap").ok and s.wall<=70,"掘壕削弱城防")
	var paid: int = game.money.gold
	check(not game.execute(target,"war_order","storm").ok and paid==game.money.gold,"同轮拒绝再次下令")
	var broken := game.snapshot()
	broken.war.camps[target].wall = 101
	check(not game.restore(broken) and s.wall<=70,"异常围城存档不能污染当前战局")
	if not check(_reload(),"围城读档"): return false
	w = game.war
	check(not game.execute(target,"war_order","sap").ok,"读档不能刷新军令")
	var guards: int = w.garrisons[target].men
	clock.advance(Clock.DAY)
	check(w.garrisons[target].men==guards and w.states["秦"].army+w.council.camps[target].men<=pool,"被围不增援，围军仍算入本国上限")
	clock.advance(Clock.DAY)
	if not check(w.council.camps.has(target) and w.council.camps[target].rounds==1,"两日推进一轮攻守"): return false
	w.garrisons[target].men = 1
	w.renown = 10
	check(game.execute(target,"war_order","storm").ok and army.available("qin_t1_01")<12 and army.pending_battle(Armies.PLAYER).is_empty(),"强攻结算亲兵伤亡并解锁队伍")
	check(w.owner(target)=="秦" and game.region.place(target).country=="秦" and w.council.pending.has(target),"攻下城邑并取得处置权")
	if not check(_reload(),"战后待办可读档"): return false
	check(game.execute(target,"war_order","petition").ok and target in game.war.fiefs,"功勋请封")
	check(not game.execute(target,"war_order","relief").ok and _reload() and target in game.war.fiefs,"已受封不可重复开仓，封地可读档")
	check(game.execute(target,"leave").ok and game.war.fiefs.is_empty(),"解籍后封地交还")
	return true


func _defend() -> bool:
	if not _army_ready(): return false
	var w = game.war
	if not check(w.council.start(w,CITY,"楚",false),"楚军围本国国都"): return false
	var s: Dictionary = w.council.camps[CITY]
	s.wall = 36
	check(game.execute(CITY,"war_order","repair").ok and s.wall>=66 and not game.execute(CITY,"war_order","storm").ok,"守方可补城不可强攻")
	var enemy := game.parties.ensure("invader","vanguard","秦","楚",HERE,CITY)
	if not check(not enemy.is_empty(),"城外出现围城国游军"): return false
	enemy.units = {THIEF:2}
	var pool: int = w.states["楚"].army
	var strength: int = s.men
	if not check(game.battle.begin("invader",{},HERE),"接战截粮"): return false
	game.active_battle = true
	check(not game.execute(CITY,"war_order","sortie").ok,"野战中禁止二次出阵")
	for i in 2: check(game.battle.fallen("invader",THIEF),"野战敌损")
	var win := game.battle.finish(game,"victory",HERE)
	check(win.get("won",false) and "截断" in win.detail and s.men==strength-8 and w.states["楚"].army==pool-2+8,"野战减敌两人，另八人撤营归国")
	clock.advance(Clock.DAY*2)
	s.men = 1
	check(game.execute(CITY,"war_order","sortie").ok and not w.council.camps.has(CITY) and w.owner(CITY)=="秦","突击解围并保住城权")
	game.battle.captives[THIEF] = 1
	var prestige: int = w.renown
	var gold: int = game.money.gold
	check(game.execute(CITY,"pardon",THIEF).ok and w.renown==prestige+1 and game.money.gold==gold and not game.execute(CITY,"pardon",THIEF).ok,"遣返不收钱且只加一次声望")
	return _reload()


func _envoys() -> bool:
	if not _army_ready(): return false
	var w = game.war
	var key: String = w.pair("秦","楚")
	if not check(game.execute("chen","war_order","invest").ok,"议和前围城"): return false
	check(not game.execute(CITY,"war_order","peace","楚").ok and not game.execute("chen","war_order","peace","楚").ok,"声望不足或非本国不可议和")
	w.renown = 15
	check(game.execute(CITY,"war_order","peace","楚").ok and w.fronts[key].truce==8 and w.council.camps.is_empty() and w.states["秦"].army==w.states["秦"].cap,"议和撤兵")
	check(not game.execute(CITY,"war_order","declare","楚").ok,"停战保护")
	check(game.execute(CITY,"war_order","pact","楚").ok and game.execute(CITY,"war_order","ally","楚").ok and w.attitude("楚")=="友军","协约进为同盟")
	if not check(_reload(),"条约读档"): return false
	w = game.war
	for i in 15: w._turn(w.fronts[key])
	check(w.fronts[key].truce==0 and not w.hostile("秦","楚") and not game.execute(CITY,"war_order","declare","楚").ok,"同盟阻止自动战争和直接宣战")
	check(game.execute(CITY,"war_order","break","楚").ok and w.renown==13 and game.execute(CITY,"war_order","declare","楚").ok and w.hostile("秦","楚"),"解约损失声望，再次宣战")
	return _reload()


func _full_siege() -> bool:
	if not _army_ready(): return false
	var w = game.war
	var city := "chen"
	clock.set_country("楚")
	if not check(w.garrisons[city].men==w.garrisons[city].cap and game.execute(city,"war_order","invest").ok,"满编驻军开战"): return false
	var group := game.parties.ensure("wallpatrol","patrol","楚","楚",HERE,city)
	if not check(not group.is_empty() and w.council.objective(w,group)=="破防","城防巡军可追踪"): return false
	var before: int = w.garrisons[city].men
	if not check(game.battle.begin(group.id,{},HERE),"城外迎战巡军"): return false
	game.active_battle = true
	var hit := 0
	for unit: String in group.units:
		for i in group.units[unit]:
			if not game.battle.fallen(group.id,unit): return false
			hit += 1
	var result := game.battle.finish(game,"victory",HERE)
	check(result.get("won",false) and w.council.camps[city].wall==75 and w.garrisons[city].men==before-hit,"城防削弱且巡军减员只扣一次")
	check(game.execute(city,"war_order","sap").ok,"城下工程")
	for i in 6:
		if not w.council.camps.has(city): break
		clock.advance(Clock.DAY*2)
		if not w.council.camps.has(city): break
		if not check(game.execute(city,"war_order","storm").ok,"整军再攻"): return false
	if not check(w.owner(city)=="秦" and w.council.pending.has(city),"满编守城战以易主收束"): return false
	var old: int = w.renown
	var purse: int = game.money.gold
	check(game.execute(city,"war_order","relief").ok and w.renown==old+3 and game.money.gold==purse-120,"开仓安民一次扣款")
	check(not game.execute(city,"war_order","fortify").ok and not game.execute(city,"war_order","petition").ok,"处理后互斥")
	return _reload()


func _withdraw() -> bool:
	if not _army_ready(): return false
	var w = game.war
	if not game.execute("chen","war_order","invest").ok: return false
	var camp: Dictionary = w.council.camps.chen
	w.council.turn(w,"chen")
	var survivors: int = camp.men
	var reserve: int = w.states["秦"].army
	check(game.execute("chen","war_order","lift").ok and w.states["秦"].army==reserve+survivors and survivors<32,"撤营只归还幸存围军")
	check(not game.execute("chen","war_order","lift").ok and w.states["秦"].army==reserve+survivors,"不可重复撤营领兵")
	if not w.council.start(w,CITY,"楚",false): return false
	for i in 6:
		if w.council.camps.has(CITY): w.council.turn(w,CITY)
	check(not w.council.camps.has(CITY) and w.owner(CITY)=="秦","都城守满六轮，围军断粮回营")
	w.renown = 10
	check(game.execute(CITY,"war_order","ally","南越").ok,"从协约国结盟")
	var ally := game.parties.ensure("allied","patrol","南越","南越",HERE)
	var enemy := game.parties.ensure("raiders","vanguard","秦","楚",HERE,CITY)
	if not check(not ally.is_empty() and not enemy.is_empty() and game.battle.begin(enemy.id,{},HERE),"盟军在野战附近"): return false
	game.active_battle = true
	check(game.battle.reinforce(ally.id,88) and ally.id in game.battle.current.friends,"盟军加入战场")
	if not check(_reload() and "allied" in game.battle.current.friends,"援军战中存读不变阵营"): return false
	check(not game.battle.finish(game,"retreat",HERE).is_empty(),"可从盟军协同作战撤出")
	return _reload()
