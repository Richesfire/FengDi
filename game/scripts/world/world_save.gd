extends RefCounted
## 每段旅程有自己的自动档。手动档与旧版单档只有明确选择时才读入，自动保存永远不写它们。
const WorldLocation := preload("res://scripts/world/world_location.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
## ---------------- 存档 ----------------
const Clock := preload("res://scripts/world/world_time.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const LEGACY := "save.json"
const FOLDER := "user://saves"
const SAVE_VERSION := 5   # 存档格式版本；字段有增减就 +1，并在 _migrate_save 里补迁移


var world: Node3D
var folder := FOLDER
var legacy_path := "user://save.json"
var active := ""
var error := ""
var _selected := false
var _pending := {}
var _warned := false


func _init(scene: Node3D) -> void:
	world = scene


func _save_snapshot() -> Dictionary:
	var armies: WorldArmies = world.armies
	var recruitment: Recruitment = world.recruitment
	var campaign: Campaign = world.campaign
	if campaign.active_battle and world.get("wilds") != null:
		world.wilds.line.record_wounds(true)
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
		"cartography": world.atlas.marks.snapshot() if "atlas" in world and world.atlas else {},
		"hero_health": float(world.player.get("health")),
		"defeated": bool(world.player.call("is_defeated")),
		"x": local.x,
		"y": local.y,
		"z": local.z,
		"yaw": world.player.rotation.y,
		"soul": world._soul,
	}


func begin(data := {}, slot := "") -> void:
	_selected = true
	_pending = data
	active = slot if slot.begins_with("auto_") and _managed(slot) else ""


func _managed(slot: String) -> bool:
	if not slot.ends_with(".json") or not (slot.begins_with("auto_") or slot.begins_with("manual_")):
		return false
	var digits := slot.get_basename().get_slice("_", 1)
	return digits.is_valid_int() and slot == ("auto_" if slot.begins_with("auto_") else "manual_") + digits + ".json"


func _path(slot: String) -> String:
	if slot == LEGACY:
		return legacy_path
	return folder.path_join(slot) if _managed(slot) else ""


func _slots() -> Array[String]:
	var result: Array[String] = []
	if world.options.fresh:
		return result
	if FileAccess.file_exists(legacy_path):
		result.append(LEGACY)
	var dir := DirAccess.open(folder)
	if dir:
		for file in dir.get_files():
			if _managed(file):
				result.append(file)
			elif file.ends_with(".bak") and _managed(file.trim_suffix(".bak")):
				var slot := file.trim_suffix(".bak")
				if not dir.file_exists(slot):
					result.append(slot)
	return result


func has_saves() -> bool:
	return not _slots().is_empty()


func _read(slot: String) -> Dictionary:
	var path := _path(slot)
	if world.options.fresh or path == "":
		return {}
	if slot != LEGACY and not FileAccess.file_exists(path):
		path += ".bak"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or not json.data is Dictionary:
		return {}
	var entry: Dictionary = json.data
	if slot == LEGACY:
		entry = {"world":entry}
	var d: Variant = entry.get("world")
	if not d is Dictionary or not WorldLocation.valid_origin(d):
		return {}
	var v: Variant = d.get("v", 0)
	if not WorldLocation.valid_number(v) or v < 0 or floorf(v) != v:
		return {}
	if v > SAVE_VERSION:
		error = "此存档来自更新的版本，请更新游戏后再载入。"
		return {}
	if not WorldLocation.valid_number(d.get("t", Clock.START)) or d.get("t", Clock.START) < 0 \
			or WorldLocation.resume(d, Vector2.INF).is_empty():
		return {}
	if not WorldLocation.valid_number(entry.get("stamp")):
		entry.stamp = FileAccess.get_modified_time(path) * 1000
	return entry


func catalog(manual_only := false) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for slot in _slots():
		var manual := slot.begins_with("manual_")
		if manual_only and not manual:
			continue
		error = "存档损坏或无法读取。"
		var entry := _read(slot)
		var kind := "旧版" if slot == LEGACY else ("手动" if manual else "自动")
		var row := {"id":slot, "kind":kind, "name":kind + "存档", "stamp":0, "issue":error,
				"removable":slot != LEGACY and slot != active}
		if not entry.is_empty():
			var d: Dictionary = entry.world
			var rec: Variant = d.get("recruitment")
			var clock: Variant = d.get("world_time")
			var origin := "未选出身"
			if rec is Dictionary:
				for item in Recruitment.ORIGINS:
					if item.id == rec.get("origin"):
						origin = item.name
			if entry.get("name") is String and not entry.name.is_empty():
				row.name = entry.name.left(20)
			row.stamp = int(entry.stamp)
			row.issue = ""
			row.origin = origin
			row.minute = d.get("t", Clock.START)
			row.gold = rec.gold if rec is Dictionary and WorldLocation.valid_number(rec.get("gold")) else 0
			row.place = str(clock.get("country", "")) if clock is Dictionary else ""
			row.defeated = d.get("defeated") == true
		rows.append(row)
	rows.sort_custom(func(a, b): return a.stamp > b.stamp if a.stamp != b.stamp else a.id > b.id)
	error = ""
	return rows


func _new_slot(kind: String) -> String:
	var stamp := int(Time.get_unix_time_from_system() * 1000)
	var slot := "%s_%d.json" % [kind, stamp]
	while FileAccess.file_exists(_path(slot)) or FileAccess.file_exists(_path(slot) + ".bak"):
		stamp += 1
		slot = "%s_%d.json" % [kind, stamp]
	return slot


func _can_save() -> bool:
	return not world.options.fresh and not world._save_read_only and not world._traveling and world.boot_layer == null \
			and world.is_inside_tree() and is_instance_valid(world.terrain) and is_instance_valid(world.player) \
			and world.player.is_inside_tree() and not world.recruitment.origin.is_empty()


func _save_game() -> void:
	if not _can_save():
		return
	if active.is_empty():
		active = _new_slot("auto")
	if _write(active, ""):
		_warned = false
	elif not _warned:
		_warned = true
		world.toast(error)
		push_warning(error)


func manual(slot: String, caption: String) -> bool:
	error = "当前无法存档，请先完成开局或等待场景载入。"
	if not _can_save():
		return false
	if slot == "":
		slot = _new_slot("manual")
	elif not slot.begins_with("manual_") or not _managed(slot) or _read(slot).is_empty():
		error = "无法覆盖此存档，请新建存档。"
		return false
	return _write(slot, caption.strip_edges().left(20))


func _write(slot: String, caption: String) -> bool:
	error = "保存失败，请检查磁盘空间和目录权限。原档已保留。"
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	var path := _path(slot)
	var temp := path + ".tmp"
	var backup := path + ".bak"
	var snapshot := _save_snapshot()
	var payload := JSON.stringify({"name":caption, "stamp":int(Time.get_unix_time_from_system()*1000),
			"world":snapshot}, "", true, true)
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return false
	var written := f.store_string(payload)
	f.flush()
	var ok := written and f.get_error() == OK and f.get_length() == payload.to_utf8_buffer().size()
	f.close()
	if not ok:
		DirAccess.remove_absolute(temp)
		return false
	# 中断发生在两次改名之间时，目录扫描和读取仍能找到上一份完整快照。
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(backup) and DirAccess.remove_absolute(backup) != OK:
			return false
		if DirAccess.rename_absolute(path, backup) != OK:
			return false
	if DirAccess.rename_absolute(temp, path) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup, path)
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	error = ""
	return true


