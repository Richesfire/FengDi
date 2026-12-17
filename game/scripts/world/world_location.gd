extends RefCounted
## v1 存档的 lon/lat 是投影原点，x/z 是相对原点走过的米数。
## 独立于场景树，读档和快速旅行可用同一套坐标测试。
const TG := preload("res://scripts/world/terrain_gen.gd")
const Grid := preload("res://scripts/world/terrain_grid.gd")


static func valid_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


static func valid_origin(data: Dictionary) -> bool:
	return (valid_number(data.get("lon")) and valid_number(data.get("lat"))
			and absf(data.lon) <= 180.0 and absf(data.lat) <= 85.0)


static func resume(data: Dictionary, stream: bool, explicit_center: Vector2) -> Dictionary:
	if not stream or explicit_center.is_finite() or not valid_origin(data):
		return {}
	if not valid_number(data.get("x")) or not valid_number(data.get("z")):
		return {}
	var origin := Vector2(data.lon, data.lat)
	var offset := Vector2(data.x, data.z)
	var ll := TG.lonlat_of(offset.x, offset.y, origin.x, origin.y)
	if not ll.is_finite() or absf(ll.y) > 85.0 or absf(ll.x) > 180.0:
		return {}
	# 远行后读档要把城市、河网和远景重建在玩家附近。
	# 短程沿用原网格，不因反复存取发生经纬度舍入漂移。
	if offset.length_squared() > pow(4.0 * Grid.TILE_M, 2.0):
		origin = ll
		offset = Vector2.ZERO
	return {"origin": origin, "offset": offset}


static func distance_km(here: Vector2, destination: Vector2) -> float:
	return TG.distance_m(here.x, here.y, destination.x, destination.y) / 1000.0
