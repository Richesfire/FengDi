extends Node3D
## 流式地形·阶段 1 第 2 笔（两级）：64 m 粗网格先上屏 → 后台细化到 32 m
##
## 粗：31×31（961 点）；细：63×63（3,969 点）。
## 高度一律由世界经纬度采样（去 LOD 化），相邻瓦片共享边天然一致。

const TG := preload("res://scripts/world/terrain_gen.gd")

const TILE_M := 2000.0
const GRID_C := 31
const GRID_F := 63
const LOAD_R := 8000.0
const UNLOAD_R := 12000.0
const LON0 := 108.71
const LAT0 := 34.33

var terrain: Node3D = null
var player: Node3D = null

var _tiles := {}        # Vector2i -> MeshInstance3D
var _level := {}        # Vector2i -> 当前网格级别（0 粗 / 1 细）
var _pending := {}      # Vector2i -> 已派的任务级数
var _results := {}      # "ix,iz,lv" -> PackedFloat32Array
var _mutex := Mutex.new()
var _gen_ms := 0.0
var _gen_count := 0
var _threads := 0
var _stat_t := 0.0
var _refine_t := 0.0
var _loading_t0 := 0
var _first_screen := -1
var _all_fine := -1
var _near_done := -1


func setup(p_terrain: Node3D, p_player: Node3D) -> void:
	terrain = p_terrain
	player = p_player
	_loading_t0 = Time.get_ticks_msec()
	_threads = OS.get_processor_count()
	# 主线程先完成所有惰性初始化（DEM / 山体 / 置换贴图 / 编号图），
	# 否则每个工作线程都会各自触发一次 ensure_loaded → 并发建表（日志刷屏且极慢）
	TG.ensure_loaded()
	TG.height_ll_base(LON0, LAT0, 0.0)
	print("[瓦片] 两级：粗 %d×%d（%.0f m）→ 细 %d×%d（%.1f m）｜线程 %d｜加载 %.0f / 卸载 %.0f m"
			% [GRID_C, GRID_C, TILE_M / float(GRID_C - 1),
			GRID_F, GRID_F, TILE_M / float(GRID_F - 1), _threads, LOAD_R, UNLOAD_R])


