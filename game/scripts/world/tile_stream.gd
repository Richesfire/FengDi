extends Node3D

const TG := preload("res://scripts/world/terrain_gen.gd")
## 流式地形·阶段 1 第 2 笔（第一步）：线程池 + 瓦片高度网格（灰度，无光照）
##
## 32 m 间距、63×63 顶点/块；后台线程只算 height_ll_base 数组；
## 主线程提交 ArrayMesh（纯灰材质，先不带法线）。
## 顶点高度一律由世界经纬度采样 → 相邻瓦片共享边的顶点高度完全相同，天然无裂缝。

const TILE_M := 2000.0
const GRID := 63
const LOAD_R := 8000.0
const UNLOAD_R := 12000.0
const LON0 := 108.71
const LAT0 := 34.33
const EST_BYTES_PER_TILE := 63 * 63 * 16

var terrain: Node3D = null
var player: Node3D = null

var _tiles := {}        # Vector2i -> MeshInstance3D
var _pending := {}      # Vector2i -> task_id
var _results := {}      # Vector2i -> PackedFloat32Array
var _mutex := Mutex.new()
var _gen_ms := 0.0
var _gen_count := 0
var _stat_t := 0.0
var _loading_t0 := 0
var _loading_done := -1


func setup(p_terrain: Node3D, p_player: Node3D) -> void:
	terrain = p_terrain
	player = p_player
	_loading_t0 = Time.get_ticks_msec()
	print("[瓦片] 第2笔：%d×%d 顶点/块，间距 %.1f m｜加载 %.0f / 卸载 %.0f m"
			% [GRID, GRID, TILE_M / float(GRID - 1), LOAD_R, UNLOAD_R])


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
	# 提交就绪的瓦片
	_mutex.lock()
	var ready_keys := _results.keys()
	var snap := {}
	for k in ready_keys:
		snap[k] = _results[k]
		_results.erase(k)
	_mutex.unlock()
	for k in snap.keys():
		if _tiles.has(k):
			continue
		if not want.has(k):
			continue
		_tiles[k] = _build_tile(k, snap[k])
	# 排新任务
	for key in want.keys():
		if _tiles.has(key) or _pending.has(key):
			continue
		_pending[key] = WorkerThreadPool.add_task(
				Callable(self, "_job").bind(key), false, "tile")
	# 位置跟随（地形 recenter 时瓦片跟着走）
	for key in _tiles.keys():
		var node: MeshInstance3D = _tiles[key]
		node.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	if _loading_done < 0 and _tiles.size() >= 50 and _pending.is_empty():
		_loading_done = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 首屏 52 块就绪：%d ms（%d 块）" % [_loading_done, _tiles.size()])
	# 日志
	_stat_t += _delta
	if _stat_t >= 3.0:
		_stat_t = 0.0
		print("[瓦片] 数 %d｜待算 %d｜顶点 %d｜mesh 内存 %.1f MB｜平均线程 %.1f ms（%d 块）"
				% [_tiles.size(), _pending.size(), _tiles.size() * GRID * GRID,
				float(_tiles.size() * EST_BYTES_PER_TILE) / 1048576.0,
				_gen_ms / maxf(float(_gen_count), 1.0), _gen_count])


func _job(key: Vector2i) -> void:
	var t0 := Time.get_ticks_msec()
	var hs := _compute(key)
	_mutex.lock()
	_results[key] = hs
	_mutex.unlock()
	_mutex.lock()
	_pending.erase(key)
	_gen_ms += float(Time.get_ticks_msec() - t0)
	_gen_count += 1
	_mutex.unlock()


func _compute(key: Vector2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(GRID * GRID)
	var step := TILE_M / float(GRID - 1)
	var x0 := key.x * TILE_M
	var z0 := key.y * TILE_M
	# 预取：高度只由世界经纬度决定（去 LOD 化后与网格密度无关）
	var coslat := cos(deg_to_rad(LAT0))
	for j in GRID:
		var wz := z0 + float(j) * step
		var lat: float = LAT0 - wz / 110540.0
		for i in GRID:
			var wx := x0 + float(i) * step
			var lon: float = LON0 + wx / (111320.0 * coslat)
			out[j * GRID + i] = TG.height_ll_base(lon, lat, 0.0)
	return out


func _build_tile(key: Vector2i, hs: PackedFloat32Array) -> MeshInstance3D:
	var step := TILE_M / float(GRID - 1)
	var verts := PackedVector3Array()
	verts.resize(GRID * GRID)
	for j in GRID:
		for i in GRID:
			var idx := j * GRID + i
			verts[idx] = Vector3(float(i) * step, hs[idx], float(j) * step)
	var idxs := PackedInt32Array()
	idxs.resize((GRID - 1) * (GRID - 1) * 6)
	var w := 0
	for j in range(GRID - 1):
		for i in range(GRID - 1):
			var a := j * GRID + i
			var b := a + 1
			var c := a + GRID
			var d := c + 1
			idxs[w] = a; idxs[w + 1] = c; idxs[w + 2] = b
			idxs[w + 3] = b; idxs[w + 4] = c; idxs[w + 5] = d
			w += 6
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
	mat.vertex_color_use_as_albedo = false
	mi.material_override = mat
	mi.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	add_child(mi)
	return mi
