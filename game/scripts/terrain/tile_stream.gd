extends Node3D
## 玩家附近用细网格，远处保留粗网格与碰撞。精度切换按到地块边界的距离判断。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const TILE_M := Grid.TILE_M
const GRID_C := Grid.COARSE
const GRID_F := Grid.FINE
const Detail := preload("res://scripts/terrain/ground_detail.gd")
const LOAD_R := 8000.0
const UNLOAD_R := 12000.0
const Join := preload("res://scripts/terrain/terrain_transition.gd")
var _join: Join
var observer: Variant = null # 灵魂观察的目标世界坐标，不跟随动画骨架的临时相机变换
var _horizon: MeshInstance3D
var _horizon_center := Vector2i.ZERO
var _horizon_busy := false
var _horizon_result := []
var _mask_dirty := false
const Ecology := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
var _grass: RefCounted
var _trees := {}
var _canopy := preload("res://scripts/terrain/ecology/terrain_canopy.gd").new()
const CanopyShade := preload("res://scripts/terrain/ecology/canopy_shade.gd")
var _shade: CanopyShade
var _rock_mat: ShaderMaterial
var _leaf_mat: ShaderMaterial
var _rock_faces := {}
var _plant_ready: Array = []
var _plant_queue: Array[Vector2i] = []
var _plant_progress := {}
var _peak_install_us := 0
var _peak_plant_us := 0
var _ground: ShaderMaterial
var _origin := Vector2.ZERO
var _generation := 0

var terrain: Node3D = null
var player: Node3D = null

var _tiles := {}        # Vector2i -> MeshInstance3D
var _level := {}        # Vector2i -> 当前网格级别（0 粗 / 1 细）
var _bodies := {}       # Vector2i -> StaticBody3D
var _pending := {}      # Vector2i -> 已派的任务级数
var _results := {}      # tile key -> [generation, level, heights]
var _rims := {}
var _samples := {}     # 地貌与跨块群落的公共采样格
var _surfaces := {}    # 当前渲染、碰撞、树根、石块及角色使用的实际高度
var _mutex := Mutex.new()
var _jobs: Array[int] = []
var _gen_ms := 0.0
var _gen_count := 0
var _threads := 0
var _stat_t := 0.0
var _coarse := {}  # 仅细地块保留降级用的采样
var _loading_t0 := 0
var _first_screen := -1
var _near_done := -1


func _bind_rocks() -> void:
	var crag := preload("res://scripts/terrain/ecology/outcrop_mesh.gd")
	for i in crag.SOLID_COUNT:
		var mesh := crag.make(i)
		_trees[Ecology.ROCK+i] = mesh
		_rock_faces[Ecology.ROCK+i] = mesh.get_faces()
	_trees[Ecology.GRAVEL] = [crag.make(6),crag.make(7)]


func setup(p_terrain: Node3D, p_player: Node3D, spawn: Vector3) -> void:
	terrain = p_terrain
	player = p_player
	_threads = OS.get_processor_count()
	# 主线程先完成所有惰性初始化（DEM / 山体 / 置换贴图 / 编号图），
	# 否则每个工作线程都会各自触发一次 ensure_loaded → 并发建表（日志刷屏且极慢）
	TG.ensure_loaded()
	TG._tl("warm")     # 主线程先创建线程本地缓存设施（含 mutex），避免工作线程懒初始化竞态
	TG._ensure_grade()
	TG._ensure_towns()
	TG.prepare_relief()
	if not OS.get_cmdline_user_args().has("--noveg"):
		_grass = preload("res://scripts/terrain/ecology/terrain_grass.gd").new()
		if DisplayServer.get_name() != "headless":
			_shade = CanopyShade.new()
		_canopy.setup(terrain._load_tree_assets(_canopy.forms))
		_leaf_mat = ShaderMaterial.new()
		_leaf_mat.shader = preload("res://shaders/stream_foliage.gdshader")
		_leaf_mat.set_shader_parameter("leaf_tex", terrain._tree_mat().albedo_texture)
		_rock_mat = ShaderMaterial.new()
		_rock_mat.shader = preload("res://shaders/outcrop.gdshader")
		_bind_rocks()
		# 通过明确的资源名绑定，避免添加新品种后改变已有群落的编号。
		var assets := {203:"shrub_jingtiao",206:"shrub_ningtiao",207:"shrub_shaji",208:"shrub_shaliu"}
		for id in assets:
			var path := "res://assets/trees/%s.glb" % assets[id]
			if ResourceLoader.exists(path):
				var src := (load(path) as PackedScene).instantiate()
				var node: MeshInstance3D = terrain._find_mesh_node(src)
				if node and node.mesh:
					_trees[id] = node.mesh
				src.free()
	reset_region(spawn)
	print("[瓦片] 两级：粗 %d×%d（%.0f m）→ 细 %d×%d（%.1f m）｜线程 %d｜加载 %.0f / 卸载 %.0f m"
			% [GRID_C, GRID_C, TILE_M / float(GRID_C - 1),
			Grid.DENSE, Grid.DENSE, TILE_M / float(Grid.DENSE - 1), _threads, LOAD_R, UNLOAD_R])


