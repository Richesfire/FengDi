extends SceneTree
## 真实时间骑行压测。--fresh 禁止读写存档。短测可另加 --ride-seconds=65。
## godot --path game --resolution 1280x720 --max-fps 60 --script res://tests/stream_ride_test.gd -- --start --fresh --stream=1 --at=108.81,34.33 --mount
var _last_us := 0
var _frame_times := PackedInt32Array()
var _minute_times := PackedInt32Array()
var _worst_minute := 0


func _initialize() -> void:
	_run.call_deferred()


func _frame() -> void:
	var now := Time.get_ticks_usec()
	if _last_us > 0:
		_frame_times.append(now - _last_us)
		_minute_times.append(now - _last_us)
	_last_us = now


func _timing(data: PackedInt32Array) -> String:
	if data.is_empty():
		return "no frames"
	data.sort()
	var spikes := data.size() - data.bsearch(100000)
	_worst_minute = maxi(_worst_minute, spikes)
	return "frames=%d p95=%.2fms p99=%.2fms max=%.2fms >=50ms=%d >=100ms=%d" % [
		data.size(), data[int(data.size()*0.95)]/1000.0, data[int(data.size()*0.99)]/1000.0,
		data[-1]/1000.0, data.size()-data.bsearch(50000), spikes]


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for flag in ["--start", "--fresh", "--stream=1", "--mount"]:
		if not args.has(flag):
			push_error("Missing " + flag)
			quit(2)
			return
	var seconds := 600
	for arg in args:
		if arg.begins_with("--ride-seconds="):
			seconds = clampi(int(arg.trim_prefix("--ride-seconds=")), 10, 3600)
	var world := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	var deadline := Time.get_ticks_msec() + 120000
	var tiles: Node3D
	var player: CharacterBody3D
	var horse: CharacterBody3D
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		tiles = world.get("_stream_tiles")
		player = world.get("player")
		if tiles != null and tiles.get("_near_done") >= 0 and player != null and bool(player.get("riding")) and not bool(player.get("is_mounting")):
			horse = player.get("mount_horse")
			break
	if horse == null:
		push_error("骑行未就绪")
		quit(1)
		return
	var start := Vector3(-80, 0, 1000)
	start.y = float(tiles.call("walk_y", start.x, start.z)) + 0.15
	horse.global_position = start
	horse.look_at(start + Vector3.RIGHT, Vector3.UP)
	horse.velocity = Vector3.ZERO
	horse.set("gallop_speed", 120.0)
	horse.set("speed", 120.0)
	var t0 := Time.get_ticks_msec()
	var next_report := 60000
	var crossed := 0
	var last_key := -1
	var low := INF
	var missed := 0
	var coarse := 0
	var buried := 0
	var frames := 0
	var peak := 0
	var stalled := 0
	var prev_x := start.x
	var elapsed := 0
	tiles.set("_peak_plant_us", 0)
	tiles.set("_peak_install_us", 0)
	process_frame.connect(_frame)
	Input.action_press("move_forward")
	print("[长骑] start seconds=", seconds, " renderer=", RenderingServer.get_current_rendering_method())
	while elapsed < seconds * 1000:
		await physics_frame
		elapsed = Time.get_ticks_msec() - t0
		if not bool(player.get("riding")):
			break
		frames += 1
		var p := horse.global_position
		var key := Vector2i(floori(p.x / 2000.0), floori(p.z / 2000.0))
		if absf(prev_x - p.x) < 0.01:
			stalled += 1
		else:
			stalled = 0
		if stalled > Engine.physics_ticks_per_second * 5:
			print("[长骑] 未前进超过五秒 ", p, " floor=", horse.get_floor_normal())
			break
		prev_x = p.x
		var h: float = tiles.call("surface_y", p.x, p.z)
		var levels: Dictionary = tiles.get("_level")
		peak = maxi(peak, levels.size())
		if not is_finite(h):
			missed += 1
		else:
			if levels.get(key, -1) != 1:
				coarse += 1
			low = minf(low, p.y - h)
			if p.y - h < -0.5:
				buried += 1
				if buried == 1:
					print("[长骑] below ", p, " surface=", h)
		if key.x > last_key:
			crossed += key.x - last_key
			last_key = key.x
		if elapsed >= next_report:
			print("[耗时] 安装峰值 %.2f ms 植被分批峰值 %.2f ms" % [tiles.get("_peak_install_us")/1000.0, tiles.get("_peak_plant_us")/1000.0])
			print("[长骑] %ds x=%.1f z=%.1f edges=%d min=%.3f missing=%d coarse=%d below=%d tiles=%d %s" % [
				elapsed/1000.0, p.x, p.z, crossed, low, missed, coarse, buried, levels.size(), _timing(_minute_times)])
			tiles.set("_peak_plant_us", 0)
			tiles.set("_peak_install_us", 0)
			_minute_times.clear()
			next_report += 60000
	Input.action_release("move_forward")
	process_frame.disconnect(_frame)
	var meters := horse.global_position.x - start.x
	var ok := elapsed >= seconds * 1000 and meters >= seconds * 90.0 and missed == 0 and coarse == 0 and buried == 0
	var worst := _worst_minute
	ok = ok and worst <= 2
	print("[帧耗时验收] ", "PASS" if worst <= 2 else "FAIL", " 完整分钟内超 100ms 峰值次数 ", worst)
	print("[长骑] %s elapsed=%.2fs progress=%.1fm steps=%d edges=%d min=%.3f missing=%d coarse=%d below=%d peak_tiles=%d worst_full_minute_100ms=%d %s" % [
		"PASS" if ok else "FAIL", elapsed/1000.0, meters, frames, crossed, low, missed, coarse, buried, peak, worst, _timing(_frame_times)])
	quit(0 if ok else 1)
