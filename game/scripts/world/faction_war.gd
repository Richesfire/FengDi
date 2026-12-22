extends RefCounted
## 战线只随交战双方共同活跃的时间前进。普通县用于民生，军镇、都城及只有县的势力起家地参与攻守。
const Clock := preload("res://scripts/world/world_time.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const TURN := Clock.DAY * 2.0
const MAX_NEWS := 96
const WARRING := ["赵", "燕", "魏", "韩", "齐", "楚", "项氏", "沛"]
var states := {}
var garrisons := {}
var fronts := {}
## 仅记录实际发生的外交事件。旧档没有分国伤亡，不把历史总数均摊。
var history := {}
var treaties := {}
var fiefs := []
var council := preload("res://scripts/world/war_council.gd").new()
var reports: Array = []
var allegiance := ""
var renown := 0
var relation := {}
var revision := 0
var ownership_revision := 0
var _clock: Clock
var _region: Regions
var _rules: Rules
var _order := 0
var _event_minute := -1.0
var _active: Array = []
var _active_country := "#"
var _active_edges := -1
var _links := {}
var _distance := {}


func _init(clock: Clock, region: Regions, rules: Rules) -> void:
	_clock = clock
	_region = region
	_rules = rules


static func pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func initialize() -> void:
	states.clear()
	garrisons.clear()
	fronts.clear()
	history.clear()
	treaties.clear()
	fiefs.clear()
	council.camps.clear()
	council.pending.clear()
	_links.clear()
	_active_country = "#"
	var index := _region.seats()
	for nation: String in index:
		var row: Dictionary = index[nation]
		var ranks: Array = row.seats
		var pool := 36 + mini(100, ranks.size() * 9)
		var capital: String = ranks[0]
		for id: String in ranks:
			var town := _region.place(id)
			if town.kind == "都":
				capital = id
			var capacity := 72 if town.kind == "都" else (34 if town.kind == "城" else 22)
			garrisons[id] = {"owner":nation, "home":nation, "cap":capacity, "men":capacity}
		states[nation] = {"home": capital, "towns": row.towns, "seats": ranks.duplicate(),
				"army": pool, "cap": pool, "morale": 60, "local": 0.0, "turn":0}
		_links[nation] = []
	var start := {}
	for edge: Array in _region.starting_wars:
		start[pair(edge[0], edge[1])] = true
	for a: String in states:
		for b: String in _clock.neighbors(a):
			if not states.has(b) or a >= b:
				continue
			var id := pair(a, b)
			fronts[id] = {"a": a, "b": b, "war": start.has(id), "round": 0, "phase": 0.0,
					"engaged":0, "truce":0, "last":"", "casualties":0}
			_links[a].append(id)
			_links[b].append(id)
	for kind: String in _region.starting_treaties:
		var rows: Variant = _region.starting_treaties[kind]
		if rows is Array:
			for row in rows:
				if row is Array and row.size()==2 and row[0] is String and row[1] is String:
					treaty(row[0],row[1],kind)
	revision += 1


## 只有明确受封的据点才写入个人名下。效力一国不会自动获得该国城邑。
func grant_fief(seat: String) -> bool:
	if allegiance.is_empty() or seat in fiefs or not garrisons.has(seat) or owner(seat)!=allegiance:
		return false
	fiefs.append(seat)
	revision += 1
	return true


func _record(a: String, b: String) -> Dictionary:
	var key := pair(a,b)
	if not history.has(key):
		history[key] = {"wins":[0,0], "losses":[0,0], "exports":[0,0], "sales":[0,0]}
	return history[key]


func treaty(a: String, b: String, kind: String) -> bool:
	if a == b or not states.has(a) or not states.has(b) or hostile(a,b) or kind not in ["ally","pact",""]:
		return false
	var key := pair(a,b)
	if kind == "":
		treaties.erase(key)
	else:
		treaties[key] = {"a":a if a < b else b, "b":b if a < b else a, "kind":kind, "since":_clock.minute}
	revision += 1
	return true


func commerce(nation: String, purchases: int, sales: int) -> void:
	if allegiance == "" or nation == allegiance or not states.has(nation) or purchases < 0 or sales < 0:
		return
	if purchases == 0 and sales == 0:
		return
	var ledger := _record(nation, allegiance)
	var i := 0 if nation < allegiance else 1
	ledger.exports[i] += purchases
	ledger.exports[1-i] += sales
	ledger.sales[i] += int(purchases > 0)
	ledger.sales[1-i] += int(sales > 0)
	revision += 1


func _read_history(data: Dictionary) -> bool:
	for key in ["history","treaties"]:
		if not data.get(key,{}) is Dictionary:
			return false
		for link in data.get(key,{}):
			if not link is String:
				return false
			var parts: PackedStringArray = link.split("|")
			if parts.size()!=2 or parts[0]>=parts[1] or not states.has(parts[0]) or not states.has(parts[1]):
				return false
			var row: Variant = data[key][link]
			if not row is Dictionary:
				return false
			if key == "history":
				var record := _record(parts[0],parts[1])
				for field in record:
					if not row.get(field) is Array or row[field].size()!=2:
						return false
					for i in 2:
						if not Armies._whole(row[field][i],0):
							return false
						record[field][i] = int(row[field][i])
			else:
				if row.get("a")!=parts[0] or row.get("b")!=parts[1] or row.get("kind") not in ["ally","pact"] \
						or hostile(parts[0],parts[1]) or not _time(row.get("since"),INF):
					return false
				treaties[link] = row.duplicate()
	return true


func owner(seat: String) -> String:
	if garrisons.has(seat):
		return garrisons[seat].owner
	return _region.place(seat).get("country","")


func enemies(nation: String) -> Array:
	var result := []
	for id: String in _links.get(nation, []):
		var front: Dictionary = fronts[id]
		if front.war:
			result.append(front.b if front.a == nation else front.a)
	return result


func hostile(a: String, b: String) -> bool:
	return a != "" and b != "" and a != b and fronts.get(pair(a,b), {}).get("war",false)


func attitude(nation: String) -> String:
	if nation == "":
		return "无主"
	if nation == allegiance or treaties.get(pair(allegiance,nation),{}).get("kind","")=="ally":
		return "友军"
	if hostile(allegiance, nation) or relation.get(nation, 0) <= -30:
		return "敌对"
	return "中立"


func serve(nation: String) -> bool:
	if nation == allegiance or (nation != "" and (not states.has(nation) or allegiance != "" or attitude(nation) == "敌对")):
		return false
	var previous := allegiance
	allegiance = nation
	if nation == "":
		fiefs.clear()
		council.pending.clear()
		for camp: Dictionary in council.camps.values(): camp.joined = false
	_news("军籍", nation if nation != "" else previous, "", "投效" + nation if nation != "" else "离开" + previous,
			"此后与所效力势力的敌军交战。" if nation != "" else "已解下军籍，恢复自由身份。", true)
	return true


func _news(tag: String, a: String, b: String, title: String, body: String, personal := false) -> void:
	_order += 1
	reports.push_front({"id":_order, "at":_event_minute if _event_minute >= 0 else _clock.minute, "tag":tag, "a":a, "b":b, "title":title,
			"body":body, "personal":personal, "read":false})
	if reports.size() > MAX_NEWS:
		reports.pop_back()
	revision += 1


func dispatches() -> Array:
	# 停战不会令刚送达的邻国军报消失。远方只有军籍相关和亲历事件可见。
	var local := _clock.active_countries()
	if allegiance != "":
		local.append(allegiance)
	var result := []
	for event: Dictionary in reports:
		if event.personal or (event.a != "" and event.a in local) or (event.b != "" and event.b in local):
			result.append(event)
	return result


func player_result(country: String, enemy: String, won: bool, detail: String, renown_gain: int, tag := "野战") -> void:
	renown = maxi(0, renown + (renown_gain if won else -1))
	if country != "" and states.has(country):
		relation[country] = clampi(relation.get(country, 0) + (3 if won else -1), -100, 100)
	if enemy != "" and states.has(enemy) and won:
		relation[enemy] = maxi(-100, relation.get(enemy, 0) - 6)
	_news(tag, country, enemy, ("得胜" if won else "失利") + " · " + tag, detail, true)


func _update_active() -> void:
	if _active_country == _clock.country and _active_edges == _clock.border_revision:
		return
	_active_edges = _clock.border_revision
	_active_country = _clock.country
	_active.clear()
	var countries := _clock.active_countries()
	for a: String in countries:
		for link: String in _links.get(a, []):
			var f: Dictionary = fronts[link]
			if f.a == a and f.b in countries:
				_active.append(link)


func advance(minutes: float) -> void:
	if _clock.country.is_empty() or states.is_empty() or minutes <= 0:
		return
	_update_active()
	var active := _clock.active_countries()
	# 推进至下一个地方日或交战日。批量等待与正常行军遵循同一顺序。
	var remaining := minutes
	while remaining > 0.00000001:
		var step := remaining
		for id: String in active:
			if states.has(id):
				step = minf(step, Clock.DAY - states[id].local)
		for link: String in _active:
			step = minf(step, TURN - fronts[link].phase)
		_event_minute = _clock.minute - remaining + step
		for id: String in active:
			if not states.has(id):
				continue
			var state: Dictionary = states[id]
			state.local += step
			if state.local >= Clock.DAY - 0.00000001:
				state.local = 0.0
				_muster(state)
		# 同一时刻多条战线按顺序结算，刚刚易主的城不能被下一条战线立刻再打一遍。
		var resolved := {}
		for link: String in _active:
			var front: Dictionary = fronts[link]
			front.phase += step
			if front.phase >= TURN - 0.00000001:
				front.phase = 0.0
				_turn(front,resolved)
		remaining -= step
	_event_minute = -1.0


func _muster(state: Dictionary) -> void:
	state.turn += 1
	if state.seats.is_empty():
		return
	var deployed := 0
	for s: Dictionary in council.camps.values():
		if s.a==owner(state.seats[0]): deployed += s.men
	state.army = mini(state.cap-deployed, state.army + 2 + mini(4, state.seats.size()))
	state.morale = mini(75, state.morale + 1)
	for id: String in state.seats:
		var g: Dictionary = garrisons[id]
		if not council.camps.has(id):
			g.men = mini(g.cap, g.men + 1)
	revision += 1


func _km(a: String, b: String) -> float:
	var key := pair(a, b)
	if not _distance.has(key):
		var p := _region.place(a)
		var q := _region.place(b)
		_distance[key] = TG.distance_m(p.lon, p.lat, q.lon, q.lat) * 0.001
	return _distance[key]


func _nearest_seat(state: Dictionary, from: String) -> String:
	var closest := INF
	var target := ""
	for id: String in state.seats:
		var km := _km(id, from)
		if km < closest:
			target = id
			closest = km
	return target


func _turn(f: Dictionary, resolved := {}) -> void:
	f.round += 1
	var a: Dictionary = states[f.a]
	var b: Dictionary = states[f.b]
	if a.seats.is_empty() or b.seats.is_empty():
		if f.war: _peace(f)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([f.a, f.b, int(f.round), 209])
	if not f.war:
		if f.truce > 0:
			f.truce -= 1
			return
		if treaties.has(pair(f.a,f.b)) or int(f.round) % 15 != 0:
			return
		var other: String = f.b if f.a == "秦" else f.a
		var weight := 0.44
		if "秦" in [f.a, f.b]:
			weight = 1.0 if other in WARRING else 0.60
		elif f.a in WARRING and f.b in WARRING:
			weight = 0.30
		var target := _nearest_seat(b, a.home)
		var distance := _km(a.home, target)
		var gap := 1.0 + absf(a.army - b.army) / maxf(1.0, a.army + b.army)
		if weight * pow(0.7, distance / 500.0) * gap * rng.randf_range(0.5, 1.65) < 0.6:
			return
		treaties.erase(pair(f.a,f.b))
		f.war = true
		f.engaged = 0
		_news("宣战", f.a, f.b, "%s与%s开战" % [f.a, f.b], "两国前线动员，边境巡军转为敌对。")
		return
	f.engaged += 1
	if f.engaged >= 15 or (f.engaged > 3 and mini(a.morale, b.morale) < 20):
		_peace(f)
		return
	var invested := council.at_front(self,f)
	if invested != "":
		resolved[invested] = true
		council.turn(self,invested)
		return
	var bias := float(a.army) / maxf(1.0, float(a.army + b.army))
	var attack: String = f.a if rng.randf() < clampf(bias, 0.22, 0.78) else f.b
	var defend: String = f.b if attack == f.a else f.a
	var source: Dictionary = states[attack]
	var dest: Dictionary = states[defend]
	if source.army < 8:
		return
	var id := _nearest_seat(dest, source.home)
	if council.camps.has(id) or resolved.has(id): return
	resolved[id] = true
	var g: Dictionary = garrisons[id]
	var town := _region.place(id)
	var send := mini(source.army, rng.randi_range(18, 36))
	var relief := mini(dest.army, rng.randi_range(4, 14))
	var power: float = float(send) * (0.55 + source.morale / 100.0) * rng.randf_range(0.8, 1.3)
	var defense: float = (float(relief) + g.men * 0.46) * (0.55 + dest.morale / 100.0)
	var win := power > defense
	var lost := mini(send, rng.randi_range(2, 5) if win else rng.randi_range(5, 10))
	var field_loss := mini(relief, rng.randi_range(3, 7) if win else rng.randi_range(1, 4))
	var wall_loss := mini(g.men, rng.randi_range(8, 15) if win else rng.randi_range(1, 4))
	source.army -= lost
	dest.army -= field_loss
	g.men -= wall_loss
	source.morale = clampi(source.morale + (3 if win else -5), 0, 100)
	dest.morale = clampi(dest.morale + (-5 if win else 3), 0, 100)
	f.casualties += lost + field_loss + wall_loss
	var logbook := _record(attack,defend)
	var side := 0 if attack < defend else 1
	logbook.wins[side if win else 1-side] += 1
	logbook.losses[side] += lost
	logbook.losses[1-side] += field_loss + wall_loss
	f.last = id
	var body := "%s出兵%d，折损%d。%s援军折损%d，守军折损%d。" % [attack, send, lost, defend, field_loss, wall_loss]
	var title := "%s击退%s" % [defend, attack] if not win else "%s攻至%s" % [attack, town.name]
	var tag := "交锋"
	if g.men <= 0 and win:
		if attack == "匈奴":
			g.men = 4
			title = "匈奴劫掠" + town.name
			tag = "劫掠"
		elif capture(id, attack):
			title = "%s攻下%s" % [attack, town.name]
			tag = "易主"
			body += "当地募兵沿用原乡兵种。"
	_news(tag, attack, defend, title, town.name + " · " + body)
	if win and g.owner == defend and g.men > 0 and source.army>=24 and attack!="匈奴":
		council.start(self,id,attack,false)
	if dest.seats.is_empty():
		_peace(f)


func _peace(f: Dictionary) -> void:
	council.lift(self,council.at_front(self,f))
	f.war = false
	f.truce = 8
	_news("停战", f.a, f.b, "%s与%s停战" % [f.a, f.b], "两军收兵，巡队不再因这场战争主动交战。")


func capture(id: String, by: String) -> bool:
	if not garrisons.has(id) or not states.has(by) or garrisons[id].owner == by or by == "匈奴":
		return false
	var g: Dictionary = garrisons[id]
	var old: Dictionary = states[g.owner]
	var next: Dictionary = states[by]
	council.lift(self,id)
	council.pending.erase(id)
	old.seats.erase(id)
	old.towns -= 1
	if old.seats.is_empty():
		for post: String in council.camps.keys():
			if council.camps[post].a==g.owner: council.lift(self,post)
	if old.home == id and not old.seats.is_empty():
		old.home = old.seats[0]
	next.seats.append(id)
	next.towns += 1
	fiefs.erase(id)
	g.owner = by
	g.men = mini(12, next.army)
	next.army -= g.men
	ownership_revision += 1
	_region.change_owner(id, by)
	_rules.transfer_clock(id, by)
	revision += 1
	return true


## 城防巡军已计入驻军。易主前出发的旧部不能扣到新守军名下。
func field_losses(nation: String, count: int, post := "") -> void:
	if not states.has(nation) or count <= 0:
		return
	var state: Dictionary = states[nation]
	if garrisons.has(post):
		var guard: Dictionary = garrisons[post]
		if guard.owner == nation:
			guard.men = maxi(0, guard.men - count)
	else:
		state.army = maxi(0, state.army - count)
	state.morale = maxi(0, state.morale - mini(6, count))
	revision += 1


func snapshot() -> Dictionary:
	var stored := {"v":1, "allegiance":allegiance, "renown":renown, "relation":relation.duplicate(),
			"states":{}, "posts":{}, "fronts":{}, "reports":reports.duplicate(true), "order":_order,
			"history":history.duplicate(true), "treaties":treaties.duplicate(true), "fiefs":fiefs.duplicate()}
	for nation: String in states:
		var st: Dictionary = states[nation]
		stored.states[nation] = [st.army, st.morale, st.local, st.turn, st.home, st.seats.duplicate()]
	for id: String in garrisons:
		var g: Dictionary = garrisons[id]
		if g.men != g.cap or g.owner != g.home:
			stored.posts[id] = [g.owner, g.men]
	for link: String in fronts:
		var f: Dictionary = fronts[link]
		stored.fronts[link] = [f.war, f.round, f.phase, f.engaged, f.truce, f.last, f.casualties]
	if not council.camps.is_empty(): stored["camps"] = council.camps.duplicate(true)
	if not council.pending.is_empty(): stored["pending"] = council.pending.duplicate()
	return stored


static func _time(t: Variant, max_value: float) -> bool:
	return (t is float or t is int) and is_finite(t) and t >= 0.0 and t < max_value


## 在独立对象中先验证全部城权、驻军和战线，最后统一切换地图索引。
func restore(data: Variant) -> bool:
	initialize()
	if data == null:
		return true
	if not data is Dictionary or data.get("v") != 1 or not data.get("allegiance") is String \
			or (data.allegiance != "" and not states.has(data.allegiance)) \
			or not Armies._whole(data.get("renown"), 0) or not Armies._whole(data.get("order"), 0):
		return false
	for key in ["states", "posts", "fronts", "relation"]:
		if not data.get(key) is Dictionary:
			return false
	if data.states.size() != states.size() or data.fronts.size() != fronts.size():
		return false
	for id in data.posts:
		var row: Variant = data.posts[id]
		if not garrisons.has(id) or not row is Array or row.size() != 2 or not states.has(row[0]) \
				or not Armies._whole(row[1], 0) or row[1] > garrisons[id].cap:
			return false
		var g: Dictionary = garrisons[id]
		states[g.home].towns -= 1
		states[row[0]].towns += 1
		g.owner = row[0]
		g.men = int(row[1])
	var seen := {}
	for nation in data.states:
		var values: Variant = data.states[nation]
		if not states.has(nation) or not values is Array or values.size() != 6 \
				or not Armies._whole(values[0], 0) or values[0] > states[nation].cap \
				or not Armies._whole(values[1], 0) or values[1] > 100 or not _time(values[2], Clock.DAY) \
				or not Armies._whole(values[3], 0) or not garrisons.has(values[4]) or not values[5] is Array:
			return false
		for seat in values[5]:
			if seen.has(seat) or not garrisons.has(seat) or garrisons[seat].owner != nation:
				return false
			seen[seat] = true
		if not values[5].is_empty() and values[4] not in values[5]:
			return false
		var st: Dictionary = states[nation]
		st.army = int(values[0])
		st.morale = int(values[1])
		st.local = float(values[2])
		st.turn = int(values[3])
		st.home = values[4]
		st.seats = values[5].duplicate()
	if seen.size() != garrisons.size():
		return false
	for link in data.fronts:
		var values: Variant = data.fronts[link]
		if not fronts.has(link) or not values is Array or values.size() != 7 or not values[0] is bool \
				or not _time(values[2], TURN) or (values[5] != "" and not garrisons.has(values[5])):
			return false
		for i in [1,3,4,6]:
			if not Armies._whole(values[i],0):
				return false
		var f: Dictionary = fronts[link]
		f.war = values[0]
		f.round = int(values[1])
		f.phase = float(values[2])
		f.engaged = int(values[3])
		f.truce = int(values[4])
		f.last = values[5]
		f.casualties = int(values[6])
	# 旧档没有条约字段时维持旧局关系，不套用新局外交配置。
	treaties.clear()
	if not data.get("fiefs",[]) is Array:
		return false
	for seat in data.get("fiefs",[]):
		if not seat is String or seat in fiefs or not garrisons.has(seat) or garrisons[seat].owner != data.allegiance:
			return false
		fiefs.append(seat)
	if not _read_history(data):
		return false
	if not data.get("reports") is Array or data.reports.size() > MAX_NEWS:
		return false
	var last := int(data.order) + 1
	for event in data.reports:
		if not event is Dictionary or not Armies._whole(event.get("id")) or event.id >= last \
				or not _time(event.get("at"), INF) or not event.get("personal") is bool or not event.get("read") is bool:
			return false
		for k in ["tag", "title", "body", "a", "b"]:
			if not event.get(k) is String:
				return false
		last = int(event.id)
	for nation in data.relation:
		var value: Variant = data.relation[nation]
		if not states.has(nation) or not Armies._whole(value, -100) or value > 100:
			return false
		relation[nation] = int(value)
	reports = data.reports.duplicate(true)
	for event: Dictionary in reports:
		event.id = int(event.id)
		event.at = float(event.at)
	_order = int(data.order)
	renown = int(data.renown)
	allegiance = data.allegiance
	return council.read(self,data)


func apply_ownership() -> void:
	for id: String in garrisons:
		var owner: String = garrisons[id].owner
		if _region.place(id).country != owner:
			_region.change_owner(id, owner)
			_rules.transfer_clock(id, owner)
