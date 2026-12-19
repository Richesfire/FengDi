extends RefCounted
## 可选的帧耗时、HUD 和地图烘焙测量。正常游戏不创建实例。
const MapDetail := preload("res://scripts/terrain/map_detail.gd")

var _frames: bool
var _slow: bool
var _peaks: bool
var _fps: bool
var _elapsed := 0.0
var _samples := 0
var _shapes := -1
var _bodies := -1
var _window := 0.0
var _peak := 0.0
var _hud_us := 0
var _bake: MapDetail
var _bake_start := 0


static func requested(flags: Dictionary) -> bool:
	return flags.has("--perf") or flags.has("--proftime") or flags.has("--prof") \
			or flags.has("--fps") or flags.has("--bakebench")


func _init(flags: Dictionary) -> void:
	_frames = flags.has("--perf")
	_slow = flags.has("--proftime")
	_peaks = flags.has("--prof")
	_fps = flags.has("--fps")
	if not flags.has("--bakebench"):
		return
	MapDetail.dbg_state = flags.has("--dbgstate")
	MapDetail.dbg_bakelog = flags.has("--bakelog")
	MapDetail.cache_on = not flags.has("--nocache")
	_bake = MapDetail.new()
	_bake.setup(100.0, 27.0, 106.0, 23.0, 920, 570)
	_bake_start = Time.get_ticks_msec()


func benchmarking() -> bool:
	return _bake != null


func poll_benchmark(tree: SceneTree) -> void:
	_bake.poll()
	var ms := Time.get_ticks_msec() - _bake_start
	if not _bake.done() and ms <= 120000:
		return
	var complete := _bake.done() and _bake.tiles_done == _bake.tiles_total
	if complete:
		var texels := _bake.px_w * _bake.px_h
		var rate := int(float(texels) * 1000.0 / maxf(float(ms), 1.0))
		print("[bench] bake_ms=", ms, "  texel/s=", rate, "  tiles=", _bake.tiles_done, "/", _bake.tiles_total)
	else:
		_bake.cancel()
		_bake.wait()
		push_error("舆图测速未完成，已回收后台任务。完成块数 %d/%d" % [_bake.tiles_done, _bake.tiles_total])
	_bake = null
	tree.quit(0 if complete else 1)


func tick(delta: float, playing: bool, tree: SceneTree) -> void:
	if _frames and playing:
		_elapsed += delta
		if _elapsed >= 1.0:
			_elapsed = 0.0
			_sample(delta, tree)
	if _slow and delta > 0.025:
		print("[proftime] 帧 %.1f ms | HUD %.1f ms | fps %.0f"
				% [delta * 1000.0, _hud_us / 1000.0, 1.0 / maxf(delta, 0.001)])
	if _peaks:
		_window += delta
		_peak = maxf(_peak, delta)
		if _window >= 0.25:
			print("[prof] %d ms 最长帧 %.1f ms（%.0f fps）" % [Time.get_ticks_msec(),
					_peak * 1000.0, 1.0 / maxf(_peak, 0.001)])
			_window = 0.0
			_peak = 0.0


func _sample(delta: float, tree: SceneTree) -> void:
	# 场景树计数只在第一次采样时统计，避免每帧扫描。
	if _shapes < 0:
		_shapes = tree.root.find_children("*", "CollisionShape3D", true, false).size()
		_bodies = tree.root.find_children("*", "PhysicsBody3D", true, false).size()
	_samples += 1
	print("[perf] fps=%.0f frame=%.1f draw=%.0f prim=%.0f objs=%.0f nodes=%.0f phys=%.2fms proc=%.2fms shapes=%d bodies=%d"
			% [Engine.get_frames_per_second(), delta * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.OBJECT_COUNT),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0,
			float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0,
			_shapes, _bodies])
	if _samples >= 10:
		print("[perf] 结束（10 行）")
		tree.quit()


func begin_hud() -> int:
	if _fps:
		print("[帧率] %.1f fps  绘制调用 %d  三角形 %d" % [Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	return Time.get_ticks_usec() if _slow else 0


func end_hud(start: int) -> void:
	if _slow:
		_hud_us = Time.get_ticks_usec() - start
