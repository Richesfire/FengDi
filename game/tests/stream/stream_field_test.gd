extends SceneTree
## 在仓库根目录执行
## godot --headless --path game --script res://tests/stream/stream_field_test.gd -- --start --fresh --at=108.81,34.33
## 记录从地块重置到首轮任务、远景与植被全部就绪的时间。计时不含菜单及前置城市加载。

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--fresh") and args.has("--start")):
		push_error("需要 --start --fresh")
		quit(2)
		return
	var world := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	var deadline := Time.get_ticks_msec() + 110000
	var idle_since := -1
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		var tiles: Node = world.get("_stream_tiles")
		if (tiles == null or tiles.get("_near_done") < 0
				or not tiles.get("_pending").is_empty() or not tiles.get("_plant_queue").is_empty()
				or tiles.get("_horizon") == null):
			idle_since = -1
			continue
		if idle_since < 0:
			idle_since = Time.get_ticks_msec()
		if Time.get_ticks_msec() - idle_since < 1500:
			continue
		var count := 0
		for hs in tiles.get("_surfaces").values():
			count += hs.size()
		var levels: Dictionary = tiles.get("_level")
		print("[BENCH] tiles=%d fine=%d samples=%d jobs=%d ready_ms=%d" % [levels.size(), levels.values().count(1), count, tiles.get("_gen_count"), idle_since - tiles.get("_loading_t0")])
		var trees := 0
		for tile in tiles.get("_tiles").values():
			for child in tile.get_children():
				if child is MultiMeshInstance3D and child.name.begins_with("Grove_"):
					var mm: MultiMesh = child.multimesh
					if mm != null and mm.mesh != null and mm.mesh.get_surface_count() > 0:
						trees += mm.instance_count
		var city := preload("res://scripts/settlements/city.gd")
		var usable := 0
		for pair in city._mods.values():
			if pair[0] != null and pair[0].get_surface_count() > 0:
				usable += 1
		print("[资产] 树木落点（不重复计算近景替换） ", trees, " 城市构件 ", usable)
		var probe: Dictionary = tiles.call("probe_collision")
		var mixed: bool = probe.seams.mixed > 0 and levels.values().count(1) < levels.size() / 2.0
		var dense := preload("res://scripts/terrain/terrain_grid.gd").DENSE
		for key in levels:
			var expected: int = dense if levels[key]==1 else 33
			mixed = mixed and tiles._surfaces[key].size()==expected*expected
			mixed = mixed and tiles._bodies[key].get_child(0).shape.map_width==expected
		var ok: bool = mixed and usable > 0 and (trees > 0 or args.has("--noveg")) and probe.n == 100 and probe.over == 0 and probe.seams.peak < 0.001
		print("[野外分级] ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	print("[BENCH] FAIL timeout")
	quit(1)
