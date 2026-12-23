extends Node3D

const GP := preload("res://scripts/core/game_paths.gd")
## 流式世界的地表材质、城池、水系和树种资源。地块生成与碰撞由 tile_stream 管理。
## 所有高度都向 terrain_gen.gd 取，渲染/碰撞/植被/小地图是同一套数据。

const TG := preload("res://scripts/terrain/terrain_gen.gd")
const LandformDb := preload("res://scripts/terrain/landform_db.gd")
const BiomeLib := preload("res://scripts/terrain/ecology/biome_library.gd")

var _city_root: Node3D
const RiverSurface := preload("res://scripts/terrain/river_surface.gd")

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
var build_seq := 0              # 区域加载序号：城遮罩带着它，晚到的旧遮罩会被丢弃
var _mask_seq := -1             # 道路遮罩对应的区域序号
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


## 世界坐标用于县镇的街口、招募点与驻军。经度越过日期变更线时取较近方向。
func world_xz(lon: float, lat: float) -> Vector2:
	var delta_lon := wrapf(lon-center_lon,-180.0,180.0)
	return Vector2(global_position.x+delta_lon*111320.0*cos(deg_to_rad(center_lat)),
			global_position.z+(center_lat-lat)*110540.0)


func height_xyz(x: float, z: float, spacing: float = -1.0) -> float:
	var ll := lonlat_of(x, z)
	return TG.height_ll(ll.x, ll.y, spacing)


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
static func _emit_river_strip(stations: Array, widths: Array, acc: Array, focus: Vector2) -> int:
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
			var xzr: Vector2 = Vector2(px, py)
			var camd: float = xzr.distance_to(focus)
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


static func _river_data(origin: Vector2, focus: Vector2) -> Array:
	var edge := 15000.0
	var acc: Array = [PackedVector3Array(), PackedColorArray(), PackedInt32Array()]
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
				_emit_river_strip(stations, widths, acc, focus)
				stations = [[pa_w, float(s[5])]]
				widths = [RiverSurface.shore_half(pa.x, pa.y)]
		stations.append([pb_w, float(s[6])])
		# 查不到河段时（链端）沿用上一站宽度，避免条带掐成零宽 → 视觉断口
		var _w1: float = RiverSurface.shore_half(pb.x, pb.y)
		widths.append(_w1 if _w1 > 1.0 else _last_w)
	if stations.size() >= 2:
		_emit_river_strip(stations, widths, acc, focus)
	if OS.get_cmdline_user_args().has("--dbgwater"):
		print("[水诊断] 段 远裁 %d 无水位 %d；断链 %d 次，最大缺口 %.0f m；条带 %d 条"
				% [_st["far"], _st["lvl"], _st["breaks"], _st["maxgap"], _st["breaks"] + 1])
	return acc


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


## 地表图集缓存和资源缺失时的备用色（草/枯草/裸土/砾石/岩石/雪/泥…）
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
	if _city_root==null:
		return
	if pos.distance_squared_to(_city_focus)>=350.*350.:
		_city_focus = pos
		_city_root.update_window(here, Vector2(center_lon,center_lat))
	_city_root.update_districts(pos)
	if _mat_cache != null and pos.distance_squared_to(_road_focus) >= 4500.0 * 4500.0:
		_road_focus = pos
		_update_road_uniforms(_mat_cache)


## 使用布城时已读的同一份聚落表。选最近 8 城，着色仍按场景的固定原点。
## 只有玩家靠近的这一处聚落上传铺地，离开即释放。城镇和地表使用同一组本地坐标。
func set_town_streets(place: Dictionary) -> void:
	if _mat_cache == null:
		return
	var area := Vector4.ZERO
	var data: Image = place.get("paving")
	if data != null:
		var center: Vector3 = place.center
		var extent := float(place.street_extent)
		area = Vector4(center.x,center.z,extent,float(place.half))
		_mat_cache.set_shader_parameter("ward_paving",ImageTexture.create_from_image(data))
	else:
		_mat_cache.set_shader_parameter("ward_paving",null)
	_mat_cache.set_shader_parameter("ward_streets",area)


func _update_road_uniforms(mat: ShaderMaterial) -> void:
	var focus := lonlat_of(_road_focus.x, _road_focus.y)
	var near: Array = []
	var dbg_total := 0
	var dbg_min := 1e12
	for s2 in preload("res://scripts/settlements/city.gd")._load_settlements():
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
		# 远处只显示大街、内巡道与城门引道。咸阳的巡道来自宫城路网。
		b_arr.append(Vector4(half-29., 6.0 if half<1200. else 0.0, 90.0, 0.0))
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
	set_town_streets({})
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
	_river_output = _river_data(origin, focus)


func _exit_tree() -> void:
	if _river_job >= 0:
		WorkerThreadPool.wait_for_task_completion(_river_job)
		_river_job = -1


func prepare_stream_region() -> void:
	_city_focus = Vector2.ZERO
	_road_focus = Vector2.ZERO
	build_seq += 1
	_reset_road_state()
	_mat_cache = null
	_far_color_tex = null
	RiverSurface.ensure_loaded()
	_river_focus = Vector2.ZERO
	var rivers := _river_data(Vector2(center_lon, center_lat), _river_focus)
	_install_water(ArrayMesh.new(), rivers)
	print("[水面] 流式河面三角形 ", (rivers[2] as PackedInt32Array).size() / 3)
	if _city_root == null:
		_city_root = load("res://scripts/settlements/city.gd").new()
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


func _find_mesh_node(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _find_mesh_node(c)
		if r != null:
			return r
	return null


## 资产前缀与 tree_mix 的树种编号保持一致。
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
	m.albedo_color = Color(1.45, 1.45, 1.35)   # 树干底色偏暗，整体提亮
	m.vertex_color_use_as_albedo = false       # 不用顶点色：树冠内部暗部会把整棵压黑
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.28
	m.roughness = 0.92
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_tree_mat_cache = m
	return m


## 树的反照率贴图：共享图集优先，没有就退回程序生成的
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
