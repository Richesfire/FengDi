extends RefCounted
## 主存档格式、只读防护及旧版本迁移。开局和调试副本沿用场景的存档入口。
const WorldLocation := preload("res://scripts/world/world_location.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
## ---------------- 存档 ----------------
const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 5   # 存档格式版本；字段有增减就 +1，并在 _migrate_save 里补迁移


var world: Node3D


func _init(scene: Node3D) -> void:
	world = scene


func _save_snapshot() -> Dictionary:
	var armies: WorldArmies = world.armies
	var recruitment: Recruitment = world.recruitment
	var campaign: Campaign = world.campaign
	if campaign.active_battle and world.get("wilds") != null:
		world.wilds.line.record_wounds()
	var local: Vector3 = world.player.global_position - world.terrain.global_position
	return {
		"v": SAVE_VERSION,
		"lon": world.terrain.center_lon,
		"lat": world.terrain.center_lat,
		"t": world.clock_min,
		"world_time": world.world_time.snapshot(),
		"armies": armies.snapshot(),
		"recruitment": recruitment.snapshot(),
		"campaign": campaign.snapshot(),
		"hero_health": float(world.player.get("health")),
		"defeated": bool(world.player.call("is_defeated")),
		"x": local.x,
		"y": local.y,
		"z": local.z,
		"yaw": world.player.rotation.y,
		"soul": world._soul,
	}


func _save_game() -> void:
	if world.options.fresh or world._save_read_only or world._traveling or world.boot_layer != null:
		return
	if not world.is_inside_tree() or world.terrain == null or world.player == null:
		return
	if not world.player.is_inside_tree():
		return
	var d := _save_snapshot()
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "", true, true))
		f.close()


func _load_game() -> Dictionary:
	if world.options.fresh or not FileAccess.file_exists(SAVE_PATH):
		return {}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		world._save_read_only = true
		return {}
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if not js is Dictionary or not WorldLocation.valid_origin(js) or not WorldLocation.valid_number(js.get("v", 0)) \
			or js.get("v", 0) < 0 or floorf(js.get("v", 0)) != js.get("v", 0):
		world._save_read_only = true
		push_warning("主存档无法读取，本次不覆盖原档。")
		return {}
	var d: Dictionary = js
	var v: int = int(d.get("v", 0))
	if v > SAVE_VERSION:
		world._save_read_only = true
		print("[存档] 版本 %d 比本程序(%d)新，忽略该存档" % [v, SAVE_VERSION])
		return {}
	if v < SAVE_VERSION:
		d = _migrate_save(d, v)
		print("[存档] 已从 v%d 迁移到 v%d" % [v, SAVE_VERSION])
	return d


## 旧存档迁移：加字段/改语义都在这里补
func _migrate_save(d: Dictionary, from_v: int) -> Dictionary:
	var out := d.duplicate(true)
	# 旧存档从读入那一刻开始计地区时间，不补算过去的国事。
	if from_v < 2:
		out["world_time"] = {}
		out["defeated"] = false
	if from_v < 3:
		# 旧主世界未保存逐兵名册。空编制不改变已经过的时间与熟人记录。
		out["armies"] = WorldArmies.empty_snapshot()
	if from_v < 4:
		out["recruitment"] = Recruitment.empty_snapshot()
	if from_v < 5:
		out["campaign"] = Campaign.empty_snapshot()
	out["v"] = SAVE_VERSION
	return out
