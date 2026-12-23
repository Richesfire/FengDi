extends "res://tests/gameplay/campaign_test.gd"
const Names := preload("res://scripts/settlements/town_people.gd")
const Blocks := preload("res://scripts/settlements/city_blocks.gd")
var restored_health := 0.


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	region.load_world(clock,true)
	clock.set_country("秦")
	check(armies.load_catalog() and rules.setup() and game.setup() and game.choose_origin("merchant","ziwei"),"开局")
	game.money.gold = 10000
	var plan := Blocks.draw(HOME,1500.)
	var site := {"id":HOME,"kind":"都","shops":plan.shops}
	Names.arrange(site)
	var indexes := {}
	var wine := []
	var inns := []
	var office := {}
	for shop: Dictionary in site.shops:
		check(not indexes.has(shop.ref),"独立门牌 "+shop.ref)
		indexes[shop.ref] = true
		if shop.role=="tavern": wine.append(shop)
		if shop.role=="inn": inns.append(shop)
		if shop.role=="official": office = shop
	check(wine.size()>=5 and inns.size()==wine.size() and not office.is_empty(),"多处店址")
	var same: Array = site.shops.duplicate(true)
	Names.arrange(site)
	check(same==site.shops,"重进店主和门牌不变")
	var ids := {}
	var seats := []
	var keeper := {}
	var guest := {}
	var merc := {}
	var helper := {}
	for shop: Dictionary in wine:
		var patrons := game.visits.list(game,shop)
		check(patrons[0].role=="tavern" and patrons[0].name==shop.owner,"固定掌柜")
		for who: Dictionary in patrons:
			check(not ids.has(who.id),"人不分身 "+who.id)
			ids[who.id] = true
			if shop==wine[0]:
				match who.role:
					"guest": guest = who
					"merc": merc = who
					"worker": helper = who
					"tavern": keeper = who
	var day := game.market.day()
	check(not guest.is_empty() and not merc.is_empty() and not helper.is_empty(),"三类来客")
	check(game.visits.interact(game,HOME,wine[0],guest.id,"meet",day).ok and game.visitor(HOME).known,"见到真正的伙伴")
	check(game.visits.interact(game,HOME,wine[0],guest.id,"hero",day).ok and game.visitor(HOME).joined and game.visits.find(game,wine[0],guest.id).is_empty(),"邀请后不再坐在酒肆")
	check(not game.visits.interact(game,HOME,wine[0],helper.id,"employ",day).ok,"无伤兵不空收工钱")
	var gold := game.money.gold
	check(not game.visits.interact(game,HOME,wine[1],merc.id,"employ",day).ok and not game.visits.interact(game,"handan",wine[0],merc.id,"employ",day).ok,"跨店、跨城拒绝")
	check(game.visits.interact(game,HOME,wine[0],merc.id,"employ",day).ok and armies.soldier_count()==1 and game.money.gold==gold-merc.fee,"雇佣一次")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(game.snapshot(),"",true,true))
	check(game.restore(saved) and game.visits.find(game,wine[0],merc.id).is_empty() and not game.visits.interact(game,HOME,wine[0],merc.id,"employ",day).ok,"重载不重复")
	for bad in [{"day":day,"used":["bad"]},{"day":day,"used":[merc.id,merc.id]},{"day":day+10,"used":[merc.id]},{"day":day,"used":[23]}]:
		var tamper := saved.duplicate(true)
		tamper["visits"] = bad
		check(not game.restore(tamper) and game.visits.find(game,wine[0],merc.id).is_empty(),"坏账不覆盖")
	for shop in inns:
		var lodging := game.visits.lodging(game,shop)
		var lodge := game.visits.list(game,shop)
		check(lodge[0].name==shop.owner and lodge.size()==1+game.visits.lobby_count(lodging.occupied),"掌柜和前堂住客由同一张住店单决定")
		var bed_ids := {}
		for n in lodging.occupied:
			var resident := game.visits.lodger(shop,lodging,n)
			check(resident.bed==n+1 and resident.role=="lodger" and not bed_ids.has(resident.id) and resident==game.visits.lodger(shop,lodging,n),"每铺一个当日住客")
			bed_ids[resident.id] = true
			check(game.visits.find(game,shop,resident.id)==resident,"当日按本人进入前堂或客房")
			check(game.visits.find(game,inns[1] if shop==inns[0] else inns[0],resident.id).is_empty(),"另一家旅店不能凭同一门牌接待住客")
			check(lodge.has(resident)==resident.lobby,"回房休息的人不重复站在前堂")
		check(game.visits.lodger(shop,lodging,lodging.occupied).is_empty(),"空铺没有虚构的住客")
		for wrong in ["0","-1","+1","01","1.5","1000","x",str(lodging.occupied+1)]:
			check(game.visits.find(game,shop,"%s/day%d/bed%s"%[shop.ref,lodging.date,wrong]).is_empty(),"空铺或无效铺号不能进房 "+wrong)
		seats.append(lodging)
		check(game.visits.lodging(game,shop)==lodging and lodging.occupied<=lodging.beds,"客舍客流不随打开变化")
	var min_bonus := 1000
	var max_bonus := -1
	for item in seats:
		min_bonus = mini(min_bonus,item.bonus)
		max_bonus = maxi(max_bonus,item.bonus)
	check(min_bonus<max_bonus,"客满程度影响恢复")
	var start := clock.minute
	var quote: Dictionary = seats[0]
	var inn: Dictionary = inns[0]
	game.recovery_due.connect(func(n):restored_health+=n)
	var first := game.visits.lodger(inn,quote,0)
	check(not first.is_empty() and not game.visits.interact(game,HOME,inn,first.id,"stay",day).ok and game.money.gold==gold-merc.fee,"不能找普通旅客付房费")
	game.active_battle = true
	check(not game.visits.interact(game,HOME,inn,inn.ref,"stay",day).ok and game.money.gold==gold-merc.fee and clock.minute==start,"交战中不可逃进客舍")
	game.active_battle = false
	game.money.gold = quote.fee-1
	check(not game.visits.interact(game,HOME,inn,inn.ref,"stay",day).ok and clock.minute==start and restored_health==0.,"盘缠不足不走时")
	game.money.gold += 1
	check(game.visits.interact(game,HOME,inn,inn.ref,"stay",day).ok and game.money.gold==0 and clock.minute==start+quote.hours*60. and is_equal_approx(restored_health,quote.heal),"投宿付钱，实际走时、个人恢复")
	var officials := game.visits.officials(game,office)
	check(officials.size()==3 and officials[0].id!=officials[1].id and officials[1].post=="orders","长官分职")
	clock.advance(Clock.DAY)
	check(game.visits.find(game,inn,first.id).is_empty(),"跨日离店后旧住客不可再交谈")
	check(game.visits.find(game,wine[0],keeper.id)==keeper and game.visits.wine(game,wine[0]).any(func(row):return row.role=="merc" and row.seed!=merc.seed) and game.visits.find(game,wine[0],guest.id).is_empty(),"固定掌柜，次日重新来客，同行伙伴不刷新")
	check(not game.visits.interact(game,HOME,wine[0],merc.id,"employ",day).ok,"旧报价作废")
	print("[舍馆] 核对 ",_checks," 项，失败 ",_fails)
	print("[舍馆] ","PASS" if not _fails else "FAIL")
	quit(1 if _fails else 0)
