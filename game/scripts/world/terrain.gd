extends Node3D

const GP := preload("res://scripts/core/game_paths.gd")
## 地形：极坐标 Clipmap + 最终地形（底图 + 山体特征 + 细节噪声）
## 所有高度都向 terrain_gen.gd 取，渲染/碰撞/植被/小地图是同一套数据。

const TG := preload("res://scripts/world/terrain_gen.gd")
const LandformDb := preload("res://scripts/world/landform_db.gd")
const BiomeLib := preload("res://scripts/world/biome_library.gd")

const N_THETA := 160
const R_MIN := 6.0
const R_MAX := 90000.0
const Q := 1.062
const COLLIDE_R := 5000.0

const DEM2K_W := 16384
const DEM2K_H := 8192
const DEM_W := 4096
const DEM_H := 2048

var _mesh: MeshInstance3D
var _body: StaticBody3D
var _veg: Node3D
var _city_root: Node3D
const RiverSurface := preload("res://scripts/world/river_surface.gd")

var _water: MeshInstance3D
var _river_job := -1
var _river_focus := Vector2.ZERO
var _river_target := Vector2.ZERO
var _river_build := -1
var _river_output := []
var _mat_cache: ShaderMaterial
var _palace_tex: ImageTexture
var _market_tex: ImageTexture
var _road_tex: ImageTexture
var _mask_tex: ImageTexture
var _mask_rect := Vector4(0, 0, 0, 0)
var _pal_rect := Vector4(0, 0, 0, 0)
var _gate_rects: Array = []          # 四个城门洞 + 引道的石板铺装范围（Vector4: xz 中心, zw 半宽/半深）
var _sync_tick := 0
var _sync_logged := false
var _mask_dirty := false        # 刚清过遮罩：要再走一遍材质把旧 uniform 抹掉
var build_seq := 0              # terrain.build() 的序号：城遮罩带着它，晚到的旧遮罩会被丢弃
var _mask_seq := -1             # 当前这份遮罩属于哪一次 build
var _nrm_cache: ImageTexture
var _road_blocks: Array = []
var _road_markets: Array = []

var _far_color_tex: ImageTexture = null
var center_lon := 113.72
var center_lat := 36.00


func _ready() -> void:
	TG.ensure_loaded()

# ---------------- 地形真源 ----------------

func dem_at(lon: float, lat: float) -> float:
	TG.ensure_loaded()
	return TG.dem_at(lon, lat)


func lonlat_of(x: float, z: float) -> Vector2:
	return TG.lonlat_of(x, z, center_lon, center_lat)


## 顶点间距（米）：角度间距与径向间距取大者，用来决定细节噪声何时淡出，
## 避免远处出现采样混叠（不是“只在 6km 内有细节”的硬截断）。
func spacing_at(r: float) -> float:
	return maxf(r * TAU / float(N_THETA), r * (Q - 1.0))


func height_xyz(x: float, z: float, spacing: float = -1.0) -> float:
	var ll := lonlat_of(x, z)
	if spacing < 0.0:
		spacing = spacing_at(sqrt(x * x + z * z))
	return TG.height_ll(ll.x, ll.y, spacing)


# ---------------- 分类取样：固定世界网格 ----------------
## 分类（地貌/材质/群区）与「第二套贴图」一律按 60 m 世界格取。
## 以前按**顶点**取（相邻顶点 60 m 内就沿用上一个的分类），取样密度随半径变：
## 粗环上相邻顶点常常跨类别 → wgt 饱和成 1 → 整套贴图切成第二套 → 远看一圈圆盘边界
## （用户 2026-12-12 报的「等宽平行带」；22dc12a 当时只是把这条带抹宽，没治源头）。
## 改成世界格后：任何半径、任何网格密度，同一个格里的顶点分类完全相同。
const CLASS_CELL := 120.0         # 格边长（米）：分类底图本身是 2.4 km 一级，60 m 太细且更慢
var _cg := {}                     # Vector2i -> [pid_lo, pid_hi, weight_raw, weight_平滑后(-1=未算)]
var _cg_base := {}                # Vector2i -> [pid, 底图高程]（只算本格，供邻格查询）
var _cg_col := {}                 # Vector2i -> 群区色（顶点循环用，惰性算）


## 顶点所在的固定世界格（用赤道尺度换算成"米"，与地形中心无关，换区域也不动）
func _cg_key(lon: float, lat: float) -> Vector2i:
	return Vector2i(int(floor(lon * 111320.0 / CLASS_CELL)), int(floor(lat * 110540.0 / CLASS_CELL)))


## 格中心经纬度
func _cg_ll(key: Vector2i) -> Vector2:
	return Vector2((float(key.x) + 0.5) * CLASS_CELL / 111320.0,
			(float(key.y) + 0.5) * CLASS_CELL / 110540.0)


## 格的分类包号（lf + mat*32）。只算本格、不查邻居（避免递归）。
## 邻格查询只走这一份；群区色另走 _cg_color，省掉 4 倍的 biome_at/biome_color。
func _cg_pid(key: Vector2i) -> int:
	var e: Array = _cg_base.get(key, [])
	if e.is_empty():
		e = _cg_base_make(key)
	return int(e[0])


func _cg_base_make(key: Vector2i) -> Array:
	var ll := _cg_ll(key)
	var h: float = TG.dem_at(ll.x, ll.y)
	# 分类用**底图高程**（和 2D 舆图同一份输入），不用带程序细节的顶点高度：
	# 否则同一道山脊，地图说"丘陵"、脚下贴图说"花岗岩"，两边对不上。
	var e := [TG.landform_kind(ll.x, ll.y, h) + TG.landform_material(ll.x, ll.y) * 32, h]
	_cg_base[key] = e
	return e


## 格的群区色（顶点循环里对自己那一格取一次）
func _cg_color(key: Vector2i) -> Color:
	if _cg_col.has(key):
		return _cg_col[key]
	var e: Array = _cg_base.get(key, [])
	if e.is_empty():
		e = _cg_base_make(key)
	var ll := _cg_ll(key)
	var col: Color = TG.biome_color(TG.biome_at(ll.x, ll.y, float(e[1])))
	_cg_col[key] = col
	return col


func _cg_make(key: Vector2i) -> Array:
	var own: int = _cg_pid(key)
	# 4 邻格里最常见的"别的类别"作为第二套贴图（规范对：小的当 lo、大的当 hi）。
	# 用 4 邻而不是 8 邻 + 内层重数：每格会连带创建 4 个邻格，8 邻那版实测把构建时间翻倍。
	var ids := [_cg_pid(key + Vector2i(1, 0)), _cg_pid(key + Vector2i(-1, 0)),
			_cg_pid(key + Vector2i(0, 1)), _cg_pid(key + Vector2i(0, -1))]
	var other := -1
	var best := 0
	for k in 4:
		var v: int = ids[k]
		if v == own:
			continue
		var cnt := 0
		for t in 4:
			if ids[t] == v:
				cnt += 1
		if cnt > best:
			best = cnt
			other = v
	var lo := own
	var hi := own
	var w := 0.0
	if other >= 0 and best > 0:
		lo = mini(own, other)
		hi = maxi(own, other)
		var t2 := clampf(float(best) / 4.0, 0.0, 0.75)
		w = t2 if own < other else 1.0 - t2
	var e := [lo, hi, w, -1.0]
	_cg[key] = e
	return e


## 取（含平滑与抖动）：平滑和抖动都在**格空间**做，跟网格密度无关。
## 抖动是 20~50 m 尺度、±0.30，把直的类别边界打碎成自然过渡。
## 注意：平滑只能喂**原始**权重（e[2]），不能喂已平滑的值，否则结果依赖遍历顺序。
func _cg_info(key: Vector2i) -> Array:
	var e: Array = _cg.get(key, [])
	if e.is_empty():
		e = _cg_make(key)
	if float(e[3]) >= 0.0:
		return e
	var w: float = 0.4 * float(e[2]) + 0.15 * (_cg_raw_w(key + Vector2i(1, 0)) + _cg_raw_w(key + Vector2i(-1, 0))
			+ _cg_raw_w(key + Vector2i(0, 1)) + _cg_raw_w(key + Vector2i(0, -1)))
	var ll := _cg_ll(key)
	var jn: float = TG._vnoise(ll.x * 111320.0 * 0.02, ll.y * 110540.0 * 0.02, 7717) - 0.5
	e[3] = clampf(w + jn * 0.30, 0.0, 1.0)
	_cg[key] = e
	return e


## 格的**原始**（未平滑）第二贴图权重
func _cg_raw_w(key: Vector2i) -> float:
	var e: Array = _cg.get(key, [])
	if e.is_empty():
		e = _cg_make(key)
	return float(e[2])


# ---------------- 网格 ----------------
## 分帧构建：每 12 环让出一帧，加载界面才能转起来、进度条才能动。
## 分帧构建：按**时间预算**让帧（每帧 ≤ BUILD_FRAME_MS），加载界面才能一直 60 fps。
## 以前是“每 12 环让一帧”，一帧干 130–150 ms 的活，加载条一顿一顿。
const BUILD_FRAME_MS := 16


func build(progress: Callable = Callable(), q_ratio: float = Q) -> void:
	# 换区域重建：先把上一座城留下的路网/城址遮罩清干净。
	# 不清的话新地形会照旧参数画——雪地上出现旧城的路、别处出现咸阳的纹理（同一份 uniform 污染）。
	build_seq += 1
	_cg.clear()          # 分类缓存只在一次 build 内有效（换区域/重建要重新取）
	_cg_base.clear()
	_cg_col.clear()
	_reset_road_state()
	# 旧网格先留着：第二遍重建时玩家已经在跑了，不能让他站在空气里。
	# 新网格挂上去之后再释放旧的。
	var old_mesh := _mesh
	var old_body := _body
	var old_water := _water
	_mesh = null
	_body = null
	_water = null

	var t0 := Time.get_ticks_msec()
	var radii: Array[float] = []
	# 近处环更密：第三人称视角最容易看到 10~300 m 的地形边缘，环距 6.2% 在那里太粗
	# （50 m 处 3.1 m 一格 → 凸地边缘出现多边形硬边）。近处用 1.045，500 m 外保持原比例。
	var r := R_MIN
	var q_near := 1.045
	while r < R_MAX:
		radii.append(r)
		r *= (q_near if r < 500.0 else q_ratio)
	radii.append(R_MAX)

	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var pid := PackedInt32Array()      # 每顶点的地貌包号：lf + mat*32
	var pid2 := PackedInt32Array()     # 过渡用的第二个包号（与 pid 构成规范对）
	var wgt := PackedFloat32Array()    # 两套贴图的混合权重

	var b0 := TG.biome_at(center_lon, center_lat, TG.macro_height(center_lon, center_lat))
	var h0 := height_xyz(0, 0, 1.0)
	verts.append(Vector3(0, h0, 0))
	var c0 := TG.biome_color(b0)
	var lf0 := TG.landform_kind(center_lon, center_lat, TG.dem_at(center_lon, center_lat))
	var mat0 := TG.landform_material(center_lon, center_lat)
	var info_c := _cg_info(_cg_key(center_lon, center_lat))
	pid.append(int(info_c[0]))
	pid2.append(int(info_c[1]))
	wgt.append(float(info_c[3]))
	cols.append(Color(c0.r, c0.g, c0.b, 0.0))

	var total := radii.size()
	var _frame_t0 := Time.get_ticks_msec()
	for ri in total:
		var rr: float = radii[ri]
		var sp := spacing_at(rr)
		for j in N_THETA:
			var a := TAU * float(j) / float(N_THETA)
			var x := cos(a) * rr
			var z := sin(a) * rr
			var h := TG.height_xyz(x, z, center_lon, center_lat, sp)
			var ll := lonlat_of(x, z)
			# 分类（地貌/材质/群区）与「第二套贴图」全部按固定 60 m 世界格取，见 _cg_info()：
			# 顶点只查自己所在格，取样密度与网格半径无关，圆盘边界从根上消失。
			var info := _cg_info(_cg_key(ll.x, ll.y))
			var c: Color = _cg_color(_cg_key(ll.x, ll.y))
			var k := 0.90 + 0.20 * TG._vnoise(x * 0.0025, z * 0.0025, 771)
			pid.append(int(info[0]))
			pid2.append(int(info[1]))
			wgt.append(float(info[3]))
			verts.append(Vector3(x, h, z))
			cols.append(Color(c.r * k, c.g * k, c.b * k, 0.0))

		if progress.is_valid():
			progress.call(0.04 + 0.76 * float(ri + 1) / float(total))
		# 时间预算让帧：这一环干完后如果已经超预算，就交还一帧
		if Time.get_ticks_msec() - _frame_t0 >= BUILD_FRAME_MS:
			_frame_t0 = Time.get_ticks_msec()
			await get_tree().process_frame

	for j in N_THETA:
		idx.append(0)
		idx.append(1 + j)
		idx.append(1 + ((j + 1) % N_THETA))
	for i in radii.size() - 1:
		var r0 := 1 + i * N_THETA
		var r1 := 1 + (i + 1) * N_THETA
		for j in N_THETA:
			var j2 := (j + 1) % N_THETA
			idx.append(r0 + j)
			idx.append(r1 + j)
			idx.append(r0 + j2)
			idx.append(r0 + j2)
			idx.append(r1 + j)
			idx.append(r1 + j2)

	if progress.is_valid():
		progress.call(0.84)
	await get_tree().process_frame
	# 双套贴图的「第二个 id + 权重」已在上面的顶点循环里按 60 m 世界格填好（见 _cg_info），
	# 不再按网格邻居顶点算——那样取样密度会随半径变，粗环上 wgt 直接饱和成 1，
	# 整套贴图切成第二套，远看就是一圈圆盘边界（用户 2026-12-12 报的那条；22dc12a 只把带子抹宽了）。

	var uv2 := PackedVector2Array()
	uv2.resize(verts.size())
	for i in verts.size():
		var c := cols[i]
		cols[i] = Color(c.r, c.g, c.b, float(pid[i]) / 128.0)
		uv2[i] = Vector2(float(pid2[i]) / 128.0, wgt[i])

	# 法线：用网格邻点解析计算（含环形回绕），修接缝与环间明暗带
	var nrms := PackedVector3Array()
	nrms.resize(verts.size())
	nrms[0] = Vector3.UP
	var last_ring := radii.size() - 1
	for i in radii.size():
		var base_idx := 1 + i * N_THETA
		var below := 0 if i == 0 else base_idx - N_THETA
		var above := base_idx + N_THETA if i < last_ring else base_idx
		for j in N_THETA:
			var jp := (j + 1) % N_THETA
			var jm := (j - 1 + N_THETA) % N_THETA
			var dxv := verts[base_idx + jp] - verts[base_idx + jm]
			var dzv := verts[above + j] - verts[below + j]
			var nv := dzv.cross(dxv)
			if nv.length() < 0.0001:
				nv = Vector3.UP
			nv = nv.normalized()
			if nv.y < 0.0:
				nv = -nv
			nrms[base_idx + j] = nv

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in verts.size():
		st.set_color(cols[i])
		st.set_uv2(uv2[i])
		st.set_normal(nrms[i])
		st.add_vertex(verts[i])
	for i in idx.size():
		st.add_index(idx[i])
	var mesh := st.commit()
	mesh.surface_set_material(0, _mat())

	_mesh = MeshInstance3D.new()
	_mesh.mesh = mesh
	# 调试：--dbgnoland 隐藏地形网格，单看水面（判断断口是水面还是地形遮挡）
	if OS.get_cmdline_user_args().has("--dbgnoland"):
		_mesh.visible = false
	add_child(_mesh)

	# 水面（海 / 河 / 湖）：和地形同一批顶点算出来的，中心一换就跟着重建
	_build_water(verts, idx)
	if old_water != null:
		old_water.queue_free()

	if progress.is_valid():
		progress.call(0.92)
	await get_tree().process_frame

	_build_collision(verts, idx, radii)
	# 新网格和新碰撞都挂上了，这时才释放旧的一套
	if old_mesh != null:
		old_mesh.queue_free()
	if old_body != null:
		old_body.queue_free()

	# 手工城市：跟着地形一起重建（位置按当前中心换算）
	if _city_root == null:
		_city_root = load("res://scripts/world/city.gd").new()
		add_child(_city_root)
	_city_root.rebuild(center_lon, center_lat)

	if progress.is_valid():
		progress.call(1.0)
	print("[地形] 顶点 %d，环 %d，用时 %d ms"
			% [verts.size(), radii.size(), Time.get_ticks_msec() - t0])


