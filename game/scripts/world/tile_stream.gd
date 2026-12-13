extends Node3D
## 流式地形·阶段 1 第 1 笔：瓦片管理器骨架（纯色占位）
##
## 2 km 方格瓦片，按 (ix, iz) 索引；玩家 8 km 内加载、12 km 外卸载。
## 世界原点固定为 lon0/lat0（不随玩家 recenter），保证瓦片索引稳定。
## 用法：main.gd 在 --stream=1 时创建并 add_child。

const TILE_M := 2000.0
const LOAD_R := 8000.0
const UNLOAD_R := 12000.0
const LON0 := 108.71
const LAT0 := 34.33
## 每个瓦片在内存里的大致字节数（骨架阶段只有 1 个 quad）
const EST_BYTES_PER_TILE := 64 * 1024

var terrain: Node3D = null
var player: Node3D = null

var _tiles := {}          # Vector2i -> MeshInstance3D
var _gen_ms := 0.0
var _gen_count := 0
var _stat_t := 0.0


func setup(p_terrain: Node3D, p_player: Node3D) -> void:
	terrain = p_terrain
	player = p_player
	print("[瓦片] 管理器就绪：瓦片 %.0f m，加载 %.0f m / 卸载 %.0f m" % [TILE_M, LOAD_R, UNLOAD_R])


func _process(delta: float) -> void:
	if terrain == null or player == null:
		return
	var p := player.global_position
	var tp := terrain.global_position
	# 玩家相对世界原点的本地坐标
	var wx := (p.x - tp.x)
	var wz := (p.z - tp.z)
	var cix := int(floor(wx / TILE_M))
	var ciz := int(floor(wz / TILE_M))
	var r_load := int(ceil(LOAD_R / TILE_M))
	var r_unload := int(ceil(UNLOAD_R / TILE_M))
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
	# 加载
	for key in want.keys():
		if _tiles.has(key):
			# 位置随玩家移动而更新（地形本身 recenter）
			var node: MeshInstance3D = _tiles[key]
			node.position = _tile_pos(key, tp)
			continue
		_tiles[key] = _make_tile(key, tp)

	# 统计日志（每 3 秒一次）
	_stat_t += delta
	if _stat_t >= 3.0:
		_stat_t = 0.0
		var n := _tiles.size()
		print("[瓦片] 数 %d｜内存估算 %.1f MB｜平均生成 %.2f ms（累计 %d 块）"
				% [n, float(n * EST_BYTES_PER_TILE) / 1048576.0,
				_gen_ms / maxf(float(_gen_count), 1.0), _gen_count])


func _tile_pos(key: Vector2i, tp: Vector3) -> Vector3:
	# 瓦片中心在世界原点坐标系下的位置 → 转成相对地形节点的本地坐标
	var wx := key.x * TILE_M + TILE_M * 0.5
	var wz := key.y * TILE_M + TILE_M * 0.5
	return Vector3(wx, 0.0, wz)


func _make_tile(key: Vector2i, tp: Vector3) -> MeshInstance3D:
	var t0 := Time.get_ticks_msec()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(TILE_M, 2.0, TILE_M)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.45, 0.30)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mi.material_override = mat
	mi.mesh = bm
	mi.position = _tile_pos(key, tp)
	# 高度：取瓦片中心的地形高度（骨架阶段只验证加载逻辑）
	var ll := lonlat_of(key)
	var h: float = 0.0
	if terrain != null and terrain.has_method("height_ll"):
		h = float(terrain.height_ll(ll.x, ll.y, 60.0))
	mi.position.y = h
	add_child(mi)
	_gen_ms += float(Time.get_ticks_msec() - t0)
	_gen_count += 1
	return mi


func lonlat_of(key: Vector2i) -> Vector2:
	var wx := key.x * TILE_M + TILE_M * 0.5
	var wz := key.y * TILE_M + TILE_M * 0.5
	return Vector2(LON0 + wx / (111320.0 * cos(deg_to_rad(LAT0))), LAT0 - wz / 110540.0)