func remove(slot: String) -> bool:
	error = "无法删除此存档。"
	if world.options.fresh or not _managed(slot) or slot == active:
		return false
	var path := _path(slot)
	if FileAccess.file_exists(path + ".bak") and DirAccess.remove_absolute(path + ".bak") != OK:
		return false
	if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
		return false
	error = ""
	return true


## 切换场景前用临时数据验证各模块，坏档不会拆掉正在玩的世界。
func prepare(slot: String) -> Dictionary:
	error = "存档损坏或无法读取，请选择其他存档。"
	var entry := _read(slot)
	if entry.is_empty():
		return {}
	var d: Dictionary = entry.world
	if int(d.get("v", 0)) < SAVE_VERSION:
		d = _migrate_save(d, int(d.get("v", 0)))
	if not d.get("world_time") is Dictionary:
		return {}
	var clock := Clock.new()
	clock.restore(d.get("t", Clock.START), d.world_time)
	var armies := WorldArmies.new(clock)
	var recruits := Recruitment.new(clock, armies)
	var regions := Regions.new()
	var campaign := Campaign.new(clock, armies, recruits, regions)
	if not armies.load_catalog() or not armies.restore(d.get("armies")) \
			or not recruits.setup() or not recruits.restore(d.get("recruitment")):
		return {}
	var edges: Variant = d.world_time.get("edges")
	var old: bool = not (d.get("campaign") is Dictionary and d.campaign.has("war"))
	regions.load_world(clock, not edges is Array or (edges.is_empty() and old))
	if not campaign.setup() or not campaign.restore(d.get("campaign")):
		return {}
	error = ""
	return d


func _load_game() -> Dictionary:
	if world.options.fresh:
		return {}
	if _selected:
		var saved := _pending
		_pending = {}
		return saved
	# 保留命令行 --start 的读档习惯。首页“新游戏”已显式选择空白开局。
	var rows := catalog()
	if rows.is_empty():
		return {}
	var data := prepare(rows[0].id)
	if data.is_empty():
		world._save_read_only = true
		push_warning(error)
	elif rows[0].id.begins_with("auto_"):
		active = rows[0].id
	return data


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