## 3D 水面：海（地形低于 0 且掩膜判水的三角面抬到 y=0）+ 河（hydro 折线扩成条带）+ 湖（多边形扇面）。
## 以前 3D 世界完全没有水：海就是一块低洼地，还在上面长草。
var _hydro_loaded := false
var _hydro_rivers: Array = []
var _hydro_lakes: Array = []


func _load_hydro() -> void:
	if _hydro_loaded:
		return
	_hydro_loaded = true
	var f := FileAccess.open(GP.d("raw/hydro.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	_hydro_rivers = js.get("rivers", [])
	_hydro_lakes = js.get("lakes", [])


func _xz_of(lon: float, lat: float) -> Vector2:
	return Vector2((lon - center_lon) * 111320.0 * cos(deg_to_rad(center_lat)),
			(center_lat - lat) * 110540.0)


## 三角形按 y<=0 裁剪，返回投影到 y=0 的多边形（x,z），0..4 个点。
func _clip_below(a: Vector3, b: Vector3, c: Vector3) -> PackedVector2Array:
	var out := PackedVector2Array()
	var vs := [a, b, c]
	for i in 3:
		var p0: Vector3 = vs[i]
		var p1: Vector3 = vs[(i + 1) % 3]
		var in0: bool = p0.y < 0.0
		var in1: bool = p1.y < 0.0
		if in0:
			out.append(Vector2(p0.x, p0.z))
		if in0 != in1:
			var t: float = p0.y / (p0.y - p1.y)
			out.append(Vector2(lerpf(p0.x, p1.x, t), lerpf(p0.z, p1.z, t)))
	return out


## 水面半宽交给断面公式解析求根（见 RiverSurface.water_half），不再二分采样世界地形：
## 采样点在最近河段之外时量到的是别的河段的岸，水面宽度会忽 1 m 忽 250 m。


## 铺一块水面四边形（两个三角），保证**从上方看是正面**。
## 河段走向不同，顶点顺序会反转 —— 不统一的话，一半的河只能从水底下看见
## （用户报的"上面看不见、下面才看得到"）。
func _water_quad(st: SurfaceTool, pos: Array, depth: Array) -> void:
	var tris := [[0, 2, 1], [1, 2, 3]]
	for tri in tris:
		var a: Vector3 = pos[tri[0]]
		var b: Vector3 = pos[tri[1]]
		var c: Vector3 = pos[tri[2]]
		# Godot 的正面是**顺时针**（从上方看），所以法线朝上时要把后两个顶点换过来
		if (b - a).cross(c - a).y > 0.0:
			var tmp: int = tri[1]
			tri[1] = tri[2]
			tri[2] = tmp
		for k in tri:
			var p: Vector3 = pos[k]
			st.set_normal(Vector3.UP)
			st.set_color(Color(clampf(float(depth[k]) / 5.0, 0.0, 1.0), 0, 0, 1))
			st.add_vertex(p)


## 把一条链（stations: [[Vector2 lonlat, level], ...]，widths: 半宽）做成连续条带：
## Catmull-Rom 细分 → 每站左右两顶点 → 相邻站两个三角形 → 顶点共享（无接缝）
static func _emit_river_strip(stations: Array, widths: Array, acc: Array, origin: Vector2, focus: Vector2, streaming: bool) -> int:
	var n := stations.size()
	if n < 2:
		return 0
	# 仅给真实链端加短封口。旧版本把首站先倒走再折返，造成回折和重叠。
	var head: Vector2 = stations[0][0]
	var end: Vector2 = stations[-1][0]
	var back := head.direction_to(stations[1][0])
	var front := end.direction_to(stations[-2][0])
	stations = [[head-back*minf(widths[0]*0.55,55.0),stations[0][1]]] + stations + [[end-front*minf(widths[-1]*0.55,55.0),stations[-1][1]]]
	widths = [widths[0]]+widths+[widths[-1]]
	n = stations.size()
	var verts: PackedVector3Array = acc[0]
	var cols: PackedColorArray = acc[1]
	var idxs: PackedInt32Array = acc[2]
	var index_start := idxs.size()
	# 每段按距离细分（近 30 m / 远 120 m）
	var first_row := -1
	var prev_row := -1
	for i in range(n - 1):
		var p0: Vector2 = stations[maxi(i - 1, 0)][0]
		var p1: Vector2 = stations[i][0]
		var p2: Vector2 = stations[i + 1][0]
		var p3: Vector2 = stations[mini(i + 2, n - 1)][0]
		var l1: float = float(stations[i][1])
		var l2: float = float(stations[i + 1][1])
		var w1: float = float(widths[i])
		var w2: float = float(widths[i + 1])
		var dist := p1.distance_to(p2)
		var step := 30.0 if dist < 2000.0 else 120.0
		var sub: int = clampi(int(ceil(dist / step)), 1, 200)
		for k in range(0, sub + (1 if i == n - 2 else 0)):
			var u := float(k) / float(sub)
			var u2 := u * u
			var u3 := u2 * u
			var px: float = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * u
					+ (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * u2
					+ (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * u3)
			var py: float = 0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * u
					+ (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * u2
					+ (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * u3)
			var tx: float = 0.5 * ((-p0.x + p2.x)
					+ 2.0 * (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * u
					+ 3.0 * (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * u2)
			var ty: float = 0.5 * ((-p0.y + p2.y)
					+ 2.0 * (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * u
					+ 3.0 * (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * u2)
			var tl := sqrt(tx * tx + ty * ty)
			if tl < 1e-6:
				continue
			# 曲线贴合用于挖槽的折线，短段旁的长切线不能把水甩出河谷。
			var spine := p1.lerp(p2,u)
			var curve := (Vector2(px,py)-spine).limit_length(15.0)
			px = spine.x+curve.x
			py = spine.y+curve.y
			var hw: float = lerpf(w1, w2, u)
			var lv: float = lerpf(l1, l2, u)
			# —— 按相机距离两档：2.5 km 内真实水位；外贴地 +0.5 m；2.0–2.5 km 线性混合 ——
			var xzr: Vector2 = Vector2(px, py)
			var camd: float = xzr.distance_to(focus)
			var tf: float = clampf((camd - 2000.0) / 500.0, 0.0, 1.0)
			if not streaming and tf > 0.0:
				var llp: Vector2 = TG.lonlat_of(px, py, origin.x, origin.y)
				var hb2: float = TG.height_ll_base(llp.x, llp.y, 6.0)
				var yfar: float = maxf(lv, hb2 + 0.5)
				lv = lerpf(lv, yfar, tf)
				var sp2: float = maxf(camd * TAU / float(N_THETA), camd * (Q - 1.0))
				var wfar: float = maxf(hw, sp2)          # 远处至少 1 倍网格间距（半宽）
				hw = lerpf(hw, wfar, tf)
			var nx: float = -ty / tl * hw
			var ny: float = tx / tl * hw
			var pxl := Vector3(px + nx, lv, py + ny)
			var pxr := Vector3(px - nx, lv, py - ny)
			var pxc := Vector3(px, lv, py)
			verts.append(pxl)
			verts.append(pxc)
			verts.append(pxr)
			var w01: float = clampf(hw * 2.0 / 1000.0, 0.0, 1.0)
			var av: float = clampf((15000.0 - camd) / 200.0, 0.0, 1.0)   # 边缘 200 m 渐隐
			cols.append(Color(w01, 0.0, 0, av))
			cols.append(Color(w01, 1.0, 0, av))
			cols.append(Color(w01, 0.0, 0, av))
			var row: int = verts.size() - 3      # 本排左顶点序号（每排 3 个：左/中/右）
			if first_row < 0:
				first_row = row
			if prev_row >= 0:
				# 两个四边形（左半 + 右半），各两个三角形
				for q in 2:
					var a0: int = prev_row + q
					var a1: int = prev_row + q + 1
					var b0: int = row + q
					var b1: int = row + q + 1
					idxs.append(a0)
					idxs.append(a1)
					idxs.append(b0)
					idxs.append(a1)
					idxs.append(b1)
					idxs.append(b0)
			prev_row = row
	var tri := (idxs.size() - index_start) / 3
	acc[0] = verts
	acc[1] = cols
	acc[2] = idxs
	return tri


func _emit_sea(st: SurfaceTool, verts: PackedVector3Array, idx: PackedInt32Array, offset: Vector2) -> int:
	var tri := 0
	# —— 海面：三角面按 y=0 精确裁剪（只留水下部分），海岸线才不会被裁成锯齿 ——
	for i in range(0, idx.size(), 3):
		var a := verts[idx[i]]
		var b := verts[idx[i + 1]]
		var c := verts[idx[i + 2]]
		if a.y >= 0.0 and b.y >= 0.0 and c.y >= 0.0:
			continue
		var poly := _clip_below(a, b, c)
		if poly.size() < 3:
			continue
		# 用三角形重心判海陆：裁剪后的第一个点常常正好落在岸线上，掩膜会判成陆地
		# 只对原始地形就低于海平面的地方铺海面（河槽是挖出来的，不能当海）
		var cen := lonlat_of(offset.x + (a.x + b.x + c.x) / 3.0, offset.y + (a.z + b.z + c.z) / 3.0)
		if TG.dem_at(cen.x, cen.y) >= -0.5:
			continue
		for k in range(1, poly.size() - 1):
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(poly[0].x, 0.0, poly[0].y))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(poly[k].x, 0.0, poly[k].y))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(poly[k + 1].x, 0.0, poly[k + 1].y))
			tri += 1
	return tri


func stream_sea(tile: MeshInstance3D, verts: PackedVector3Array, idx: PackedInt32Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0, 0, 0, 1))
	if _emit_sea(st, verts, idx, Vector2(tile.position.x, tile.position.z)) == 0:
		return
	var sea := MeshInstance3D.new()
	sea.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/water.gdshader")
	sea.material_override = mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(sea)


static func _river_data(origin: Vector2, focus: Vector2, streaming: bool) -> Array:
	var edge := 15000.0
	var acc: Array = [PackedVector3Array(), PackedColorArray(), PackedInt32Array()]
	var riv := 0
	var stations: Array = []
	var widths: Array = []
	var _st := {"far": 0, "nochange": 0, "lvl": 0, "breaks": 0, "maxgap": 0.0, "strips": 0}
	var lon_m := 111320.0 * cos(deg_to_rad(origin.y))
	var center := TG.lonlat_of(focus.x, focus.y, origin.x, origin.y)
	var area := Vector2(edge / maxf(lon_m, 1.0), edge / 110540.0)
	var nearby := RiverSurface.nearby_segments(center, area)
	_st["far"] = RiverSurface._segs.size() - nearby.size()
	for s in nearby:
		if float(s[5]) < -900.0 or float(s[6]) < -900.0:
			_st["lvl"] += 1
			continue
		var pa := Vector2(float(s[0]), float(s[1]))
		var pb := Vector2(float(s[2]), float(s[3]))
		var pa_w := Vector2((pa.x - origin.x) * lon_m, (origin.y - pa.y) * 110540.0)
		var pb_w := Vector2((pb.x - origin.x) * lon_m, (origin.y - pb.y) * 110540.0)
		if Geometry2D.get_closest_point_to_segment(focus,pa_w,pb_w).distance_squared_to(focus) > edge*edge:
			_st["far"] += 1
			continue
		var _last_w: float = 0.0 if widths.is_empty() else float(widths[widths.size() - 1])
		if stations.is_empty():
			stations.append([pa_w, float(s[5])])
			var _w0: float = RiverSurface.shore_half(pa.x, pa.y)
			widths.append(_w0 if _w0 > 1.0 else 40.0)
		else:
			var last: Array = stations[stations.size() - 1]
			# 只拼接实际共享端点的段。不能把附近另一条河强接在上一段尾部。
			var gap: float = (last[0] as Vector2).distance_to(pa_w)
			if gap > 1.0 or absf(float(last[1])-s[5]) > 0.25:
				_st.breaks += 1
				_st.maxgap = maxf(_st.maxgap,gap)
				riv += _emit_river_strip(stations, widths, acc, origin, focus, streaming)
				stations = [[pa_w, float(s[5])]]
				widths = [RiverSurface.shore_half(pa.x, pa.y)]
		stations.append([pb_w, float(s[6])])
		# 查不到河段时（链端）沿用上一站宽度，避免条带掐成零宽 → 视觉断口
		var _w1: float = RiverSurface.shore_half(pb.x, pb.y)
		widths.append(_w1 if _w1 > 1.0 else _last_w)
	if stations.size() >= 2:
		riv += _emit_river_strip(stations, widths, acc, origin, focus, streaming)
	if OS.get_cmdline_user_args().has("--dbgwater"):
		print("[水诊断] 段 远裁 %d 无水位 %d；断链 %d 次，最大缺口 %.0f m；条带 %d 条"
				% [_st["far"], _st["lvl"], _st["breaks"], _st["maxgap"], _st["breaks"] + 1])
	return acc


func _build_water(verts: PackedVector3Array, idx: PackedInt32Array) -> void:
	var t0 := Time.get_ticks_msec()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 顶点色格式必须在**第一次 add_vertex 之前**定下来：海面那段不设色，
	# 之后河面 _water_quad 再 set_color 会报 "ARRAY_FORMAT_COLOR"（几千行刷屏）
	st.set_color(Color(0.0, 0.0, 0.0, 1.0))
	var tri := _emit_sea(st, verts, idx, Vector2.ZERO)
	# —— 河：按链整条建（一套顶点 + 索引缓冲，相邻站共享顶点）——
	_load_hydro()
	var edge := 15000.0
	var acc := _river_data(Vector2(center_lon, center_lat), Vector2.ZERO, false)
	var riv := (acc[2] as PackedInt32Array).size() / 3
	var lak := 0
	for l in []:   # 湖泊改由高程水面表现，不再单独铺多边形
		var poly: Array = l["p"]
		var pts2: Array = []
		var sum := Vector2.ZERO
		var far := true
		for q in poly:
			var xz2 := _xz_of(float(q[0]), float(q[1]))
			if xz2.length() <= edge:
				far = false
			pts2.append(xz2)
			sum += xz2
		if far or pts2.size() < 3:
			continue
		var c := sum / float(pts2.size())
		if c.length() > edge:
			continue
		var y := height_xyz(c.x, c.y) + 0.4
		for i in pts2.size():
			var p0: Vector2 = pts2[i]
			var p1: Vector2 = pts2[(i + 1) % pts2.size()]
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(c.x, y, c.y))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p0.x, y, p0.y))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p1.x, y, p1.y))
			lak += 1
	# 河面：整链条带作为独立 surface 并入同一 mesh（顶点共享、无接缝）
	var mesh0 := st.commit()
	var mesh: ArrayMesh = mesh0 if mesh0 != null else ArrayMesh.new()
	_install_water(mesh, acc)
	print("[水面] 三角面 %d（海 %d / 河 %d / 湖 %d），用时 %d ms"
			% [tri + riv + lak, tri, riv, lak, Time.get_ticks_msec() - t0])