func reset_region(spawn: Vector3) -> void:
	_ground = terrain._mat()
	if _shade:
		_shade.bind(_ground)
	if _rock_mat:
		_rock_mat.set_shader_parameter("stone_tex",_ground.get_shader_parameter("ground_atlas"))
		_rock_mat.set_shader_parameter("stone_normal",_ground.get_shader_parameter("ground_normal"))
		_rock_mat.set_shader_parameter("noise_tex",_ground.get_shader_parameter("erosion_field"))
	_origin = Vector2(terrain.center_lon, terrain.center_lat)
	if _grass:
		_grass.reset(terrain,_origin)
	global_position = terrain.global_position
	_generation += 1
	if is_instance_valid(_horizon):
		_horizon.queue_free()
		_horizon = null
		_join = null
	for key in _tiles.keys():
		_remove_tile(key)
	_pending.clear()
	_plant_queue.clear()
	_loading_t0 = Time.get_ticks_msec()
	_first_screen = -1
	_near_done = -1
	# A spawn can be on a tile corner. Prime both sides so the player and
	# nearby horse have collision on their first physics step.
	var local := spawn - global_position
	var low := _tile_key(local.x - 8.0, local.z - 8.0)
	var high := _tile_key(local.x + 8.0, local.z + 8.0)
	for iz in range(low.y, high.y + 1):
		for ix in range(low.x, high.x + 1):
			var key := Vector2i(ix, iz)
			_install_tile(key, 1, _prepare(key,1,_origin))
	print("[瓦片] 地区 %.3f, %.3f｜出生碰撞 %d 块" % [_origin.x, _origin.y, _tiles.size()])


func _tile_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / TILE_M), floori(z / TILE_M))


func _remove_tile(key: Vector2i) -> void:
	var mesh: MeshInstance3D = _tiles[key]
	var body: StaticBody3D = _bodies[key]
	remove_child(mesh)
	remove_child(body)
	mesh.queue_free()
	body.queue_free()
	_mask_dirty = true
	_tiles.erase(key)
	_bodies.erase(key)
	_level.erase(key)
	_samples.erase(key)
	_surfaces.erase(key)
	_rims.erase(key)
	_coarse.erase(key)
	_plant_queue.erase(key)
	_plant_progress.erase(key)
	_canopy.remove_tile(key)
	if _shade:
		_shade.remove_tile(key)


