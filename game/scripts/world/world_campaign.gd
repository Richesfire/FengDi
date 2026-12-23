extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 单机主世界的行军、城镇事务、恢复与成长。场景传入当前实际所在的聚落编号。
const Battle := preload("res://scripts/world/field_battle.gd")
const FieldParties := preload("res://scripts/world/field_parties.gd")
const War := preload("res://scripts/world/faction_war.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const Identity := preload("res://scripts/world/player_identity.gd")
var identity := Identity.initial()
const Gear := preload("res://scripts/world/world_gear.gd")
const Market := preload("res://scripts/items/town_market.gd")
const Stables := preload("res://scripts/settlements/stables.gd")
var market := Market.new()
var stables := Stables.new()
const Growth := preload("res://scripts/world/world_growth.gd")
const March := preload("res://scripts/army/march.gd")
const Money := preload("res://scripts/items/economy.gd")
const Ground := preload("res://scripts/items/ground_stock.gd")
const Train := preload("res://scripts/army/wagon_train.gd")
const HERO_MAX := 6
const LEGACY := "taiwei"
const QUICK := ["quiver", "shield", "draw", "select_extra"]
const PERSONAL := ["wear", "take_off", "gift", "pace"] + QUICK
const Visits := preload("res://scripts/settlements/town_visits.gd")
var visits := Visits.new()
const GUESTS := {
	"xianyang": ["季蘅", "医术", 2, 29, 480, "从前在渭水边行医。我替伤者换药，你替我寻一条出关的路。"],
	"v3_ch_003": ["陶照", "烹饪", 2, 24, 240, "行路人最怕一连几天只吃粟米。我会调羹，也会腌菜。"],
	"qm22": ["成章", "交易", 2, 31, 520, "出市看货色，入市听行情。往来关东的账，我算得清。"],
	"handan": ["燕祁", "向导", 2, 34, 640, "我熟悉太行山口，也记得沿途的水源。愿为足下引路。"],
	"chen": ["杜羽", "教练", 2, 38, 720, "我能带新卒跟上老兵的脚步。"],
	"linzi": ["姜澄", "后勤", 2, 27, 510, "东海的盐车走几个月都不能误期。我来管你队里的粮秣。"],
	"qm02": ["卢信", "交易", 1, 23, 220, "沛中商旅南来北往，捎上我，货物也能卖个好价。"],
}
signal recovery_due(amount: float)
var gear := Gear.new()
var ground := Ground.new()
var growth := Growth.new()
var march := March.new()
var morale := 60
var train := Train.new()
var food: Array:
	get: return train.provisions
var carts: int:
	get: return train.count
var pack := false
var uniforms := {} # 目标兵种编号 -> 已付清、待配发的军装套数
var fast := true
var job := {}
var deliveries := 0
var war: War
var parties: FieldParties
var battle: Battle
var active_battle := false
var revision := 0
var money: Money
var armies: Armies
var rules: Rules
var region: Regions
var _clock: Clock
var _route_cache := {}
var _skill_cache := {}
var _skill_rev := -1
var _field_minutes := 0.0
var _heal_bank := 0.0
var _day_count := 0
var _starting := {}
var wardrobe_city := ""
var _civilian := "qin_body_t1"


func _init(clock: Clock, groups: Armies, hires: Rules, places: Regions) -> void:
	_clock = clock
	armies = groups
	rules = hires
	region = places
	rules.regions = places
	war = War.new(clock, places, hires)
	parties = FieldParties.new(clock, groups, war)
	battle = Battle.new(clock, groups, parties)
	money = rules.economy


func setup() -> bool:
	if not gear.setup(money) or not _load_origins():
		return false
	if not market.setup(_clock,region,gear,money.food_ids()):
		return false
	war.initialize()
	if not _clock.advanced.is_connected(_elapsed):
		_clock.advanced.connect(_elapsed)
	gear.hero.strength = int(growth.attributes["力"])
	return true


func _load_origins() -> bool:
	var source := FileAccess.open(GP.d("starting_loadouts.json"), FileAccess.READ)
	if source == null:
		return false
	var cfg: Variant = JSON.parse_string(source.get_as_text())
	if not cfg is Dictionary or cfg.get("schema") != 1 or not cfg.get("origins") is Dictionary:
		return false
	_civilian = str(cfg.get("civilian","qin_body_t1"))
	if gear.slot(_civilian)!="身":
		return false
	for entry in Rules.ORIGINS:
		var row: Variant = cfg.origins.get(entry.id)
		if not row is Dictionary or not row.get("wear") is Array:
			return false
		var armor := []
		var hands := []
		for id in row.wear:
			if not id is String or not gear.table.has_item(id):
				return false
			var key := gear.slot(id)
			if key in Gear.SLOTS:
				if id in hands or hands.size() >= Gear.SLOTS.size():
					return false
				hands.append(id)
			else:
				if key in armor:
					return false
				armor.append(key)
		_starting[entry.id] = row.wear.duplicate()
	return true


func origin_options() -> Array:
	var result := Rules.ORIGINS.duplicate(true)
	for entry in result:
		var kit := PackedStringArray()
		for id in _starting.get(entry.id, []):
			kit.append(gear.display_name(id).trim_prefix("秦·"))
		entry["kit"] = "、".join(kit) if not kit.is_empty() else "无随身行装"
	return result


## 初装不扣钱。先验证全部配置，任何一件无法入账就撤销本次领取。
func choose_origin(id: String, talent: String) -> bool:
	if rules.origin != "" or growth.root != "" or not _starting.has(id):
		return false
	var learner := Growth.new()
	if not learner.select(talent):
		return false
	var previous := gear.snapshot()
	for item: String in _starting[id]:
		if not gear.add(item) or (not gear.worn(item) and not gear.put_on(item)):
			gear.restore(previous)
			return false
	if not gear.issue_civilian(_civilian) or not rules.choose(id):
		gear.restore(previous)
		return false
	growth = learner
	refresh_skills()
	return true


## 城门只触发一次。追兵被守军赶走、在城内遇袭或读档，都不重新挑选行装。
func cross_gate(place: String, pursued: bool) -> bool:
	if rules.origin == "" or place == wardrobe_city:
		return false
	if place != "" and region.place(place).is_empty():
		return false
	wardrobe_city = place
	var target := Gear.WAR if place=="" or pursued else Gear.CIVIL
	if target == gear.active_set:
		return false
	gear.change_outfit(target)
	revision += 1
	return true


func refresh_skills() -> void:
	gear.hero.strength = int(growth.attributes["力"])
	rules.command = growth.level("统御")
	revision += 1


func practice(skill: String, amount := 1.0) -> void:
	var before := growth.revision
	growth.practice(skill, amount)
	if before != growth.revision:
		refresh_skills()


func effective(skill: String) -> int:
	var own := growth.level(skill)
	if skill not in Growth.PARTY and skill not in Growth.MIXED:
		return own
	if armies.revision != _skill_rev:
		_skill_rev = armies.revision
		_skill_cache.clear()
		for city: String in GUESTS:
			var id := "guest." + city
			var profile := armies.profile(id)
			if profile.get("army") != "player" or not profile.get("alive", false) or profile.get("ill", true):
				continue
			var guest: Array = GUESTS[city]
			var key: String = guest[1]
			var rank := int(_skill_cache.get(key, 0))
			_skill_cache[key] = rank + int(guest[2]) if key == "教练" else maxi(rank, guest[2])
	var other := int(_skill_cache.get(skill, 0))
	return own + other if skill == "教练" else maxi(own, other)


func personal_capacity() -> float:
	return march.cargo_capacity(0, 1 if pack else 0)


func total_load() -> float:
	return gear.weight() + train.weight()


func can_buy_into_bag(id: String) -> bool:
	if not gear.table.has_item(id):
		return false
	var after := gear.weight() + float(gear.table.get_item(id).weight) - money.wallet_weight()
	after += money.wallet_weight(maxi(0, money.gold - gear.price(id)))
	return after <= personal_capacity() * March.OVERLOAD_HARD + 0.000001


func capacity() -> float:
	return march.cargo_capacity(carts, 1 if pack else 0)


func tier(riding := false) -> String:
	if carts > 0:
		return "cart"
	if armies.has_companions():
		if riding and armies.soldier_count() + armies.roster().members.size() <= 5:
			return "mounted"
		return "party"
	return "solo_fast" if fast else "solo_plain"


func speed(riding := false) -> float:
	var band := tier(riding)
	var spirits := morale if armies.has_companions() else 60
	# 车队共用货单，按合计车容与全队总负重两者中较重的比例减速。
	var ratio := maxf(total_load()/capacity(),train.weight()/maxf(1.0,train.capacity()))
	return march.speed({"tier": band, "morale": spirits, "load": ratio, "capacity": 1.0})


func diversity() -> float:
	return float(food.size()) + 0.5 * effective("烹饪") if not food.is_empty() else 0.0


func daily_morale() -> int:
	if not armies.has_companions():
		return 0
	var mix := diversity()
	var change := 2 if mix >= 5.0 else (0 if mix >= 3.0 else -3)
	return change - (1 if rules.over() > 0 else 0)


func recovery_rate() -> float:
	return 50.0 / 7.0 * (1.0 + 0.05 * effective("医术"))


func _elapsed(minutes: float) -> void:
	var before := war.revision
	war.advance(minutes)
	if before != war.revision:
		parties.sync_patrols(battle.current.get("lost", {}))
	if not active_battle:
		_heal_bank += minutes
		if _heal_bank >= 60.0:
			var hours := floorf(_heal_bank / 60.0)
			_heal_bank -= hours * 60.0
			recovery_due.emit(hours * recovery_rate() / 24.0)
	if not armies.has_companions():
		_field_minutes = 0.0
		return
	_field_minutes += minutes
	var days := floori((_field_minutes + 0.0000001) / Clock.DAY)
	if days < 1:
		return
	_field_minutes = maxf(0.0, _field_minutes - days * Clock.DAY)
	# 食物最多八类。食物全部耗尽后直接合并剩余天数，不逐日回放长年代。
	var remaining := days
	while remaining > 0 and not food.is_empty():
		_day_count += 1
		morale = clampi(morale + daily_morale(), 0, 100)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_day_count, 209, "food"])
		if rng.randf() < maxf(0.1, 0.35 - effective("后勤") * 0.02):
			food.remove_at(rng.randi_range(0, food.size() - 1))
		remaining -= 1
	if remaining > 0:
		morale = clampi(morale + daily_morale() * remaining, 0, 100)
		_day_count += remaining
	revision += 1