func _process(_delta: float) -> void:
	if terrain == null or player == null:
		return
	var p := player.global_position
	var tp := terrain.global_position
	var wx := p.x - tp.x
	var wz := p.z - tp.z
	var cix := int(floor(wx / TILE_M))
	var ciz := int(floor(wz / TILE_M))
	var r_load := int(ceil(LOAD_R / TILE_M))
	var want := {}
	for dz in range(-r_load, r_load + 1):
		for dx in range(-r_load, r_load + 1):
			var cx := float((cix + dx) * TILE_M + TILE_M * 0.5)
			var cz := float((ciz + dz) * TILE_M + TILE_M * 0.5)
			if Vector2(cx - wx, cz - wz).length() <= LOAD_R:
				want[Vector2i(cix + dx, ciz + dz)] = true
	# 卸载
	for key in _tiles.keys():
		var d := Vector2((key.x * TILE_M + TILE_M * 0.5) - wx, (key.y * TILE_M + TILE_M * 0.5) - wz)
		if d.length() > UNLOAD_R:
			var node: MeshInstance3D = _tiles[key]
			node.queue_free()
			_tiles.erase(key)
			_level.erase(key)
	# 提交就绪结果
	_mutex.lock()
	var ready := _results.duplicate()
	_results.clear()
	_mutex.unlock()
	for k in ready.keys():
		var parts: PackedStringArray = String(k).split(",")
		var key := Vector2i(int(parts[0]), int(parts[1]))
		var lv := int(parts[2])
		if not want.has(key):
			continue
		if _level.get(key, -1) >= lv:
			continue
		if _tiles.has(key):
			var old: MeshInstance3D = _tiles[key]
			old.queue_free()
		_tiles[key] = _build_tile(key, ready[k], lv)
		_level[key] = lv
		# 2 km 内：粗网格一到位就立即派细网格，不等 0.5 s 批量
		if lv == 0:
			var dnp := Vector2((key.x * TILE_M + TILE_M * 0.5) - wx,
					(key.y * TILE_M + TILE_M * 0.5) - wz).length()
			if dnp <= 2000.0 and not _pending.has(key):
				_schedule(key, 1)
	# 派活：没粗的先派粗；细网格按到玩家距离排序，每 0.5 s 最多派 4 块
	for key in want.keys():
		if int(_level.get(key, -1)) < 0 and not _pending.has(key):
			_schedule(key, 0)
	_refine_t += _delta
	if _refine_t >= 0.5:
		_refine_t = 0.0
		var cand: Array = []
		for key2 in want.keys():
			if int(_level.get(key2, -1)) == 0 and not _pending.has(key2):
				var ddx := float(key2.x * TILE_M + TILE_M * 0.5) - wx
				var ddz := float(key2.y * TILE_M + TILE_M * 0.5) - wz
				cand.append([sqrt(ddx * ddx + ddz * ddz), key2])
		cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		for i in mini(4, cand.size()):
			_schedule(cand[i][1], 1)
	# 位置跟随
	for key in _tiles.keys():
		(_tiles[key] as MeshInstance3D).position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	if _first_screen < 0 and _tiles.size() >= 50:
		_first_screen = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 首屏（粗）52 块：%d ms" % _first_screen)
	# 2 km 内是否已全部细化
	var near_all := true
	for key3 in want.keys():
		var d3 := Vector2((key3.x * TILE_M + TILE_M * 0.5) - wx, (key3.y * TILE_M + TILE_M * 0.5) - wz).length()
		if d3 <= 2000.0 and int(_level.get(key3, -1)) < 1:
			near_all = false
			break
	if near_all and _near_done < 0 and _first_screen >= 0:
		_near_done = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 玩家 2 km 内全部细化：%d ms" % _near_done)
	var fine_n := 0
	for k2 in _level.keys():
		if int(_level[k2]) == 1:
			fine_n += 1
	if _all_fine < 0 and fine_n >= 50:
		_all_fine = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 全部细化到 32 m：%d ms" % _all_fine)
	# 日志
	_stat_t += _delta
	if _stat_t >= 3.0:
		_stat_t = 0.0
		print("[瓦片] 数 %d（细 %d）｜线程 %d｜顶点 %d｜mesh %.1f MB｜平均线程 %.1f ms（%d 块）"
				% [_tiles.size(), fine_n, _threads, _tiles.size() * GRID_F * GRID_F,
				float(_tiles.size() * GRID_F * GRID_F * 16) / 1048576.0,
				_gen_ms / maxf(float(_gen_count), 1.0), _gen_count])


func _schedule(key: Vector2i, lv: int) -> void:
	_pending[key] = lv
	WorkerThreadPool.add_task(Callable(self, "_job").bind(key, lv), false, "tile")


func _job(key: Vector2i, lv: int) -> void:
	var t0 := Time.get_ticks_msec()
	var g: int = GRID_C if lv == 0 else GRID_F
	var hs := _compute(key, g)
	_mutex.lock()
	_results["%d,%d,%d" % [key.x, key.y, lv]] = hs
	_pending.erase(key)
	_gen_ms += float(Time.get_ticks_msec() - t0)
	_gen_count += 1
	_mutex.unlock()