func _install_water(mesh: ArrayMesh, acc: Array) -> void:
	if _water != null:
		_water.queue_free()
		_water = null
	var rverts: PackedVector3Array = acc[0]
	var ridx: PackedInt32Array = acc[2]
	if rverts.size() > 0 and ridx.size() > 0:
		var nrm := PackedVector3Array()
		nrm.resize(rverts.size())
		for i in rverts.size():
			nrm[i] = Vector3.UP
		var rarr := []
		rarr.resize(Mesh.ARRAY_MAX)
		rarr[Mesh.ARRAY_VERTEX] = rverts
		rarr[Mesh.ARRAY_NORMAL] = nrm
		rarr[Mesh.ARRAY_COLOR] = acc[1]
		rarr[Mesh.ARRAY_INDEX] = ridx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rarr)
	if mesh.get_surface_count() == 0:
		return
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	# 调试：把水染成品红，确认水域位置（正常运行时由 shader 默认色决定）
	if OS.get_cmdline_user_args().has("--pinkwater"):
		mat.set_shader_parameter("deep_color", Color(1, 0, 1))
		mat.set_shader_parameter("shallow_color", Color(1, 0, 1))
		mat.set_shader_parameter("sky_color", Color(1, 0, 1))
	for si in mesh.get_surface_count():
		mesh.surface_set_material(si, mat)
	_water = MeshInstance3D.new()
	_water.mesh = mesh
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)



## 程序生成 4x4 地表纹理图集（草/枯草/裸土/砾石/岩石/雪/泥…）
static var _atlas_tex: ImageTexture

const ATLAS_TILE := 256
const ATLAS_COLS := [
	Color(0.34, 0.43, 0.21), Color(0.60, 0.55, 0.30), Color(0.22, 0.37, 0.14),
	Color(0.40, 0.32, 0.21), Color(0.50, 0.49, 0.45), Color(0.42, 0.42, 0.40),
	Color(0.52, 0.48, 0.42), Color(0.72, 0.66, 0.46), Color(0.85, 0.87, 0.89),
	Color(0.28, 0.24, 0.17), Color(0.28, 0.40, 0.20), Color(0.48, 0.40, 0.28),
	Color(0.54, 0.40, 0.28), Color(0.56, 0.52, 0.28), Color(0.24, 0.28, 0.14),
	Color(0.70, 0.66, 0.52),
	# ---- 16~35：只给"坡度/高程"规则用的补充材质 ----
	Color(0.46, 0.43, 0.38),   # 16 碎石坡（砾石+砂）
	Color(0.36, 0.35, 0.34),   # 17 裸岩（深灰）
	Color(0.30, 0.33, 0.26),   # 18 苔岩（岩石带苔）
	Color(0.55, 0.52, 0.44),   # 19 河滩砾（浅灰砾）
	Color(0.42, 0.34, 0.22),   # 20 耕地（翻耕土）
	Color(0.74, 0.72, 0.62),   # 21 盐壳
	Color(0.26, 0.22, 0.20),   # 22 火山渣
	Color(0.60, 0.50, 0.34),   # 23 砂岩（暖褐）
	Color(0.52, 0.52, 0.50),   # 24 石灰岩（浅灰）
	Color(0.44, 0.38, 0.30),   # 25 黄土陡壁
	Color(0.22, 0.26, 0.19),   # 26 密林地被
	Color(0.64, 0.60, 0.42),   # 27 干草原
	Color(0.48, 0.46, 0.40),   # 28 戈壁砾幕
	Color(0.78, 0.74, 0.58),   # 29 风成沙脊
	Color(0.32, 0.30, 0.26),   # 30 阴坡岩
	Color(0.50, 0.44, 0.36),   # 31 冲积土
	Color(0.38, 0.36, 0.30),   # 32 碎石堆（talus）
	Color(0.66, 0.64, 0.58),   # 33 雪原（带石）
	Color(0.40, 0.44, 0.34),   # 34 高山草甸
	Color(0.28, 0.26, 0.22),   # 35 玄武岩
]


func _make_atlas() -> ImageTexture:
	if _atlas_tex != null:
		return _atlas_tex
	# 优先加载 CC0 真实贴图图集（data/textures/ground_atlas.png）
	var real: Image = Image.load_from_file(_abs_path(GP.d("textures/ground_atlas.png")))
	if real != null and not real.is_empty():
		real.generate_mipmaps()
		_atlas_tex = ImageTexture.create_from_image(real)
		print("[地形] 使用真实贴图图集 %dx%d" % [real.get_width(), real.get_height()])
		return _atlas_tex
	var n := FastNoiseLite.new()
	n.frequency = 0.02
	n.fractal_octaves = 5
	n.fractal_gain = 0.55
	var fine := FastNoiseLite.new()
	fine.frequency = 0.16
	fine.fractal_octaves = 3
	var streak := FastNoiseLite.new()
	streak.frequency = 0.05
	streak.fractal_octaves = 2

	var size := ATLAS_TILE * 6
	var buf := PackedByteArray()
	buf.resize(size * size * 3)
	for k in 16:
		var ox := (k % 6) * ATLAS_TILE
		var oy := (k / 6) * ATLAS_TILE
		var base: Color = ATLAS_COLS[k]
		var amp := 0.11
		if k == 4 or k == 5 or k == 6:
			amp = 0.20
		elif k == 8:
			amp = 0.05
		elif k == 9:
			amp = 0.16
		elif k == 7:
			amp = 0.09
		var grassy := (k == 0 or k == 1 or k == 2 or k == 13 or k == 14)
		var rocky := (k == 4 or k == 5 or k == 6 or k == 11)
		var sandy := (k == 7 or k == 15)
		for y in ATLAS_TILE:
			for x in ATLAS_TILE:
				var fx := float(ox + x)
				var fy := float(oy + y)
				var v := n.get_noise_2d(fx, fy) * 0.5 + 0.5
				var g := fine.get_noise_2d(fx * 1.6, fy * 1.6) * 0.5 + 0.5
				var fold := 1.0 + (v - 0.5) * amp * 2.0 + (g - 0.5) * 0.10

				# 结构层：不同地貌的纹理要有“形态”，不能只是噪声
				if grassy:
					# 草叶走向：沿一个方向拉长的条带
					var s := streak.get_noise_2d(fx * 0.6, fy * 3.2) * 0.5 + 0.5
					fold *= 0.88 + 0.30 * s
					fold *= 1.0 - 0.10 * smoothstep(0.55, 0.75, g)
				elif rocky:
					# 岩石：脊状裂纹
					var r := absf(streak.get_noise_2d(fx * 1.1, fy * 1.1))
					fold *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.16, r))
					fold *= 0.94 + 0.18 * g
				elif sandy:
					# 沙：横向波痕
					fold *= 0.94 + 0.12 * sin(fy * 0.55 + v * 6.0)
				elif k == 8:
					# 雪：柔和团块
					fold *= 0.96 + 0.10 * g
				elif k == 9:
					# 泥地：斑驳水洼
					fold *= 0.85 + 0.30 * smoothstep(0.45, 0.7, v)
				var i := ((oy + y) * size + (ox + x)) * 3
				buf[i] = int(clampf(base.r * fold, 0.0, 1.0) * 255.0)
				buf[i + 1] = int(clampf(base.g * fold, 0.0, 1.0) * 255.0)
				buf[i + 2] = int(clampf(base.b * fold, 0.0, 1.0) * 255.0)
	# 显卡不支持 RGB8 采样，补 alpha 用 RGBA8（顺带消掉 "RGB8 not supported" 警告）
	var rgba := PackedByteArray()
	rgba.resize(size * size * 4)
	for i in size * size:
		rgba[i * 4] = buf[i * 3]
		rgba[i * 4 + 1] = buf[i * 3 + 1]
		rgba[i * 4 + 2] = buf[i * 3 + 2]
		rgba[i * 4 + 3] = 255
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, rgba)
	img.generate_mipmaps()
	_atlas_tex = ImageTexture.create_from_image(img)
	print("[地形] 地表纹理图集 %dx%d（%d 张 256px）" % [size, size, ATLAS_COLS.size()])
	return _atlas_tex


## 31 类地貌的基础贴图。共享资源配置的针叶林和苔原保留各自独立的地表配色。
const LF_TILES := LandformDb.TILES


## 128x1 查表：索引 = lf + mat*32，值 = (t0,t1,t2,t3) 各存 index*17
func _kind_table() -> ImageTexture:
	var buf := PackedByteArray()
	buf.resize(128 * 4)
	for p in 128:
		var lf := p % 32
		var mat := (p - lf) / 32
		var tl: Array = LF_TILES.get(lf, [0, 2, 1, 3])
		if lf < TG.LF_TAIGA:
			var listed: Array = TG.BiomeLib.profile_for(lf).tex_tiles
			if listed.size()==4 and listed.all(func(id): return id>=0 and id<16):
				tl = listed
		var t0: int = tl[0]
		var t1: int = tl[1]
		var t2: int = tl[2]
		var t3: int = tl[3]
		if mat == 1:      # 砂质：更偏沙/砾
			t0 = 7
			t1 = 4
		elif mat == 2:    # 岩质：更偏碎石/岩石
			t0 = 5
			t1 = 6
		buf[p * 4] = t0 * 17
		buf[p * 4 + 1] = t1 * 17
		buf[p * 4 + 2] = t2 * 17
		buf[p * 4 + 3] = t3 * 17
	return ImageTexture.create_from_image(
			Image.create_from_data(128, 1, false, Image.FORMAT_RGBA8, buf))


static var _aridity_cache: ImageTexture

## 湿度图：512×256 覆盖全球，采样 TG.moist_at（和判定群系用的是同一份数据）
func _aridity_tex() -> ImageTexture:
	if _aridity_cache != null:
		return _aridity_cache
	var w := 512
	var h := 256
	var buf := PackedByteArray()
	buf.resize(w * h * 4)
	for y in h:
		var lat := 90.0 - (float(y) + 0.5) / float(h) * 180.0
		for x in w:
			var lon := (float(x) + 0.5) / float(w) * 360.0 - 180.0
			var m := clampf(TG.moist_at(lon, lat), 0.0, 1.0)
			var i := (y * w + x) * 4
			var v := int(clampf(m * 255.0, 0.0, 255.0))
			buf[i] = v
			buf[i + 1] = v
			buf[i + 2] = v
			buf[i + 3] = 255
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, buf)
	img.generate_mipmaps()
	_aridity_cache = ImageTexture.create_from_image(img)
	return _aridity_cache



var _city_focus := Vector2.ZERO
var _road_focus := Vector2.ZERO


func update_city_window(pos: Vector2, here: Vector2) -> void:
	if _city_root == null or pos.distance_squared_to(_city_focus) < 350.0 * 350.0:
		return
	_city_focus = pos
	_city_root.update_window(here, Vector2(center_lon, center_lat))
	if _mat_cache != null and pos.distance_squared_to(_road_focus) >= 4500.0 * 4500.0:
		_road_focus = pos
		_update_road_uniforms(_mat_cache)


## 使用布城时已读的同一份聚落表。选最近 8 城，着色仍按场景的固定原点。
func _update_road_uniforms(mat: ShaderMaterial) -> void:
	var focus := lonlat_of(_road_focus.x, _road_focus.y)
	var near: Array = []
	var dbg_total := 0
	var dbg_min := 1e12
	for s2 in preload("res://scripts/world/city.gd")._load_settlements():
		var kind := String(s2.get("kind", ""))
		if kind != "都" and kind != "城":
			continue
		var lon := float(s2.get("lon", 0.0))
		var lat := float(s2.get("lat", 0.0))
		dbg_total += 1
		var d := TG.distance_m(lon, lat, focus.x, focus.y)
		dbg_min = minf(dbg_min, d)
		if d > 12000.0:
			continue
		var half := 760.0 if kind == "都" else 420.0
		var is_cap: bool = String(s2.get("name", "")) == "咸阳"
		if is_cap:
			half = 1500.0
		var wx := (lon - center_lon) * 111320.0 * cos(deg_to_rad(center_lat))
		var wz := -(lat - center_lat) * 110540.0
		near.append({"d": d, "x": wx, "z": wz, "half": half,
				"road_w": (40.0 if is_cap else (20.0 if kind == "都" else 14.0))})
	near.sort_custom(func(a, b): return a["d"] < b["d"])
	var a_arr: Array[Vector4] = []
	var b_arr: Array[Vector4] = []
	for i in mini(near.size(), 8):
		var n: Dictionary = near[i]
		var half: float = float(n["half"])
		a_arr.append(Vector4(float(n["x"]), float(n["z"]), half, float(n["road_w"])))
		var lane_v: float = 0.0 if half >= 1200.0 else float(n.get("lane", 68.0))
		b_arr.append(Vector4(half * 0.78, 14.0, 90.0, lane_v))   # 方形环路 / 环路宽 / 引道 / 巷道间距
	# 不足 8 个补零
	while a_arr.size() < 8:
		a_arr.append(Vector4.ZERO)
		b_arr.append(Vector4.ZERO)
	mat.set_shader_parameter("road_city_a", a_arr)
	mat.set_shader_parameter("road_city_b", b_arr)
	mat.set_shader_parameter("road_count", mini(near.size(), 8))
	var cnt := mini(near.size(), 8)
	var head := ""
	if cnt > 0:
		var n0: Dictionary = near[0]
		head = " 首城 中心(%.0f,%.0f) half=%.0f 路宽=%.0f 环路=%.0f" % [float(n0["x"]), float(n0["z"]),
				float(n0["half"]), float(n0["road_w"]), float(n0["half"]) * 0.8]
	print("[地形] 道路着色 %d 座城（候选 %d，最近 %.0f m）%s" % [cnt, dbg_total, dbg_min, head])


## GP.d 在编辑器里返回 res://…，Image.load_from_file 会警告；先转绝对路径
## 宫殿：大石板，512²，板 128 px（≈1.5 m）
func _make_palace_tex() -> ImageTexture:
	var n := 512
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var slab := 128
	var mortar := 4
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206
	var shades := {}
	for y in n:
		for x in n:
			var sx: int = x / slab
			var sy: int = y / slab
			var lx: int = x % slab
			var ly: int = y % slab
			var key := Vector2i(sx, sy)
			if not shades.has(key):
				shades[key] = rng.randf_range(0.54, 0.64)
			var v: float = shades[key]
			if lx < mortar or ly < mortar:
				v = 0.40
			else:
				v += rng.randf_range(-0.015, 0.015)
			img.set_pixel(x, y, Color(v, v * 0.99, v * 0.955))
	return ImageTexture.create_from_image(img)


## 集市：夯土，512²（踩踏斑 + 草屑 + 浅辙）
func _make_market_tex() -> ImageTexture:
	var n := 512
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5501
	var noise := FastNoiseLite.new()
	noise.seed = 5501
	noise.frequency = 0.02
	for y in n:
		for x in n:
			var base: float = 0.60 + 0.10 * noise.get_noise_2d(float(x), float(y))
			# 踩踏暗斑
			var trample: float = 0.0
			for k in 26:
				var cxp: float = rng.randf() * n
				var cyp: float = rng.randf() * n
				var rr: float = rng.randf_range(10.0, 40.0)
				var dd: float = Vector2(x - cxp, y - cyp).length()
				trample += clampf(1.0 - dd / rr, 0.0, 1.0) * 0.12
			var v: float = base - trample
			# 草屑
			if rng.randf() < 0.004:
				v += 0.10
			v = clampf(v, 0.40, 0.80)
			img.set_pixel(x, y, Color(v, v * 0.88, v * 0.66))
	return ImageTexture.create_from_image(img)


## 道路：土路，512²（细砂 + 车辙 + 碎石）
func _make_road_tex() -> ImageTexture:
	var n := 512
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7717
	var noise := FastNoiseLite.new()
	noise.seed = 7717
	noise.frequency = 0.05
	for y in n:
		for x in n:
			var v: float = 0.36 + 0.09 * noise.get_noise_2d(float(x), float(y))
			# 碎石
			if rng.randf() < 0.01:
				v += 0.12
			v = clampf(v, 0.30, 0.66)
			img.set_pixel(x, y, Color(v, v * 0.92, v * 0.80))
	return ImageTexture.create_from_image(img)