func _install_tile(key: Vector2i, level: int, data: Array) -> void:
	var install_start := Time.get_ticks_usec()
	var upgrading: bool = level==1 and _level.get(key,-1)==0
	var heights: PackedFloat32Array = data[0]
	if _tiles.has(key):
		_remove_tile(key)
	if level == 1:
		_coarse[key] = Grid.coarse_copy(heights, data[1], data[2])
		_coarse[key].append(data[3])
	_rims[key] = data[3]
	var prepared: Array = data[4] if data.size() > 4 else Grid.prepare_mesh(heights, data[1], data[2], data[3])
	_tiles[key] = _build_tile(key, level, prepared)
	_mask_dirty = true
	_level[key] = level
	_samples[key] = heights
	_surfaces[key] = data[5] if data.size()>5 else heights
	if upgrading and is_instance_valid(player):
		# 远跳可能先在粗地面着地。替换碰撞时抬起被新地面埋住的脚，避免卡在高度场背面。
		if player is CharacterBody3D and not player.get("riding"):
			_clear_raised_floor(player,key)
		for horse in get_tree().get_nodes_in_group("horse"):
			if horse is CharacterBody3D:
				_clear_raised_floor(horse,key)
	if level == 1 and not _trees.is_empty():
		_plant_queue.append(key)
		var tag: int = _tiles[key].get_instance_id()
		_jobs.append(WorkerThreadPool.add_task(_plant_job.bind(key,tag,_origin,heights,_surfaces[key]),false,"grove"))
	_peak_install_us = maxi(_peak_install_us, Time.get_ticks_usec() - install_start)


func _clear_raised_floor(body: CharacterBody3D, key: Vector2i) -> void:
	var p := body.global_position
	if _tile_key(p.x-global_position.x,p.z-global_position.z)!=key:
		return
	var height := surface_y(p.x,p.z)
	if not is_finite(height) or p.y>=height:
		return
	p.y = height+.035
	body.global_position = p
	body.velocity.y = maxf(0.0,body.velocity.y)


## 相同三角面上的高度。没有已加载地块时返回 NAN。
func walk_y(x: float, z: float) -> float:
	var ll := TG.lonlat_of(x - global_position.x, z - global_position.z, _origin.x, _origin.y)
	var plat := preload("res://scripts/settlements/city.gd").platform_at(ll.x, ll.y)
	var y := surface_y(x, z)
	return y if plat.is_empty() else maxf(y, float(plat["h"]))


func surface_y(world_x: float, world_z: float) -> float:
	var x := world_x - global_position.x
	var z := world_z - global_position.z
	var key := _tile_key(x, z)
	if not _surfaces.has(key):
		return NAN
	return global_position.y+Grid.face(_surfaces[key],x-key.x*TILE_M,z-key.y*TILE_M).x


