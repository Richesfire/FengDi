extends RefCounted
## 归属与当前镜头、界面、地形加载解耦。只在有记录的聚落范围内判定政权。
const GP := preload("res://scripts/core/game_paths.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Location := preload("res://scripts/world/world_location.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const RADII := {"都": 760.0 * 2.2, "城": 420.0 * 2.2, "县治": 190.0 * 2.2,
		"游牧营地": 260.0, "关": 165.0, "圣所": 125.0, "陵": 120.0}
var _cells := {}
var _places := {}
var _cities := []
var starting_wars: Array = []
var starting_treaties := {}
var starting_edges: Array = []


static func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func load_world(clock: Clock, use_starting_borders: bool) -> void:
	var raw: Variant = _read(GP.d("generated/settlements.json"))
	var rows: Variant = raw.get("settlements") if raw is Dictionary else raw
	index(rows if rows is Array else [])
	var borders: Variant = _read(GP.d("world_borders.json"))
	if borders is Dictionary and borders.get("edges") is Array:
		starting_edges = borders.edges
		starting_wars = borders.get("wars", [])
		starting_treaties = {"ally":borders.get("alliances",[]),"pact":borders.get("agreements",[])}
		if use_starting_borders:
			clock.add_borders(starting_edges)


static func _text(value: Variant) -> String:
	if not value is String:
		return ""
	var clean: String = value.strip_edges()
	return "" if clean in ["—", "-"] else clean


static func _cell(ll: Vector2) -> Vector2i:
	return Vector2i(floori(ll.x * 10.0), floori(ll.y * 10.0))


func index(rows: Array) -> void:
	_cells.clear()
	_places.clear()
	_cities.clear()
	for row in rows:
		if not row is Dictionary or not RADII.has(row.get("kind")) or not Location.valid_origin(row):
			continue
		var key := _cell(Vector2(row.lon, row.lat))
		if not _cells.has(key):
			_cells[key] = []
		_cells[key].append({"id": _text(row.get("id")), "name": _text(row.get("name")),
				"kind": row.kind, "country": _text(row.get("faction")), "parent": _text(row.get("parent")),
				"homeland": _text(row.get("faction")), "language": _text(row.get("language")),
				"lon": float(row.lon), "lat": float(row.lat), "radius": RADII[row.kind]})
		var town: Dictionary = _cells[key].back()
		if town.id != "":
			_places[town.id] = town
			if town.kind in ["都", "城"] and town.country != "":
				_cities.append(town)


func place(id: String) -> Dictionary:
	return _places.get(id, {}).duplicate()


## 按政权整理驻军据点，只有县的政权保留一个起家地。普通县不逐帧进入战线计算。
func seats() -> Dictionary:
	var grouped := {}
	for row: Dictionary in _places.values():
		if row.homeland == "":
			continue
		if not grouped.has(row.homeland):
			grouped[row.homeland] = {"towns":0, "fallback":row.id, "seats":[]}
		var group: Dictionary = grouped[row.homeland]
		group.towns += 1
		if row.kind in ["都", "城", "关", "游牧营地"]:
			group.seats.append(row.id)
		if row.kind == "游牧营地":
			group.fallback = row.id
	for group: Dictionary in grouped.values():
		if group.seats.is_empty():
			group.seats.append(group.fallback)
	return grouped


## 只查开局军镇的兵源。无政权记载的县不因借用兵种而成为邻国领地。
func recruitment_source(id: String) -> String:
	var place_data: Dictionary = _places.get(id, {})
	if place_data.is_empty():
		return ""
	if place_data.homeland != "":
		return place_data.homeland
	if place_data.has("recruits"):
		return place_data.recruits
	var nearest := 450000.0
	var found := ""
	for other: Dictionary in _cities:
		if place_data.language != "" and other.language != place_data.language:
			continue
		var distance := TG.distance_m(place_data.lon, place_data.lat, other.lon, other.lat)
		if distance < nearest:
			nearest = distance
			found = other.homeland
	place_data["recruits"] = found
	return found


func change_owner(id: String, owner: String) -> bool:
	if not _places.has(id) or owner.is_empty():
		return false
	_places[id].country = owner
	return true


## 只有战败时才查一次。按实际距离选择可落脚、有坊市、当前不敌对的城镇。
func refuge(origin: Vector2, attitude: Callable) -> Dictionary:
	if not origin.is_finite():
		return {}
	var best := INF
	var found := {}
	for town: Dictionary in _places.values():
		if town.kind not in ["都","城","县治"]:
			continue
		var distance := TG.distance_m(origin.x,origin.y,town.lon,town.lat)
		if distance >= best or (town.country != "" and attitude.call(town.country) == "敌对"):
			continue
		if TG.is_water(town.lon,town.lat) or TG.dem_at(town.lon,town.lat) < 0.5:
			continue
		best = distance
		found = town
	return found.duplicate()


## 委托只连接真实聚落。逐城计算只发生在打开驿站时，近海无法落脚的点不进入候选。
func routes_from(id: String, limit := 3) -> Array:
	if not _places.has(id):
		return []
	TG.ensure_loaded()
	var origin: Dictionary = _places[id]
	var found := []
	for dest: Dictionary in _cities:
		if dest.id == id:
			continue
		var km := TG.distance_m(origin.lon, origin.lat, dest.lon, dest.lat) / 1000.0
		if km < 5.0:
			continue
		found.append({"id": dest.id, "name": dest.name, "km": km, "lon": dest.lon, "lat": dest.lat})
	found.sort_custom(func(a, b): return a.km < b.km)
	var choices := []
	for dest in found:
		if TG.is_water(dest.lon, dest.lat) or TG.dem_at(dest.lon, dest.lat) < 0.5:
			continue
		choices.append(dest)
		if choices.size() == limit:
			break
	return choices


func settlement_at(ll: Vector2) -> Dictionary:
	if not ll.is_finite():
		return {}
	var key := _cell(ll)
	var found := {}
	var closest := INF
	# 高纬度一格经度较窄。检索范围按最大的聚落半径确定。
	var reach := ceili(float(RADII["都"]) / (11100.0 * maxf(0.08, cos(deg_to_rad(ll.y)))))
	for dx in range(-reach, reach + 1):
		for dy in [-1, 0, 1]:
			var k := key + Vector2i(dx, dy)
			if not _cells.has(k):
				continue
			for town: Dictionary in _cells[k]:
				var d := TG.distance_m(town.lon, town.lat, ll.x, ll.y)
				if d < town.radius and d < closest:
					found = town
					closest = d
	return found


func visit(clock: Clock, ll: Vector2, relocated := false) -> Dictionary:
	var town := settlement_at(ll)
	# 连续穿行野外沿用最近确认的政权。跨区跳转或明确无归属的聚落清空旧值。
	if not town.is_empty() or relocated:
		clock.set_country(town.get("country", ""))
	return town
