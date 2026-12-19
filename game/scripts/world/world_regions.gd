extends RefCounted
## 归属与当前镜头、界面、地形加载解耦。只在有记录的聚落范围内判定政权。
const GP := preload("res://scripts/core/game_paths.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Location := preload("res://scripts/world/world_location.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const RADII := {"都": 760.0 * 2.2, "城": 420.0 * 2.2, "县治": 190.0 * 2.2}
var _cells := {}
var _places := {}
var _cities := []


static func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func load_world(clock: Clock, use_starting_borders: bool) -> void:
	var raw: Variant = _read(GP.d("generated/settlements.json"))
	var rows: Variant = raw.get("settlements") if raw is Dictionary else raw
	index(rows if rows is Array else [])
	# 只有新局和旧版本存档采用开局邻接。存档中的空边表也有效。
	if use_starting_borders:
		var borders: Variant = _read(GP.d("world_borders.json"))
		if borders is Dictionary and borders.get("edges") is Array:
			clock.add_borders(borders.edges)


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
				"lon": float(row.lon), "lat": float(row.lat), "radius": RADII[row.kind]})
		var town: Dictionary = _cells[key].back()
		if town.id != "":
			_places[town.id] = town
			if town.kind in ["都", "城"] and town.country != "":
				_cities.append(town)


func place(id: String) -> Dictionary:
	return _places.get(id, {}).duplicate()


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