func _process(_delta: float) -> void:
	_join_completed_jobs()
	if terrain == null or player == null:
		return
	var p: Vector3 = observer if observer != null else player.global_position
	var tp := terrain.global_position
	var body_local := player.global_position-tp
	var body := Vector2(body_local.x,body_local.z)
	var wx := p.x - tp.x
	var wz := p.z - tp.z
	var cix := int(floor(wx / TILE_M))
	var ciz := int(floor(wz / TILE_M))
	var focus := Vector2(wx, wz)
	var foci := [focus,body] if observer != null and focus.distance_squared_to(body)>1.0 else [focus]
	var r_load := ceili(LOAD_R / TILE_M)
	var want := {}
	var requests := []
	var drop: Variant = null
	var farthest := -1.0
	for key: Vector2i in _tiles.keys():
		var center := (Vector2(key)+Vector2.ONE*0.5)*TILE_M
		var offset := center-focus
		if center.distance_squared_to(body)<offset.length_squared():
			offset = center-body
		var dist := offset.length_squared()
		if dist > UNLOAD_R * UNLOAD_R:
			_remove_tile(key)
		elif _level[key] == 1 and dist > farthest and Grid.detail_level(offset, 1) == 0:
			drop = key
			farthest = dist
	# 降级最多一块，保留两块安装预算给前方的地面。
	if drop != null:
		_install_tile(drop, 0, _coarse[drop])
	# 灵魂相机与肉身各自维持驻留，重叠处只派发一次。返回身体无需重建脚下碰撞。
	var distances := {}
	for area: Vector2 in foci:
		var home := _tile_key(area.x,area.y)
		for dz in range(-r_load,r_load+1):
			for dx in range(-r_load,r_load+1):
				var key := home+Vector2i(dx,dz)
				var offset := (Vector2(key)+Vector2.ONE*0.5)*TILE_M-area
				var dist := offset.length_squared()
				if dist > LOAD_R*LOAD_R:
					continue
				var target := Grid.detail_level(offset,int(_level.get(key,-1)))
				want[key] = maxi(target,int(want.get(key,0)))
				distances[key] = minf(dist,float(distances.get(key,INF)))
	for key: Vector2i in want:
		var installed := int(_level.get(key,-1))
		if installed < int(want[key]) and not _pending.has(key):
			var dist: float = distances[key]
			var urgent := dist <= 1700.0*1700.0
			var next_level := int(want[key]) if installed >= 0 or urgent else 0
			var priority := dist if installed < 0 or urgent else dist+LOAD_R*LOAD_R
			requests.append([priority,key,next_level])

	_mutex.lock()
	var ready := []
	for id in _results.keys():
		ready.append(_results[id])
		_results.erase(id)
		if ready.size() >= (2 if drop != null else 3):
			break
	_mutex.unlock()
	for result: Array in ready:
		if int(result[2]) != _generation:
			continue
		var key: Vector2i = result[0]
		var lv: int = result[1]
		_pending.erase(key)
		# 骑行过程中目标可能已变。迟到的细网格不再盖回远处，粗网格可先补缺。
		if not want.has(key) or lv > int(want[key]) or int(_level.get(key, -1)) >= lv:
			continue
		_install_tile(key, lv, result[3])

	# 就近派发，限制在途工作量，快速旅行后不会排在整圈旧任务之后。
	var slots := clampi(_threads - 2, 2, 16) - _pending.size()
	if slots > 0 and not requests.is_empty():
		requests.sort_custom(func(a, b): return a[0] < b[0])
		for i in mini(slots, requests.size()):
			_schedule(requests[i][1], requests[i][2])
	if _first_screen < 0 and want.keys().all(func(k): return _tiles.has(k)):
		_first_screen = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 首屏覆盖完成：%d ms" % _first_screen)
	if _near_done < 0 and _first_screen >= 0 and want.keys().all(func(k): return _level.get(k, -1) >= want[k]):
		_near_done = Time.get_ticks_msec() - _loading_t0
		print("[瓦片] 近处精算、远处覆盖完成：%d ms" % _near_done)
	terrain.update_stream_water(focus)
	terrain.update_wake(player, _delta)
	if _grass:
		_grass.update(self,focus,p.y,terrain.visual_detail)
		_canopy.update(focus)
	_update_horizon(Vector2i(cix, ciz))
	_mutex.lock()
	var ready_plants := _plant_ready
	_plant_ready = []
	_mutex.unlock()
	for result: Array in ready_plants:
		var key: Vector2i = result[2]
		if _tiles.has(key) and _tiles[key].get_instance_id() == result[0]:
			_plant_progress[key] = result[1]
			if _shade:
				_shade.add_tile(key,_tiles[key],result[3])
	if _shade:
		_shade.flush_one()
	if not _plant_queue.is_empty():
		var next := _plant_queue[0]
		for k in _plant_queue:
			if _plant_progress.has(k):
				next = k
				break
		var plant_start := Time.get_ticks_usec()
		if _level.get(next, -1) != 1 or _plant_step(next, plant_start + 1200):
			_plant_queue.erase(next)
			_plant_progress.erase(next)
		_peak_plant_us = maxi(_peak_plant_us, Time.get_ticks_usec() - plant_start)
	_stat_t += _delta
	if _stat_t >= 3.0:
		_stat_t = 0.0
		var fine_n := _level.values().count(1)
		var points := fine_n * Grid.DENSE * Grid.DENSE + (_level.size() - fine_n) * GRID_C * GRID_C
		_mutex.lock()
		var count := _gen_count
		var avg := _gen_ms / maxf(float(count), 1.0)
		_mutex.unlock()
		print("[瓦片] 数 %d（细 %d）｜地表采样 %d｜在途 %d｜平均生成 %.1f ms（%d 块）"
				% [_level.size(), fine_n, points, _pending.size(), avg, count])