func study(activity: String, hours: int) -> void:
	if active_battle or hours < 1:
		return
	var days := float(hours) / 24.0
	match activity:
		"操练":
			if armies.has_companions():
				armies.drill(hours,effective("教练"))
				practice("统御", days * (1.0 + minf(2.0, armies.soldier_count() / 20.0) + 0.1 * effective("教练")))
				growth.advance_attribute("力", days * 1.5)
				refresh_skills()
		"读书":
			growth.advance_attribute("智", days * 3.0)
			refresh_skills()
		"养伤":
			armies.nurse(hours)
			practice("医术", days)
			recovery_due.emit(0.5 * recovery_rate() * days)
		"烹饪":
			if not food.is_empty():
				practice("烹饪", days * 1.5)


func visitor(city: String) -> Dictionary:
	if not GUESTS.has(city):
		return {}
	var row: Array = GUESTS[city]
	var id := "guest." + city
	var person := armies.profile(id)
	return {"id": id, "name": row[0], "skill": row[1], "level": row[2], "age": person.get("age", row[3]),
			"cost": row[4], "line": row[5], "known": person.get("known", false),
			"joined": person.get("army") == "player", "alive": person.get("alive", true)}


func _meet(city: String, person: Dictionary) -> bool:
	if person.known:
		return false
	var home := "inn." + city
	armies.create_army(home, region.place(city).country)
	return armies.register(person.id, person.name, "hero", person.age, home) and armies.introduce(person.id)


