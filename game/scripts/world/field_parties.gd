extends RefCounted
## 野外一队只存兵种栈、驻点、距驻点的米数和当地时间。可见角色由附近场景短暂持有。
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const War := preload("res://scripts/world/faction_war.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const TYPES := {
	"outlaw": ["山贼", 2, 4, 2.64, 44, 2],
	"deserter": ["溃卒", 4, 7, 2.90, 39, 3],
	"raider": ["游掠骑队", 3, 6, 4.95, 56, 3],
	"patrol": ["巡军", 4, 7, 3.25, 66, 2],
	"vanguard": ["游军", 5, 9, 3.42, 62, 3],
}
const MAX_RECORDS := 128
var groups := {}
var tracking := ""
var revision := 0
var _clock: Clock
var _armies: Armies
var _war: War
var _counter := 0
var pinned := {}


func _init(clock: Clock, army: Armies, war: War) -> void:
	_clock = clock
	_armies = army
	_war = war


func local_time(place: String) -> float:
	return _clock.minute if place == "" else _clock.country_minutes(place)


static func count(units: Dictionary) -> int:
	var total := 0
	for n: Variant in units.values():
		total += int(n)
	return total


func power(units: Dictionary, morale: int, night := false, slope := 0.0) -> float:
	var score := 0.0
	for id: String in units:
		var t := _armies.template(id)
		var mounted := int(t.get("division", 1)) >= 3
		var penalty := 1.0 - clampf(slope, 0.0, 0.7) * (0.7 if mounted else 0.28)
		score += int(units[id]) * pow(float(t.get("tier",1)), 2.0) * penalty
	return score * (0.45 + morale * 0.01) * (0.83 if night else 1.0)


func player_power(morale: int, departing := {}) -> float:
	var units := {}
	var roster := _armies.roster()
	for row: Dictionary in roster.units:
		units[row.id] = maxi(0,row.count - row.wounded - int(departing.get(row.id,0)))
	return 2.6 + roster.members.filter(func(person):return person.alive).size() * 4.0 + power(units, morale)


func is_active(row: Dictionary) -> bool:
	if row.country == "":
		return true
	if not _war.states.has(row.country) or _war.states[row.country].seats.is_empty():
		return false
	if row.get("post","") != "" and _war.owner(row.post) != row.local:
		return false
	return row.country == row.local if row.kind == "patrol" else _war.hostile(row.country,row.local)


func status(row: Dictionary) -> String:
	if row.country == "":
		return "敌对"
	return _war.attitude(row.country)


func allied_aid(row: Dictionary, target: Dictionary) -> bool:
	var side := _war.allegiance
	if side=="" or row.country=="" or target.country=="" or row.country==target.country:
		return false
	return _war.treaties.get(_war.pair(side,row.country),{}).get("kind","")=="ally" \
			and _war.hostile(side,target.country) and not _war.treaties.has(_war.pair(row.country,target.country))


func rivals(a: Dictionary, b: Dictionary) -> bool:
	if a.country == "" or b.country == "":
		return a.country != b.country
	return _war.hostile(a.country, b.country)


func label(row: Dictionary) -> String:
	return row.country + TYPES[row.kind][0]


func approach(row: Dictionary, morale: int, own: float, slope := 0.0) -> String:
	if row.resume > local_time(row.local):
		return "整队"
	if status(row) != "敌对":
		return "巡行"
	var hour := fmod(_clock.minute, Clock.DAY) / 60.0
	var strength := power(row.units, row.morale, hour < 5 or hour >= 20, slope)
	if row.morale < 15 or strength < own * 0.54:
		return "避战"
	if strength >= own * 0.86 or morale < 20:
		return "追击"
	return "游弋"


func _troop(kind: String, nation: String, tier: int, roll: int) -> String:
	var culture: String = kind if nation.is_empty() else Rules.CULTURES.get(nation, "levy")
	var id := "%s_t%d_01" % [culture, tier]
	if nation == "沛":
		id = ["chu_t1_04","chu_t2_04","chu_t3_06","chu_t4_06"][tier - 1]
	elif nation == "项氏":
		id = Rules.JIANGDONG[tier-1]
	elif nation == "骊山刑徒军":
		id = "qin_t%d_02" % tier
	elif not nation.is_empty() and roll > 64:
		var branch := "%s_t%d_02" % [culture,tier]
		if not _armies.template(branch).is_empty():
			id = branch
	return id if not _armies.template(id).is_empty() else ("levy_t%d_01" % tier)


## 只有本城派出的巡军属于驻军。敌国游军虽以同一城门为目标，兵力来自其本国。
func patrol_post(row: Dictionary) -> String:
	var post: String = row.get("post", "")
	return post if row.kind == "patrol" and _war.garrisons.has(post) else ""