func _schedule(key: Vector2i, lv: int) -> void:
	_pending[key] = lv
	var task := WorkerThreadPool.add_task(Callable(self, "_job").bind(key, lv, _generation, _origin), false, "tile")
	_jobs.append(task)


func _join_completed_jobs() -> void:
	for i in range(_jobs.size() - 1, -1, -1):
		var task := _jobs[i]
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_jobs.remove_at(i)


func _exit_tree() -> void:
	# Tasks use this node's result mutex and must finish before the node is freed.
	for task in _jobs:
		WorkerThreadPool.wait_for_task_completion(task)
	_jobs.clear()


func _job(key: Vector2i, lv: int, generation: int, origin: Vector2) -> void:
	var t0 := Time.get_ticks_msec()
	var hs := _prepare(key,lv,origin)
	_mutex.lock()
	_results[Vector3i(key.x, key.y, generation)] = [key, lv, generation, hs]
	_gen_ms += float(Time.get_ticks_msec() - t0)
	_gen_count += 1
	_mutex.unlock()


func _prepare(key: Vector2i, lv: int, origin: Vector2) -> Array:
	var dry := PackedFloat32Array()
	if lv==1:
		dry.resize(GRID_F*GRID_F)
	var base := _compute(key,GRID_F if lv==1 else GRID_C,origin,dry)
	var mesh := Detail.refine(base,origin,key,dry) if lv==1 else base
	base.append(Grid.prepare_mesh(mesh[0],mesh[1],mesh[2],mesh[3]))
	base.append(mesh[0])
	return base


## 只在近海低地查探相邻的底图。由地貌小格共享，切换显示精度不改变海滩。
## 不使用开挖过的河床作海域判据，吐鲁番等内陆负高程仍保留陆地材质。
static func coast_at(lon: float, lat: float, h: float) -> float:
	if h>6.0 or TG._in_deep_basin(lon,lat):
		return 0.0
	if TG.dem_at(lon,lat)<0.0:
		return 1.0
	var east := .0011/maxf(cos(deg_to_rad(lat)),.2)
	if TG.dem_at(lon+east,lat)<0. or TG.dem_at(lon-east,lat)<0. \
			or TG.dem_at(lon,lat+.0011)<0. or TG.dem_at(lon,lat-.0011)<0.:
		return .68
	return 0.0