## 程序化石砖：512²，砖 64×32、灰浆 3 px、逐砖明暗
func _make_brick_texture() -> ImageTexture:
	var n := 512
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var bw := 64
	var bh := 32
	var mortar := 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 7331
	for y in n:
		var row := int(y / bh)
		var off: int = (bw / 2) if (row % 2 == 1) else 0
		for x in n:
			var bx: int = (x + off) % bw
			var by: int = y % bh
			var col := Color(0.42, 0.41, 0.39)
			if bx >= mortar and by >= mortar:
				var shade: float = 0.52 + rng.randf_range(-0.06, 0.06)
				col = Color(shade, shade * 0.99, shade * 0.96)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _abs_path(rel: String) -> String:
	if rel.begins_with("res://"):
		return ProjectSettings.globalize_path(rel)
	return rel


func _sync_road_uniforms() -> void:
	var has_mask: bool = _mask_tex != null and _mask_rect.z > 1.0
	if not has_mask and not _mask_dirty:
		return                      # 没遮罩、也不是刚清过：什么都不用做
	var stack: Array = [get_tree().root]
	var patched := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var sm: ShaderMaterial = null
			if mi.material_override is ShaderMaterial:
				sm = mi.material_override
			elif mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var mm: Material = mi.mesh.surface_get_material(0)
				if mm is ShaderMaterial:
					sm = mm
			# 只碰地形着色器：以前这里对所有 ShaderMaterial 一律写 road_mask/palace_rect，
			# 会把地形遮罩怼到别的材质上——这也是"纹理串味"的一条来源
			if sm != null and sm.shader != null \
					and String(sm.shader.resource_path).ends_with("shaders/terrain.gdshader"):
				if has_mask:
					sm.set_shader_parameter("road_mask", _mask_tex)
					sm.set_shader_parameter("road_mask_rect", _mask_rect)
					if _pal_rect.z > 1.0:
						sm.set_shader_parameter("palace_rect", _pal_rect)
				else:
					sm.set_shader_parameter("road_mask", null)
					sm.set_shader_parameter("road_mask_rect", Vector4.ZERO)
					sm.set_shader_parameter("palace_rect", Vector4.ZERO)
				patched += 1
		for c in n.get_children():
			stack.append(c)
	if has_mask and patched > 0 and not _sync_logged:
		_sync_logged = true
		print("[地形] 重贴路网 uniform：%d 个材质" % patched)
	elif not has_mask and patched > 0:
		print("[地形] 已清掉 %d 个材质上的路网遮罩" % patched)
	_mask_dirty = false


## 清掉上一座城留下的路网/城址遮罩（只动「城与道路」这一组，不碰玩家/相机/植被）
func _reset_road_state() -> void:
	print("[地形] build#%d 清城态（清前 mask=%s rect=%s）"
			% [build_seq, str(_mask_tex != null), str(_mask_rect)])
	_mask_tex = null
	_mask_rect = Vector4.ZERO
	_pal_rect = Vector4.ZERO
	_gate_rects = []
	_road_blocks = []
	_road_markets = []
	_sync_logged = false
	_mask_dirty = true
	_mask_seq = -1
	if _mat_cache != null:
		_mat_cache.set_shader_parameter("road_mask", null)
		_mat_cache.set_shader_parameter("road_mask_rect", Vector4.ZERO)
		_mat_cache.set_shader_parameter("palace_rect", Vector4.ZERO)
		_mat_cache.set_shader_parameter("block_count", 0)
		_mat_cache.set_shader_parameter("market_count", 0)
		var zb: Array[Vector4] = []
		for i in 6:
			zb.append(Vector4.ZERO)
		_mat_cache.set_shader_parameter("road_block", zb)
		var zm: Array[Vector4] = []
		for i in 2:
			zm.append(Vector4.ZERO)
		_mat_cache.set_shader_parameter("market_rect", zm)


func _process(_dt: float) -> void:
	_sync_tick += 1
	if _sync_tick % 60 == 0:
		_sync_road_uniforms()


# 15 km 河面范围覆盖 8 km 地面。移动 5 km 后异步补新区域，
# 旧水面留到新网格就绪，传送时用 build_seq 拒绝旧结果。
func update_stream_water(focus: Vector2) -> void:
	if _river_job >= 0:
		if not WorkerThreadPool.is_task_completed(_river_job):
			return
		WorkerThreadPool.wait_for_task_completion(_river_job)
		_river_job = -1
		if _river_build == build_seq and focus.distance_to(_river_target) < 5000.0:
			_river_focus = _river_target
			_install_water(ArrayMesh.new(), _river_output)
			print("[水面] 中心 ", _river_focus, " 三角形 ", (_river_output[2] as PackedInt32Array).size() / 3)
		_river_output = []
	if focus.distance_to(_river_focus) >= 5000.0:
		_river_target = focus
		_river_build = build_seq
		_river_job = WorkerThreadPool.add_task(_compute_rivers.bind(Vector2(center_lon, center_lat), focus))


func _compute_rivers(origin: Vector2, focus: Vector2) -> void:
	_river_output = _river_data(origin, focus, true)


func _exit_tree() -> void:
	if _river_job >= 0:
		WorkerThreadPool.wait_for_task_completion(_river_job)
		_river_job = -1


func prepare_stream_region() -> void:
	_city_focus = Vector2.ZERO
	_road_focus = Vector2.ZERO
	build_seq += 1
	_cg.clear()
	_cg_base.clear()
	_cg_col.clear()
	_reset_road_state()
	_mat_cache = null
	_far_color_tex = null
	RiverSurface.ensure_loaded()
	_river_focus = Vector2.ZERO
	var rivers := _river_data(Vector2(center_lon, center_lat), _river_focus, true)
	_install_water(ArrayMesh.new(), rivers)
	print("[水面] 流式河面三角形 ", (rivers[2] as PackedInt32Array).size() / 3)
	if _city_root == null:
		_city_root = load("res://scripts/world/city.gd").new()
		add_child(_city_root)
	_city_root.rebuild(center_lon, center_lat)


static var _layers: Texture2DArray
static var _normal_layers: Texture2DArray


# 每格独立环绕和生成 mip，远看不会串入图集邻格，近看也不用收缩 UV 留硬边。
static func _split_atlas(atlas: ImageTexture, cols: int, normal: bool) -> Texture2DArray:
	var img := atlas.get_image()
	var size := img.get_width() / cols
	var layers: Array[Image] = []
	for y in cols:
		for x in cols:
			var cell := img.get_region(Rect2i(x*size,y*size,size,size))
			cell.generate_mipmaps(normal)
			layers.append(cell)
	var array := Texture2DArray.new()
	var err := array.create_from_images(layers)
	if err != OK:
		push_error("无法建立独立地表纹理层 %d" % err)
	return array


func _mat() -> ShaderMaterial:
	if _mat_cache != null:
		_update_road_uniforms(_mat_cache)
		_apply_mask_uniforms(_mat_cache)
		return _mat_cache
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/terrain.gdshader")
	if _layers == null:
		_layers = _split_atlas(_make_atlas(),6,false)
	m.set_shader_parameter("ground_atlas",_layers)
	m.set_shader_parameter("kind_tex", _kind_table())
	if _nrm_cache == null:
		var nrm: Image = Image.load_from_file(_abs_path(GP.d("textures/ground_normal.png")))
		if nrm != null and not nrm.is_empty():
			nrm.generate_mipmaps(true)
			_nrm_cache = ImageTexture.create_from_image(nrm)
	if _nrm_cache != null:
		if _normal_layers == null:
			_normal_layers = _split_atlas(_nrm_cache,4,true)
		m.set_shader_parameter("ground_normal", _normal_layers)
	if _palace_tex == null:
		_palace_tex = _make_palace_tex()
		_market_tex = _make_market_tex()
		_road_tex = _make_road_tex()
	m.set_shader_parameter("palace_tex", _palace_tex)
	m.set_shader_parameter("market_tex", _market_tex)
	m.set_shader_parameter("road_tex", _road_tex)
	var dbg := 0
	for a in OS.get_cmdline_user_args():
		if str(a) == "--dbg=wb":
			dbg = 1
		elif str(a) == "--dbg=id":
			dbg = 2
		elif str(a) == "--dbg=flat":
			dbg = 3
		elif str(a) == "--dbg=vcol":
			dbg = 4
	m.set_shader_parameter("dbg_mode", dbg)
	# 诊断开关 --noroad：把路面层的混合强度压到 0（比清 uniform 更彻底，city 路环/巷道也一起杀掉）。
	# 用来分清「等宽平行带」是路面层还是地形材质/分类带。
	var road_off := false
	var far_off := false
	for a in OS.get_cmdline_user_args():
		if str(a) == "--noroad":
			road_off = true
		elif str(a) == "--nofar":
			far_off = true
	m.set_shader_parameter("road_strength", 0.0 if road_off else 0.9)
	# 诊断开关 --nofar：不混 187 m/像素的远景底图，只用近景纹理（分清远处色带是不是底图带来的）
	m.set_shader_parameter("far_off", 1.0 if far_off else 0.0)
	m.set_shader_parameter("tex_scale", 0.075)
	# 远景底色：宏观配色底图（bake_map 的第 1 张）+ 地理范围，用来给 10 km 外的地形上色。
	# 以前远景用顶点色（接近白），远山就是一条白带。
	if _far_color_tex == null:
		_far_color_tex = _bake_far_surface()
		if _far_color_tex != null:
			print("[地形] 远景地表色 %s（%d km 视野）" % [str((_far_color_tex as ImageTexture).get_size()), FAR_KM])
	if _far_color_tex != null:
		m.set_shader_parameter("world_color", _far_color_tex)
	m.set_shader_parameter("world_lon", center_lon)
	m.set_shader_parameter("world_lat", center_lat)
	var nw := lonlat_of(-FAR_KM * 1000.0, -FAR_KM * 1000.0)
	var se := lonlat_of(FAR_KM * 1000.0, FAR_KM * 1000.0)
	m.set_shader_parameter("world_rect", Vector4(nw.x, nw.y, se.x, se.y))
	m.set_shader_parameter("geographic_offset", Vector2(fposmod(center_lon*90000.0,65536.0), fposmod(-center_lat*110540.0,65536.0)))
	m.set_shader_parameter("east_scale", 90000.0/(111320.0*maxf(0.01,cos(deg_to_rad(center_lat)))))
	# 气候湿度（中心点）：0=极干 1=湿润；用于地表沙化与草色
	var mw := clampf(TG.moist_at(center_lon, center_lat) * 1.35 - 0.12, 0.0, 1.0)
	m.set_shader_parameter("veg_center", mw)
	var n := FastNoiseLite.new()
	n.frequency = 0.32
	n.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = n
	m.set_shader_parameter("noise_tex", tex)
	# 雪线随纬度：赤道约 4800 m，45° 约 2775 m，60° 约 2100 m，70° 约 1650 m
	# （以前固定 2800 m，阿尔卑斯 2737 m 差一点没雪、西伯利亚/加拿大更不可能有雪）
	m.set_shader_parameter("snow_line", clampf(4800.0 - 45.0 * absf(center_lat), 600.0, 5200.0))
	_update_road_uniforms(m)
	_apply_mask_uniforms(m)
	_mat_cache = m
	return m


## 由 city_kit2 调用：把「建筑占比区」和「集市广场」传给着色器，路/巷道绕开它们
## 由 city_kit2 调用：把烘焙好的路网遮罩交给着色器
func set_palace_rect(rect: Vector4) -> void:
	_pal_rect = rect
	if _mat_cache != null:
		_apply_mask_uniforms(_mat_cache)


## 由 city_kit2 调用：四个城门洞 + 门外引道铺石板（门道里不能是土/草）
func set_gate_pavement(rects: Array) -> void:
	_gate_rects = rects
	if _mat_cache != null:
		_apply_mask_uniforms(_mat_cache)


## 该点是否在「门洞+引道」的石板铺装上（植被撒点要跳过，否则石板上长草）
func on_gate_pavement(lon: float, lat: float) -> bool:
	if _gate_rects.is_empty():
		return false
	if TG == null:
		return false
	var x := (lon - center_lon) * 111320.0 * cos(deg_to_rad(center_lat))
	var z := (lat - center_lat) * 110540.0
	for r in _gate_rects:
		var v: Vector4 = r
		if absf(x - v.x) < v.z - 1.5 and absf(z - v.y) < v.w - 1.5:
			return true
	return false


func set_road_mask(img: Image, rect: Vector4, seq: int = -1) -> void:
	# seq 是 city_kit2 建城那一刻的 terrain.build 序号：晚到的延迟调用（上一轮重建留下的）
	# 直接丢掉，否则会把新地形刚清好的遮罩又写回旧城的数据。
	if seq >= 0 and seq != build_seq:
		print("[地形] 丢弃过期遮罩（来自 build#%d，当前 build#%d）" % [seq, build_seq])
		return
	_mask_tex = ImageTexture.create_from_image(img)
	_mask_rect = rect
	_mask_seq = build_seq
	if _mat_cache != null:
		_apply_mask_uniforms(_mat_cache)
	call_deferred("_sync_road_uniforms")
	var lit := 0
	var n := img.get_width() * img.get_height()
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			if img.get_pixel(x, y).r > 0.5:
				lit += 1
	print("[地形] 道路遮罩 %dx%d rect=%s｜build#%d｜白像素约 %d/%d"
			% [img.get_width(), img.get_height(), str(rect), build_seq,
			lit * 16, n])


func _apply_mask_uniforms(m: ShaderMaterial) -> void:
	if _mask_tex != null and _mask_rect.z > 1.0:
		m.set_shader_parameter("road_mask", _mask_tex)
		m.set_shader_parameter("road_mask_rect", _mask_rect)
	if _pal_rect.z > 1.0:
		m.set_shader_parameter("palace_rect", _pal_rect)
	var gr: Array = []
	for i in 4:
		gr.append(_gate_rects[i] if i < _gate_rects.size() else Vector4.ZERO)
	m.set_shader_parameter("gate_rect", gr)
	m.set_shader_parameter("gate_count", mini(_gate_rects.size(), 4))


func set_road_blocks(blocks: Array, markets: Array) -> void:
	_road_blocks = blocks
	_road_markets = markets
	if _mat_cache != null:
		_apply_road_blocks()
	print("[地形] 道路遮罩 %d 个建筑区 / %d 个集市" % [_road_blocks.size(), _road_markets.size()])


func _apply_road_blocks() -> void:
	if _mat_cache == null:
		return
	var arr: Array[Vector4] = []
	for b in _road_blocks:
		if arr.size() >= 6:
			break
		arr.append(Vector4(float(b[0]), float(b[1]), float(b[2]), float(b[3])))
	while arr.size() < 6:
		arr.append(Vector4.ZERO)
	_mat_cache.set_shader_parameter("road_block", arr)
	_mat_cache.set_shader_parameter("block_count", mini(_road_blocks.size(), 6))
	var marr: Array[Vector4] = []
	for mk in _road_markets:
		if marr.size() >= 2:
			break
		marr.append(Vector4(float(mk[0]), float(mk[1]), float(mk[2]), float(mk[3])))
	while marr.size() < 2:
		marr.append(Vector4.ZERO)
	_mat_cache.set_shader_parameter("market_rect", marr)
	_mat_cache.set_shader_parameter("market_count", mini(_road_markets.size(), 2))