func _available_guards(post: String) -> int:
	var g: Dictionary = _war.garrisons[post]
	var available: int = g.men
	for other: Dictionary in groups.values():
		if other.country == g.owner and patrol_post(other) == post:
			available -= count(other.units)
	return maxi(0, available)


## 战略交锋可能消耗已在城外巡行的守军。先保留实战中的队伍，其余按固定次序收拢。
## 调整编制时战略层已经减过员，不能再调用 settle 重扣。
func sync_patrols(engaged: Dictionary) -> void:
	var available := {}
	var ids := []
	for row: Dictionary in groups.values():
		if row.kind != "patrol" or row.units.is_empty():
			continue
		var post := patrol_post(row)
		if post == "" or _war.garrisons[post].owner != row.country:
			continue
		if not available.has(post):
			available[post] = int(_war.garrisons[post].men)
		if engaged.has(row.id):
			available[post] = maxi(0, available[post] - count(row.units))
		else:
			ids.append(row.id)
	ids.sort()
	for id: String in ids:
		var row: Dictionary = groups[id]
		var left: int = available[row.post]
		var size := count(row.units)
		var keep := mini(left, size)
		available[row.post] = left - keep
		if keep == size:
			continue
		row.units = _take_units(row.units, keep)
		if keep == 0:
			row.resume = local_time(row.local) + Clock.DAY
			if tracking == id:
				tracking = ""
		revision += 1