func _compute(key: Vector2i, g: int, origin: Vector2, dry := PackedFloat32Array()) -> Array:
	var colors := PackedColorArray()
	colors.resize(g * g)
	var banks := PackedFloat32Array()
	banks.resize(g*g)
	var palette := {}
	var out := PackedFloat32Array()
	out.resize(g * g)
	var step := TILE_M / float(g - 1)
	var x0 := key.x * TILE_M
	var z0 := key.y * TILE_M
	var lon_m := 111320.0 * cos(deg_to_rad(origin.y))
	for j in g:
		var lat: float = origin.y - (z0 + float(j) * step) / 110540.0
		var row := j * g
		for i in g:
			var lon: float = origin.x + (x0 + float(i) * step) / lon_m
			var river := TG.RiverSurface.profile(lon,lat)
			out[row+i] = TG.carved_height(lon,lat,river,dry,row+i if not dry.is_empty() else -1)
			if river.y>0.0 and river.x<river.y+185.0 and TG.city_blend(lon,lat).x<0.02:
				var d := river.x-TG.RiverSurface.bank_radius(lon,lat,river.y)
				banks[row+i] = 1.0-smoothstep(0.0,150.0,d)
			var cell := Vector2i(roundi(lon * 800), roundi(lat * 800))
			if not palette.has(cell):
				var x := cell.x / 800.0
				var y := cell.y / 800.0
				var h := TG.base_height(x, y)
				var biome := TG.biome_at(x,y,h)
				# 红通道存相对河面高度，绿通道存陆地权重，海岸由着色器按实际高程收窄。
				var color := Color(1.,1.-coast_at(x,y,h),0.,1.)
				# 蓝通道留给林下地色，和群落共用大尺度林窗。
				var grove := 0.65*TG._vnoise(x*285.0,y*335.0,2941)+0.35*TG._vnoise(x*1010.0,y*1200.0,7842)
				color.b = smoothstep(0.32,0.71,grove)*clampf(TG.tree_density(biome)*2.65,0.0,1.0)
				color.a = (TG.landform_kind(x, y, h) + 32 * TG.landform_material(x, y)) / 128.0
				palette[cell] = color
			colors[row + i] = palette[cell]
			# 岸带红通道编码通行面到水面的高度差（±8 m），留出水渍与潮湿泥沙的窄带。
			# 远离水体时固定为干地，不参与几何、碰撞或植被选址。
			var wet_height := clampf(.5+(out[row+i]-river.z)/16.,0.,1.) if banks[row+i]>.01 else 1.
			colors[row+i].r = wet_height
	if g == GRID_F:
		Grid.lock_edges(out)
	var rim := Grid.rim_normals(out, func(x: float, z: float) -> float:
		var lon := origin.x + (x0+x)/lon_m
		var lat := origin.y - (z0+z)/110540.0
		return TG.height_ll(lon,lat,0.0))
	return [out,colors,banks,rim]


func _build_tile(key: Vector2i, lv: int, prepared: Array) -> MeshInstance3D:
	var g: int = GRID_C if lv == 0 else Grid.DENSE
	var step := TILE_M / float(g - 1)
	var arr: Array = prepared[0]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.layers |= preload("res://scripts/world/contact_shade.gd").GROUND
	mi.material_override = _ground
	mi.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	add_child(mi)
	if prepared[2]:
		terrain.stream_sea(mi, arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_INDEX].slice(0, prepared[3]))
	# 5) 碰撞：HeightMapShape3D 用同一份高度数组（与视觉一致）
	var hs3 := HeightMapShape3D.new()
	hs3.map_width = g
	hs3.map_depth = g
	# 物理形状三个轴使用相同比例。预除高度以保留世界空间的 Y 值。
	hs3.map_data = prepared[1]
	var body := StaticBody3D.new()
	body.collision_layer |= 1 << 28
	var cs := CollisionShape3D.new()
	cs.shape = hs3
	# HeightMapShape3D 以原点为中心、跨度 (g-1) 单位 → 缩放+平移映射到 0..TILE_M
	cs.scale = Vector3.ONE * step
	cs.position = Vector3(TILE_M * 0.5, 0.0, TILE_M * 0.5)
	body.add_child(cs)
	body.position = Vector3(key.x * TILE_M, 0.0, key.y * TILE_M)
	add_child(body)
	_bodies[key] = body
	return mi

