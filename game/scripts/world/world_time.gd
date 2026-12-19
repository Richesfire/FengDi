extends RefCounted
## 所有游戏时长都用分钟。地块的加载、卸载和渲染不会改变时钟。
## 政权时钟只在切换范围时结账。熟人从相识时刻起按全局时间计算，
## 不再叠加当地的时长，未到期的人生事件也不需要逐帧扫描。
signal person_changed(id: String)
signal advanced(minutes: float)

const DAY := 1440.0
const YEAR := 360.0 * DAY
const RATE := 20.0 / 60.0
const START := 480.0
var minute := START
var country := ""
var _active_since := START
var _active := {}
var _elapsed := {}
var _borders := {}
var border_revision := 0
var _people := {}
var _pending: Array = []


static func year_text(at_minute: float) -> String:
	var years := floori(maxf(at_minute, 0.0) / YEAR)
	return "公元前 %d 年" % (209 - years) if years < 209 else "公元 %d 年" % (years - 208)


func active_countries() -> Array:
	return _active.keys()


func neighbors(id: String) -> Array:
	return _borders.get(id, {}).keys()


func country_minutes(id: String) -> float:
	var value := float(_elapsed.get(id, 0.0))
	return value + (minute - _active_since if _active.has(id) else 0.0)


func _settle() -> void:
	for id: String in _active:
		_elapsed[id] = country_minutes(id)
	_active_since = minute
	_active.clear()


func _activate() -> void:
	if country.is_empty():
		return
	_active[country] = true
	for neighbor in _borders.get(country, {}):
		_active[neighbor] = true


func set_country(id: String) -> void:
	if country == id:
		return
	_settle()
	country = id
	_activate()


## 只使用明确的接壤关系。边界对称，不沿邻国继续扩散。
func set_border(a: String, b: String, connected: bool = true) -> void:
	if a == b or a.is_empty() or b.is_empty():
		return
	_settle()
	border_revision += 1
	for id in [a, b]:
		var other: String = b if id == a else a
		if connected:
			if not _borders.has(id):
				_borders[id] = {}
			_borders[id][other] = true
		elif _borders.has(id):
			_borders[id].erase(other)
	_activate()


func add_borders(edges: Array) -> void:
	for pair in edges:
		if pair is Array and pair.size() == 2 and pair[0] is String and pair[1] is String:
			set_border(pair[0].strip_edges(), pair[1].strip_edges())


## 只登记已实际结识的独立人物。再次见面不能重置年龄或抹掉死亡记录。
func meet(id: String, age_years: float) -> bool:
	if id.is_empty() or _people.has(id) or not is_finite(age_years * YEAR) or age_years < 0:
		return false
	_people[id] = {"met": minute, "age_min": age_years * YEAR, "ill": false,
			"died": -1.0, "history": []}
	person_changed.emit(id)
	return true


## 未相识的将领在阵亡时只登记终局，保留编号，避免同名重建或日后重新结识。
func record_unmet_death(id: String, age_minutes: float) -> bool:
	if id.is_empty() or _people.has(id) or not is_finite(age_minutes) or age_minutes < 0:
		return false
	_people[id] = {"met": minute, "age_min": age_minutes, "ill": false,
			"died": minute, "history": [], "known": false}
	person_changed.emit(id)
	return true


func has_record(id: String) -> bool:
	return _people.has(id)


func knows(id: String) -> bool:
	return _people.has(id) and _people[id].get("known", true)


func living(id: String) -> bool:
	return _people.has(id) and float(_people[id].died) < 0.0


func person(id: String) -> Dictionary:
	if not _people.has(id):
		return {}
	var p: Dictionary = _people[id].duplicate(true)
	var until := minute if float(p.died) < 0.0 else float(p.died)
	p["age"] = floori((float(p.age_min) + maxf(0.0, until - float(p.met))) / YEAR)
	p["alive"] = float(p.died) < 0.0
	return p


## 事件时间由剧情、人物或医疗规则提供，不在时钟里假定死亡率。
func schedule(id: String, at_minute: float, kind: String, detail := "") -> bool:
	if not _people.has(id) or float(_people[id].died) >= 0.0:
		return false
	if not is_finite(at_minute) or at_minute < minute or kind not in ["ill", "well", "event", "death"]:
		return false
	var item := {"id": id, "at": at_minute, "kind": kind, "detail": detail}
	# 队尾为最早事件，同一时间按登记顺序执行。
	var index := _pending.bsearch_custom(item, func(a, b): return a.at > b.at)
	_pending.insert(index, item)
	if at_minute == minute:
		_apply_due()
	return true


func _apply_due() -> void:
	while not _pending.is_empty() and float(_pending.back().at) <= minute:
		var event: Dictionary = _pending.pop_back()
		var p: Dictionary = _people[event.id]
		if float(p.died) >= 0.0:
			continue
		match event.kind:
			"ill": p.ill = true
			"well": p.ill = false
			"death":
				p.died = event.at
				p.ill = false
		p.history.append(event)
		person_changed.emit(event.id)


func advance(minutes: float) -> void:
	if not is_finite(minutes) or minutes <= 0.0 or not is_finite(minute + minutes):
		return
	minute += minutes
	advanced.emit(minutes)
	if not _pending.is_empty():
		_apply_due()


func snapshot() -> Dictionary:
	var elapsed := _elapsed.duplicate()
	for id in _active:
		elapsed[id] = country_minutes(id)
	var edges := []
	for a in _borders:
		for b in _borders[a]:
			if a < b:
				edges.append([a, b])
	return {"country": country, "elapsed": elapsed, "edges": edges,
			"people": _people.duplicate(true), "pending": _pending.duplicate(true)}


func restore(at_minute: float, data: Dictionary) -> void:
	minute = at_minute if is_finite(at_minute) and at_minute >= 0.0 else START
	_active_since = minute
	_active.clear()
	_elapsed.clear()
	_borders.clear()
	border_revision += 1
	_people.clear()
	_pending.clear()
	country = ""
	if data.get("elapsed") is Dictionary:
		for id in data.elapsed:
			var duration: Variant = data.elapsed[id]
			if id is String and _number(duration) and duration >= 0.0:
				_elapsed[id] = float(duration)
	if data.get("edges") is Array:
		add_borders(data.edges)
	if data.get("country") is String:
		set_country(data.country)
	if data.get("people") is Dictionary:
		for id in data.people:
			var p: Variant = data.people[id]
			if not (id is String and p is Dictionary and _number(p.get("met"))
					and _number(p.get("age_min")) and _number(p.get("died"))
					and p.get("ill") is bool and p.get("history") is Array):
				continue
			if p.met < 0 or p.met > minute or p.age_min < 0 or p.died > minute:
				continue
			if p.died != -1.0 and p.died < p.met:
				continue
			if not p.get("known", true) is bool or (not p.get("known", true) and p.died < 0):
				continue
			_people[id] = p.duplicate(true)
	if data.get("pending") is Array:
		# 逆序还原，同刻事件维持原顺序。已结算事件不重放。
		for i in range(data.pending.size() - 1, -1, -1):
			var e: Variant = data.pending[i]
			if (e is Dictionary and e.get("id") is String and e.get("kind") is String
					and _number(e.get("at")) and e.at > minute):
				schedule(e.id, e.at, e.kind, str(e.get("detail", "")))


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
