extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 一场遭遇共用同一张出场清单。场景只上报谁倒下，退场、读档和战报都由这里核算。
const Salvage := preload("res://scripts/world/battle_salvage.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Parties := preload("res://scripts/world/field_parties.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const War := preload("res://scripts/world/faction_war.gd")
const PLAYER := Armies.PLAYER
const WINDOW := 10.0
const LIMIT := 48
var current := {}
var captives := {}
# 我方失陷的普通士兵也只记兵种与数量。交换只会领回实际失去过的人。
var missing := {}
var victories := 0
var defeats := 0
var grace_until := 0.0
var _army: Armies
var _field: Parties
var _clock: Clock


func _init(clock: Clock, army: Armies, field: Parties) -> void:
	_clock = clock
	_army = army
	_field = field


func begin(id: String, busy: Dictionary, at: Vector2) -> bool:
	var foe: Dictionary = _field.groups.get(id, {})
	if not current.is_empty() or not at.is_finite() or absf(at.x) > 180 or absf(at.y) > 90 \
			or foe.is_empty() or foe.units.is_empty() or not _field.is_active(foe) \
			or _field.status(foe) != "敌对" or not _army.pending_battle(PLAYER).is_empty():
		return false
	var roster := _army.roster()
	var units := {}
	var marching := {}
	var heroes := []
	for person: Dictionary in roster.members:
		if person.alive:
			heroes.append(person.id)
	for row: Dictionary in roster.units:
		var ready := _army.available(row.id)
		var late := clampi(int(busy.get(row.id,0)),0,ready)
		if late > 0:
			marching[row.id] = late
		if ready > late:
			units[row.id] = ready-late
	var serial := 0
	if not units.is_empty() or not heroes.is_empty():
		var ticket := _army.begin_battle(PLAYER, units, heroes)
		if ticket.is_empty():
			return false
		serial = ticket.serial
	current = {"target":id, "serial":serial, "units":units, "heroes":heroes, "fallen":[],
			"foes":[id], "friends":[], "lost":{PLAYER:{},id:{}}, "start":_clock.minute,
			"lon":float(at.x), "lat":float(at.y), "wounds":{}, "deployed":{}, "stunned":{}}
	if not marching.is_empty():
		current["marching"] = marching
	call_reserves()
	return true


## 只接纳开战时已在出城路上的人。交战中刚刚伤愈的人留营，不能重复增援。
func muster(departing: Dictionary) -> int:
	if not current.has("marching"):
		return 0
	var arrived := {}
	for id: String in current.marching:
		var n := int(current.marching[id]) - maxi(0,int(departing.get(id,0)))
		if n > 0:
			arrived[id] = n
	if arrived.is_empty():
		return 0
	var serial := _army.join_battle(current.serial,arrived)
	if serial == 0:
		return 0
	current.serial = serial
	for id: String in arrived:
		current.units[id] = int(current.units.get(id,0)) + arrived[id]
		current.marching[id] -= arrived[id]
		if current.marching[id] == 0:
			current.marching.erase(id)
	if current.marching.is_empty():
		current.erase("marching")
	return Parties.count(arrived)


## 一次锁定全队，只为当前梯队创建角色。按兵种轮转补位，超出上限的人仍能参战。
func call_reserves() -> Array:
	var fresh := []
	if current.is_empty():
		return fresh
	var deployed: Dictionary = current.deployed
	var room: int = LIMIT - current.heroes.size() + current.fallen.size() - Parties.count(deployed) + Parties.count(current.lost[PLAYER])
	while room > 0:
		var before := room
		for unit: String in current.units:
			var index := int(deployed.get(unit,0))
			if index < current.units[unit]:
				deployed[unit] = index + 1
				fresh.append([unit,false,index])
				room -= 1
				if room <= 0:
					break
		if before == room:
			break
	return fresh


func reinforce(id: String, distance: float) -> bool:
	if current.is_empty() or _clock.minute - current.start > WINDOW or not is_finite(distance) or distance < 0 or distance > 5000 \
			or not _field.groups.has(id) or current.lost.has(id) or current.lost.size() >= 5:
		return false
	var row: Dictionary = _field.groups[id]
	if row.units.is_empty() or not _field.is_active(row) or row.resume > _field.local_time(row.local):
		return false
	var target: Dictionary = _field.groups[current.target]
	if _field.status(row) == "敌对" and not _field.rivals(row, target):
		current.foes.append(id)
	elif _field.status(row) != "敌对" and (_field.rivals(row,target) or _field.allied_aid(row,target)):
		current.friends.append(id)
	else:
		return false
	current.lost[id] = {}
	return true


func stacks(id: String) -> Dictionary:
	return current.units if id == PLAYER else _field.groups[id].units


func remaining(id: String) -> int:
	var value := Parties.count(stacks(id)) - Parties.count(current.lost[id])
	if id == PLAYER:
		value += current.heroes.size() - current.fallen.size()
	return value


func fallen(id: String, unit: String, hero := false, stunned := false, equipment := []) -> bool:
	if current.is_empty() or not current.lost.has(id):
		return false
	if hero:
		if id != PLAYER or unit not in current.heroes or unit in current.fallen:
			return false
		current.fallen.append(unit)
		return true
	var loss: Dictionary = current.lost[id]
	var n := 1 + int(loss.get(unit, 0))
	var in_line: Dictionary = current.deployed if id == PLAYER else stacks(id)
	if n > int(in_line.get(unit, 0)):
		return false
	loss[unit] = n
	if id in current.foes and not equipment.is_empty():
		Salvage.record(current,id,unit,equipment)
	if stunned and (id == PLAYER or id in current.foes):
		if not current.stunned.has(id):
			current.stunned[id] = {}
		current.stunned[id][unit] = int(current.stunned[id].get(unit,0)) + 1
	return true


func side_count(foes: bool, initial := false) -> int:
	if current.is_empty():
		return 0
	var total := 0
	for id: String in (current.foes if foes else current.friends + [PLAYER]):
		total += Parties.count(stacks(id)) if initial else remaining(id)
		if initial and id == PLAYER:
			total += current.heroes.size()
	return total


func routed(foes: bool, morale: int) -> bool:
	var initial := side_count(foes, true)
	var alive := side_count(foes)
	if initial == 0:
		return false
	var fraction := float(alive) / initial
	return fraction < 0.30 and morale - 64.0 * (1.0 - fraction) < 15.0


func _captured(room: int, captured_alive: Dictionary) -> int:
	var taken := 0
	for id: String in current.foes:
		for unit: String in stacks(id):
			if taken >= room:
				return taken
			var survivors := int(stacks(id)[unit]) - int(current.lost[id].get(unit,0))
			var stunned := int(current.stunned.get(id,{}).get(unit,0))
			var n := mini(room - taken, survivors + stunned)
			if n > 0:
				# 击晕者已登记在倒下人数中，只额外扣走被俘的溃兵。
				captured_alive[id] = int(captured_alive.get(id,0)) + maxi(0, n - stunned)
				captives[unit] = int(captives.get(unit,0)) + n
				taken += n
	return taken


func exchange_target() -> String:
	var ids := missing.keys()
	ids.sort()
	return "" if ids.is_empty() else ids[0]


func exchange(count: int) -> String:
	var unit := exchange_target()
	if unit.is_empty() or count <= 0 or count > missing[unit] or not _army.add_troops(PLAYER,unit,count):
		return ""
	missing[unit] -= count
	if missing[unit] == 0:
		missing.erase(unit)
	return _army.template(unit).name


func finish(game, outcome: String, at: Vector2, locate := Callable()) -> Dictionary:
	if current.is_empty() or outcome not in ["victory","retreat","defeat","rout"]:
		return {}
	var won := outcome == "victory"
	var row: Dictionary = _field.groups[current.target]
	var before := side_count(true,true)
	var foes := side_count(true)
	if won and foes != 0 and not routed(true, row.morale):
		return {}
	# 主角倒下或全军溃散时，最后一名尚在战线的普通兵可能失陷。预备队和主动撤退者不扣。
	var removed: Dictionary = current.lost[PLAYER].duplicate()
	var prisoner := ""
	if outcome in ["defeat","rout"] and foes > 0:
		for unit: String in current.deployed:
			if current.deployed[unit] > int(removed.get(unit,0)):
				prisoner = unit
				removed[unit] = int(removed.get(unit,0)) + 1
				break
	var aid := _army.triage(current.lost[PLAYER],current.stunned.get(PLAYER,{}),won,game.effective("医术"))
	if current.serial != 0 and not _army.settle(PLAYER,current.serial,removed,current.fallen,aid):
		return {}
	return _post_battle(game,outcome,at,before,foes,prisoner,aid,locate)


func estimate(units: Dictionary, looting: int) -> int:
	return Salvage.forecast(units,_army,looting)


func _post_battle(game, outcome: String, at: Vector2, before: int, foes: int, prisoner: String, aid: Dictionary, locate: Callable) -> Dictionary:
	var row: Dictionary = _field.groups[current.target]
	var won := outcome == "victory"
	var lost := Parties.count(current.lost[PLAYER]) - Parties.count(aid.kept)
	var title := _field.label(row)
	var local: String = row.local if row.country == "" else game.war.allegiance
	var enemy_units := {}
	var strength := 0
	for side: String in current.foes:
		for id: String in stacks(side):
			enemy_units[id] = int(enemy_units.get(id,0)) + int(stacks(side)[id])
			strength += int(current.lost[side].get(id,0)) * int(_army.template(id).tier)
	var points := _army.combat_practice(current.deployed,current.lost[PLAYER],prisoner,strength,won)
	var casualties := PackedStringArray()
	var shortfall := 0
	for id: String in current.lost[PLAYER]:
		var wounded := int(aid.kept.get(id,0))
		var dead := int(current.lost[PLAYER][id])-wounded
		var spec := _army.template(id)
		casualties.append("%s　亡 %d · 伤 %d" % [spec.name,dead,wounded])
		shortfall += dead * (game.rules.cost(1) + (game.rules.cost(spec.tier)/2 if spec.tier>1 else 0))
	var paid := 0
	var loot := []
	var value := 0
	var taken := 0
	var captured_alive := {}
	var previous_morale: int = game.morale
	var dispatch := PackedStringArray()
	if won:
		taken = _captured(maxi(0,5 + 3*game.effective("俘虏管理")-Parties.count(captives)),captured_alive)
		victories += 1
		paid = mini(Armies.MAX_EXACT-game.money.gold,estimate(enemy_units,game.effective("掠夺")))
		game.money.gold += paid
		game.morale = mini(100,game.morale + 8)
		game.practice("战术", 1.0 + 0.45 * before)
		game.practice("统御", 0.4 * before)
		loot = Salvage.recover(game,current,at,locate)
		if not loot.is_empty():
			var labels := PackedStringArray()
			for piece: Dictionary in loot:
				labels.append(piece.name)
				value += int(piece.sell)
			dispatch.append("遗落　%s，合计约 %d 钱。靠近按 %s 拾取，到市集出售。" % ["、".join(labels),value,Keys.caption("interact")])
		if taken > 0:
			dispatch.append("俘获 %d 人，进城后在俘虏名册中招降、交换、收赎或遣返。" % taken)
	else:
		defeats += 1
		game.morale = maxi(0,game.morale-(10 if outcome=="retreat" else 25))
		dispatch.append({"retreat":"主动撤离。","rout":"全军溃散。","defeat":"主角倒下。"}[outcome])
		if prisoner != "":
			missing[prisoner] = int(missing.get(prisoner,0))+1
			dispatch.append("一名%s被俘，进城后可用俘虏换回。" % _army.template(prisoner).name)
	if not casualties.is_empty():
		dispatch.append("　".join(casualties))
	if shortfall > 0:
		dispatch.append("补齐阵亡兵员约需 %d 钱，按新募一阶与逐级打造军装估算。" % shortfall)
	if not current.fallen.is_empty():
		var dead := PackedStringArray()
		for id: String in current.fallen:
			dead.append(_army.profile(id).name)
		dispatch.append("战亡　" + "、".join(dead) + "。")
	if points > 0:
		var ready := _army.promotion_count()
		var promote := "%d 人可在铁匠铺换装升阶。" % ready if ready > 0 else "按 %s 操练可继续积累。" % Keys.caption("wait")
		dispatch.append("士兵历练 +%d，%s" % [points,promote])
	if not aid.kept.is_empty():
		dispatch.append("伤兵在队休养，等待时选「养伤」可加快归队。")
	if game.money.gold < game.rules.cost(1):
		dispatch.append("钱不足以募兵，可向驿站接取送信差事。")
	# 各队仅结算本队的损失，援军不会扣在玩家名下。
	var posts := {}
	for id: String in current.foes + current.friends:
		var post := _field.patrol_post(_field.groups[id])
		if post != "" and not posts.has(post):
			posts[post] = game.war.garrisons[post].men
		_field.settle(id,current.lost[id],won and id in current.foes,captured_alive.get(id,0))
	for post: String in posts:
		var left: int = game.war.garrisons[post].men
		if left < posts[post]:
			dispatch.append("%s驻军损失%d人，余%d人。" % [game.region.place(post).name,posts[post]-left,left])
	# 同一座城一场战斗只改变一次守势，伤亡已由上方各队独立结算。
	var affected := {}
	for id: String in current.foes:
		var enemy: Dictionary = _field.groups[id]
		var city: String = enemy.get("post","")
		if city.is_empty() or affected.has(city): continue
		var change: String = game.war.council.field(game.war,enemy,won)
		if change.is_empty(): continue
		affected[city] = true
		dispatch.append(change)
		var end: String = game.war.council._conclude(game.war,city)
		if end!="": dispatch.append(end)
	_field.sync_patrols({})
	var duration := ceili(maxf(0.0,_clock.minute-current.start))
	var wounded := Parties.count(aid.kept)
	var morale_delta: int = game.morale-previous_morale
	var detail := "对阵%s　历时 %d 分　敌军 %d 人 · 倒下 %d 人\n我军阵亡 %d · 负伤 %d　入账 %d 钱 · 士气 %+d" % [
			title,duration,before,before-foes,lost,wounded,paid,morale_delta]
	if not dispatch.is_empty():
		detail += "\n" + "\n".join(dispatch)
	game.war.player_result(local,row.country,won,detail,maxi(1,before/2),title)
	current = {}
	game.active_battle = false
	game.revision += 1
	grace_until = _clock.minute + (5.0 if won else 30.0)
	return {"won":won,"result":outcome,"money":paid,"lost":lost,"wounded":wounded,"xp":points,"captured":taken,
			"missing":prisoner,"dropped":not loot.is_empty(),"loot":loot,"value":value,"refit":shortfall,
			"detail":detail,"enemy":title,"foes":before,"routed":foes,"morale":morale_delta,"ready":_army.promotion_count(),
			"summary":("得胜　+%d 钱" % paid if won else "已脱离战斗") + "　·　阵亡 %d　负伤 %d" % [lost,wounded]}


func snapshot() -> Dictionary:
	return {"v":1,"current":current.duplicate(true),"captives":captives.duplicate(),"missing":missing.duplicate(),
			"victories":victories,"defeats":defeats,"grace_until":grace_until}


func restore(data: Variant) -> bool:
	if data == null:
		return true
	if not data is Dictionary or data.get("v") != 1 or not data.get("current") is Dictionary \
			or not Armies._whole(data.get("victories"),0) or not Armies._whole(data.get("defeats"),0) \
			or not War._time(data.get("grace_until"),INF) or not _army._valid_stacks(data.get("captives"), {}) \
			or not _army._valid_stacks(data.get("missing",{}), {}):
		return false
	victories = int(data.victories)
	defeats = int(data.defeats)
	grace_until = float(data.grace_until)
	captives = Armies._int_stacks(data.captives)
	missing = Armies._int_stacks(data.get("missing",{}))
	if data.current.is_empty():
		return true
	var c: Dictionary = data.current.duplicate(true)
	if not c.get("foes") is Array or not c.get("friends") is Array or not c.get("lost") is Dictionary \
			or not c.get("heroes") is Array or not c.get("fallen") is Array or not c.get("wounds") is Dictionary \
			or not Armies._whole(c.get("serial"),0) or not _army._valid_stacks(c.get("units"),{}) \
			or not War._time(c.get("start"),INF) or c.start > _clock.minute or not c.get("target") in c.foes \
			or not (c.get("lon") is float or c.get("lon") is int) or not (c.get("lat") is float or c.get("lat") is int) \
			or not is_finite(c.lon) or not is_finite(c.lat) or absf(c.lon) > 180 or absf(c.lat) > 90:
		return false
	c.units = Armies._int_stacks(c.units)
	c.serial = int(c.serial)
	if not _army._within(c.get("deployed",c.units),c.units) or not c.get("stunned",{}) is Dictionary:
		return false
	c.deployed = Armies._int_stacks(c.get("deployed",c.units))
	c.stunned = c.get("stunned",{})
	var pending := _army.pending_battle(PLAYER)
	if c.serial == 0:
		if not c.units.is_empty() or not c.heroes.is_empty() or not pending.is_empty():
			return false
	elif pending.get("serial") != c.serial or pending.units != c.units or pending.members != c.heroes:
		return false
	if c.has("marching"):
		if not _army._valid_stacks(c.marching,{}):
			return false
		c.marching = Armies._int_stacks(c.marching)
		for id: String in c.marching:
			if c.marching[id] > _army.available(id):
				return false
	var seen := {}
	for id in c.fallen:
		if id not in c.heroes or seen.has(id):
			return false
		seen[id] = true
	seen.clear()
	for id in [PLAYER] + c.foes + c.friends:
		if seen.has(id) or (id != PLAYER and not _field.groups.has(id)):
			return false
		seen[id] = true
		var full: Dictionary = c.deployed if id == PLAYER else _field.groups[id].units
		if id != PLAYER and full.is_empty():
			return false
		if not _army._within(c.lost.get(id),full):
			return false
		c.lost[id] = Armies._int_stacks(c.lost[id])
	if seen.size() != c.lost.size() or seen.size() > 5:
		return false
	if Parties.count(c.deployed) - Parties.count(c.lost[PLAYER]) + c.heroes.size() - c.fallen.size() > LIMIT:
		return false
	for id in c.stunned:
		if (id != PLAYER and id not in c.foes) or not _army._within(c.stunned[id],c.lost[id]):
			return false
		c.stunned[id] = Armies._int_stacks(c.stunned[id])
	for k in c.wounds:
		if not k is String or not War._time(c.wounds[k],1000.0):
			return false
	if not Salvage.valid(c,_field):
		return false
	if c.has("layout") and not _valid_layout(c):
		return false
	current = c
	return true


static func _integer(v: Variant, limit: int, low: int = 0) -> bool:
	return (v is int or v is float) and is_finite(v) and v >= low and v <= limit and floorf(v) == v


static func _pair(data: Variant, limit: int) -> bool:
	return data is Array and data.size() == 2 and _integer(data[0], limit, -limit) and _integer(data[1], limit, -limit)


func _valid_layout(c: Dictionary) -> bool:
	var layout: Variant = c.layout
	if not layout is Dictionary or not layout.get("actors") is Dictionary or not layout.get("orders") is Dictionary:
		return false
	var live := {}
	for company: String in c.lost:
		var units: Dictionary = c.deployed if company == PLAYER else _field.groups[company].units
		for unit: String in units:
			for n in range(int(c.lost[company].get(unit, 0)), int(units[unit])):
				live["%s:%s:%d" % [company, unit, n]] = true
	for id in c.heroes:
		if id not in c.fallen:
			live["%s:%s:0" % [PLAYER, id]] = true
	for key in layout.actors:
		var state: Variant = layout.actors[key]
		if not live.has(key) or not state is Dictionary or not _integer(state.get("x"), 100000, -100000) \
				or not _integer(state.get("z"), 100000, -100000) or not _integer(state.get("yaw"), 31416, -31416) \
				or not _integer(state.get("arrows"), 999) or not state.get("loaded") is String or not state.get("ranged") is bool \
				or not _integer(state.get("rest"), 10000) or not _integer(state.get("stun"), 10000):
			return false
	for group in layout.orders:
		var cmd: Variant = layout.orders[group]
		if not group is String or group not in ["1","2","3","4","5","6","7","8","9"] or not cmd is Dictionary \
				or cmd.get("mode") not in ["charge","hold","follow","advance","back","move","retreat"] \
				or not _integer(cmd.get("shape"), 7) or not _pair(cmd.get("anchor"), 100000) or not _pair(cmd.get("face"), 10000):
			return false
		for key in ["blunt", "delegate", "hold_fire", "dismount"]:
			if not cmd.get(key, false) is bool:
				return false
	return true