func routes(city: String) -> Array:
	if not _route_cache.has(city):
		var list := region.routes_from(city)
		var bounds := money.reward_range("bounty")
		for dest in list:
			dest["pay"] = clampi(bounds.x + roundi(dest.km * 6.0), bounds.x, bounds.y)
		_route_cache[city] = list
	return _route_cache[city].duplicate(true)


func order_text() -> String:
	if job.is_empty():
		return ""
	return "送信至%s　酬金 %d 钱" % [region.place(job.to).get("name", "驿站"), job.pay]


func upgrade_price(target: String) -> int:
	var unit := armies.template(target)
	return 0 if unit.is_empty() else money.upgrade_cost(unit.tier)


func _ok(note: String) -> Dictionary:
	revision += 1
	return {"ok": true, "message": note}


static func _no(note: String) -> Dictionary:
	return {"ok": false, "message": note}


func _debit(amount: int) -> bool:
	if amount <= 0 or money.gold < amount:
		return false
	money.gold -= amount
	return true


## 位置与可达性由主世界提供。落地只搬移实物，绝不进入辎重或商铺。
func drop_piece(id: String, on_body: bool, lon: float, lat: float, slot := "") -> Dictionary:
	if active_battle or rules.origin == "":
		return _no("当前无法丢弃物品")
	if not ground.place(gear, id, on_body, lon, lat, slot):
		return _no("物品或落点已改变")
	return _ok("已放下%s，靠近按 %s 捡回" % [gear.display_name(id),Keys.caption("interact")])