func _replace(row: Dictionary) -> void:
	var cfg: Array = TYPES[row.kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([row.id, int(row.gen), "field"])
	var n := rng.randi_range(cfg[1],cfg[2])
	if row.country != "":
		var state: Dictionary = _war.states[row.country]
		var post := patrol_post(row)
		n = mini(n, _available_guards(post) if post != "" else int(state.army))
		if state.seats.is_empty():
			n = 0
	row.units = {}
	for i in n:
		var tier := 1
		if row.kind != "outlaw":
			tier = rng.randi_range(1, 2) + (1 if i == 0 and n > 4 else 0)
		elif i > 1 and rng.randf() < 0.35:
			tier = 2
		var unit := _troop(row.kind, row.country, tier, rng.randi_range(0,99))
		row.units[unit] = int(row.units.get(unit, 0)) + 1
	row.morale = int(cfg[4])
	row.resume = 0.0 if n > 0 else local_time(row.local) + Clock.DAY
	row.dx = 0.0
	row.dz = 0.0
	revision += 1


## 已清剿的队伍保留冷却。只回收休整已结束、没有残部或从未交战的远处记录。
func _trim() -> void:
	if groups.size() < MAX_RECORDS:
		return
	var oldest := ""
	var stamp := _counter + 1
	for row: Dictionary in groups.values():
		if row.id == tracking or pinned.has(row.id) or row.stamp >= stamp or row.resume > local_time(row.local):
			continue
		if not row.units.is_empty() and row.get("hurt",false) and local_time(row.local) < row.resume + 3.0 * Clock.DAY:
			continue
		stamp = row.stamp
		oldest = row.id
	if not oldest.is_empty():
		groups.erase(oldest)


func ensure(id: String, kind: String, local: String, country: String, anchor: Vector2, post := "") -> Dictionary:
	if not TYPES.has(kind) or not Armies._id(id) or not anchor.is_finite() or absf(anchor.x)>180 or absf(anchor.y)>90 \
			or (country != "" and not _war.states.has(country)) or ((kind in ["patrol","vanguard"]) != (country != "")):
		return {}
	if not _war.states.has(local):
		local = ""
	if not groups.has(id) and country != "" and (local == "" or (post != "" and _war.owner(post) != local)):
		return {}
	if not groups.has(id):
		_trim()
		if groups.size() >= MAX_RECORDS:
			return {}
		var fresh := {"id":id, "post":post, "kind":kind, "country":country, "local":local, "lon":float(anchor.x),
				"lat":float(anchor.y), "gen":0, "stamp":0, "hurt":false}
		_replace(fresh)
		groups[id] = fresh
	var row: Dictionary = groups[id]
	if not is_active(row):
		return {}
	_counter += 1
	row.stamp = _counter
	if row.units.is_empty() and local_time(row.local) >= row.resume:
		row.gen += 1
		row.hurt = false
		_replace(row)
	return row


func settle(id: String, losses: Dictionary, routed: bool, captured_alive := 0) -> bool:
	if not groups.has(id):
		return false
	var row: Dictionary = groups[id]
	if row.units.is_empty() or not _armies._within(losses, row.units):
		return false
	var removed := count(losses)
	if captured_alive < 0 or captured_alive > count(row.units) - removed or (captured_alive > 0 and not routed):
		return false
	for unit: String in losses:
		row.units[unit] -= int(losses[unit])
		if row.units[unit] == 0:
			row.units.erase(unit)
	if routed:
		row.units.clear()
	_war.field_losses(row.country, removed + captured_alive, patrol_post(row))
	if row.units.is_empty():
		row.resume = local_time(row.local) + Clock.DAY * int(TYPES[row.kind][5])
		if tracking == id:
			tracking = ""
	else:
		row.resume = local_time(row.local) + 60.0
		row.morale = clampi(row.morale + 4 - removed * 4, 10, 95)
		row.hurt = removed > 0 or row.hurt
	revision += 1
	return true


func _take_units(stacks: Dictionary, amount: int) -> Dictionary:
	var selected := {}
	for id: String in stacks:
		if amount <= 0:
			break
		var n := mini(amount, stacks[id])
		selected[id] = n
		amount -= n
	return selected


## 无玩家介入时同一支队伍只结算一次，胜方也按实际损失减员。
func clash(a: Dictionary, b: Dictionary) -> Dictionary:
	if not is_active(a) or not is_active(b) or not rivals(a,b) or a.units.is_empty() or b.units.is_empty() \
			or a.resume > local_time(a.local) or b.resume > local_time(b.local):
		return {}
	var left := power(a.units, a.morale)
	var right := power(b.units, b.morale)
	var winner := a if left >= right else b
	var loser := b if left >= right else a
	var lost := count(loser.units)
	var cost := mini(count(winner.units) - 1, floori(count(winner.units) * minf(left,right) / maxf(left,right) * 0.56))
	var where: String = winner.country if winner.country != "" else loser.country
	settle(winner.id, _take_units(winner.units,cost), false)
	settle(loser.id, loser.units.duplicate(), true)
	var detail := "%s折损%d人，%s失去%d人。" % [label(winner), cost, label(loser), lost]
	for side: Dictionary in [winner, loser]:
		var post := patrol_post(side)
		if post != "":
			detail += "%s驻军尚余%d人。" % [_war._region.place(post).name, _war.garrisons[post].men]
	_war._news("遭遇", where, loser.country, label(winner) + "击溃" + label(loser), detail)
	return {"winner":winner.id,"loser":loser.id,"loss":cost,"fallen":lost}


func snapshot() -> Dictionary:
	# 只规整副本，消除 JSON 十进制往返的末位差。经纬度误差小于 0.06 毫米。
	var stable := groups.duplicate(true)
	for row: Dictionary in stable.values():
		for key in ["lon", "lat", "dx", "dz"]:
			row[key] = snappedf(row[key], 1e-9)
	return {"v":1, "groups":stable, "tracking":tracking, "counter":_counter}


func restore(data: Variant) -> bool:
	if data == null:
		return true
	if not data is Dictionary or data.get("v") != 1 or not data.get("groups") is Dictionary \
			or not Armies._whole(data.get("counter"),0) or not data.get("tracking") is String:
		return false
	if data.groups.size() > MAX_RECORDS:
		return false
	var checked := {}
	for id in data.groups:
		var row: Variant = data.groups[id]
		if not Armies._id(id) or not row is Dictionary or row.get("id") != id or not TYPES.has(row.get("kind")) \
				or not row.get("hurt") is bool or not Armies._whole(row.get("gen"),0) \
				or not Armies._whole(row.get("morale"),0) or row.morale > 100 or not Armies._whole(row.get("stamp"),0) \
				or row.stamp > data.counter or not War._time(row.get("resume"), INF) \
				or not _armies._valid_stacks(row.get("units"), {}) or count(row.units) > 64:
			return false
		for side in ["country","local"]:
			if row.get(side) != "" and not _war.states.has(row.get(side)):
				return false
		if not row.get("post","") is String or ((row.kind in ["patrol","vanguard"]) != (row.country != "")):
			return false
		var entry: Dictionary = row.duplicate()
		for k in ["dx","dz","lon","lat"]:
			var v: Variant = row.get(k)
			if not (v is int or v is float) or not is_finite(v) or absf(v) > 10000:
				return false
			entry[k] = float(v)
		if absf(entry.lon) > 180 or absf(entry.lat) > 90:
			return false
		for k in ["gen", "morale", "stamp"]:
			entry[k] = int(entry[k])
		entry.resume = float(entry.resume)
		entry.units = Armies._int_stacks(row.units)
		checked[id] = entry
	if data.tracking != "" and (not checked.has(data.tracking) or checked[data.tracking].units.is_empty()):
		return false
	groups = checked
	tracking = data.tracking
	_counter = int(data.counter)
	return true