func _compute(key: Vector2i, g: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(g * g)
	var step := TILE_M / float(g - 1)
	var x0 := key.x * TILE_M
	var z0 := key.y * TILE_M
	var coslat := cos(deg_to_rad(LAT0))
	for j in g:
		var lat: float = LAT0 - (z0 + float(j) * step) / 110540.0
		var row := j * g
		for i in g:
			var lon: float = LON0 + (x0 + float(i) * step) / (111320.0 * coslat)
			out[row + i] = TG.height_ll_base(lon, lat, 0.0)
	return out


func _build_tile(key: Vector2i, hs: PackedFloat32Array, lv: int) -> MeshInstance3D:
	var g: int = GRID_C if lv == 0 else GRID_F
	var step := TILE_M / float(g - 1)
	# 1) 主网格顶点
	var verts := PackedVector3Array()
	verts.resize(g * g)
	for j in g:
		for i in g:
			var idx := j * g + i
			verts[idx] = Vector3(float(i) * step, hs[idx], float(j) * step)
	# 2) 索引（相邻四边形两个三角形）
	var idxs := PackedInt32Array()
	idxs.resize((g - 1) * (g - 1) * 6)
	var w := 0
	for j in range(g - 1):
		for i in range(g - 1):
			var a0 := j * g + i
			var b0 := a0 + 1
			var c0 := a0 + g
			var d0 := c0 + 1
			idxs[w] = a0; idxs[w + 1] = c0; idxs[w + 2] = b0
			idxs[w + 3] = b0; idxs[w + 4] = c0; idxs[w + 5] = d0
			w += 6
	# 3) 裙边：左右两侧各一排下压 30 m 的顶点，补三角形盖住接缝
	var n0 := verts.size()
	for j in g:
		verts.append(Vector3(0.0, hs[j * g] - 30.0, float(j) * step))
		verts.append(Vector3(TILE_M, hs[j * g + g - 1] - 30.0, float(j) * step))
	for j in range(g - 1):
		var a1 := n0 + j * 2
		var b1 := a1 + 2
		var a2 := j * g
		var b2 := a2 + g
		idxs.append(a2); idxs.append(b2); idxs.append(a1)
		idxs.append(b2); idxs.append(b1); idxs.append(a1)
		var c1 := a1 + 1
		var d1 := b1 + 1
		var c2 := a2 + g - 1
		var d2 := b2 + g - 1
		idxs.append(c2); idxs.append(c1); idxs.append(d2)
		idxs.append(d2); idxs.append(c1); idxs.append(d1)
	# 4) 提交 mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idxs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.55, 0.55)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	add_child(mi)
	# 5) 碰撞：HeightMapShape3D 用同一份高度数组（与视觉一致）
	var hs3 := HeightMapShape3D.new()
	hs3.map_width = g
	hs3.map_depth = g
	hs3.map_data = hs
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = hs3
	# HeightMapShape3D 以原点为中心、跨度 (g-1) 单位 → 缩放+平移映射到 0..TILE_M
	cs.scale = Vector3(TILE_M / float(g - 1), 1.0, TILE_M / float(g - 1))
	cs.position = Vector3(TILE_M * 0.5, 0.0, TILE_M * 0.5)
	body.add_child(cs)
	body.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	add_child(body)
	return mi

## 碰撞探针：随机 100 点（20 点在瓦片边界 5 m 内）从上往下打射线，
## 与 height_ll_base 比。返回统计字典。
func probe_collision() -> Dictionary:
	var space := get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261213
	var errs: Array = []
	var edge_errs: Array = []
	var over := 0
	for i in 100:
		var is_edge := i < 20
		var wx: float
		var wz: float
		if is_edge:
			# 取一条瓦片边界线附近 ±5 m
			var bix := rng.randi_range(-4, 4)
			var bz := rng.randi_range(-4, 4)
			var along := rng.randf_range(0.0, TILE_M)
			if rng.randf() < 0.5:
				wx = float(bix * TILE_M) + rng.randf_range(-5.0, 5.0)
				wz = float(bz * TILE_M) + along
			else:
				wx = float(bix * TILE_M) + along
				wz = float(bz * TILE_M) + rng.randf_range(-5.0, 5.0)
		else:
			wx = rng.randf_range(-7000.0, 7000.0)
			wz = rng.randf_range(-7000.0, 7000.0)
		var from := Vector3(wx, 3000.0, wz)
		var to := Vector3(wx, -500.0, wz)
		var q := PhysicsRayQueryParameters3D.create(from, to)
		var hit := space.intersect_ray(q)
		var coslat := cos(deg_to_rad(LAT0))
		var lon: float = LON0 + wx / (111320.0 * coslat)
		var lat: float = LAT0 - wz / 110540.0
		var want: float = TG.height_ll_base(lon, lat, 0.0)
		if hit.is_empty():
			errs.append(999.0)
			if is_edge:
				edge_errs.append(999.0)
			over += 1
			continue
		var e := absf(float(hit["position"].y) - want)
		errs.append(e)
		if is_edge:
			edge_errs.append(e)
		if e > 0.3:
			over += 1
	var sum := 0.0
	var mx := 0.0
	for e2 in errs:
		sum += float(e2)
		mx = maxf(mx, float(e2))
	var esum := 0.0
	var emx := 0.0
	for e3 in edge_errs:
		esum += float(e3)
		emx = maxf(emx, float(e3))
	var out := {
		"avg": sum / float(errs.size()),
		"max": mx,
		"over": over,
		"edge_avg": esum / maxf(float(edge_errs.size()), 1.0),
		"edge_max": emx,
		"n": errs.size(),
	}
	print("[碰撞探针] 平均 %.3f m｜最大 %.3f m｜超 0.3 m %d 个｜边界平均 %.3f｜边界最大 %.3f（%d 点）"
			% [out["avg"], out["max"], out["over"], out["edge_avg"], out["edge_max"], out["n"]])
	return out
