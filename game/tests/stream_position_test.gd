extends SceneTree
## godot --headless --path game --script res://tests/stream_position_test.gd -- --start --fresh
## 仅使用内存中的存档样本。测试场景无法读写玩家存档。
const Location := preload("res://scripts/world/world_location.gd")
const TG := preload("res://scripts/world/terrain_gen.gd")


class TestWorld extends "res://scripts/core/main.gd":
	func _load_game() -> Dictionary:
		var old := {"v": 1, "lon": 108.81, "lat": 34.33, "x": 5510.5, "z": 989.25,
				"y": -12345.0, "yaw": 0.42, "t": 720.0}
		return _migrate_save(JSON.parse_string(JSON.stringify(old)), 1)

	func _save_game() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--fresh") and args.has("--start")):
		quit(2)
		return
	var auto := Vector2(INF, INF)
	var sample := {"lon": 108.81, "lat": 34.33, "x": 44321.0, "z": -233.0}
	var far := Location.resume(sample, auto)
	var ll := TG.lonlat_of(sample.x, sample.z, sample.lon, sample.lat)
	var ok: bool = not far.is_empty() and far.offset == Vector2.ZERO and Location.distance_km(far.origin, ll) < 0.002
	ok = ok and Location.resume(sample, Vector2(113.72, 36.0)).is_empty()
	var old := {"lon": 113.72, "lat": 36.0}
	var geographic := Location.resume(old, auto)
	ok = ok and geographic == {"origin": Vector2(113.72, 36.0), "offset": Vector2.ZERO}
	ok = ok and Location.resume(old, Vector2(110.0, 34.0)).is_empty()
	for direction: int in [-1,1]:
		var across := {"v":1, "lon":179.99*direction, "lat":68.0, "x":2200.0*direction, "z":-15.0}
		var crossed := Location.resume(across, auto)
		var target := TG.lonlat_of(across.x, across.z, across.lon, across.lat)
		ok = ok and not crossed.is_empty() and crossed.offset==Vector2.ZERO and absf(crossed.origin.x)<=180.0
		ok = ok and Location.distance_km(crossed.origin,target)<.002
	sample["x"] = NAN
	ok = ok and Location.resume(sample, auto).is_empty()
	sample.erase("x")
	ok = ok and Location.resume(sample, auto).is_empty()
	ok = ok and Location.resume({"lon":0.0,"lat":84.99,"x":0.0,"z":-5000.0}, auto).is_empty()
	print("[坐标] 经度跨线、远行、旧地理存档、显式落点及损坏偏移 ", "PASS" if ok else "FAIL")
	var world := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	world.set_script(TestWorld)
	root.add_child(world)
	current_scene = world
	var deadline := Time.get_ticks_msec() + 110000
	var tiles: Node3D
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		tiles = world.get("_stream_tiles")
		if tiles != null and tiles.get("_near_done") >= 0:
			break
	if tiles == null or tiles.get("_near_done") < 0:
		print("[坐标] FAIL 未就绪")
		quit(1)
		return
	var player: CharacterBody3D = world.get("player")
	var p := player.global_position
	var foot: float = tiles.call("walk_y", p.x, p.z)
	var expected := TG.lonlat_of(5510.5, 989.25, 108.81, 34.33)
	var current: Vector2 = world.call("_player_lonlat")
	var map_error_m := Location.distance_km(current, expected) * 1000
	ok = ok and absf(p.x - 5510.5) < 0.5 and absf(p.z - 989.25) < 0.5
	ok = ok and absf(p.y - foot) < 1.0 and map_error_m < 2.0
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(world.call("_save_snapshot")))
	var readback := Location.resume(snapshot, auto)
	ok = ok and not readback.is_empty() and readback.offset.distance_to(Vector2(p.x, p.z)) < 0.01
	ok = ok and not world.get("_save_read_only") and snapshot.v == TestWorld.SAVE_VERSION
	var original_camera := root.get_camera_3d()
	world.call("_open_map")
	# 俯视过渡完成后地图才完全遮住世界，关图须恢复原相机。
	var stop := Time.get_ticks_msec() + 5000
	while tiles.visible and Time.get_ticks_msec() < stop:
		await process_frame
	ok = ok and not tiles.visible and Location.distance_km(world.get("map_center"), current) < 0.001
	world.call("_close_map")
	ok = ok and tiles.visible and root.get_camera_3d()==original_camera
	await physics_frame
	var probe: Dictionary = tiles.call("probe_collision")
	ok = ok and probe.n == 100 and probe.over == 0 and probe.seams.peak < 0.001
	print("[坐标] 恢复位置 ", p, " 地面=", foot, " 地图误差米=", map_error_m, " 检查=", ok)
	var destination := Vector2(113.72, 36.00)
	var expected_days := Location.distance_km(current, destination) / float(world.call("_march_km_per_day"))
	var before: float = world.get("clock_min")
	var generation: int = tiles.get("_generation")
	await world.call("_travel_ll", destination)
	var charged := (float(world.get("clock_min")) - before) / 1440.0
	ok = ok and absf(charged - expected_days) < 0.01
	ok = ok and Location.distance_km(world.call("_player_lonlat"), destination) < 0.01
	ok = ok and tiles==world.get("_stream_tiles") and tiles.get("_generation")==generation+1
	var landing: float = world.call("_travel_ground")
	ok = ok and is_finite(landing) and absf(player.global_position.y-landing)<1.0
	print("[坐标] ", "PASS" if ok else "FAIL", " 旅行预期天数=", expected_days, " 实际=", charged)
	quit(0 if ok else 1)
