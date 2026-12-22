extends RefCounted
## 行囊以外的实物。经纬度分别使用双精度数，避免经 Vector2 量化后偏移到墙内。
## 索引只在落地、拾取和读档时更新，玩家行走时仅查周边格。
const Gear := preload("res://scripts/world/world_gear.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const CELLS := 36000
var pieces := {}
var revision := 0
var _cells := {}
var _serial := 0


static func _cell(lon: float, lat: float) -> Vector2i:
	return Vector2i(posmod(floori((lon + 180.0) * 100.0), CELLS), floori(lat * 100.0))


static func _location(lon: Variant, lat: Variant) -> bool:
	return (lon is int or lon is float) and (lat is int or lat is float) \
			and is_finite(lon) and is_finite(lat) and absf(lon) <= 180.0 and absf(lat) <= 89.0


func _insert(row: Dictionary) -> int:
	_serial += 1
	var cell := _cell(row.lon, row.lat)
	if not _cells.has(cell):
		_cells[cell] = []
	_cells[cell].append(_serial)
	pieces[_serial] = row
	revision += 1
	return _serial


func place(gear: Gear, id: String, on_body: bool, lon: float, lat: float, slot := "") -> bool:
	if not _location(lon, lat):
		return false
	var row := gear.take_piece(id, on_body, slot)
	if row.is_empty():
		return false
	row["lon"] = lon
	row["lat"] = lat
	_insert(row)
	return true


func spoils(gear: Gear, id: String, lon: float, lat: float, left := -1) -> int:
	if not gear.table.has_item(id) or not _location(lon, lat):
		return 0
	var full := Gear.full(id)
	if left == -1:
		left = full
	if left <= 0 or left > full or (left != full and Gear.Profile.capacity(id)<=0):
		return 0
	return _insert({"id":id, "lon":lon, "lat":lat, "left":left})


func nearby(lon: float, lat: float) -> Array:
	var cell := _cell(lon, lat)
	var found := []
	for x in range(cell.x - 1, cell.x + 2):
		for y in range(cell.y - 1, cell.y + 2):
			var key := Vector2i(posmod(x, CELLS), y)
			if _cells.has(key):
				found.append_array(_cells[key])
	return found


func recover(gear: Gear, key: int) -> bool:
	var row: Dictionary = pieces.get(key, {})
	if row.is_empty() or not gear.add(row.id, row.left):
		return false
	var cell := _cell(row.lon, row.lat)
	_cells[cell].erase(key)
	if _cells[cell].is_empty():
		_cells.erase(cell)
	pieces.erase(key)
	revision += 1
	return true


func restore(rows: Variant, gear: Gear, legacy := false, caps := {}) -> bool:
	if not rows is Array:
		return false
	var loaded := []
	for row in rows:
		if not row is Dictionary or not row.get("id") is String or not gear.table.has_item(row.id) \
				or not _location(row.get("lon"), row.get("lat")) \
				or not Armies._whole(row.get("left")):
			return false
		var amount := int(row.left)
		var limit := Gear.full(row.id)
		if legacy and Gear.Profile.kind(row.id) == "throw":
			if amount != Gear.FULL:
				return false
			amount = 1
		if amount > Gear.old_capacity(row.id, legacy, caps) or (Gear.Profile.capacity(row.id) == 0 and amount != Gear.FULL):
			return false
		while amount > 0:
			loaded.append({"id":row.id, "left":mini(limit, amount), "lon":float(row.lon), "lat":float(row.lat)})
			amount -= limit
	pieces.clear()
	_cells.clear()
	revision += 1
	for row in loaded:
		_insert(row)
	return true