## 碰撞探针：随机 100 点（20 点在瓦片边界 5 m 内）从上往下打射线，
## 与已加载的可见三角面对比，分别统计未加载和未命中的点。
func probe_collision() -> Dictionary:
	var seams := Grid.inspect(_surfaces)
	print("[地块接缝] 相邻 %d 对，混合精度 %d 对，最大高差 %.6f m" % [seams.pairs, seams.mixed, seams.peak])
	var focus := player.global_position - terrain.global_position
	var home := _tile_key(focus.x, focus.z)
	var space := get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261213
	var errs: Array = []
	var edge_errs: Array = []
	var over := 0
	var missing := 0
	var not_loaded := 0
	for i in 100:
		var is_edge := i < 20
		var wx: float
		var wz: float
		if is_edge:
			# 取一条瓦片边界线附近 ±5 m
			var bix := home.x + rng.randi_range(-1, 1)
			var bz := home.y + rng.randi_range(-1, 1)
			var along := rng.randf_range(0.0, TILE_M)
			if rng.randf() < 0.5:
				wx = float(bix * TILE_M) + rng.randf_range(-5.0, 5.0)
				wz = float(bz * TILE_M) + along
			else:
				wx = float(bix * TILE_M) + along
				wz = float(bz * TILE_M) + rng.randf_range(-5.0, 5.0)
		else:
			# 只在已加载的 8 km 圆内取点（方框四角在圆外，会打空）
			var ang := rng.randf_range(0.0, TAU)
			var rad := sqrt(rng.randf()) * 6500.0
			wx = focus.x + cos(ang) * rad
			wz = focus.z + sin(ang) * rad
		var off := terrain.global_position
		var want := surface_y(off.x + wx, off.z + wz)
		if is_nan(want):
			not_loaded += 1
			continue
		var from := Vector3(off.x + wx, want + 100.0, off.z + wz)
		var to := Vector3(off.x + wx, want - 100.0, off.z + wz)
		var q := PhysicsRayQueryParameters3D.create(from, to, 1 << 28)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit["collider"] != _bodies[_tile_key(wx, wz)]:
			missing += 1
			continue
		if i < 5:
			print("[碰撞明细] 请求(%.0f,%.0f) 期望 %.1f 命中(%.1f,%.1f,%.1f) 差 %.1f"
					% [wx, wz, want, float(hit["position"].x) - off.x, float(hit["position"].y),
					float(hit["position"].z) - off.z, float(hit["position"].y) - want])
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
		"seams": seams,
		"avg": sum / maxf(float(errs.size()), 1.0),
		"max": mx,
		"over": over,
		"edge_avg": esum / maxf(float(edge_errs.size()), 1.0),
		"edge_max": emx,
		"n": errs.size(),
		"missing": missing,
		"not_loaded": not_loaded,
	}
	print("[碰撞探针] 平均 %.3f m｜最大 %.3f m｜超 0.3 m %d 个｜边界平均 %.3f｜边界最大 %.3f（命中 %d，未命中 %d，未加载 %d）"
			% [out["avg"], out["max"], out["over"], out["edge_avg"], out["edge_max"], out["n"], missing, not_loaded])
	return out

# 远景只参与绘制。近景安装后按实际地块挖孔，换区时丢弃旧任务。
func _update_horizon(center: Vector2i) -> void:
	_mutex.lock()
	var result := _horizon_result
	_horizon_result = []
	_mutex.unlock()
	if not result.is_empty():
		_horizon_busy = false
		if result[0] == _generation:
			_horizon_center = result[1]
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result[2])
			if _horizon != null:
				_horizon.queue_free()
			_horizon = MeshInstance3D.new()
			_horizon.mesh = mesh
			_horizon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://shaders/stream_horizon.gdshader")
			mat.set_shader_parameter("anchor", Vector2(_horizon_center) * TILE_M)
			for param in ["geographic_offset","east_scale","veg_center","weather_field"]:
				mat.set_shader_parameter(param,_ground.get_shader_parameter(param))
			mat.set_shader_parameter("world_color", _ground.get_shader_parameter("world_color"))
			mat.set_shader_parameter("snow_line", _ground.get_shader_parameter("snow_line"))
			_horizon.material_override = mat
			add_child(_horizon)
			_join = Join.new()
			_join.setup(result[3],result[2],_horizon_center,mat,_surfaces,_rims)
			_mask_dirty = true
			print("[远山] 覆盖半径 104 km，中心 ", _horizon_center)
	if not _horizon_busy and (_horizon == null or center.distance_to(_horizon_center) >= 5.0):
		_horizon_busy = true
		_jobs.append(WorkerThreadPool.add_task(_make_horizon.bind(_generation, center, _origin)))
	if _mask_dirty and _horizon != null:
		var mask := Image.create(128, 128, false, Image.FORMAT_R8)
		for key: Vector2i in _tiles:
			var pixel := key - _horizon_center + Vector2i(64, 64)
			if Rect2i(0, 0, 128, 128).has_point(pixel):
				mask.set_pixelv(pixel, Color.WHITE)
		_join.sync(_horizon,mask)
		(_horizon.material_override as ShaderMaterial).set_shader_parameter("loaded", ImageTexture.create_from_image(mask))
		_mask_dirty = false