## 只给 COLLIDE_R 内的顶点建碰撞（凹三角网），与渲染顶点完全同一批数据
func _build_collision(verts: PackedVector3Array, idx: PackedInt32Array, radii: Array) -> void:
	var max_ring := 0
	for i in radii.size():
		if float(radii[i]) <= COLLIDE_R:
			max_ring = i + 1

	var vs := PackedVector3Array()
	var cidxs := PackedInt32Array()
	var remap := {}
	for i in idx.size():
		var vi: int = idx[i]
		if vi > max_ring * N_THETA:
			continue
		if not remap.has(vi):
			remap[vi] = vs.size()
			vs.append(verts[vi])
		cidxs.append(remap[vi])

	if cidxs.is_empty():
		return

	var cmesh := ArrayMesh.new()
	var carr := []
	carr.resize(Mesh.ARRAY_MAX)
	carr[Mesh.ARRAY_VERTEX] = vs
	carr[Mesh.ARRAY_INDEX] = cidxs
	cmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, carr)

	_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = cmesh.create_trimesh_shape()
	_body.add_child(cs)
	add_child(_body)
	print("[地形] 碰撞三角面 %d" % (cidxs.size() / 3))


## 植被：按地貌密度撒点（森林密、草原稀、荒漠几乎没有），颜色随地貌变化
## 找 assets/trees 下的 glb：有就用写实模型，没有退回程序化树
func _find_mesh_node(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _find_mesh_node(c)
		if r != null:
			return r
	return null


## 资产前缀 → tree_kinds() 的下标（tree_mix 用的就是这套编号）
## 0 云杉 2 松 4 白桦 5 橡 6 榆 7 柳 8 杨 16 柽柳 18 胡杨（新加，旱区）
const TREE_SPECIES := {
	# 0 云杉 1 冷杉 2 松 3 落叶松 4 白桦 5 橡 6 榆 7 柳 8 杨 9 樟 10 榕 11 竹
	# 12 棕榈 13 金合欢 14 橄榄 15 柏 16 柽柳 17 猴面包 18 胡杨
	"spruce": 0, "abies": 1, "fir": 1, "pine": 2, "masson": 2, "larch": 3,
	"birch": 4, "birch_alt": 4, "oak": 5, "cork_oak": 5, "walnut": 5,
	"elm": 6, "locust": 6, "willow": 7,
	"poplar": 8, "shazao": 8, "camphor": 9,
	"banyan": 10, "bodhi": 10, "bamboo": 11, "palm": 12,
	"olive": 14, "cypress": 15, "haloxylon": 16, "euphratica": 18,
}


## 资产文件名：编辑器里用目录列表；导出后目录为空，退回 tree_manifest.gd 的清单
func _asset_files() -> Array:
	var out: Array = []
	var dir := DirAccess.open("res://assets/trees")
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".glb") or f.ends_with(".gltf"):
				out.append(f)
	if out.is_empty():
		# 导出后 res:// 里没有 .glb 源文件：读 data 里的清单
		var mf := FileAccess.open(GP.d("generated/tree_assets.json"), FileAccess.READ)
		if mf != null:
			var js: Variant = JSON.parse_string(mf.get_as_text())
			mf.close()
			if typeof(js) == TYPE_DICTIONARY and js.has("files"):
				for f in js["files"]:
					out.append(String(f))
	out.sort()
	return out


## 读 assets/trees 下指定前缀（shrub_ / rock_）的 glb，返回网格数组
func _load_prop_meshes(prefix: String) -> Array:
	var out: Array = []
	var files: Array = []
	for f in _asset_files():
		if String(f).begins_with(prefix) and not String(f).contains("_lod"):
			files.append(f)
	files.sort()
	for f in files:
		var ps: PackedScene = load("res://assets/trees/" + f)
		if ps == null:
			continue
		var inst := ps.instantiate()
		var mi := _find_mesh_node(inst)
		if mi != null and mi.mesh != null:
			out.append(mi.mesh)
		inst.free()
	if not out.is_empty():
		print("[植被] %s 资产 %d 个" % [prefix, out.size()])
	return out


## 读 assets/trees 下的 glb：按 `<物种>_<变体>` 分组，收集 <base>.glb / _lod1 / _lod2
func _load_tree_assets() -> Array:
	var out: Array = []
	var groups := {}
	for f in _asset_files():
		var base: String = String(f).get_basename()
		# 只加载 LOD0/LOD1：LOD2 只有 120 面、几乎没叶子，远看是枯枝；
		# 跳过它省下 16 个 glb（约 16 MB）的加载时间
		if base.ends_with("_lod2"):
			continue
		var lod: int = 0
		if base.ends_with("_lod1"):
			lod = 1
			base = base.substr(0, base.length() - 5)
		# 从末尾剥离变体字母，保留 cork_oak、birch_alt 等复合前缀。
		# 枯桩、倒木和芦苇等道具不能作为零号云杉进入树库。
		if not TREE_SPECIES.has(base.rsplit("_",true,1)[0]):
			continue
		var ps: PackedScene = load("res://assets/trees/" + f)
		if ps == null:
			continue
		var inst := ps.instantiate()
		var m := _find_mesh_node(inst)
		# 先保留 Mesh 的强引用，成功和空资产两条路径都释放场景实例。
		var mesh_ref: Mesh = m.mesh if m != null else null
		inst.free()
		if mesh_ref == null:
			continue
		if not groups.has(base):
			groups[base] = {"base": base, "lods": [null, null, null]}
		(groups[base]["lods"] as Array)[lod] = mesh_ref
	for k in groups:
		var g: Dictionary = groups[k]
		var lods: Array = g["lods"]
		# 缺哪级就用上面一级顶上
		if lods[0] == null:
			lods[0] = lods[1] if lods[1] != null else lods[2]
		if lods[1] == null:
			lods[1] = lods[0]
		if lods[2] == null:
			lods[2] = lods[1]
		if lods[0] == null:
			continue
		var nm: String = str(g["base"])
		out.append({
			"base": nm,
			"species": int(TREE_SPECIES[nm.rsplit("_",true,1)[0]]),
			"lods": lods,
		})
	out.sort_custom(func(a, b): return str(a["base"]) < str(b["base"]))
	if not out.is_empty():
		print("[植被] 树木资产 %d 组（含 LOD）" % out.size())
	return out


static var _grass_tex: ImageTexture


## 按地形中心的气候挑草卡片图集：温带 / 旱区 / 南方
func _grass_sheet_for_climate() -> String:
	var m := TG.moist_at(center_lon, center_lat)
	var lat := center_lat
	if m < 0.45:
		return GP.d("textures/grass_sheet_arid.png")
	if lat < 32.0 and m > 0.55:
		return GP.d("textures/grass_sheet_south.png")
	return GP.d("textures/grass_sheet.png")


func _make_grass_tex(path: String = "") -> ImageTexture:
	if _grass_tex != null:
		return _grass_tex
	var real_path := path if path != "" else GP.d("textures/grass_sheet.png")
	var real: Image = Image.load_from_file(_abs_path(real_path))
	if real != null and not real.is_empty():
		real.generate_mipmaps()
		_grass_tex = ImageTexture.create_from_image(real)
		print("[植被] 使用真实草叶图集")
		return _grass_tex
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# 20 根叶片
	for b in 52:
		var x0 := rng.randf_range(0.12, 0.88) * n
		var h := rng.randf_range(0.45, 0.95) * n
		var lean := rng.randf_range(-0.18, 0.18) * n
		var w := rng.randf_range(1.6, 3.4)
		var col := Color(0.34 + rng.randf() * 0.20, 0.50 + rng.randf() * 0.18, 0.18 + rng.randf() * 0.12)
		for yy in int(h):
			var tt := float(yy) / h
			var cx := x0 + lean * tt * tt
			var ww := w * (1.0 - tt * 0.85)
			for xx in int(maxf(ww, 1.0)):
				var px := int(cx + float(xx) - ww * 0.5)
				var py := n - 1 - yy
				if px >= 0 and px < n and py >= 0 and py < n:
					var a := 1.0 - tt * 0.25
					img.set_pixel(px, py, Color(col.r, col.g, col.b, a))
	img.generate_mipmaps()
	_grass_tex = ImageTexture.create_from_image(img)
	return _grass_tex


## ── 草 / 灌木 / 岩石的形态与分布 ─────────────────────────────────
## 草：名字, 半宽, 高, 倾斜, 颜色 r,g,b
const GRASS_KINDS := [
	["细叶草", 0.55, 0.34, 0.05, 0.90, 1.00, 0.80],
	["宽叶草", 0.85, 0.28, 0.16, 0.84, 0.96, 0.70],
	["高草", 0.62, 0.62, 0.10, 1.00, 0.96, 0.72],
	["芦苇", 0.34, 1.10, 0.04, 0.96, 1.00, 0.76],
	["苔草", 0.46, 0.18, 0.06, 0.80, 0.90, 0.72],
	["枯草丛", 0.74, 0.50, 0.22, 1.00, 0.90, 0.58],
]

## 地貌编号 → 草形态下标（0..5）
const GRASS_BY_LF := {
	0: 0, 1: 0, 2: 4, 3: 4, 4: 0, 5: 3, 6: 5, 7: 2, 8: 0, 9: 3, 10: 4,
	11: 5, 12: 1, 13: 5, 14: 2, 15: 5, 16: 4, 17: 3, 18: 4, 19: 1, 20: 2,
	21: 4, 22: 4, 23: 1, 24: 2, 25: 1, 26: 5, 27: 5, 28: 5,
}

## 地貌编号 → 灌木形态（0 矮丛 / 1 球丛 / 2 带刺灌丛）
const SHRUB_BY_LF := {
	0: 1, 1: 1, 2: 0, 3: 0, 4: 1, 5: 0, 6: 2, 7: 2, 8: 1, 9: 1, 10: 0,
	11: 0, 12: 1, 13: 2, 14: 2, 15: 2, 16: 0, 17: 1, 18: 0, 19: 1, 20: 2,
	21: 0, 22: 0, 23: 1, 24: 2, 25: 1, 26: 2, 27: 2, 28: 2,
}

## 地貌编号 → 岩石形态（0 漂砾 / 1 棱角碎石 / 2 碎石堆）
const ROCK_BY_LF := {
	0: 0, 1: 1, 2: 1, 3: 1, 4: 0, 5: 0, 6: 2, 7: 1, 8: 0, 9: 0, 10: 2,
	11: 0, 12: 1, 13: 1, 14: 1, 15: 2, 16: 1, 17: 0, 18: 1, 19: 1, 20: 1,
	21: 2, 22: 1, 23: 0, 24: 1, 25: 1, 26: 2, 27: 2, 28: 2,
}


## 多形态撒点：每个候选点按地貌选 spec，每个 spec 一个 MultiMesh
func _scatter_multi(specs: Array, lf_map: Dictionary, target: int, radius: float,
		seed_i: int, smin: float, smax: float, key: String,
		mat: Material = null) -> Node3D:
	var root := Node3D.new()
	var acc: Array = []
	for i in specs.size():
		acc.append({"trs": [], "cols": []})
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var placed := 0
	var guard := 0
	var ft := Time.get_ticks_msec()
	while placed < target and guard < target * 6:
		guard += 1
		if Time.get_ticks_msec() - ft >= VEG_FRAME_MS:
			await get_tree().process_frame
			ft = Time.get_ticks_msec()
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * radius
		var x := cos(ang) * rad
		var z := sin(ang) * rad
		var ll := lonlat_of(x, z)
		if TG.city_blend(ll.x, ll.y).x > 0.3 or TG.in_town(ll.x, ll.y) or TG.in_settlement(ll.x, ll.y) or on_gate_pavement(ll.x, ll.y):
			continue
		var kind := TG.kind_baked(ll.x, ll.y)
		var prof: Dictionary = TG.BiomeLib.profile_for(kind)
		var dens: float = float(prof.get(key, 0.0))
		dens *= clampf(1.0 - (rad / radius) * 0.75, 0.2, 1.0)
		var mask := TG._vnoise(ll.x * 6.5 + 11.0, ll.y * 6.5 - 7.0, 5150)
		dens *= 0.25 + 1.5 * mask * mask
		# 草密度跟湿度走：半荒漠/荒漠不能按温带草原的密度长草
		dens *= clampf((TG.moist_at(ll.x, ll.y) - 0.12) * 1.55, 0.06, 1.0)
		if dens <= 0.001 or rng.randf() > dens:
			continue
		var si: int = clampi(int(lf_map.get(kind, 0)), 0, acc.size() - 1)
		var b: Dictionary = acc[si]
		if (b["trs"] as Array).size() >= BUCKET_CAP:
			continue
		var h := TG.height_xyz(x, z, center_lon, center_lat, spacing_at(rad))
		var s2 := rng.randf_range(smin, smax)
		var tr := Transform3D()
		tr = tr.scaled(Vector3(s2, s2 * rng.randf_range(0.85, 1.25), s2))
		tr = tr.rotated(Vector3.UP, rng.randf() * TAU)
		tr.origin = Vector3(x, h, z)
		(b["trs"] as Array).append(tr)
		var tc: Color = specs[si]["tint"]
		var k2 := rng.randf_range(0.85, 1.15)
		(b["cols"] as Array).append(Color(tc.r * k2, tc.g * k2, tc.b * k2))
		placed += 1
	for i in specs.size():
		var b: Dictionary = acc[i]
		var trs: Array = b["trs"]
		if trs.is_empty():
			continue
		var node := MultiMeshInstance3D.new()
		node.multimesh = _mm_fill(specs[i]["mesh"], trs, b["cols"])
		# 每种形态可以带自己的材质（草要按图集格子设 uv_scale/uv_offset）
		var spec_mat: Variant = specs[i].get("mat", null)
		if spec_mat != null:
			node.material_override = spec_mat
		elif mat == null:
			var m := StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.roughness = 0.95
			node.material_override = m
		else:
			node.material_override = mat
		root.add_child(node)
	return root