func collect_piece(key: int) -> Dictionary:
	if active_battle or rules.origin == "" or not ground.pieces.has(key):
		return _no("当前无法拾取")
	var id: String = ground.pieces[key].id
	var mass := gear.piece_weight(id, ground.pieces[key].left)
	if gear.weight() + mass > personal_capacity() * March.OVERLOAD_HARD + 0.000001:
		return _no("行囊过重，腾出一些余量再捡")
	if not ground.recover(gear, key):
		return _no("物品已不在原处")
	return _ok("已捡回%s" % gear.display_name(id))


## 仅由主场景在实体马车交互中调用。近身核验入口，库存、载重与余箭由全队共用。
func transfer_cargo(number: int, id: String, put: bool) -> Dictionary:
	if active_battle:
		return _no("交战中无法装卸马车")
	var reason := train.move_item(gear, number, id, put, personal_capacity() * March.OVERLOAD_HARD)
	if reason != "":
		return _no(reason)
	var title: String = gear.display_name(id)
	return _ok("%s已放入随军辎重" % title if put else "已取回%s" % title)


## 按正式表重新定价并验证归属。界面只传操作、聚落与对象编号，不能指定任意价格。
func execute(city: String, action: String, id := "", arg := "", count := 1) -> Dictionary:
	if active_battle and action not in QUICK:
		return _no("交战中无法变更队伍或行装")
	if action not in PERSONAL and region.place(city).is_empty():
		return _no("请进入城镇后办理")
	if rules.origin.is_empty() and action not in ["wear", "take_off", "pace"]:
		return _no("请先选择出身")
	match action:
		"war_order":
			return war.council.execute(self,city,id,arg)
		"recruit_captive", "ransom", "exchange", "pardon":
			var number := int(battle.captives.get(id, 0))
			var spec := armies.template(id)
			if number <= 0 or spec.is_empty() or count <= 0 or count > number:
				return _no("俘虏名册已经改变")
			var change := ""
			if action == "recruit_captive":
				var expense: int = rules.cost(spec.tier) * count / 2
				if money.gold < expense or morale < 35 or not armies.add_troops(Armies.PLAYER,id,count):
					return _no("安置金不足或士气低于 35")
				money.gold -= expense
				morale = maxi(0,morale-2)
				change = "%s归队，花费%d钱" % [spec.name,expense]
			elif action == "pardon":
				if count != 1: return _no("每次遣返一人")
				war.renown += 1
				change = "遣返%s一人，声望 +1" % spec.name
			elif action == "ransom":
				var received := int(spec.tier) * count * 65
				if money.gold > Armies.MAX_EXACT - received:
					return _no("钱袋已满")
				money.gold += received
				change = "交付俘虏，得%d钱" % received
			else:
				var rescued := battle.exchange(count)
				if rescued.is_empty():
					return _no("没有可换回的失陷士兵")
				change = "换回%s %d 人，已归队" % [rescued,count]
			if number == count:
				battle.captives.erase(id)
			else:
				battle.captives[id] = number - count
			war._news("俘虏",region.place(city).country,"",change,region.place(city).name + " · " + change,true)
			practice("俘虏管理",float(count))
			return _ok(change)
		"serve":
			var lord: String = region.place(city).country
			if lord == "" or not war.serve(lord):
				return _no("此地无军籍可投，或你已有所属")
			armies.set_country(Armies.PLAYER, lord)
			return _ok("已投效%s，行军时留意敌军" % lord)
		"leave":
			if not war.serve(""):
				return _no("你仍是自由身")
			armies.set_country(Armies.PLAYER, "")
			return _ok("已解下军籍，部队仍由你率领")
		"buy":
			var price := gear.price(id)
			if price > money.gold:
				return _no("还差 %d 钱" % (price - money.gold))
			if price <= 0 or not can_buy_into_bag(id):
				return _no("行囊已满，可先把散件装车" if carts > 0 else "行囊已满，可在集市购买驮具或马车")
			if gear.buy(id):
				practice("交易", 0.5)
				return _ok("已购入%s" % gear.display_name(id))
		"sell":
			var income := gear.resale(id, effective("交易"))
			if gear.sell(id, effective("交易")):
				practice("交易", 0.5)
				return _ok("售出%s，得 %d 钱" % [gear.display_name(id), income])
		"wear":
			if gear.slot(id) in Gear.SLOTS and gear.destination(id) == "" and arg == "":
				return _no("携行四格已满，请先选择要替换的一格")
			if gear.put_on(id, arg):
				return _ok(("已携带%s" if gear.slot(id) in Gear.SLOTS else "已穿戴%s") % gear.display_name(id))
		"take_off":
			if gear.remove(id, arg):
				return _ok("已卸下%s" % gear.display_name(id))
		"craft", "upgrade":
			var cost := upgrade_price(arg)
			if count < 1 or count > armies.available(id) or arg not in armies.branches(id) or cost <= 0:
				return _no("可升阶的人数或分支已变化")
			var stock := int(uniforms.get(arg,0))
			if action == "craft":
				if count > armies.available(id)-stock:
					return _no("已备军装足够，请先配发")
				if count > floori(float(money.gold) / cost):
					return _no("盘缠不足，每套需要 %d 钱" % cost)
				money.gold -= cost * count
				uniforms[arg] = stock+count
				practice("工机", sqrt(float(count)))
				return _ok("已打造 %d 套%s军装，花费 %d 钱" % [count,armies.template(arg).name,cost*count])
			if stock < count:
				return _no("请先在铁匠铺打造对应军装")
			if count > armies.qualified(id):
				return _no("历练不足，先率队实战或等待时选择操练。军装已保留")
			if armies.promote(id, arg, count):
				if stock == count:
					uniforms.erase(arg)
				else:
					uniforms[arg] = stock-count
				practice("教练", sqrt(float(count)))
				return _ok("配发 %d 套军装，%s升为%s" % [count, armies.template(id).name, armies.template(arg).name])
		"food":
			if id not in money.food_ids() or id in food:
				return _no("队中已有这种食物")
			if carts <= 0:
				return _no("购置辎重车后才能储备军粮")
			if _debit(money.price_of(id)):
				food.append(id)
				practice("后勤", 0.5)
				return _ok("备下%s，现有 %d 种军粮" % [money.food_name(id), food.size()])
		"cart":
			if carts < Train.MAX_CARTS and _debit(money.price_of("cart")):
				train.count += 1
				return _ok("马车已备好。对准车身，短按 %s 装卸共享辎重。" % Keys.caption("interact"))
		"pack":
			if not pack and _debit(money.price_of("pack")):
				pack = true
				return _ok("装好驮具，载重增加 15")
		"gift":
			var men: int = armies.soldier_count() + armies.roster().members.size()
			if men == 0 or morale >= 100:
				return _no("暂无需要犒赏的部下")
			var pts := mini(count, 100 - morale)
			if pts < 1 or pts > 100:
				return _no("犒赏数量无效")
			var amount := money.morale_gift_cost(pts, men)
			if _debit(amount):
				morale += pts
				practice("统御", 0.5)
				return _ok("犒赏 %d 人，士气升至 %d" % [men, morale])
		"draw":
			if gear.draw(id):
				return _ok("已收起" if id == "empty" else str(gear.display_name(id)))
			return _no("没有其他已携带的主手，可按 %s 配置" % Keys.caption("bag"))
		"shield":
			if gear.switch_shield():
				return _ok("已取出%s" % gear.table.get_item(gear.shield_id()).name if gear.use_shield else "已收起盾牌")
			return _no("请先在携行格中装备盾牌")
		"select_extra":
			if gear.select_extra(id):
				return _ok("已收起盾牌" if Gear.Profile.kind(id) == "shield" and not gear.use_shield else "已选用%s" % gear.display_name(id))
			return _no("当前无法换用这件副手")
		"quiver":
			if gear.has_arrows():
				gear.quiver = "rear" if gear.quiver == "waist" else "waist"
				gear.revision += 1
				return _ok("改从后腰取箭" if gear.quiver == "rear" else "改从腰侧取箭")
		"pace":
			fast = not fast
			return _ok("独行时改用%s" % ("快马" if fast else "常速"))
		"meet":
			var person := visitor(city)
			if not person.is_empty() and _meet(city, person):
				practice("识人")
				return _ok("你结识了%s" % person.name)
		"hero":
			var person := visitor(city)
			if person.is_empty() or not person.alive or not person.known or person.joined:
				return _no("先与此人交谈")
			var members: Array = armies.roster().members
			if members.filter(func(p): return p.role == "hero").size() >= HERO_MAX:
				return _no("同行英雄已满六人")
			if money.gold >= person.cost and armies.assign(person.id, "player"):
				money.gold -= int(person.cost)
				practice("口才")
				return _ok("%s已同行，%s %d 级" % [person.name, person.skill, person.level])
		"accept":
			if not job.is_empty():
				return _no("手上已有一封待交的信")
			for dest in routes(city):
				if dest.id == id:
					job = {"from": city, "to": id, "pay": dest.pay}
					return _ok("收下书信，在%s驿站交付" % dest.name)
		"deliver":
			if job.is_empty() or job.to != city:
				return _no("尚未到达交信的驿站")
			var pay := int(job.pay)
			if money.gold > Armies.MAX_EXACT - pay:
				return _no("钱袋已满")
			job.clear()
			money.gold += pay
			deliveries += 1
			practice("向导", 2.0)
			return _ok("书信已送达，领到 %d 钱" % pay)
	return _no("盘缠不足或当前无法办理")


