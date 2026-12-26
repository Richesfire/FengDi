extends RefCounted
## 主世界军队。普通兵按兵种编号计数，只有将领与英雄有持久身份。
## 数据层不访问界面或场景节点。玩家自身由主场景管理，不占名册。
const Clock := preload("res://scripts/world/world_time.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const Mastery := preload("res://action/scripts/weapon_mastery.gd")
const Service := preload("res://scripts/world/troop_service.gd")
const PLAYER := "player"
const FORMAT := 1
# JSON 读回为 double，数量与序号需能无损往返。
const MAX_EXACT := 9007199254740991
var revision := 0
var _clock: Clock
var _care := Service.new()
var _catalog := {}
var _same_name := {}
var _upgrades := {}  # 由兵种表的同文化上级字段构建，避免同名异国串线。
var _groups := {}
var _people := {}
var _by_army := {}  # 反向索引由个人归属重建，不进存档。
var _next_serial := 1
const DIVISIONS := ["全军","步兵","射手","骑兵","骑射手","组5","组6","组7","组8","组9"]
var _assigned := {}
var _names := {}


static func _default_group(title: String) -> int:
	# 当前导出表没有兵种类别字段，优先使用今后表内明确指定的 division。
	var mounted := "骑" in title or "战象" in title
	var ranged := "弓" in title or "弩" in title or "射" in title or "鸣镝" in title
	if mounted:
		return 4 if ranged else 3
	for hint in ["投手","投矛","猎手","猎人","散兵","发石","蹶张"]:
		if hint in title:
			return 2
	return 2 if ranged else 1


func division_name(group:int) -> String:
	return _names.get(str(group),DIVISIONS[group]) if group in range(10) else ""


func division(id:String) -> int:
	return int(_assigned.get(id,_catalog.get(id,{}).get("division",1)))


func division_counts() -> Dictionary:
	var totals := {}
	for id in _groups[PLAYER].units:
		var n := available(id)
		if n > 0:
			var group := division(id)
			totals[group] = int(totals.get(group,0))+n
	totals.sort()
	return totals


func assign_division(id:String,group:int) -> bool:
	if not _catalog.has(id) or group < 1 or group > 9 or available(id) == 0:
		return false
	if group == _catalog[id].division:
		_assigned.erase(id)
	else:
		_assigned[id] = group
	revision += 1
	return true


func rename_division(group:int, label:String) -> bool:
	label = label.strip_edges()
	if group < 1 or group > 9 or label.is_empty() or label.length() > 8 or "\n" in label:
		return false
	if label == DIVISIONS[group]:
		_names.erase(str(group))
	else:
		_names[str(group)] = label
	revision += 1
	return true


func _init(clock: Clock) -> void:
	_clock = clock
	_clock.person_changed.connect(_on_person_changed)
	_clock.advanced.connect(_recover)
	create_army(PLAYER)


func load_catalog() -> bool:
	var path := GP.d("generated/troops.json")
	if not FileAccess.file_exists(path):
		return false
	var src: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not src is Dictionary or not src.get("troops") is Array or src.troops.is_empty():
		return false
	if src.has("count") and src.count != src.troops.size():
		return false
	# 生成的正兵表保持只读，乡兵与野外兵种单列，仍统一校验编号和升级路径。
	var field: Variant = JSON.parse_string(FileAccess.get_file_as_string(GP.d("field_troops.json")))
	if not field is Dictionary or field.get("schema") != 1 or not field.get("troops") is Array:
		return false
	src.troops.append_array(field.troops)
	var table := {}
	var names := {}
	for row in src.troops:
		if not row is Dictionary or not _id(row.get("id")) or table.has(row.id):
			return false
		if not _id(row.get("name")) or not _whole(row.get("tier")) or row.tier > 6:
			return false
		var group: Variant = row.get("division",_default_group(row.name))
		if not _whole(group) or group > 4:
			return false
		table[row.id] = {"id":row.id, "division":int(group),"name": row.name, "tier": int(row.tier), "faction": str(row.get("faction", ""))}
		for key in ["weapon", "ranged", "shield"]:
			if row.has(key) and row[key] is String:
				table[row.id][key] = row[key]
		names[row.name] = int(names.get(row.name, 0)) + 1
	for group in _groups.values():
		for id in group.units:
			if not table.has(id):
				return false
	var by_name := {}
	var upgrades := {}
	for key in table:
		var row: Dictionary = table[key]
		by_name[[row.faction, row.name, row.tier]] = key
	for row in src.troops:
		var parents: Array = [row.get("up_from", "")]
		# 兵种表 01 的唯一合流项，原始 up_from 写的是“4 路汇入（见备注）”。
		if row.id == "qin_t6_01":
			parents = ["秦国陷阵校尉", "秦国甲士校尉", "秦国强弩校尉", "秦国咸阳中尉骑"]
		for parent in parents:
			if parent == "":
				continue
			var before: String = by_name.get([row.faction, parent, int(row.tier) - 1], "")
			if before == "":
				return false
			if not upgrades.has(before):
				upgrades[before] = []
			upgrades[before].append(row.id)
	_catalog = table
	_upgrades = upgrades
	_same_name = names
	return true


## 招募按同一份兵种表建立索引，外部不可修改名册的模板。
func catalog() -> Dictionary:
	return _catalog.duplicate(true)


func catalog_size() -> int:
	return _catalog.size()


static func _id(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.strip_edges() == value


static func _whole(value: Variant, minimum := 1) -> bool:
	return (value is int or value is float) and value >= minimum and value <= MAX_EXACT and float(value) == floorf(value)


static func empty_snapshot() -> Dictionary:
	return {"v": FORMAT, "groups": {PLAYER: {"country": "", "units": {}}}, "people": {}, "next_serial": 1}


func create_army(id: String, country := "") -> bool:
	if not _id(id) or _groups.has(id):
		return false
	_groups[id] = {"country": country, "units": {}}
	_by_army[id] = {}
	revision += 1
	return true


## 一支部队换到别国时，未结识人物先结清原国时间，再从目的国的当前时刻起算。
func set_country(army: String, country: String) -> bool:
	if not _groups.has(army) or _groups[army].country == country:
		return false
	for id in _by_army[army]:
		if not _clock.has_record(id):
			var p: Dictionary = _people[id]
			p.age_min = _local_age(p)
			p.since = _clock.country_minutes(country)
	_groups[army].country = country
	revision += 1
	return true


func soldier_count(army: String = PLAYER) -> int:
	if not _groups.has(army):
		return 0
	var total := 0
	for n in _groups[army].units.values():
		total += int(n)
	return total


func has_companions() -> bool:
	return not _groups[PLAYER].units.is_empty() or not _by_army[PLAYER].is_empty()


func add_troops(army: String, unit: String, count: Variant) -> bool:
	if not _groups.has(army) or not _catalog.has(unit) or not _whole(count):
		return false
	if soldier_count(army) > MAX_EXACT - int(count):
		return false
	var stacks: Dictionary = _groups[army].units
	stacks[unit] = int(stacks.get(unit, 0)) + int(count)
	revision += 1
	return true


## 一次接收多个兵种。任一兵种、数量或总数无效时不动原编制。
func add_company(army: String, additions: Dictionary) -> bool:
	if additions.is_empty() or not _groups.has(army) or _groups[army].has("battle"):
		return false
	var left := MAX_EXACT - soldier_count(army)
	for unit in additions:
		if not _catalog.has(unit) or not _whole(additions[unit]) or int(additions[unit])>left:
			return false
		left -= int(additions[unit])
	var stacks: Dictionary = _groups[army].units
	for id: String in additions:
		stacks[id] = int(stacks.get(id,0))+int(additions[id])
	revision += 1
	return true


func template(id: String) -> Dictionary:
	return _catalog.get(id, {}).duplicate()


func branches(id: String) -> Array:
	return _upgrades.get(id, []).duplicate()


func wounded(id := "") -> int:
	return _care.wounded(id)


func recovery_eta(id := "") -> int:
	return _care.eta(_clock.minute,id)


func _recover(_minutes: float, extra := 0.0) -> void:
	if _care.recover(_clock.minute,extra) > 0:
		revision += 1


func nurse(hours: int) -> void:
	if hours > 0 and not _groups[PLAYER].has("battle"):
		_recover(0.0, hours*60.0)


func experience(id: String) -> int:
	return int(_groups[PLAYER].get("training",{}).get(id,0))


func requirement(id: String) -> int:
	return Service.COST[int(_catalog[id].tier)] if _upgrades.has(id) else 0


func qualified(id: String) -> int:
	var need := requirement(id)
	return mini(available(id), experience(id) / need) if need > 0 else 0


func promotion_count() -> int:
	var n := 0
	for id: String in _groups[PLAYER].get("training",{}):
		n += qualified(id)
	return n


func train(id: String, points: int) -> int:
	var gained := Service.gain(_groups[PLAYER],id,requirement(id),points)
	if gained > 0:
		revision += 1
	return gained


func drill(hours: int, coach: int) -> void:
	if hours < 1:
		return
	for id: String in _groups[PLAYER].units:
		var count := available(id)
		if count > 0:
			var rate := mini(hours,191) * (2 + clampi(coach,0,10))
			train(id,Service.capacity(count,rate))


## 仅结算真正出过阵且仍在阵中的兵。预备队、伤兵和仍在出城的人不分本场历练。
func combat_practice(deployed: Dictionary, fallen: Dictionary, prisoner: String, strength: int, won: bool) -> int:
	var standing := {}
	var total := 0
	for id: String in deployed:
		var n := int(deployed[id])-int(fallen.get(id,0))-(1 if prisoner == id else 0)
		if n > 0:
			standing[id] = n
			total += n
	if total < 1 or strength < 1:
		return 0
	var per_head := clampi(ceili(8.0*strength/total) + (2 if won else 0),1,24)
	if not won:
		per_head = maxi(1,per_head/2)
	var earned := 0
	for id: String in standing:
		earned += train(id,standing[id]*per_head)
	return earned


## 击晕者悉数收治，普通倒地按胜负和医术分摊。先试算，只有名册结算成功才记账。
func triage(losses: Dictionary, stunned: Dictionary, won: bool, medicine: int) -> Dictionary:
	var kept := {}
	var credit := _care.carry
	var chance := mini(85, (50 if won else 25)+3*medicine)
	var ids := losses.keys()
	ids.sort()
	for id: String in ids:
		var dazed := int(stunned.get(id,0))
		credit += (int(losses[id])-dazed)*chance
		var n := dazed + credit/100
		credit %= 100
		if n > 0:
			kept[id] = n
	var hours := maxi(6,Service.RECOVERY_HOURS - medicine/2)
	return {"kept":kept, "carry":credit, "at":_clock.minute+60.0*hours}


func available(id: String, army: String = PLAYER) -> int:
	if not _groups.has(army):
		return 0
	var group: Dictionary = _groups[army]
	var ready := int(group.units.get(id, 0)) - int(group.get("battle", {}).get("units", {}).get(id, 0))
	return ready - wounded(id) if army == PLAYER else ready


## 只调换兵种，不增减总数。作战中已派出的人必须等该批结算后再升阶。
func promote(before: String, after: String, count: int) -> bool:
	if count < 1 or count > qualified(before) or after not in _upgrades.get(before, []):
		return false
	var stacks: Dictionary = _groups[PLAYER].units
	Service.spend(_groups[PLAYER],before,count*requirement(before))
	_take(stacks, before, count)
	stacks[after] = int(stacks.get(after, 0)) + count
	revision += 1
	return true


func _take(stacks: Dictionary, unit: String, count: int) -> void:
	if int(stacks[unit]) == count:
		stacks.erase(unit)
	else:
		stacks[unit] = int(stacks[unit]) - count


func transfer(from: String, to: String, unit: String, count: Variant) -> bool:
	if from == to or not _groups.has(from) or not _whole(count):
		return false
	var stacks: Dictionary = _groups[from].units
	if available(unit,from) < int(count) or not add_troops(to, unit, count):
		return false
	var points := Service.split(_groups[from],unit,int(count),requirement(unit))
	Service.gain(_groups[to],unit,requirement(unit),points)
	_take(stacks, unit, int(count))
	return true


## 未相识的将领只经历所属区域实际经过的时间。相识后生命记录由世界时钟独占。
func _local_age(p: Dictionary) -> float:
	var age := float(p.age_min)
	if p.army != "":
		age += maxf(0.0, _clock.country_minutes(_groups[p.army].country) - float(p.since))
	return age


func register(id: String, title: String, role: String, age_years: float, army: String) -> bool:
	if not _id(id) or id == PLAYER or _people.has(id) or not _id(title) or not _groups.has(army):
		return false
	if role not in ["general", "hero"] or not is_finite(age_years * Clock.YEAR) or age_years < 0:
		return false
	if _clock.has_record(id) and not _clock.living(id):
		return false
	var p := {"name": title, "role": role, "army": army}
	if not _clock.has_record(id):
		p["age_min"] = age_years * Clock.YEAR
		p["since"] = _clock.country_minutes(_groups[army].country)
	_people[id] = p
	_by_army[army][id] = true
	if army == PLAYER:
		introduce(id)
	revision += 1
	return true


func introduce(id: String) -> bool:
	if not _people.has(id) or _clock.has_record(id):
		return false
	return _clock.meet(id, _local_age(_people[id]) / Clock.YEAR)


func _on_person_changed(id: String) -> void:
	if not _people.has(id):
		return
	var p: Dictionary = _people[id]
	p.erase("age_min")
	p.erase("since")
	if not _clock.living(id):
		_detach(id)
	revision += 1


func _detach(id: String) -> void:
	var p: Dictionary = _people[id]
	if p.army != "":
		_by_army[p.army].erase(id)
		p.army = ""


func assign(id: String, to: String) -> bool:
	if not _people.has(id) or (to != "" and not _groups.has(to)):
		return false
	var p: Dictionary = _people[id]
	if p.army == to or (_clock.has_record(id) and not _clock.living(id)):
		return false
	if p.army != "" and id in _groups[p.army].get("battle", {}).get("members", []):
		return false
	if to == PLAYER:
		introduce(id)
	elif not _clock.has_record(id):
		p.age_min = _local_age(p)
		p.since = _clock.country_minutes(_groups[to].country) if to != "" else 0.0
	_detach(id)
	p.army = to
	if to != "":
		_by_army[to][id] = true
	revision += 1
	return true


## 只给有名字的出战者保存独立的累积历练。普通兵从兵种模板获得熟练度。
func fighter_spec(id: String) -> Dictionary:
	if not _people.has(id):
		return {}
	var p: Dictionary = _people[id]
	if not p.has("mastery"):
		p.mastery = {}
	return {"name":p.name, "tier":3, "division":1, "mastery":p.mastery}


func training(id: String) -> Dictionary:
	return _people.get(id,{}).get("mastery",{}).duplicate()


func profile(id: String) -> Dictionary:
	if not _people.has(id):
		return {}
	var p: Dictionary = _people[id]
	var life := _clock.person(id)
	var recorded := not life.is_empty()
	return {"id": id, "name": p.name, "role": p.role, "army": p.army, "known": _clock.knows(id),
			"alive": not recorded or life.alive,
			"age": life.age if recorded else floori(_local_age(p) / Clock.YEAR),
			"ill": recorded and life.ill}


## 故交按结识顺序显示。包括离队及故去的熟人，不泄露尚未认识的人。
func acquaintances() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: String in _people:
		if not _clock.knows(id):
			continue
		var row := profile(id)
		var life := _clock.person(id)
		row["met"] = life.met
		row["last"] = life.history.back().duplicate(true) if not life.history.is_empty() else {}
		rows.append(row)
	rows.sort_custom(func(a, b): return a.met > b.met if a.met != b.met else a.id < b.id)
	return rows


func roster(army: String = PLAYER) -> Dictionary:
	if not _groups.has(army):
		return {}
	var units := []
	var members := []
	var stacks: Dictionary = _groups[army].units
	var ids: Array = stacks.keys()
	ids.sort()
	for id in ids:
		var spec: Dictionary = _catalog[id]
		var label: String = spec.name
		if _same_name[label] > 1:
			label = "%s · %s" % [label, spec.faction]
		var row := {"id": id, "name": spec.name, "label": label, "count": stacks[id], "tier": spec.tier}
		if army == PLAYER:
			row.merge({"wounded":wounded(id), "eta":recovery_eta(id), "ready":qualified(id),
					"xp":experience(id), "need":requirement(id)})
		units.append(row)
	var persons: Array = _by_army[army].keys()
	persons.sort()
	for id in persons:
		members.append(profile(id))
	return {"soldiers": soldier_count(army), "units": units, "members": members}


## 锁住出场数量与独立人物。临时场景得到副本，不能反向改写名册。
func _valid_stacks(stacks: Variant, limits: Dictionary) -> bool:
	if not stacks is Dictionary:
		return false
	var total := 0
	for id in stacks:
		if not _catalog.has(id) or not _whole(stacks[id]):
			return false
		if not limits.is_empty() and int(stacks[id]) > int(limits.get(id, 0)):
			return false
		total += int(stacks[id])
		if total > MAX_EXACT:
			return false
	return true


func _within(items: Variant, limits: Dictionary) -> bool:
	return items is Dictionary and (items.is_empty() or (not limits.is_empty() and _valid_stacks(items, limits)))


func begin_battle(army: String, units: Dictionary, members: Array = []) -> Dictionary:
	if not _groups.has(army) or _groups[army].has("battle") or _next_serial >= MAX_EXACT:
		return {}
	if (units.is_empty() and members.is_empty()) or not _within(units, _groups[army].units):
		return {}
	for unit: String in units:
		if int(units[unit]) > available(unit,army):
			return {}
	var seen := {}
	for id in members:
		if not _id(id) or seen.has(id) or not _by_army[army].has(id):
			return {}
		seen[id] = true
	var ticket := {"serial": _next_serial, "units": _int_stacks(units), "members": members.duplicate()}
	_groups[army]["battle"] = ticket
	_next_serial += 1
	revision += 1
	return ticket.duplicate(true)


## 已经跑到城外的新兵加入当前批次，原有出场序号和独立人物保持不变。
func join_battle(serial: int, arriving: Dictionary) -> int:
	if arriving.is_empty() or not _valid_stacks(arriving,{}):
		return 0
	if serial == 0:
		return int(begin_battle(PLAYER,arriving).get("serial",0))
	var ticket: Dictionary = _groups[PLAYER].get("battle",{})
	if ticket.get("serial") != serial:
		return 0
	for id: String in arriving:
		if arriving[id] > available(id):
			return 0
	for id: String in arriving:
		ticket.units[id] = int(ticket.units.get(id,0))+int(arriving[id])
	revision += 1
	return serial


func pending_battle(army: String) -> Dictionary:
	return _groups.get(army, {}).get("battle", {}).duplicate(true)


## 每支部队同时只有一批在场。先检查整份结果，再一次性扣除，重发旧序号不会再次扣人。
func settle(army: String, serial: Variant, losses: Dictionary, fallen: Array = [], aid := {}) -> bool:
	if not _groups.has(army) or not _groups[army].has("battle") or not _whole(serial):
		return false
	var group: Dictionary = _groups[army]
	var ticket: Dictionary = group.battle
	if ticket.serial != serial or not _within(losses, ticket.units):
		return false
	var seen := {}
	for id in fallen:
		if not _id(id) or id not in ticket.members or seen.has(id):
			return false
		seen[id] = true
	if not aid.is_empty():
		if army != PLAYER or not _within(aid.get("kept"),losses) or not _whole(aid.get("carry"),0) or aid.carry > 99 \
				or not _duration(aid.get("at")) or aid.at <= _clock.minute or aid.at > _clock.minute + Service.RECOVERY_HOURS*60.0 + 1.0:
			return false
		_care.carry = int(aid.carry)
	group.erase("battle")
	for unit: String in losses:
		var kept := int(aid.get("kept",{}).get(unit,0))
		var removed := int(losses[unit])-kept
		if removed > 0:
			Service.split(group,unit,removed,requirement(unit))
			_take(group.units,unit,removed)
		if kept > 0:
			_care.admit(unit,kept,aid.at)
	for id in fallen:
		if _clock.has_record(id):
			if _clock.living(id):
				_clock.schedule(id, _clock.minute, "death", "战亡")
		else:
			_clock.record_unmet_death(id, _local_age(_people[id]))
	revision += 1
	return true


static func _int_stacks(source: Dictionary) -> Dictionary:
	var out := {}
	for id in source:
		out[id] = int(source[id])
	return out


func snapshot() -> Dictionary:
	var saved := {"v": FORMAT, "groups": _groups.duplicate(true), "people": _people.duplicate(true),
			"next_serial": _next_serial}
	if not _care.wards.is_empty() or _care.carry > 0:
		saved["care"] = {"wards":_care.wards.duplicate(true),"carry":_care.carry}
	if not _names.is_empty() or not _assigned.is_empty():
		saved["divisions"] = {"names":_names.duplicate(), "units":_assigned.duplicate()}
	return saved


## 时钟先恢复。组装并校验完整的临时数据后再替换，坏档不截断数量或生成替补人物。
func restore(data: Variant) -> bool:
	if not data is Dictionary or not _whole(data.get("v")) or data.v != FORMAT or not _whole(data.get("next_serial")):
		return false
	if not data.get("groups") is Dictionary or not data.groups.has(PLAYER) or not data.get("people") is Dictionary:
		return false
	var groups := {}
	var index := {}
	var people := {}
	for key in data.groups:
		var g: Variant = data.groups[key]
		if not _id(key) or not g is Dictionary or not g.get("country") is String or not _valid_stacks(g.get("units"), {}):
			return false
		groups[key] = {"country": g.country, "units": _int_stacks(g.units)}
		var points: Variant = g.get("training",{})
		if not points is Dictionary:
			return false
		for id in points:
			if not g.units.has(id) or not _whole(points[id]) or points[id] > Service.capacity(int(g.units[id]),requirement(id)):
				return false
		if not points.is_empty():
			groups[key]["training"] = _int_stacks(points)
		index[key] = {}
	for id in data.people:
		var p: Variant = data.people[id]
		if not _id(id) or id == PLAYER or not p is Dictionary or not _id(p.get("name")):
			return false
		if p.get("role") not in ["general", "hero"] or not p.get("army") is String:
			return false
		if p.has("died") or (p.army != "" and not groups.has(p.army)):
			return false
		var person := {"army": p.army, "name": p.name, "role": p.role}
		if p.has("mastery"):
			if not Mastery.valid(p.mastery):
				return false
			person.mastery = p.mastery.duplicate()
		if _clock.has_record(id):
			if p.has("since") or p.has("age_min") or (p.army != "" and not _clock.living(id)):
				return false
		else:
			if p.army == PLAYER or not _duration(p.get("age_min")) or not _duration(p.get("since")):
				return false
			if p.army != "" and p.since > _clock.country_minutes(groups[p.army].country):
				return false
			person["age_min"] = float(p.age_min)
			person["since"] = float(p.since)

		people[id] = person
		if p.army != "":
			index[p.army][id] = true
	var serials := {}
	var deployed := {}
	for key in groups:
		if not data.groups[key].has("battle"):
			continue
		var t: Variant = data.groups[key].battle
		if not t is Dictionary or not _whole(t.get("serial")) or t.serial >= data.next_serial or serials.has(int(t.serial)):
			return false
		if not _within(t.get("units"), groups[key].units) or not t.get("members") is Array:
			return false
		if t.units.is_empty() and t.members.is_empty():
			return false
		for id in t.members:
			if not _id(id) or not people.has(id) or deployed.has(id):
				return false
			# 出场期间可能已因世界事件去世，无须再扣一次。
			if not index[key].has(id) and not (_clock.has_record(id) and not _clock.living(id)):
				return false
			deployed[id] = true
		serials[int(t.serial)] = true
		groups[key]["battle"] = {"serial": int(t.serial), "units": _int_stacks(t.units), "members": t.members.duplicate()}
	var layout: Variant = data.get("divisions",{"names":{}, "units":{}})
	if not layout is Dictionary or not layout.get("names") is Dictionary or not layout.get("units") is Dictionary:
		return false
	var checked := {}
	for id in layout.units:
		var n: Variant = layout.units[id]
		if not _catalog.has(id) or not _whole(n) or n > 9:
			return false
		checked[id] = int(n)
	for code in layout.names:
		var title: Variant = layout.names[code]
		if not code is String or code.length()!=1 or code not in "123456789" or not _id(title) or title.length()>8 or "\n" in title:
			return false
	var care := Service.new()
	if data.has("care") and not care.restore(data.care,groups[PLAYER],_clock.minute):
		return false
	_care = care
	_names = layout.names.duplicate()
	_assigned = checked
	_groups = groups
	_people = people
	_by_army = index
	_next_serial = int(data.next_serial)
	revision += 1
	return true


static func _duration(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= 0
