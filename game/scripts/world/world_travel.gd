extends RefCounted
## 旅行计划只保存本次路程、速度与耗时。检查通过后，主场景再推进时钟并调用 arrive。
const WorldLocation := preload("res://scripts/world/world_location.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const CityScript := preload("res://scripts/settlements/city.gd")
const March := preload("res://scripts/army/march.gd")

var destination: Vector2
var distance_km: float
var speed: float
var days: float
var error := ""
var overloaded := false


func _init(origin: Vector2, requested: Vector2, daily_km: float, from_place: bool) -> void:
	speed = daily_km
	if speed <= 0.0 or not is_finite(speed):
		overloaded = true
		error = "负重超过上限两成，请先减轻行装或购置车马"
		return
	if not origin.is_finite() or not requested.is_finite() or absf(requested.y) > 85.0 or absf(requested.x) > 180.0:
		error = "目标超出舆图范围"
		return
	destination = snap_to_land(requested) if from_place else requested
	if not _land_ok(destination):
		error = "那里是海面，无法前往"
		return
	distance_km = WorldLocation.distance_km(origin, destination)
	days = maxf(distance_km / speed, 0.5)


static func daily_speed(flags: Dictionary, campaign, riding: bool, companions: bool) -> float:
	if campaign != null and not flags.has("--cart") and not flags.has("--party"):
		return campaign.speed(riding)
	# 调试与开局前的查询也读行军档位表，不在旅行脚本中维护第二套速度。
	var march := March.new()
	if flags.has("--cart"):
		return march.km_of("cart")
	return march.km_of("party" if flags.has("--party") or companions else "solo_fast")


## 出生点：地形中心若落在某座城的平台内，就落在城台中心（有碰撞），否则落在地形上。
## 只决定"放哪里"，之后完全交给物理（重力/碰撞），不做逐帧吸附。
static func spawn_position(terrain: Node3D) -> Vector3:
	var plat: Dictionary = CityScript.platform_at(terrain.center_lon, terrain.center_lat)
	if plat.is_empty():
		return Vector3(0.0, terrain.height_xyz(0, 0) + 0.2, 0.0)
	var mx: float = (float(plat["lon"]) - terrain.center_lon) * 111320.0 * cos(deg_to_rad(terrain.center_lat))
	var mz: float = -(float(plat["lat"]) - terrain.center_lat) * 110540.0
	print("[城池] 出生在城台：海拔 %.1f m" % (float(plat["h"]) + 0.25))
	return Vector3(mx, float(plat["h"]) + 0.25, mz)


## 有名聚落可吸附到附近陆地。自由标注的海面目标仍会被拒绝。
static func _land_ok(ll: Vector2) -> bool:
	if absf(ll.y) > 85.0 or absf(ll.x) > 180.0:
		return false
	return not TG.is_water(ll.x, ll.y) and TG.dem_at(ll.x, ll.y) >= 0.5


static func snap_to_land(ll: Vector2) -> Vector2:
	if _land_ok(ll):
		return ll
	var cosl := maxf(cos(deg_to_rad(ll.y)), 0.2)
	for r in [0.02, 0.04, 0.08, 0.12, 0.2, 0.3]:
		for k in 12:
			var a := TAU * float(k) / 12.0
			var p := Vector2(wrapf(ll.x + cos(a) * r / cosl, -180.0, 180.0), ll.y + sin(a) * r)
			if _land_ok(p):
				return p
	return ll


func arrive(terrain: Node3D, tiles: Node3D, player: Node3D, lift: float) -> void:
	terrain.center_lon = destination.x
	terrain.center_lat = destination.y
	terrain.prepare_stream_region()
	var point := spawn_position(terrain)
	tiles.reset_region(point)
	point.y = tiles.walk_y(point.x, point.z) + 0.2
	var mount: Node3D = player.get("mount_horse")
	if bool(player.get("riding")) and is_instance_valid(mount):
		var horse_point := point + Vector3(1.5, 0.1, 1.5)
		horse_point.y = tiles.walk_y(horse_point.x, horse_point.z) + 0.3
		mount.global_position = horse_point
	player.global_position = point + Vector3.UP * lift
	# 旧区域的下落速度不能带到新落点。
	if is_instance_valid(mount):
		mount.halt()
		mount.velocity = Vector3.ZERO
	player.velocity = Vector3.ZERO