func redeem_horse(city: String, ref: String) -> Dictionary:
	if rules.origin=="" or active_battle or region.place(city).is_empty() or not stables.redeem(city,ref):
		return _no("请持未核销的马券到原马厩提领")
	return _ok("马券已核销，可以到厩前骑乘")


func snapshot() -> Dictionary:
	var data := {"v": 2, "uniforms":uniforms.duplicate(), "cargo": train.manifest(), "gear": gear.snapshot(), "growth": growth.snapshot(), "morale": morale,
			"food": food.duplicate(), "carts": carts, "pack": pack, "fast": fast,
			"job": job.duplicate(), "deliveries": deliveries, "field": _field_minutes, "heal": _heal_bank, "days": _day_count}
	var rooms := visits.snapshot(self)
	if not rooms.is_empty():
		data["visits"] = rooms
	var stock := market.snapshot()
	if not stock.is_empty():
		data["market"] = stock
	if not stables.records.is_empty():
		data["stables"] = stables.snapshot()
	if identity!=Identity.initial():
		data["identity"] = identity.duplicate(true)
	if wardrobe_city!="":
		data["wardrobe_city"] = wardrobe_city
	if not war.states.is_empty():
		data["war"] = war.snapshot()
	if not parties.groups.is_empty():
		data["field_parties"] = parties.snapshot()
	if not battle.current.is_empty() or battle.victories + battle.defeats > 0 or not battle.captives.is_empty() or not battle.missing.is_empty():
		data["battle"] = battle.snapshot()
	if not ground.pieces.is_empty():
		data["drops"] = ground.pieces.values().duplicate(true)
	var sizes := train.ammo_sizes()
	if not sizes.is_empty():
		data["cargo_sizes"] = sizes
	if data.has("drops"):
		var caps := {}
		for row in data.drops:
			if Gear.Profile.capacity(row.id) > 0:
				caps[row.id] = Gear.full(row.id)
		if not caps.is_empty():
			data["drop_sizes"] = caps
	var ammo := train.ammo_manifest()
	if not ammo.is_empty():
		data["cargo_ammo"] = ammo
	return data