## 十字交叉面片（底边在原点），半宽/高/倾斜可调
## 草丛：3 片交叉面片 + 随机偏移，一丛而不是一根
func _make_grass_card(w: float = 0.55, h: float = 0.58, tilt: float = 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(w * 1000.0 + h * 137.0 + tilt * 31.0)
	for p in 3:
		var a := float(p) * PI / 3.0 + rng.randf() * 0.5
		var ww := w * (0.75 + rng.randf() * 0.5)
		var hh := h * (0.80 + rng.randf() * 0.4)
		var dx := cos(a) * ww
		var dz := sin(a) * ww
		var ox := sin(a) * ww * tilt + (rng.randf() - 0.5) * 0.12
		var oz := -cos(a) * ww * tilt + (rng.randf() - 0.5) * 0.12
		var bx := (rng.randf() - 0.5) * 0.10
		var bz := (rng.randf() - 0.5) * 0.10
		st.set_uv(Vector2(0, 1))
		st.add_vertex(Vector3(-dx + bx, 0, -dz + bz))
		st.set_uv(Vector2(1, 1))
		st.add_vertex(Vector3(dx + bx, 0, dz + bz))
		st.set_uv(Vector2(1, 0))
		st.add_vertex(Vector3(dx + ox, hh, dz + oz))
		st.set_uv(Vector2(0, 1))
		st.add_vertex(Vector3(-dx + bx, 0, -dz + bz))
		st.set_uv(Vector2(1, 0))
		st.add_vertex(Vector3(dx + ox, hh, dz + oz))
		st.set_uv(Vector2(0, 0))
		st.add_vertex(Vector3(-dx + ox, hh, -dz + oz))
	st.generate_normals()
	return st.commit()


## 撒点分帧预算（毫秒）：每撒这么多就交还一帧，加载条才不卡
const VEG_FRAME_MS := 16
## 植被总开关：现在关掉（等甘的写实资产接入后再打开）。
## 关掉同时省掉 11500 棵树 + 38000 丛草的撒点时间。
const VEG_ENABLED := true


## 粗网格双线性取高度（配合 _scatter_multi 里的 hgrid）
func _grid_h(g: PackedFloat32Array, n: int, fx: float, fz: float) -> float:
	fx = clampf(fx, 0.0, float(n) - 0.001)
	fz = clampf(fz, 0.0, float(n) - 0.001)
	var x0 := int(fx)
	var z0 := int(fz)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var s := n + 1
	var h00 := g[z0 * s + x0]
	var h10 := g[z0 * s + x0 + 1]
	var h01 := g[(z0 + 1) * s + x0]
	var h11 := g[(z0 + 1) * s + x0 + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func _scatter_props(mesh: Mesh, target: int, radius: float, seed_i: int,
		smin: float, smax: float, tint: Color, key: String,
		mat: Material = null) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = target
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var placed := 0
	var guard := 0
	# 小半径撒点（草）：先把这片地的高度按粗网格采一遍，之后双线性插值。
	# height_xyz 是 145 µs/点，草有 1.6 万个，光算高度就 2.3 秒；插值后约 3 µs/点，
	# 误差 0.3 m 以内（草 0.5 m 高，看不出来）。
	var hgrid := PackedFloat32Array()
	var hn := 0
	var hstep := 1.0
	if radius <= 300.0:
		hn = 48
		hstep = radius * 2.0 / float(hn)
		hgrid.resize((hn + 1) * (hn + 1))
		var sp0 := spacing_at(radius)
		for gy in hn + 1:
			for gx in hn + 1:
				var xx := -radius + float(gx) * hstep
				var zz := -radius + float(gy) * hstep
				hgrid[gy * (hn + 1) + gx] = TG.height_xyz(xx, zz, center_lon, center_lat, sp0)
	var ft := Time.get_ticks_msec()
	while placed < target and guard < target * 6:
		guard += 1
		if Time.get_ticks_msec() - ft >= VEG_FRAME_MS:
			await get_tree().process_frame
			ft = Time.get_ticks_msec()   # 恢复后再计时，否则帧等待会被算进预算
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * radius
		var x := cos(ang) * rad
		var z := sin(ang) * rad
		var ll := lonlat_of(x, z)
		if TG.city_blend(ll.x, ll.y).x > 0.3 or TG.in_town(ll.x, ll.y) or TG.in_settlement(ll.x, ll.y) or on_gate_pavement(ll.x, ll.y):
			continue
		# 查预烘焙编号图（0.5 µs/次）就够判密度组，不必再算一遍完整分类
		var kind := TG.kind_baked(ll.x, ll.y)
		var prof: Dictionary = TG.BiomeLib.profile_for(kind)
		var dens: float = float(prof.get(key, 0.0))
		# 距离衰减：近处密、远处疏，最外圈基本没有（杂物 LOD）
		dens *= clampf(1.0 - (rad / radius) * 0.75, 0.2, 1.0)
		# 密度遮罩：低频噪声形成成片的疏密区
		var mask := TG._vnoise(ll.x * 6.5 + 11.0, ll.y * 6.5 - 7.0, 5150)
		dens *= 0.25 + 1.5 * mask * mask
		# 草密度跟湿度走：半荒漠/荒漠不能按温带草原的密度长草
		dens *= clampf((TG.moist_at(ll.x, ll.y) - 0.12) * 1.55, 0.06, 1.0)
		if dens <= 0.001 or rng.randf() > dens:
			continue
		var h := 0.0
		if hn > 0:
			h = _grid_h(hgrid, hn, (x + radius) / hstep, (z + radius) / hstep)
		else:
			h = TG.height_xyz(x, z, center_lon, center_lat, spacing_at(rad))
		var s := rng.randf_range(smin, smax)
		var tr := Transform3D()
		tr = tr.scaled(Vector3(s, s * rng.randf_range(0.85, 1.25), s))
		tr = tr.rotated(Vector3.UP, rng.randf() * TAU)
		tr.origin = Vector3(x, h, z)
		mm.set_instance_transform(placed, tr)
		var k := rng.randf_range(0.85, 1.15)
		mm.set_instance_color(placed, Color(tint.r * k, tint.g * k, tint.b * k))
		placed += 1
	mm.instance_count = placed
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	if mat == null:
		var m2 := StandardMaterial3D.new()
		m2.vertex_color_use_as_albedo = true
		m2.roughness = 0.95
		node.material_override = m2
	else:
		node.material_override = mat
	return node


## 灌木三种：0 松软矮丛 / 1 紧密球丛 / 2 带刺灌丛
func _make_shrub(kind: int = 0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offs: Array
	var sizes: Array
	match kind:
		1:
			offs = [Vector3(0, 0.45, 0), Vector3(0.28, 0.38, 0.16)]
			sizes = [0.55, 0.42]
		2:
			offs = [Vector3(0, 0.50, 0), Vector3(0.34, 0.36, 0.2), Vector3(-0.30, 0.40, -0.24)]
			sizes = [0.34, 0.26, 0.22]
		_:
			offs = [Vector3(0, 0.55, 0), Vector3(0.55, 0.40, 0.2), Vector3(-0.45, 0.45, -0.3)]
			sizes = [0.62, 0.46, 0.40]
	for i in offs.size():
		var s := SphereMesh.new()
		s.radius = float(sizes[i])
		s.height = float(sizes[i]) * (1.5 if kind != 2 else 1.9)
		s.radial_segments = 7 if kind != 2 else 5
		s.rings = 3
		st.append_from(s, 0, Transform3D(Basis(Vector3.UP, float(i) * 1.1), offs[i]))
	st.generate_normals()
	return st.commit()


## 岩石三种：0 圆漂砾 / 1 棱角碎石 / 2 碎石堆
func _make_rock(kind: int = 0) -> ArrayMesh:
	var st := SurfaceTool.new()
	if kind == 2:
		for i in 3:
			var s2 := SphereMesh.new()
			s2.radius = 0.34 + 0.12 * float(i)
			s2.height = s2.radius * 1.1
			s2.radial_segments = 5
			s2.rings = 3
			var off := Vector3(float(i) * 0.42 - 0.42, 0.12 + 0.05 * float(i), float(i % 2) * 0.3)
			st.append_from(s2, 0, Transform3D(Basis(), off))
		st.generate_normals()
		return st.commit()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.25 if kind == 0 else 0.95
	sm.radial_segments = 7 if kind == 0 else 5
	sm.rings = 4
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for i in verts.size():
		var v := verts[i]
		if kind == 0:
			var d := 0.62 + 0.55 * absf(TG._vnoise(v.x * 2.1 + 7.0, v.z * 2.1 - 3.0, 91))
			verts[i] = v.normalized() * d
		else:
			# 棱角：把球面推到最近的轴向平面上，做出块状
			var nn := v.normalized()
			var ax := Vector3(roundf(nn.x * 1.6) * 0.62, roundf(nn.y * 1.6) * 0.55,
					roundf(nn.z * 1.6) * 0.62)
			verts[i] = (nn * 0.45 + ax.normalized() * 0.55).normalized() * 0.9
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in idx.size():
		st2.add_vertex(verts[idx[i]])
	st2.generate_normals()
	return st2.commit()


## 石芽/风蚀柱：上细下粗的锥柱，带噪声
func _make_spire(ratio: float, seed_i: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 6
	var levels := 5
	for li in levels:
		var y0 := float(li) / float(levels)
		var y1 := float(li + 1) / float(levels)
		var r0 := (1.0 - y0 * 0.85) * 0.5
		var r1 := (1.0 - y1 * 0.85) * 0.5
		for s in seg:
			var a0 := TAU * float(s) / float(seg)
			var a1 := TAU * float(s + 1) / float(seg)
			var n := 0.82 + 0.36 * TG._vnoise(float(li) * 1.7, float(s) * 0.9, seed_i)
			var p00 := Vector3(cos(a0) * r0 * n, y0, sin(a0) * r0 * n)
			var p01 := Vector3(cos(a1) * r0 * n, y0, sin(a1) * r0 * n)
			var p10 := Vector3(cos(a0) * r1 * n, y1, sin(a0) * r1 * n)
			var p11 := Vector3(cos(a1) * r1 * n, y1, sin(a1) * r1 * n)
			st.add_vertex(p00)
			st.add_vertex(p11)
			st.add_vertex(p10)
			st.add_vertex(p00)
			st.add_vertex(p01)
			st.add_vertex(p11)
	st.generate_normals()
	return st.commit()


## 芦苇：几根细长片
func _make_reeds() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 515
	for i in 7:
		var a := rng.randf() * TAU
		var r := rng.randf() * 0.25
		var bx := cos(a) * r
		var bz := sin(a) * r
		var h := 0.9 + rng.randf() * 0.8
		var w := 0.035
		var lean := (rng.randf() - 0.5) * 0.3
		st.add_vertex(Vector3(bx - w, 0.0, bz))
		st.add_vertex(Vector3(bx + w, 0.0, bz))
		st.add_vertex(Vector3(bx + lean, h, bz))
		st.add_vertex(Vector3(bx - w, 0.0, bz))
		st.add_vertex(Vector3(bx + lean, h, bz))
		st.add_vertex(Vector3(bx - w + lean, h, bz))
	st.generate_normals()
	return st.commit()


## 只在该地貌自己的区域撒专属杂物
func _scatter_special(mesh: Mesh, target: int, radius: float, seed_i: int,
		smin: float, smax: float, tint: Color, kind: int, match_lf: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = target
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var placed := 0
	var guard := 0
	# 先花 9 次采样探一下这片地方有没有这种地貌：没有就直接返回，
	# 省掉上千次注定失败的 landform_kind（以前 6 组专属杂物全空还要各跑 1750 次）
	var probe_hit := false
	for k in 9:
		var aa := TAU * float(k) / 8.0
		var rr := radius * (0.0 if k == 0 else 0.65)
		var l2 := lonlat_of(cos(aa) * rr, sin(aa) * rr)
		if TG.kind_baked(l2.x, l2.y) == match_lf:
			probe_hit = true
			break
	if not probe_hit:
		mm.instance_count = 0
		var empty := MultiMeshInstance3D.new()
		empty.multimesh = mm
		var em := StandardMaterial3D.new()
		em.vertex_color_use_as_albedo = true
		empty.material_override = em
		return empty
	var ft := Time.get_ticks_msec()
	while placed < target and guard < target * 5:
		guard += 1
		if Time.get_ticks_msec() - ft >= VEG_FRAME_MS:
			await get_tree().process_frame
			ft = Time.get_ticks_msec()   # 恢复后再计时，否则帧等待会被算进预算
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * radius
		var x := cos(ang) * rad
		var z := sin(ang) * rad
		var ll := lonlat_of(x, z)
		if TG.city_blend(ll.x, ll.y).x > 0.3 or TG.in_town(ll.x, ll.y) or TG.in_settlement(ll.x, ll.y) or on_gate_pavement(ll.x, ll.y):
			continue
		if TG.kind_baked(ll.x, ll.y) != match_lf:
			continue
		var prof: Dictionary = TG.BiomeLib.profile_for(match_lf)
		if int(prof.get("special_kind", 0)) != kind:
			continue
		if rng.randf() > float(prof.get("special_density", 0.0)):
			continue
		var h := TG.height_xyz(x, z, center_lon, center_lat, spacing_at(rad))
		var s := rng.randf_range(smin, smax)
		var tr := Transform3D()
		tr = tr.scaled(Vector3(s, s * rng.randf_range(0.8, 1.35), s))
		tr = tr.rotated(Vector3.UP, rng.randf() * TAU)
		tr.origin = Vector3(x, h - 0.1, z)
		mm.set_instance_transform(placed, tr)
		var k := rng.randf_range(0.85, 1.15)
		mm.set_instance_color(placed, Color(tint.r * k, tint.g * k, tint.b * k))
		placed += 1
	mm.instance_count = placed
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	node.material_override = mat
	print("[杂物] 专属 %d 号 放了 %d 个（守卫 %d 次）" % [kind, placed, guard])
	return node


func _build_props(progress: Callable = Callable()) -> void:
	if not VEG_ENABLED:
		print("[植被] 已关闭（VEG_ENABLED=false），跳过草/灌木/岩石")
		return
	if _veg == null:
		return
	# 草：6 种形态，按地貌选；芦苇只长在河谷/湿地/三角洲
	var gsh: Shader = load("res://shaders/grass.gdshader")
	var gmat := ShaderMaterial.new()
	if gsh != null:
		gmat.shader = gsh
		gmat.set_shader_parameter("albedo_tex", _make_grass_tex())
		gmat.set_shader_parameter("tint", Color(1.0, 1.0, 1.0))
		gmat.set_shader_parameter("wind_strength", 1.0)
	# 草卡片图集是 4×4：每种形态取其中一格（按顺序排）
	var grass_specs: Array = []
	var gi := 0
	for g in GRASS_KINDS:
		var gm := ShaderMaterial.new()
		if gsh != null:
			gm.shader = gsh
			gm.set_shader_parameter("albedo_tex", _make_grass_tex(_grass_sheet_for_climate()))
			gm.set_shader_parameter("tint", Color(1.0, 1.0, 1.0))
			gm.set_shader_parameter("wind_strength", 1.0)
			gm.set_shader_parameter("uv_scale", Vector2(0.25, 0.25))
			gm.set_shader_parameter("uv_offset", Vector2(float(gi % 4) * 0.25, float(gi / 4) * 0.25))
		grass_specs.append({
			"mesh": _make_grass_card(float(g[1]), float(g[2]), float(g[3])),
			"tint": Color(g[4], g[5], g[6]),
			"mat": gm,
		})
		gi += 1
	_veg.add_child(await _scatter_multi(grass_specs, GRASS_BY_LF, 14000, 160.0, 7001,
			0.85, 1.35, "grass", gmat))
	if progress.is_valid():
		progress.call(0.95)

	# 灌木：优先用甘的 glb（shrub_*），没有就退回程序生成
	var shrub_glb := _load_prop_meshes("shrub_")
	var shrub_specs: Array = []
	if not shrub_glb.is_empty():
		for i in mini(3, shrub_glb.size()):
			shrub_specs.append({"mesh": shrub_glb[i], "tint": Color(1, 1, 1)})
	else:
		shrub_specs = [
			{"mesh": _make_shrub(0), "tint": Color(0.22, 0.32, 0.15)},
			{"mesh": _make_shrub(1), "tint": Color(0.26, 0.34, 0.18)},
			{"mesh": _make_shrub(2), "tint": Color(0.30, 0.31, 0.18)},
		]
	_veg.add_child(await _scatter_multi(shrub_specs, SHRUB_BY_LF, 2600, 600.0, 7002,
			0.7, 1.6, "shrub", _tree_mat()))
	# 岩石：优先用甘的 glb（rock_*）
	var rock_glb := _load_prop_meshes("rock_")
	var rock_specs: Array = []
	if not rock_glb.is_empty():
		for i in mini(3, rock_glb.size()):
			rock_specs.append({"mesh": rock_glb[i], "tint": Color(1, 1, 1)})
	else:
		rock_specs = [
			{"mesh": _make_rock(0), "tint": Color(0.42, 0.41, 0.38)},
			{"mesh": _make_rock(1), "tint": Color(0.46, 0.44, 0.40)},
			{"mesh": _make_rock(2), "tint": Color(0.38, 0.37, 0.35)},
		]
	_veg.add_child(await _scatter_multi(rock_specs, ROCK_BY_LF, 1400, 1200.0, 7003,
			0.35, 1.1, "rock", _tree_mat()))
	if progress.is_valid():
		progress.call(0.97)

	# 各地貌的专属杂物（石芽 / 风蚀柱 / 土柱 / 漂砾 / 芦苇）
	var spire_a := _make_spire(1.0, 331)
	var spire_b := _make_spire(1.4, 332)
	var reeds := _make_reeds()
	var boulder := _make_rock()
	var specials := [
		[12, spire_a, Color(0.56, 0.54, 0.50), 900.0, 0.7, 2.4, 1],   # 喀斯特石芽
		[13, spire_b, Color(0.60, 0.48, 0.36), 1100.0, 1.2, 3.6, 2],  # 雅丹风蚀柱
		[14, spire_a, Color(0.58, 0.47, 0.33), 900.0, 0.6, 2.0, 3],   # 黄土土柱
		[2, boulder, Color(0.46, 0.45, 0.43), 1000.0, 0.8, 2.8, 4],   # 山地漂砾
		[16, boulder, Color(0.50, 0.52, 0.54), 1000.0, 1.0, 3.4, 4],  # 冰川漂砾
		[17, reeds, Color(0.34, 0.42, 0.20), 260.0, 0.8, 1.4, 5],     # 三角洲芦苇
	]
	for sp in specials:
		var match_lf: int = sp[0]
		var mesh: Mesh = sp[1]
		var col: Color = sp[2]
		var rad: float = sp[3]
		_veg.add_child(await _scatter_special(mesh, 350, rad, 7100 + match_lf,
				float(sp[4]), float(sp[5]), col, int(sp[6]), match_lf))
	print("[植被] 杂物：草/灌木/岩石 已撒")


## 树用图集：左半树皮、右半叶片（RGBA）
static var _tree_tex: ImageTexture


static var _tree_mat_cache: StandardMaterial3D

## 树/灌木/岩石共用材质：共享图集 + alpha 裁剪 + 整体提亮
func _tree_mat() -> StandardMaterial3D:
	if _tree_mat_cache != null:
		return _tree_mat_cache
	var m := StandardMaterial3D.new()
	var tex := _tree_albedo()
	if tex != null:
		m.albedo_texture = tex
	m.albedo_color = Color(1.45, 1.45, 1.35)   # 甘的模型偏暗，整体提亮
	m.vertex_color_use_as_albedo = false       # 不用顶点色：树冠内部暗部会把整棵压黑
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.28
	m.roughness = 0.92
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_tree_mat_cache = m
	return m


## 树的反照率贴图：甘的共享图集优先，没有就退回程序生成的
func _tree_albedo() -> Texture2D:
	var path := GP.d("textures/bark_leaf_atlas.png")
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(_abs_path(path))
		if img != null and not img.is_empty():
			img.fix_alpha_edges()
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return _make_tree_tex()


func _make_tree_tex() -> ImageTexture:
	if _tree_tex != null:
		return _tree_tex
	var real: Image = Image.load_from_file(_abs_path(GP.d("textures/tree_atlas.png")))
	if real != null and not real.is_empty():
		real.generate_mipmaps()
		_tree_tex = ImageTexture.create_from_image(real)
		print("[植被] 使用真实树皮/树叶图集 %dx%d" % [real.get_width(), real.get_height()])
		return _tree_tex
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9911
	# 左半：树皮
	for y in h:
		for x in 256:
			var v := 0.30 + 0.16 * TG._vnoise(float(x) * 0.09, float(y) * 0.03, 313)
			var crack := TG._vnoise(float(x) * 0.35, float(y) * 0.06, 314)
			var k := v * (0.75 + 0.45 * crack)
			img.set_pixel(x, y, Color(k * 1.05, k * 0.86, k * 0.62, 1.0))
	# 右半：叶片团（alpha）
	for i in 220:
		var cx := 256.0 + rng.randf() * 250.0
		var cy := rng.randf() * 250.0
		var rr := 6.0 + rng.randf() * 16.0
		var g := 0.22 + rng.randf() * 0.28
		var col := Color(g * 0.72, g * 1.05, g * 0.55, 1.0)
		for yy in range(int(cy - rr), int(cy + rr) + 1):
			for xx in range(int(cx - rr), int(cx + rr) + 1):
				if xx < 256 or xx >= w or yy < 0 or yy >= h:
					continue
				var d := Vector2(float(xx) - cx, float(yy) - cy).length()
				if d < rr * (0.75 + 0.35 * TG._vnoise(float(xx) * 0.2, float(yy) * 0.2, 315)):
					var a := 1.0 - clampf((d / rr - 0.7) / 0.3, 0.0, 1.0)
					if a > 0.25:
						img.set_pixel(xx, yy, Color(col.r, col.g, col.b, 1.0))
	img.generate_mipmaps()
	_tree_tex = ImageTexture.create_from_image(img)
	return _tree_tex


## 一片叶卡（两侧各一张）
func _add_leaf_card(st: SurfaceTool, center: Vector3, size: float, yaw: float, tilt: float) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt)
	var hw := size * 0.5
	for s in 2:
		var b := basis * Basis(Vector3.UP, float(s) * PI * 0.5)
		var p0 := center - b * Vector3(hw, hw, 0.0)
		var p1 := center - b * Vector3(-hw, hw, 0.0)
		var p2 := center - b * Vector3(-hw, -hw, 0.0)
		var p3 := center - b * Vector3(hw, -hw, 0.0)
		var uv0 := Vector2(0.0, 0.0)
		var uv1 := Vector2(1.0, 0.0)
		var uv2 := Vector2(1.0, 1.0)
		var uv3 := Vector2(0.0, 1.0)
		st.set_uv(uv0)
		st.add_vertex(p0)
		st.set_uv(uv1)
		st.add_vertex(p1)
		st.set_uv(uv2)
		st.add_vertex(p2)
		st.set_uv(uv0)
		st.add_vertex(p0)
		st.set_uv(uv2)
		st.add_vertex(p2)
		st.set_uv(uv3)
		st.add_vertex(p3)


## 叶冠：一圈随机朝向的叶卡，装在椭球里（冠幅/冠高/冠心可调）
func _make_leaf_canopy(count: int, cr: float, ch: float, cy: float,
		s0: float, s1: float, seed_i: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	for i in count:
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * cr
		var y := cy + (rng.randf() - 0.5) * ch
		var center := Vector3(cos(a) * rr, y, sin(a) * rr)
		# 每片叶簇一点色差，避免一片死绿
		var k := 0.90 + rng.randf() * 0.22
		st.set_color(Color(k, k * 1.02, k * 0.92))
		_add_leaf_card(st, center, s0 + rng.randf() * (s1 - s0),
				rng.randf() * TAU, (rng.randf() - 0.5) * 1.2)
	st.generate_normals()
	return st.commit()


## ── 树种表：20 种生长型，覆盖全球主要生物群区 ──────────────────────────
## 每项：[名字, 形态, 干高, 干半径, 冠半径, 冠高, 冠心高, 层数, 叶卡数, 颜色]
## 形态：cone 锥层 / column 柱状 / solid 实心冠 / cards 叶卡冠 / palm 羽状 / bamboo 竹丛
## 只是"形状参数"：真正决定像哪儿的，是下面的 tree_mix() 群落规则。
static var _kinds: Array = []


static func tree_kinds() -> Array:
	if not _kinds.is_empty():
		return _kinds
	_kinds = [
		["云杉", "cone", 3.0, 0.14, 1.6, 1.9, 1.2, 6, 0, Color(0.17, 0.26, 0.21)],
		["冷杉", "cone", 2.4, 0.15, 1.9, 2.3, 1.0, 5, 0, Color(0.19, 0.29, 0.23)],
		["松", "cone", 4.4, 0.17, 2.1, 1.9, 4.2, 2, 0, Color(0.24, 0.32, 0.22)],
		["落叶松", "cone", 3.6, 0.13, 1.3, 1.7, 1.4, 5, 0, Color(0.35, 0.37, 0.23)],
		["白桦", "cards", 3.2, 0.10, 1.1, 1.1, 3.4, 0, 24, Color(0.44, 0.50, 0.32)],
		["橡", "cards", 2.6, 0.27, 2.7, 1.5, 3.4, 0, 38, Color(0.26, 0.34, 0.20)],
		["榆", "cards", 3.6, 0.18, 2.0, 1.4, 3.8, 0, 30, Color(0.32, 0.38, 0.24)],
		["柳", "cards", 1.8, 0.21, 2.3, 0.9, 2.2, 0, 32, Color(0.40, 0.46, 0.28)],
		["杨", "cards", 4.2, 0.14, 1.0, 2.1, 4.4, 0, 20, Color(0.36, 0.42, 0.26)],
		["樟", "cards", 3.0, 0.23, 2.5, 1.7, 3.6, 0, 42, Color(0.20, 0.32, 0.20)],
		["榕", "cards", 2.4, 0.33, 3.5, 1.1, 3.0, 0, 48, Color(0.18, 0.30, 0.18)],
		["竹", "bamboo", 5.0, 0.05, 0.8, 1.1, 4.6, 0, 10, Color(0.36, 0.46, 0.24)],
		["棕榈", "palm", 5.4, 0.15, 1.7, 0.5, 5.4, 0, 0, Color(0.30, 0.40, 0.22)],
		["金合欢", "cards", 3.2, 0.15, 3.0, 0.7, 4.4, 0, 26, Color(0.34, 0.36, 0.24)],
		["橄榄", "cards", 2.0, 0.19, 1.7, 1.1, 2.6, 0, 24, Color(0.36, 0.40, 0.32)],
		["柏", "column", 1.8, 0.17, 0.75, 4.4, 2.2, 1, 0, Color(0.18, 0.26, 0.20)],
		["柽柳", "cards", 1.6, 0.13, 1.5, 0.9, 2.0, 0, 16, Color(0.42, 0.42, 0.26)],
		["猴面包", "solid", 2.0, 0.85, 2.5, 1.3, 3.2, 0, 0, Color(0.36, 0.34, 0.24)],
		["高山矮松", "cone", 1.0, 0.11, 1.5, 0.9, 0.9, 2, 0, Color(0.20, 0.26, 0.20)],
		["苔原矮桦", "solid", 0.5, 0.09, 0.7, 0.45, 0.4, 0, 0, Color(0.38, 0.40, 0.30)],
	]
	return _kinds


## ── 群落规则：一个地区的树种组成（带优势度），而不是"一个温度带一种树" ──
## 返回 [[树种下标, 权重], ...]；权重是相对值，抽签用。
static func tree_mix(band: Vector2i, h: float, lf: int) -> Array:
	var t: int = band.x
	var m: int = band.y
	# 旱区特例：暖到温带的荒漠/半荒漠不按"温湿带"那套配树，改成
	# 近水（河谷/湿地/海岸/三角洲）→ 胡杨；否则 → 梭梭（暂时借用柽柳槽位 16）
	if t >= 3 and m <= 1:
		var wet_lf := (lf == 5 or lf == 9 or lf == 11 or lf == 17)
		if wet_lf:
			return [[18, 6], [7, 2], [8, 1]]
		return [[16, 6], [18, 2], [7, 1]]
	var out: Array = [[2, 1]]
	if t <= 1:
		out = [[0, 5], [3, 3], [4, 2]] if m >= 2 else [[0, 7], [3, 3]]
	elif t == 2:
		out = [[0, 3], [1, 2], [2, 2], [4, 2], [3, 1]]
	elif t == 3:
		if m >= 4:
			out = [[5, 4], [6, 3], [8, 2], [2, 1]]
		elif m == 3:
			out = [[5, 3], [6, 2], [2, 2], [4, 2], [8, 1]]
		elif m == 2:
			out = [[2, 4], [6, 2], [7, 2], [4, 2]]
		else:
			out = [[16, 4], [8, 3], [2, 3]]
	elif t == 4:
		if m >= 4:
			out = [[9, 4], [5, 2], [11, 2], [6, 2]]
		elif m == 3:
			out = [[9, 3], [5, 3], [11, 1], [2, 3]]
		elif m == 2:
			out = [[2, 3], [14, 2], [15, 2], [16, 2]]
		else:
			out = [[16, 5], [14, 3], [15, 2]]
	elif t == 5:
		if m >= 4:
			out = [[9, 3], [10, 2], [11, 3], [12, 1]]
		elif m == 3:
			out = [[9, 3], [11, 2], [2, 2], [10, 1]]
		elif m == 2:
			out = [[14, 3], [15, 3], [2, 2], [16, 1]]
		else:
			out = [[16, 4], [14, 3], [12, 2]]
	else:
		if m >= 4:
			out = [[10, 3], [12, 3], [11, 2], [9, 2]]
		elif m == 3:
			out = [[13, 3], [12, 3], [10, 2], [17, 1]]
		elif m == 2:
			out = [[13, 4], [17, 3], [12, 2]]
		else:
			out = [[12, 4], [13, 3], [16, 1]]
	# 海拔带：越高越矮、越针叶
	if h > 3600.0:
		out = [[19, 6], [18, 3]]
	elif h > 2600.0 and t <= 4:
		out = [[18, 4], [0, 3], [2, 2], [4, 1]]
	elif h > 1700.0 and t <= 3:
		out = [[0, 4], [2, 3], [4, 2], [18, 1]]
	# 河谷 / 湿地 / 沙地：地貌级的" riparian "覆盖
	if lf == 5:
		out = [[7, 5], [8, 3], [6, 1]]
	elif lf == 9 or lf == 17:
		out = [[7, 5], [8, 2], [16, 1]]
	elif lf == 6 or lf == 26 or lf == 15:
		out = [[16, 5], [8, 2], [13, 1]]
	return out


## 树干 + 冠（叶卡冠只出枝干，叶子由 _make_tree_leaf 单独出）
func _make_tree_parts(idx: int, variant: int) -> Dictionary:
	var k: Array = tree_kinds()[idx]
	var form: String = k[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + idx * 17 + variant * 7919
	var vj := 1.0 + float(variant) * 0.16 + (rng.randf() - 0.5) * 0.10
	var th: float = float(k[2]) * vj
	var tr: float = float(k[3])
	var cr: float = float(k[4]) * (0.94 + float(variant) * 0.12)
	var ch: float = float(k[5]) * vj
	var cy: float = float(k[6]) * vj
	var layers: int = int(k[7])
	# 树干（树皮）与树冠（针叶绿）分开出，才能用不同材质
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cr_st := SurfaceTool.new()
	cr_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_crown := false
	if form != "bamboo":
		var trunk := CylinderMesh.new()
		trunk.top_radius = tr * 0.55
		trunk.bottom_radius = tr
		trunk.height = th
		trunk.radial_segments = 6
		st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, th * 0.5, 0)))
	match form:
		"cone":
			has_crown = true
			for i in layers:
				var c := CylinderMesh.new()
				c.top_radius = 0.0
				c.bottom_radius = cr * (1.0 - 0.13 * float(i))
				c.height = ch * (1.0 - 0.10 * float(i))
				c.radial_segments = 7
				cr_st.append_from(c, 0, Transform3D(Basis(),
						Vector3(0, cy + float(i) * ch * 0.58, 0)))
		"column":
			has_crown = true
			var c2 := CylinderMesh.new()
			c2.top_radius = 0.0
			c2.bottom_radius = cr
			c2.height = ch
			c2.radial_segments = 8
			cr_st.append_from(c2, 0, Transform3D(Basis(), Vector3(0, cy + ch * 0.5, 0)))
		"solid":
			has_crown = true
			var s := SphereMesh.new()
			s.radius = cr
			s.height = ch * 2.0
			s.radial_segments = 10
			s.rings = 5
			cr_st.append_from(s, 0, Transform3D(Basis(), Vector3(0, cy + ch, 0)))
		"cards":
			for i in 3:
				var br := CylinderMesh.new()
				br.top_radius = 0.04
				br.bottom_radius = tr * 0.5
				br.height = th * 0.8
				br.radial_segments = 4
				var ang := float(i) * TAU / 3.0 + rng.randf() * 0.5
				var b := Basis(Vector3.UP, ang) * Basis(Vector3.RIGHT, 0.55)
				st.append_from(br, 0, Transform3D(b,
						Vector3(cos(ang) * tr, th * 0.95, sin(ang) * tr)))
		"palm":
			has_crown = true
			for i in 7:
				var frond := BoxMesh.new()
				frond.size = Vector3(cr * 1.9, 0.06, 0.42)
				var ang2 := float(i) * TAU / 7.0
				var b2 := Basis(Vector3.UP, ang2) * Basis(Vector3.FORWARD, -0.20)
				cr_st.append_from(frond, 0, Transform3D(b2,
						Vector3(cos(ang2) * cr * 0.85, cy, sin(ang2) * cr * 0.85)))
		"bamboo":
			has_crown = true
			for i in 4:
				var culm := CylinderMesh.new()
				culm.top_radius = tr * 0.6
				culm.bottom_radius = tr
				culm.height = th * (0.85 + rng.randf() * 0.3)
				culm.radial_segments = 4
				var off := Vector3((rng.randf() - 0.5) * 0.8, 0, (rng.randf() - 0.5) * 0.8)
				var tilt := Basis(Vector3.RIGHT, (rng.randf() - 0.5) * 0.12)
				cr_st.append_from(culm, 0, Transform3D(tilt,
						off + Vector3(0, culm.height * 0.5, 0)))
	st.generate_normals()
	cr_st.generate_normals()
	return {"trunk": st.commit(), "crown": cr_st.commit() if has_crown else null}


func _make_tree_leaf(idx: int, variant: int) -> ArrayMesh:
	var k: Array = tree_kinds()[idx]
	if int(k[8]) <= 0:
		return null
	return _make_leaf_canopy(int(k[8]), float(k[4]), float(k[5]), float(k[6]),
			0.9 + float(int(k[4]) > 2) * 0.5, 1.9 + float(int(k[4]) > 2) * 0.6,
			3000 + idx * 31 + variant * 977)


## 抽签：按权重从 mix 里挑一个树种
func _pick_weighted(mix: Array, rng: RandomNumberGenerator) -> int:
	var tot := 0.0
	for e in mix:
		tot += float(e[1])
	if tot <= 0.0:
		return 2
	var r := rng.randf() * tot
	for e in mix:
		r -= float(e[1])
		if r <= 0.0:
			return int(e[0])
	return int(mix[mix.size() - 1][0])


## 实例颜色：树种本色 × 当地基色 × 随机亮度，保持区域色彩统一
func _tree_color(ki: int, biome: int, rng: RandomNumberGenerator) -> Color:
	var t: Color = tree_kinds()[ki][9]
	var bc := TG.biome_color(biome)
	var c := t.lerp(Color(bc.r * 0.85, bc.g * 0.90, bc.b * 0.70), 0.22)
	var k := 0.88 + rng.randf() * 0.24
	return Color(c.r * k, c.g * k, c.b * k)


const BUCKET_CAP := 4000


## 注意：MultiMesh 的 instance_count 一旦重新赋值，缓冲区会被清空（4.7 实测），
## 所以必须先知道实例数、再一次性填，不能"先大后截断"。
func _mm_fill(mesh: Mesh, trs: Array, cols: Array) -> MultiMesh:
	var n := trs.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n
	for i in n:
		mm.set_instance_transform(i, trs[i])
		mm.set_instance_color(i, cols[i])
	return mm


## T25a：该点坡度（度）。用 44 m 间距的 DEM 差分，够判断"崖面不长树"
func _slope_deg_at(ll: Vector2) -> float:
	var d := 0.0004
	var h0: float = TG.dem_at(ll.x, ll.y)
	var hx: float = TG.dem_at(ll.x + d, ll.y)
	var hy: float = TG.dem_at(ll.x, ll.y + d)
	var mx: float = maxf(d * 111320.0 * cos(deg_to_rad(ll.y)), 1.0)
	var my: float = d * 111320.0
	var gx: float = (hx - h0) / mx
	var gy: float = (hy - h0) / my
	return rad_to_deg(atan(sqrt(gx * gx + gy * gy)))


func _build_vegetation(progress: Callable = Callable()) -> void:
	if not VEG_ENABLED:
		return
	# 诊断：--noveg 不铺植被（只用于性能对照，不影响默认行为）
	if OS.get_cmdline_user_args().has("--noveg"):
		print("[诊断] 植被已跳过（--noveg）")
		return
	if _veg != null:
		_veg.queue_free()
		_veg = null

	if TG.city_blend(center_lon, center_lat).x > 0.95:
		print("[植被] 城区内，跳过")
		return

	var assets := _load_tree_assets()
	# 物种下标 → 该物种的变体列表（每个变体带 3 级 LOD）
	var by_species := {}
	for a in assets:
		var sp: int = int(a["species"])
		if not by_species.has(sp):
			by_species[sp] = []
		(by_species[sp] as Array).append(a)
	var buckets := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 20290
	var radius := 3400.0
	# 目标棵数按「本区域平均树密度 × 面积」估，不再固定 9000 铺满（沙漠/高原应该少，密林多）
	var aim := 9000
	var dsum := 0.0
	for i in 300:
		var a2 := rng.randf() * TAU
		var r2 := sqrt(rng.randf()) * radius
		var q := lonlat_of(cos(a2) * r2, sin(a2) * r2)
		var hq: float = TG.dem_at(q.x, q.y)
		if hq > 2200.0:
			continue
		dsum += TG.tree_density(TG.biome_at(q.x, q.y, hq))
	aim = clampi(int(dsum / 300.0 * 26000.0), 200, 9000)
	var count := aim
	print("[植被] 目标棵数 %d（平均密度 %.2f × 26000，上限 9000）" % [aim, dsum / 300.0])
	var placed := 0
	var guard := 0
	var skip_alt := 0
	var skip_slope := 0
	var skip_bare := 0
	var h_max := 0.0
	var sl_max := 0.0
	var dbg_n := 0
	var ft := Time.get_ticks_msec()
	while placed < count and guard < 42000:
		guard += 1
		if Time.get_ticks_msec() - ft >= VEG_FRAME_MS:
			if progress.is_valid():
				progress.call(0.88 + 0.07 * float(placed) / float(count))
			await get_tree().process_frame
			ft = Time.get_ticks_msec()   # 恢复后再计时，否则帧等待会被算进预算
		var ang := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * radius
		var x := cos(ang) * rad
		var z := sin(ang) * rad
		var ll := lonlat_of(x, z)
		if TG.city_blend(ll.x, ll.y).x > 0.3 or TG.in_town(ll.x, ll.y) or TG.in_settlement(ll.x, ll.y) or on_gate_pavement(ll.x, ll.y):
			continue
		var h_rough := TG.dem_at(ll.x, ll.y)
		if dbg_n < 3:
			dbg_n += 1
			print("[植被] 样本%d: 局部(%.0f, %.0f) → ll(%.4f, %.4f) dem=%.1f m 中心(%.4f, %.4f)"
					% [dbg_n, x, z, ll.x, ll.y, h_rough, center_lon, center_lat])
		# 水下不长东西（海/湖）
		if h_rough < 0.5 and TG.is_water(ll.x, ll.y):
			continue
		# 河面及河岸湿带也不长树：水面高度 + 岸边 8 m 内一律跳过
		var rv := RiverSurface.profile(ll.x, ll.y)
		if rv.y > 0.0 and rv.z > -900.0 and rv.x < rv.y + 8.0:
			continue
		# T25a 分布约束（放在密度抽签之前，否则高海拔/裸岩区密度本来就是 0，
		# 这三条永远数不到、也永远不生效）：
		#   树线 2200 m 以上不长树；坡度 > 38° 的崖面裸岩不长树；
		#   戈壁(27)/盐碱(28)/裸岩(93) 只留 12% 的零星灌木
		if h_rough > h_max:
			h_max = h_rough
		var sl_deg := _slope_deg_at(ll)
		if sl_deg > sl_max:
			sl_max = sl_deg
		if h_rough > 2200.0:
			skip_alt += 1
			continue
		if sl_deg > 38.0:
			skip_slope += 1
			continue
		var biome := TG.biome_at(ll.x, ll.y, h_rough)
		var lf := TG.kind_baked(ll.x, ll.y)
		var band := TG._bands(biome)
		var density := TG.tree_density(biome)
		if lf == 27 or lf == 28 or biome == 93:
			if rng.randf() > 0.12:
				skip_bare += 1
				continue
		if density <= 0.0 or rng.randf() > density:
			continue
		# 按距离稀疏：近处密、远处疏。三次方收尾让边缘密度真正归零，
		# 否则最外圈还剩 45% 的树，从高空看是"一块圆盘树林"
		var lod := clampf(1.0 - pow(rad / radius, 3.0) * 1.15, 0.0, 1.0)
		if rng.randf() > lod:
			continue
		# 群落：温度带 × 湿度带 × 海拔 × 地貌 → 带优势度的树种组成
		var ki := _pick_weighted(tree_mix(band, h_rough, lf), rng)
		# 物种可能没有资产（比如 8 号），退回 0
		var pool: Array = by_species.get(ki, by_species.get(0, []))
		if pool.is_empty():
			continue
		# LOD：近处 LOD0，中距 LOD1，远处 LOD2
		var lod_lvl := 0 if rad < 400.0 else (1 if rad < 1400.0 else 2)
		# 合批策略：近处保留"变体"（看得清差异），中远处**只按物种分桶**，
		# 同一物种的所有变体并进一个 MultiMesh（取第一个变体），draw call 从 78 降到 ~20
		var asset: Dictionary
		if lod_lvl == 0:
			asset = pool[rng.randi() % pool.size()]
		else:
			asset = pool[0]
		var key := "%s_lod%d" % [str(asset["base"]), lod_lvl]
		var b: Dictionary = buckets.get(key, {})
		if b.is_empty():
			b = {"asset": asset, "lod": lod_lvl, "trs": [], "cols": []}
			buckets[key] = b
		if (b["trs"] as Array).size() >= BUCKET_CAP:
			continue
		var h := TG.height_xyz(x, z, center_lon, center_lat, spacing_at(rad))
		# 资产已经是"1 单位 = 1 米"的真实尺寸（松 12.7 m / 云杉 15.3 m / 梭梭 3.1 m），
		# 以前统一归一化到 11 m 会把所有树都拉成一样高，这里只加 ±20% 自然变化
		var sc := 0.85 + rng.randf() * 0.40
		# 按密度在密林里略缩（避免树挤在一起），不要用 AABB 归一化
		sc *= 0.88 + 0.24 * clampf(density, 0.0, 1.0)
		var tr := Transform3D()
		tr = tr.scaled(Vector3(sc, sc * (0.9 + rng.randf() * 0.45), sc))
		tr = tr.rotated(Vector3.UP, rng.randf() * TAU)
		tr.origin = Vector3(x, h - 0.02, z)
		(b["trs"] as Array).append(tr)
		(b["cols"] as Array).append(_tree_color(ki, biome, rng))
		placed += 1

	_veg = Node3D.new()
	var tsh: Shader = load("res://shaders/tree.gdshader")
	var mat_leaf := ShaderMaterial.new()
	var mat_plain := ShaderMaterial.new()
	var mat_crown := ShaderMaterial.new()
	if tsh != null:
		mat_leaf.shader = tsh
		mat_leaf.set_shader_parameter("wind_strength", 1.0)
		mat_leaf.set_shader_parameter("use_tex", true)
		mat_leaf.set_shader_parameter("albedo_tex", _tree_albedo())
		mat_leaf.set_shader_parameter("mode", 1)
		mat_plain.shader = tsh
		mat_plain.set_shader_parameter("wind_strength", 1.0)
		mat_plain.set_shader_parameter("use_tex", true)
		mat_plain.set_shader_parameter("albedo_tex", _tree_albedo())
		mat_plain.set_shader_parameter("mode", 0)
		mat_crown.shader = tsh
		mat_crown.set_shader_parameter("wind_strength", 1.0)
		mat_crown.set_shader_parameter("use_tex", true)
		mat_crown.set_shader_parameter("albedo_tex", _tree_albedo())
		mat_crown.set_shader_parameter("mode", 2)
	var names := ""
	for key in buckets:
		var b: Dictionary = buckets[key]
		var trs: Array = b["trs"]
		if trs.is_empty():
			continue
		var asset_b: Dictionary = b["asset"]
		var lod_b: int = int(b["lod"])
		var mesh_b: Mesh = (asset_b["lods"] as Array)[lod_b]
		# 后备分支（没有 glb 时用程序化树）需要这两个值
		var ki: int = int(asset_b.get("species", 0))
		var v: int = 0
		var white: Array = []
		for i in trs.size():
			white.append(Color(1, 1, 1))
		if mesh_b != null:
			var an := MultiMeshInstance3D.new()
			an.multimesh = _mm_fill(mesh_b, trs, b["cols"])
			# 共享图集 + StandardMaterial：不吃顶点色暗部，亮度可整体调
			an.material_override = _tree_mat()
			_veg.add_child(an)
		else:
			var parts := _make_tree_parts(ki, v)
			var tnode := MultiMeshInstance3D.new()
			tnode.multimesh = _mm_fill(parts["trunk"], trs, b["cols"])
			tnode.material_override = mat_plain
			_veg.add_child(tnode)
			if parts["crown"] != null:
				var cnode := MultiMeshInstance3D.new()
				cnode.multimesh = _mm_fill(parts["crown"], trs, b["cols"])
				cnode.material_override = mat_crown
				_veg.add_child(cnode)
			var lm := _make_tree_leaf(ki, v)
			if lm != null:
				var ln := MultiMeshInstance3D.new()
				ln.multimesh = _mm_fill(lm, trs, white)
				ln.material_override = mat_leaf
				_veg.add_child(ln)
		var sp_name: String = tree_kinds()[ki][0]
		if names.find(sp_name) < 0:
			names += sp_name + " "
	add_child(_veg)
	print("[植被] %d 棵 / %d 个网格，树种：%s" % [placed, buckets.size(), names])
	print("[植被] 中心(%.3f, %.3f) 采样峰值：海拔 %.0f m、坡度 %.1f°；T25a 剔除：海拔>2200 m %d 次、坡度>38° %d 次、戈壁/盐碱/裸岩 %d 次"
			% [center_lon, center_lat, h_max, sl_max, skip_alt, skip_slope, skip_bare])
	await _build_props(progress)

const FAR_KM := 48.0          # 远景地表色纹理覆盖半径（km）
const FAR_N := 256             # 纹理边长（256² 覆盖 96 km ≈ 375 m/px，远景够用）

## 远景地表色（真正的"地表"配色，不是舆图的绢黄）：
## 按经纬度取地貌，再按海拔/湿度上色；一次烘好，shader 远处直接采样。
func _bake_far_surface() -> ImageTexture:
	var img := Image.create(FAR_N, FAR_N, false, Image.FORMAT_RGB8)
	var t0 := Time.get_ticks_msec()
	for py in FAR_N:
		var dz: float = ((float(py) + 0.5) / float(FAR_N) - 0.5) * FAR_KM * 2.0 * 1000.0
		for px in FAR_N:
			var dx: float = ((float(px) + 0.5) / float(FAR_N) - 0.5) * FAR_KM * 2.0 * 1000.0
			var ll := lonlat_of(dx, dz)
			var h: float = TG.base_height(ll.x, ll.y)
			var c := _far_surface_color(ll.x, ll.y, h)
			img.set_pixel(px, py, c)
	print("[地形] 烘远景地表色 %d² 用时 %d ms" % [FAR_N, Time.get_ticks_msec() - t0])
	return ImageTexture.create_from_image(img)


## 单个经纬度的远景地表色
func _far_surface_color(lon: float, lat: float, h: float) -> Color:
	if h > 2800.0:
		return Color(0.93, 0.94, 0.96)                 # 雪线以上
	if h > 2600.0:
		return Color(0.52, 0.51, 0.50)                 # 高处灰岩
	var b: int = TG.biome_at(lon, lat, h)
	var bd := TG._bands(b)
	var t01: float = float(bd.x) / 8.0
	var m01: float = float(bd.y) / 4.0
	var c: Color
	if m01 < 0.25:
		c = Color(0.80, 0.71, 0.50)                    # 荒漠沙
	elif m01 < 0.45:
		c = Color(0.64, 0.63, 0.41)                    # 半干旱草原
	elif t01 > 0.60:
		c = Color(0.33, 0.50, 0.25)                    # 热湿浓绿
	else:
		c = Color(0.41, 0.52, 0.30)                    # 温带草绿
	if h > 1800.0:                                     # 高原逐渐偏灰
		c = c.lerp(Color(0.46, 0.45, 0.43), clampf((h - 1800.0) / 900.0, 0.0, 0.65))
	return c