func _make_horizon(generation: int, center: Vector2i, origin: Vector2) -> void:
	var axis := PackedInt32Array([0])
	var r := 0
	while r < 104000:
		r += 500 if r < 20000 else (1000 if r < 46000 else 2000)
		axis.append(r)
		axis.insert(0, -r)
	var g := axis.size()
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for j in g:
		var z := center.y * TILE_M + axis[j]
		for i in g:
			var x := center.x * TILE_M + axis[i]
			var ll := TG.lonlat_of(x, z, origin.x, origin.y)
			var h := TG.base_height(ll.x, ll.y)
			vertices.append(Vector3(x, h, z))
			# 远山只需要海陆资格。吐鲁番等负海拔盆地保留地表，海岸以插值高程裁分。
			colors.append(Color(0.,0.,0.,0. if TG._in_deep_basin(ll.x,ll.y) else 1.))
			if i + 1 < g and j + 1 < g:
				var a := j * g + i
				indices.append_array(PackedInt32Array([a,a+1,a+g,a+1,a+g+1,a+g]))
	for j in g:
		for i in g:
			var dx := vertices[j*g+mini(i+1,g-1)] - vertices[j*g+maxi(i-1,0)]
			var dz := vertices[mini(j+1,g-1)*g+i] - vertices[maxi(j-1,0)*g+i]
			normals.append(dz.cross(dx).normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	_mutex.lock()
	_horizon_result = [generation, center, arrays, axis]
	_mutex.unlock()


func _plant_job(key: Vector2i,tag: int,origin: Vector2,hs: PackedFloat32Array,surface: PackedFloat32Array) -> void:
	var batches := Ecology.new().generate(key,origin,hs,surface)
	var shade := CanopyShade.bake(batches) if _shade else {}
	_mutex.lock()
	_plant_ready.append([tag,batches,key,shade])
	_mutex.unlock()


func _plant_step(key: Vector2i, deadline: int) -> bool:
	if not _plant_progress.has(key):
		return false
	var tile: MeshInstance3D = _tiles[key]
	var batches: Dictionary = _plant_progress[key]
	for group: Vector2i in batches.keys():
		var batch: Array = batches[group]
		batches.erase(group)
		var kind := group.x
		if kind<Ecology.ROCK:
			_canopy.add_batch(tile,key,group,batch,_leaf_mat)
			if Time.get_ticks_usec()>=deadline:
				break
			continue
		if not _trees.has(kind):
			continue
		var stone := kind>=Ecology.ROCK and kind<Ecology.SHRUB
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		var gravel := kind==Ecology.GRAVEL
		mm.mesh = _trees[kind][group.y/4] if gravel else _trees[kind]
		mm.instance_count = batch[0].size()
		var faces := PackedVector3Array()
		for i in mm.instance_count:
			var xf: Transform3D = batch[0][i]
			mm.set_instance_transform(i,xf)
			mm.set_instance_custom_data(i,batch[1][i])
			if _rock_faces.has(kind):
				var raw: PackedVector3Array = _rock_faces[kind]
				faces.append_array(xf*raw)
		var node := MultiMeshInstance3D.new()
		node.name = ("Outcrop" if stone else "Shrub")+str(group.x)+"_"+str(group.y)
		node.multimesh = mm
		node.material_override = _rock_mat if stone else _leaf_mat
		node.visibility_range_end = 980.0 if gravel else (2750.0 if stone else 1020.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if stone and not gravel else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tile.add_child(node)
		if not faces.is_empty():
			# 大岩体与可见模型用相同三角面，独立于地面探针层，随所属地块释放。
			var body := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(faces)
			cs.shape = shape
			body.add_child(cs)
			tile.add_child(body)
		if Time.get_ticks_usec()>=deadline:
			break
	return batches.is_empty()