static func empty_snapshot() -> Dictionary:
	return {"v": 2, "cargo": {}, "gear": Gear.empty_snapshot(), "growth": Growth.new().snapshot(), "morale": 60,
			"food": [], "carts": 0, "pack": false, "fast": true, "job": {}, "deliveries": 0,
			"field": 0.0, "heal": 0.0, "days": 0}


func restore(data: Variant) -> bool:
	if not data is Dictionary or (data.get("v") != 1 and data.get("v") != 2) or not data.get("job") is Dictionary:
		return false
	for name in ["deliveries", "days", "morale"]:
		if not Armies._whole(data.get(name), 0):
			return false
	if data.morale > 100 or not data.get("pack") is bool or not data.get("fast") is bool:
		return false
	for key in ["field","heal"]:
		var value: Variant = data.get(key)
		if not (value is float or value is int) or not is_finite(value) or value < 0 or value >= (Clock.DAY if key == "field" else 60.0):
			return false
	var stock: Variant = data.get("uniforms",{})
	if not stock is Dictionary:
		return false
	var checked := {}
	for id in stock:
		if not id is String or armies.template(id).is_empty() or not Armies._whole(stock[id]):
			return false
		checked[id] = int(stock[id])
	var loaded := Train.new()
	if not loaded.restore(data, gear, money.food_ids()):
		return false
	var order: Dictionary = data.job
	if not order.is_empty():
		var bounds := money.reward_range("bounty")
		if not order.get("from") is String or not order.get("to") is String or order.from == order.to \
				or region.place(order.from).is_empty() or region.place(order.to).is_empty() or not Armies._whole(order.get("pay")) \
				or order.pay < bounds.x or order.pay > bounds.y:
			return false
	var found := Ground.new()
	var caps: Variant = data.get("drop_sizes", {})
	var legacy: bool = data.get("gear") is Dictionary and data.gear.get("v") in [1,2,3,4]
	if not Gear.valid_sizes(caps) or not found.restore(data.get("drops", []), gear, legacy, caps):
		return false
	var politics := War.new(_clock, region, rules)
	if not politics.restore(data.get("war")):
		return false
	var companies := FieldParties.new(_clock, armies, politics)
	if not companies.restore(data.get("field_parties")):
		return false
	var fighting := Battle.new(_clock, armies, companies)
	if not fighting.restore(data.get("battle")):
		return false
	var appearance := Identity.checked(data.get("identity",Identity.initial()))
	if appearance.is_empty():
		return false
	var arrived: Variant = data.get("wardrobe_city","")
	if not arrived is String or (arrived!="" and region.place(arrived).is_empty()):
		return false
	var ledger: Variant = market.checked(data.get("market",{}))
	var horses := Stables.new()
	if ledger==null or not horses.restore(data.get("stables",{}),market,gear):
		return false
	var visitors := Visits.new()
	if not visitors.restore(data.get("visits",{}),self):
		return false
	var learned := Growth.new()
	if not learned.restore(data.get("growth")) or not gear.restore(data.get("gear")):
		return false
	if data.gear.v < 6 and rules.origin != "":
		gear.issue_civilian(_civilian)
	if learned.root == "" and rules.origin != "":
		learned.select(LEGACY)
		learned.levels["统御"] = rules.command
	market.install(ledger)
	visits = visitors
	stables = horses
	identity = appearance
	wardrobe_city = arrived
	war = politics
	parties = companies
	battle = fighting
	active_battle = not battle.current.is_empty()
	war.apply_ownership()
	parties.sync_patrols(battle.current.get("lost", {}))
	growth = learned
	ground = found
	uniforms = checked
	train = loaded
	morale = int(data.morale)
	pack = data.pack
	fast = data.fast
	job = order.duplicate()
	if not job.is_empty():
		job.pay = int(job.pay)
	deliveries = int(data.deliveries)
	_field_minutes = float(data.field)
	_heal_bank = float(data.heal)
	_day_count = int(data.days)
	_skill_rev = -1
	refresh_skills()
	return true
