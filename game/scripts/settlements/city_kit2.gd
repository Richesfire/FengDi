extends Node3D
## 城池内部组装（第 3 代）：
##   - 方形环路 + 64 m 巷道网（与地形着色器一致），不再用圆形环路
##   - 分区：宫城 / 官署 / 市集（广场 + 摊位 + 粮仓 + 作坊）/ 军营（栅栏 + 校场）/ 祠堂
##   - 院落：28 宽（门 4 + 两侧各 12），纵深 18/24；按所在街区朝向旋转
##   - 10% 空地、位置 ±1.5 m 抖动，打散"棋盘感"
##   - 全部构件按类型合批成 MultiMesh

const CITY_DIR := "res://assets/city/"
const TGS := preload("res://scripts/terrain/terrain_gen.gd")

const WALL_LEN := 6.0
const GATE_W := 4.0
const YARD_W := 28.0
const YARD_D := 18.0

const RING_SCALE := 0.80
const LANE_PITCH := 64.0
const LANE_W := 5.0

var _mesh_cache: Dictionary = {}
var _inst: Dictionary = {}
var _body: StaticBody3D
var _far := false
var _h := 0.0
var _x := 0.0
var _z := 0.0
var _market_rects: Array = []
var _wards: Array = []
var _mesh_tris := {}
var _mesh_cnt := {}
var _ward_pts := {}      # 坊中心 -> 该坊已放院落中心（巷道按它的缝生成，保证不穿院子）
var audit_yards: Array = []
var audit_wards: Array = []
var audit_roads: Array = []
var _lane_z: Array = []
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
var quarter := {}
var _drum_at := Vector2(0, 0)
var audit_fixed: Array = []
var _clon := 0.0
var _clat := 0.0
var _mdeg := 111320.0


func build(city: Dictionary, x: float, z: float, half: float, h: float, near_detail := false) -> void:
	var t0 := Time.get_ticks_msec()
	_x = x
	_z = z
	_h = h
	_clon = float(city.get("lon", 0.0))
	_clat = float(city.get("lat", 0.0))
	_mdeg = 111320.0 * cos(deg_to_rad(_clat))
	_inst.clear()
	_body = StaticBody3D.new()
	add_child(_body)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(city.get("id", str(city.get("name", ""))))) + 9173
	var is_du := String(city.get("kind", "城")) == "都"
	var road_w := 20.0 if is_du else 14.0
	var ring_r: float = half * RING_SCALE
	_far = not near_detail and Vector2(x, z).length() > 1500.0

	quarter = Quarter.build(self, x, z, half >= 1200.0)

	# ---------------- 都城：宫城 / 御道 / 东西市 / 闾里 ----------------
	if half >= 1200.0:
		_build_capital(city, x, z, half, rng)
		_fields(city, x, z, half, true, rng)
		_flush_instances()
		print("[城池] 都城组装用时 %d ms" % (Time.get_ticks_msec() - t0))
		return

	# ---------------- 分区 ----------------
	var keep: Array = []
	var palace_c: float = z - half * 0.42
	if is_du:
		_compound(x, palace_c, 48.0, 38.0, 0.0, true, 4)
		keep.append([x, palace_c, 34.0, 28.0])
	else:
		_yamen(x, palace_c, h)
		keep.append([x, palace_c, 22.0, 18.0])

	var mkt_x: float = x + 34.0 * 3.0
	var mkt_z: float = z + 28.0 * 3.0
	_market_plaza(mkt_x, mkt_z, h, 56.0, 40.0, rng)
	keep.append([mkt_x, mkt_z, 30.0, 22.0])
	var m2x: float = x - 34.0 * 3.0
	var m2z: float = z + half * 0.26
	if is_du:
		_market_plaza(m2x, m2z, h, 48.0, 36.0, rng, false)   # 都城第二块广场不放圆囷/作坊（去市里归位）
		keep.append([m2x, m2z, 26.0, 20.0])

	if is_du:
		var bx: float = x + half * 0.42
		var bz: float = z + half * 0.36
		_barracks(bx, bz, h, rng)
		keep.append([bx, bz, 66.0, 54.0])

	var tpl_x: float = x - half * 0.40
	var tpl_z: float = z + half * 0.30
	_temple_compound(tpl_x, tpl_z, h, 0.0)
	keep.append([tpl_x, tpl_z, 22.0, 20.0])
	if is_du:
		_temple_compound(x + half * 0.38, z - half * 0.34, h, PI)
		keep.append([x + half * 0.38, z - half * 0.34, 22.0, 20.0])

	# ---------------- 填院落 ----------------
	var span: float = half - 30.0
	var pitch_x := 32.0
	var pitch_z := 28.0
	var per_x := int(span * 2.0 / pitch_x)
	var per_z := int(span * 2.0 / pitch_z)
	var max_court: int = 6000 if is_du else 2600

	var cand: Array = []
	for iz in per_z:
		for ix in per_x:
			# 对齐巷道：中心在 16 + 32k，64 m 主巷正好落在两个街区之间的缝里
			var bx: float = x + 16.0 + (float(ix) - float(per_x - 1) * 0.5) * pitch_x
			var bz: float = z + 14.0 + (float(iz) - float(per_z - 1) * 0.5) * pitch_z
			var dx: float = absf(bx - x)
			var dz: float = absf(bz - z)
			# 院子外框：半宽 14（28/2）、半深 9（18/2）
			var fw := YARD_W * 0.5 + 2.0
			var fd := 18.0 * 0.5 + 2.0
			# 只给街坊建筑让地，路面仍需穿过市街中央。
			if dx < 45.0 + fw and dz < 61.0 + fd:
				continue
			if dx < road_w * 0.5 + fw:
				continue
			if dz < road_w * 0.5 + fd:
				continue
			if absf(maxf(dx, dz) - ring_r) < 7.0 + 14.0 + 2.0:
				continue
			var blocked := false
			for kp in keep:
				if absf(bx - float(kp[0])) < float(kp[2]) + fw and absf(bz - float(kp[1])) < float(kp[3]) + fd:
					blocked = true
					break
			if blocked:
				continue
			# 空地率：用户要求 20–30%，别太整齐
			if rng.randf() < 0.24:
				continue
			var jx: float = bx + rng.randf_range(-0.6, 0.6)
			var jz: float = bz + rng.randf_range(-0.6, 0.6)
			cand.append({"x": jx, "z": jz, "d": dx + dz,
					"depth": 18.0})

	cand.sort_custom(func(a, b): return a["d"] < b["d"])
	var built := 0
	for c in cand:
		if built >= max_court:
			break
		var yaw: float = _yard_yaw(float(c["x"]), float(c["z"]), x, z)
		_courtyard_sized(float(c["x"]), float(c["z"]), h, YARD_W, float(c["depth"]), yaw, rng, is_du)
		built += 1
	print("[城池] 院落 %d 个" % built)

	_place("cn_paifang", Vector3(x, h, z + half * 0.55), 0.0)
	if is_du:
		_place("cn_paifang", Vector3(x, h, z - half * 0.55), 0.0)

	var well_n: int = 10 if is_du else 5
	for k in well_n:
		var side: float = 1.0 if k % 2 == 0 else -1.0
		var wz: float = z - half * 0.6 + half * 1.2 * float(k / 2) / 4.0
		_well(x + side * (road_w * 0.5 + 5.0), wz, h)

	var lantern_step := 40.0 if is_du else 56.0
	var n_lan := int(half * 1.5 / lantern_step)
	for k in n_lan:
		var lz: float = z - half * 0.75 + lantern_step * float(k)
		_lantern(x + road_w * 0.5 + 3.2, lz, h)
		_lantern(x - road_w * 0.5 - 3.2, lz, h)


	var terr2: Node = get_parent()
	while terr2 != null and not terr2.has_method("set_road_blocks"):
		terr2 = terr2.get_parent()
	if terr2 != null:
		var markets: Array = [[mkt_x, mkt_z, 30.0, 22.0]]
		if is_du:
			markets.append([m2x, m2z, 26.0, 20.0])
		terr2.set_road_blocks(keep, markets)

	_outside_props(x, z, half, road_w, rng)
	_fields(city, x, z, half, is_du, rng)
	_flush_instances()
	print("[城池] 组装用时 %d ms" % (Time.get_ticks_msec() - t0))


# ---------------------------------------------------------------- 查询
## 巷道：几何条带（宽 4 m），按街区缝隙铺，遇到公共建筑就断开
func _alleys(cx: float, cz: float, half: float, span: float, keep: Array, rng: RandomNumberGenerator) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.40, 0.35, 0.27)
	mat.roughness = 1.0
	var y: float = _h + 0.04
	var strip := 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 南北巷：x = 34 + 34k
	var k: float = -span - 34.0
	while k <= span + 34.0:
		var use: bool = rng.randf() > 0.12
		if use:
			_alley_strip(st, cx + k, cz, true, span, keep, y, strip)
		k += 34.0
	# 东西巷：z = 28k
	var j: float = -span - 28.0
	while j <= span + 28.0:
		if rng.randf() > 0.12:
			_alley_strip(st, cx, cz + j, false, span, keep, y, strip)
		j += 28.0
	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		print("[城池] 巷道合批 1 张")


func _alley_strip(st: SurfaceTool, px: float, pz: float, vertical: bool, span: float,
		keep: Array, y: float, strip: float) -> void:
	# 沿巷方向分段，遇到公共建筑区就断开
	var a: float = -span
	var b: float = span
	var cuts: Array = []
	for kp in keep:
		var kx: float = float(kp[0])
		var kz: float = float(kp[1])
		var kw: float = float(kp[2])
		var kd: float = float(kp[3])
		if vertical:
			if absf(px - kx) < kw + strip:
				cuts.append([kz - kd - strip, kz + kd + strip])
		else:
			if absf(pz - kz) < kd + strip:
				cuts.append([kx - kw - strip, kx + kw + strip])
	cuts.sort_custom(func(x, y2): return x[0] < y2[0])
	var segs: Array = []
	var cur: float = a
	for c in cuts:
		var c0: float = float(c[0])
		var c1: float = float(c[1])
		if c1 <= cur:
			continue
		if c0 > cur:
			segs.append([cur, minf(c0, b)])
		cur = maxf(cur, c1)
		if cur >= b:
			break
	if cur < b:
		segs.append([cur, b])
	for s in segs:
		var s0: float = float(s[0])
		var s1: float = float(s[1])
		if s1 - s0 < 8.0:
			continue
		if vertical:
			_alley_quad(st, Vector3(px - strip, y, pz + s0), Vector3(px + strip, y, pz + s0),
					Vector3(px + strip, y, pz + s1), Vector3(px - strip, y, pz + s1))
		else:
			_alley_quad(st, Vector3(px + s0, y, pz - strip), Vector3(px + s0, y, pz + strip),
					Vector3(px + s1, y, pz + strip), Vector3(px + s1, y, pz - strip))
func _alley_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v in [a, b, c, a, c, d]:
		st.add_vertex(v)


func _near_lane(dx: float, dz: float) -> bool:
	var hwd: float = LANE_W * 0.5 + 15.0
	var fx: float = fposmod(dx, LANE_PITCH)
	var fz: float = fposmod(dz, LANE_PITCH)
	if fx < hwd or fx > LANE_PITCH - hwd:
		return true
	if fz < hwd or fz > LANE_PITCH - hwd:
		return true
	return false


## 城外：界碑（门外主路两侧）、驿站（路旁偏一点）、墓地（远离主路）
## 道路最后生成：主路（300 网格）+ 坊内巷（院落缝隙）
func _capital_roads(cx: float, cz: float, half: float, span: float,
		pal_z: float, pal_w: float, pal_d: float,
		mkt_x: float, mkt_z: float, m2x: float, m2z: float, road_w: float, extra: Array = []) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.44, 0.39, 0.30)
	mat.roughness = 1.0
	mat.vertex_color_use_as_albedo = true
	var rects: Array = [
		[cx, pal_z, pal_w * 0.5, pal_d * 0.5, 0.0],
		[mkt_x, mkt_z, 150.0, 150.0, 0.0],
		[m2x, m2z, 150.0, 150.0, 0.0],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pal_only: Array = [[cx, pal_z, pal_w * 0.5, pal_d * 0.5, 0.0]]
	for er in extra:
		rects.append(er)
	# 地块小径：按地块边界（_lane_z），1.6 m 宽
	for lz in _lane_z:
		if _in_any_ward(cx + road_w * 0.5 + 40.0, float(lz)):
			continue
		if absf(float(lz) - _drum_at.y) < 45.0:
			continue
		_road_strip(st, [], cx + road_w * 0.5 + 2.0, float(lz), cx + road_w * 0.5 + 280.0, float(lz), 1.6, false)
		_road_strip(st, [], cx - road_w * 0.5 - 150.0, float(lz), cx - road_w * 0.5 - 2.0, float(lz), 1.6, false)
	# 正门（宫门）前的两条小径
	var gz2: float = pal_z + pal_d * 0.5 + 20.0
	_road_strip(st, [], cx + road_w * 0.5 + 2.0, gz2, cx + road_w * 0.5 + 280.0, gz2, 3.0, false)
	_road_strip(st, [], cx - road_w * 0.5 - 150.0, gz2, cx - road_w * 0.5 - 2.0, gz2, 3.0, false)
	_road_strip(st, [], cx + road_w * 0.5 + 2.0, gz2 + 8.0, cx + road_w * 0.5 + 280.0, gz2 + 8.0, 3.0, false)
	_road_strip(st, [], cx - road_w * 0.5 - 150.0, gz2 + 8.0, cx - road_w * 0.5 - 2.0, gz2 + 8.0, 3.0, false)

	# 城墙内侧巡逻道（6 m，一圈）：走路面纹理，不铺几何
	var prow: float = 3.0
	var prad: float = half - 18.0
	_road_strip(st, [], cx - prad, cz - prad, cx + prad, cz - prad, prow, false)
	_road_strip(st, [], cx - prad, cz + prad, cx + prad, cz + prad, prow, false)
	_road_strip(st, [], cx - prad, cz - prad, cx - prad, cz + prad, prow, true)
	_road_strip(st, [], cx + prad, cz - prad, cx + prad, cz + prad, prow, true)

	# 宫城外围一圈环路（12 m），让被宫墙截断的街接上
	var prx: float = pal_w * 0.5 + 22.0
	var prz: float = pal_d * 0.5 + 22.0
	_road_strip(st, [], cx - prx, pal_z - prz, cx + prx, pal_z - prz, 12.0, false)
	_road_strip(st, [], cx - prx, pal_z + prz, cx + prx, pal_z + prz, 12.0, false)
	_road_strip(st, [], cx - prx, pal_z - prz, cx - prx, pal_z + prz, 12.0, true)
	_road_strip(st, [], cx + prx, pal_z - prz, cx + prx, pal_z + prz, 12.0, true)

	# 宫城前庭：宫墙以南到南墙之间不铺网格路，只留御道
	var fore_n: float = pal_z + pal_d * 0.5
	var fore_s: float = cz + span
	if fore_s > fore_n:
		rects.append([cx, (fore_n + fore_s) * 0.5, pal_w * 0.5, (fore_s - fore_n) * 0.5, 0.0])
	# 主路：南北/东西各 300 m 一条
	var kx: int = -int(span / 300.0) - 1
	while kx <= int(span / 300.0) + 1:
		var px: float = cx + 300.0 * float(kx)
		if absf(px - cx) < 1.0:
			_road_strip(st, pal_only, px, cz - span, px, cz + span, road_w * 0.5, true)
		else:
			_road_strip(st, pal_only, px, cz - span, px, cz + span, 10.0, true)
		kx += 1
	var kz: int = -int(span / 300.0) - 1
	while kz <= int(span / 300.0) + 1:
		var pz: float = cz + 300.0 * float(kz)
		_road_strip(st, pal_only, cx - span, pz, cx + span, pz, 10.0, false)
		kz += 1
	# 城门洞与城外引道：主路到 ±span 就断了 → 门洞里是草地。从墙内 30 m 一直铺到墙外 110 m，
	# 遮罩范围也同步放大（见下面的 _bake_road_mask），否则外面那段会被裁掉
	for gd: Array in [[Vector3(0, 0, 1), 0.0], [Vector3(0, 0, -1), PI],
			[Vector3(1, 0, 0), PI * 0.5], [Vector3(-1, 0, 0), -PI * 0.5]]:
		var dvec: Vector3 = gd[0]
		_road_strip(st, [], cx + dvec.x * (half - 60.0), cz + dvec.z * (half - 60.0),
				cx + dvec.x * (half + 300.0), cz + dvec.z * (half + 300.0),
				12.0, absf(dvec.z) > 0.5)
	# 秦式：无瓮城，城外主路直对门道（以前为侧开瓮城加的东折段已删）
	# 坊内巷：只走在两个院子之间的缝里（按已放院落的中点算，不穿院子整体）
	for wd in _wards:
		var wcx: float = float(wd[0])
		var wcz: float = float(wd[1])
		var wsz: float = float(wd[2])
		var inn: float = wsz * 0.5 - 8.0
		var pts: Array = _ward_pts.get(Vector2i(int(wcx), int(wcz)), [])
		if pts.is_empty():
			continue
		var xs := {}
		var zs := {}
		for pt in pts:
			xs[snappedf(float(pt.x), 0.1)] = true
			zs[snappedf(float(pt.y), 0.1)] = true
		var xa: Array = xs.keys()
		xa.sort()
		for i in range(1, xa.size()):
			var a: float = float(xa[i - 1])
			var b: float = float(xa[i])
			if b - a >= 24.0:                  # 两列院子之间有缝才画
				var midx: float = (a + b) * 0.5
				_road_strip(st, [], midx, wcz - inn, midx, wcz + inn, 2.2, true)
		var za: Array = zs.keys()
		za.sort()
		for i in range(1, za.size()):
			var a2: float = float(za[i - 1])
			var b2: float = float(za[i])
			if b2 - a2 >= 16.0:                # 两排院子之间有缝才画
				var midz: float = (a2 + b2) * 0.5
				_road_strip(st, [], wcx - inn, midz, wcx + inn, midz, 2.2, false)
	# 不再生成路面几何：路面完全走着色器纹理
	# 遮罩范围比城墙大 320 m：城门引道要铺到墙外 300 m（以前只到 110 m，主路断在墙外）
	_bake_road_mask(cx, cz, half + 320.0)
	print("[城池] 路网：几何面 + 遮罩（主路 + 御道 + 坊内巷）")


## 一段路：每 12 m 采样地形高度；rects 内的段跳过（宫城/市集）
## 把 audit_roads（每 12 m 一段）画进 1024² mask：世界 → 像素
func _bake_road_mask(cx: float, cz: float, half: float) -> void:
	var n := 1024
	var img := Image.create(n, n, false, Image.FORMAT_R8)
	img.fill(Color(0, 0, 0))
	var px_per_m: float = float(n) / (half * 2.0)
	for seg in audit_roads:
		var mx: float = float(seg[0])
		var mz: float = float(seg[1])
		var hx: float = float(seg[2])
		var hz: float = float(seg[3])
		var x0: int = int((mx - hx - (cx - half)) * px_per_m)
		var x1: int = int((mx + hx - (cx - half)) * px_per_m)
		var z0: int = int((mz - hz - (cz - half)) * px_per_m)
		var z1: int = int((mz + hz - (cz - half)) * px_per_m)
		x0 = clampi(x0, 0, n - 1)
		x1 = clampi(x1, 0, n - 1)
		z0 = clampi(z0, 0, n - 1)
		z1 = clampi(z1, 0, n - 1)
		for py in range(z0, z1 + 1):
			for px in range(x0, x1 + 1):
				img.set_pixel(px, py, Color(1, 0, 0))
	var lit := 0
	for yy in n:
		for xx in n:
			if img.get_pixel(xx, yy).r > 0.5:
				lit += 1
	print("[城池] 路网遮罩 白像素 %d / %d" % [lit, n * n])
	# —— 临时对照图（只看都级）：院墙红 / 巷道绿，画在同一坐标空间，用来判断是整体平移还是步长错 ——
	if half > 1000.0 and OS.get_cmdline_user_args().has("--maskdebug"):
		var dbg := Image.create(n, n, false, Image.FORMAT_RGB8)
		dbg.fill(Color(0.10, 0.10, 0.12))
		for yd in audit_yards:
			var yx: float = float(yd[0])
			var yz: float = float(yd[1])
			var yw: float = float(yd[2])
			var yh: float = float(yd[3])
			var ax0: int = clampi(int((yx - yw - (cx - half)) * px_per_m), 0, n - 1)
			var ax1: int = clampi(int((yx + yw - (cx - half)) * px_per_m), 0, n - 1)
			var az0: int = clampi(int((yz - yh - (cz - half)) * px_per_m), 0, n - 1)
			var az1: int = clampi(int((yz + yh - (cz - half)) * px_per_m), 0, n - 1)
			for py in range(az0, az1 + 1):
				for px in range(ax0, ax1 + 1):
					dbg.set_pixel(px, py, Color(0.78, 0.22, 0.18))
		for seg in audit_roads:
			var mx2: float = float(seg[0])
			var mz2: float = float(seg[1])
			var hx2: float = float(seg[2])
			var hz2: float = float(seg[3])
			var bx0: int = clampi(int((mx2 - hx2 - (cx - half)) * px_per_m), 0, n - 1)
			var bx1: int = clampi(int((mx2 + hx2 - (cx - half)) * px_per_m), 0, n - 1)
			var bz0: int = clampi(int((mz2 - hz2 - (cz - half)) * px_per_m), 0, n - 1)
			var bz1: int = clampi(int((mz2 + hz2 - (cz - half)) * px_per_m), 0, n - 1)
			for py in range(bz0, bz1 + 1):
				for px in range(bx0, bx1 + 1):
					dbg.set_pixel(px, py, Color(0.25, 0.90, 0.35))
		var out_path: String = ProjectSettings.globalize_path("user://diagnostics/mask_debug.png")
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		dbg.save_png(out_path)
		var w0: Array = _wards[0] if _wards.size() > 0 else [0, 0, 0]
		print("[对照] 城原点 (%.1f, %.1f)｜院 %d 个｜巷段 %d 条｜第一个坊原点 (%.1f, %.1f)｜mask rect 原点 (%.1f, %.1f)｜ext %.0f｜图 %s"
				% [cx, cz, audit_yards.size(), audit_roads.size(),
				float(w0[0]), float(w0[1]), cx - half, cz - half, half, out_path])
	var terr := get_parent()
	while terr != null and not terr.has_method("set_road_mask"):
		terr = terr.get_parent()
	if terr != null:
		# 带上 build 序号：地形可能在城市之后重建，晚到的延迟调用会被丢掉（旧城遮罩不能再写回新地形）
		var seq: int = int(terr.get("build_seq")) if terr.get("build_seq") != null else -1
		terr.set_road_mask(img, Vector4(cx, cz, half, half), seq)
		terr.call_deferred("set_road_mask", img, Vector4(cx, cz, half, half), seq)


func _road_strip(st: SurfaceTool, rects: Array, ax: float, az: float, bx: float, bz: float,
		half_w: float, vertical: bool) -> void:
	var length: float = Vector2(bx - ax, bz - az).length()
	var n: int = maxi(1, int(length / 12.0))
	for i in n:
		var t0: float = float(i) / float(n)
		var t1: float = float(i + 1) / float(n)
		var x0: float = lerpf(ax, bx, t0)
		var z0: float = lerpf(az, bz, t0)
		var x1: float = lerpf(ax, bx, t1)
		var z1: float = lerpf(az, bz, t1)
		var mx: float = (x0 + x1) * 0.5
		var mz: float = (z0 + z1) * 0.5
		var skip := false
		for r in rects:
			if absf(mx - float(r[0])) < float(r[2]) and absf(mz - float(r[1])) < float(r[3]):
				skip = true
				break
		if skip:
			continue
		var y0: float = _ground_y(x0, z0) + 0.05
		var y1: float = _ground_y(x1, z1) + 0.05
		audit_roads.append([mx, mz, half_w if vertical else absf(x1 - x0) * 0.5,
				absf(z1 - z0) * 0.5 if vertical else half_w])




func _quad_col(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var col := tint
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


## 几何审计：院落互相重叠 / 院子跨坊墙 / 院子压路 / 院子跑出城墙
func audit_layout(half: float) -> Dictionary:
	var out := {"yards": audit_yards.size(), "overlap": 0, "ward_cross": 0,
			"road_hit": 0, "outside": 0, "ward_fixed": 0, "samples": []}
	for w2 in audit_wards:
		for f2 in audit_fixed:
			if absf(w2[0] - float(f2[1])) < float(w2[2]) + float(f2[3]) \
					and absf(w2[1] - float(f2[2])) < float(w2[2]) + float(f2[4]):
				out["ward_fixed"] += 1
	var cell := 24.0
	var grid := {}
	for i in audit_yards.size():
		var y: Array = audit_yards[i]
		var cx: float = y[0]
		var cz: float = y[1]
		var hw: float = y[2]
		var hd: float = y[3]
		var yaw: float = y[4]
		# 旋转 90/270 时宽深互换
		var q: int = int(round(fposmod(yaw, PI * 2.0) / (PI * 0.5)))
		var ehw: float = hd if (q % 2 == 1) else hw
		var ehd: float = hw if (q % 2 == 1) else hd
		if maxf(absf(cx), absf(cz)) > half - 2.0:
			out["outside"] += 1
		var gx: int = int(floor(cx / cell))
		var gz: int = int(floor(cz / cell))
		for ox in range(-2, 3):
			for oz in range(-2, 3):
				var key := Vector2i(gx + ox, gz + oz)
				if not grid.has(key):
					continue
				for j in (grid[key] as Array):
					var o: Array = audit_yards[j]
					var oq: int = int(round(fposmod(float(o[4]), PI * 2.0) / (PI * 0.5)))
					var ohw: float = float(o[3]) if (oq % 2 == 1) else float(o[2])
					var ohd: float = float(o[2]) if (oq % 2 == 1) else float(o[3])
					if absf(cx - float(o[0])) < ehw + ohw - 0.15 and absf(cz - float(o[1])) < ehd + ohd - 0.15:
						out["overlap"] += 1
						if out["samples"].size() < 5:
							out["samples"].append("院子重叠 (%.0f,%.0f) vs (%.0f,%.0f)" % [cx, cz, o[0], o[1]])
		# 跨坊墙：找包含它的坊
		for w in audit_wards:
			var wx: float = w[0]
			var wz: float = w[1]
			var ws: float = w[2]
			if absf(cx - wx) < ws and absf(cz - wz) < ws:
				if absf(cx - wx) + ehw > ws or absf(cz - wz) + ehd > ws:
					out["ward_cross"] += 1
					if out["samples"].size() < 8:
						out["samples"].append("院子跨坊墙 (%.0f,%.0f) 坊心(%.0f,%.0f)" % [cx, cz, wx, wz])
				break
		# 压路
		for road in audit_roads:
			if absf(cx - float(road[0])) < ehw + float(road[2]) - 0.1 and absf(cz - float(road[1])) < ehd + float(road[3]) - 0.1:
				out["road_hit"] += 1
				if out["samples"].size() < 6:
					out["samples"].append("压路 院子(%.0f,%.0f 半宽%.0f/%.0f) 路(%.0f,%.0f 半宽%.1f/%.1f)" % [cx, cz, ehw, ehd, road[0], road[1], road[2], road[3]])
				break
		if not grid.has(Vector2i(gx, gz)):
			grid[Vector2i(gx, gz)] = []
		(grid[Vector2i(gx, gz)] as Array).append(i)
	# 坊的分布与越墙检查
	var wmin := Vector2(1e9, 1e9)
	var wmax := Vector2(-1e9, -1e9)
	var quad := [0, 0, 0, 0]
	var over := 0
	for w in audit_wards:
		var wx: float = w[0]
		var wz: float = w[1]
		var wh: float = w[2]
		wmin.x = minf(wmin.x, wx - wh)
		wmin.y = minf(wmin.y, wz - wh)
		wmax.x = maxf(wmax.x, wx + wh)
		wmax.y = maxf(wmax.y, wz + wh)
		if wx >= 0.0 and wz < 0.0:
			quad[0] += 1
		elif wx < 0.0 and wz < 0.0:
			quad[1] += 1
		elif wx < 0.0 and wz >= 0.0:
			quad[2] += 1
		else:
			quad[3] += 1
		if maxf(absf(wx), absf(wz)) + wh > half - 1.0:
			over += 1
	out["ward_box"] = [wmin, wmax]
	out["quad"] = quad
	out["ward_over_wall"] = over
	return out


## 建筑压路：只查"摆在地上、玩家会撞到"的类型
func audit_buildings(half: float) -> Array:
	# 名字 → [半宽, 半深]（按构件实际尺寸）
	var FP := {
		"cn_shop": [4.0, 3.0], "cn_yamen": [11.0, 8.0], "cn_office_hall": [12.0, 7.0],
		"cn_yamen_s": [8.0, 6.0], "cn_stall": [2.0, 1.6], "cn_corridor": [3.0, 2.0],
		"cn_well": [1.5, 1.5], "cn_lantern": [0.6, 0.6], "cn_steps": [4.0, 1.5],
		"cn_paifang": [4.0, 1.5], "cn_disc": [0.0, 0.0],
		"cn_wine_house": [5.0, 4.0], "cn_inn": [6.0, 5.0], "cn_stage": [6.0, 6.0],
		"cn_stable": [3.0, 2.0], "cn_wine_flag": [0.4, 0.4],
		"cn_courtyard_house": [9.6, 7.6], "cn_relay_station": [8.0, 6.0],
		"cn_warehouse_gate": [5.0, 3.0], "cn_school": [10.0, 7.0],
		"cn_drum_tower": [6.0, 6.0],
		"cn_watch_tower": [4.0, 4.0], "cn_tree_small": [1.4, 1.4],
		"cn_hall": [7.0, 5.0], "cn_house_a": [5.0, 4.0], "cn_house_b": [5.0, 4.0],
		"cn_house_c": [5.0, 4.0], "cn_house_d": [5.0, 4.0], "cn_house_e": [5.0, 4.0],
	}
	var bad: Array = []
	var inst: Dictionary = _inst
	for nm in inst.keys():
		var key := String(nm).trim_suffix("@scale")
		if not FP.has(key):
			continue
		var arr: Array = inst[nm]
		var fp: Array = FP[key]
		for it in arr:
			var pos: Vector3 = _inst_pos(it)
			for road in audit_roads:
				if absf(pos.x - float(road[0])) < fp[0] + float(road[2]) - 0.05 \
						and absf(pos.z - float(road[1])) < fp[1] + float(road[3]) - 0.05:
					if bad.size() < 12:
						bad.append("%s (%.0f,%.0f) 压路(%.0f,%.0f)" % [key, pos.x, pos.z, road[0], road[1]])
					break
	return bad


## 城内空地：50 m 网格，统计没有院落的格子（排除宫城/集市/道路带）
func audit_coverage(half: float) -> Dictionary:
	var cell := 50.0
	var n: int = int(half * 2.0 / cell)
	var hit := {}
	for y in audit_yards:
		var gx := int((float(y[0]) + half) / cell)
		var gz := int((float(y[1]) + half) / cell)
		hit[Vector2i(gx, gz)] = true
	var empty: Array = []
	for gz in n:
		for gx in n:
			if hit.has(Vector2i(gx, gz)):
				continue
			var wx: float = -half + cell * (float(gx) + 0.5)
			var wz: float = -half + cell * (float(gz) + 0.5)
			# 排除宫城 / 集市 / 主路 / 城墙内边
			var in_pal := absf(wx) < 310.0 and absf(wz + 450.0) < 270.0
			var in_mkt := false
			for mr in _market_rects:
				if absf(wx - float(mr[0])) < float(mr[2]) + 8.0 and absf(wz - float(mr[1])) < float(mr[3]) + 8.0:
					in_mkt = true
			var on_road := absf(fposmod(wx, 300.0)) < 25.0 or absf(fposmod(wz, 300.0)) < 25.0
			if in_pal or in_mkt or on_road:
				continue
			empty.append(Vector2(wx, wz))
	return {"empty_cells": empty.size(), "area_m2": float(empty.size()) * cell * cell,
			"samples": empty.slice(0, 12)}


## 哪些「御道地块」的构件落进了坊的范围
func audit_ward_intrude() -> Array:
	var names := ["cn_shop", "cn_wine_house", "cn_inn", "cn_stable", "cn_wine_flag",
			"cn_stage", "cn_market_tower", "cn_office_hall"]
	var bad: Array = []
	for nm in names:
		if not _inst.has(nm):
			continue
		for it in (_inst[nm] as Array):
			var pos: Vector3 = _inst_pos(it)
			for w in audit_wards:
				if absf(pos.x - float(w[0])) < float(w[2]) and absf(pos.z - float(w[1])) < float(w[2]):
					if bad.size() < 20:
						bad.append("%s (%.0f,%.0f) 在坊(%.0f,%.0f)" % [nm, pos.x, pos.z, w[0], w[1]])
					break
	return bad


## 分类检查：酒楼/民居/市集 是否落进宫城、集市、坊、城墙带
func _inst_pos(it: Variant) -> Vector3:
	if it is Transform3D:
		return (it as Transform3D).origin
	if it is Array and (it as Array).size() > 0:
		var p0: Variant = (it as Array)[0]
		if p0 is Vector3:
			return p0 as Vector3
		if p0 is Transform3D:
			return (p0 as Transform3D).origin
	return Vector3.ZERO


## 巡逻道带上有没有建筑（环半径 half-18，宽 6）
func audit_ring(half: float) -> Array:
	var bad: Array = []
	var r: float = half - 18.0
	for nm in _inst.keys():
		var key := String(nm).trim_suffix("@scale")
		if key in ["cn_mashan", "cn_wall_a", "cn_gate", "cn_tower", "cn_watch_tower"]:
			continue
		for it in (_inst[nm] as Array):
			var p: Vector3 = _inst_pos(it)
			var cheb: float = maxf(absf(p.x), absf(p.z))
			if absf(cheb - r) < 5.5:
				if bad.size() < 15:
					bad.append("%s (%.0f,%.0f)" % [key, p.x, p.z])
	return bad


## 地块/设施两两重叠（按类型估半宽，含 90° 朝向）
func audit_pair_overlap() -> Array:
	var FP := {
		"cn_shop": [4.0, 3.7], "cn_wine_house": [5.3, 4.8], "cn_inn": [6.2, 5.8],
		"cn_stable": [3.0, 2.0], "cn_house_a": [4.9, 4.0], "cn_house_b": [7.4, 4.0],
		"cn_courtyard_house": [9.6, 7.6], "cn_stage": [6.0, 6.0],
		"cn_relay_station": [8.0, 6.0], "cn_school": [10.0, 7.0],
		"cn_drum_tower": [6.0, 6.0], "cn_market_tower": [5.0, 3.0],
	}
	var items: Array = []
	for nm in FP:
		if not _inst.has(nm):
			continue
		for it in (_inst[nm] as Array):
			items.append([nm, _inst_pos(it), FP[nm][0], FP[nm][1]])
	var bad: Array = []
	for i in items.size():
		for j in range(i + 1, items.size()):
			var a: Array = items[i]
			var b: Array = items[j]
			if absf(a[1].x - b[1].x) < float(a[2]) + float(b[2]) - 0.2 \
					and absf(a[1].z - b[1].z) < float(a[3]) + float(b[3]) - 0.2:
				if bad.size() < 15:
					bad.append("%s(%.0f,%.0f) × %s(%.0f,%.0f)" % [a[0], a[1].x, a[1].z, b[0], b[1].x, b[1].z])
	return bad


func audit_zone_mix(half: float) -> Dictionary:
	var out := {}
	var groups := {
		"酒肆": ["cn_wine_house", "cn_wine_flag"],
		"客栈": ["cn_inn", "cn_stable"],
		"民居": ["cn_house_a", "cn_house_b", "cn_courtyard_house"],
		"市集": ["cn_stall", "cn_market", "cn_market_tower", "cn_stage"],
		"商铺": ["cn_shop"],
	}
	for gname in groups:
		var res := {"palace": 0, "market": 0, "ward": 0, "wall": 0, "outside": 0, "samples": []}
		for nm in groups[gname]:
			if not _inst.has(nm):
				continue
			for it in (_inst[nm] as Array):
				var p: Vector3 = _inst_pos(it)
				var in_pal: bool = absf(p.x) < 300.0 and absf(p.z + 450.0) < 260.0
				var in_wall: bool = maxf(absf(p.x), absf(p.z)) > half - 30.0
				var in_mkt: bool = false
				for mr in _market_rects:
					if absf(p.x - float(mr[0])) < float(mr[2]) and absf(p.z - float(mr[1])) < float(mr[3]):
						in_mkt = true
				var in_ward: bool = false
				var wcen := Vector2.ZERO
				for w in audit_wards:
					if absf(p.x - float(w[0])) < float(w[2]) and absf(p.z - float(w[1])) < float(w[2]):
						in_ward = true
						wcen = Vector2(float(w[0]), float(w[1]))
						break
				if in_pal:
					res["palace"] += 1
				if in_mkt:
					res["market"] += 1
				if in_ward:
					res["ward"] += 1
				if in_wall:
					res["wall"] += 1
				if maxf(absf(p.x), absf(p.z)) > half:
					res["outside"] += 1
				if (in_pal or in_wall or in_ward or (in_mkt and gname not in ["市集"])) and res["samples"].size() < 6:
					res["samples"].append("%s (%.0f,%.0f) ward=%s cen=(%.0f,%.0f)" % [nm, p.x, p.z, in_ward, wcen.x, wcen.y])
		out[gname] = res
	return out


func _outside_props(cx: float, cz: float, half: float, road_w: float, rng: RandomNumberGenerator) -> void:
	var gate_z: float = cz + half
	for sx: float in [-1.0, 1.0]:
		var sx2: float = cx + sx * (road_w * 0.5 + 7.0)
		var sz2: float = gate_z + 90.0
		_place("cn_stele", Vector3(sx2, _ground_min(sx2, sz2, 0.5, 0.5) - 0.15, sz2), 0.0)
	var px: float = cx + road_w * 0.5 + 26.0
	var pz: float = gate_z + 230.0
	_place("cn_post", Vector3(px, _ground_y(px, pz), pz), PI * 0.5)
	for k in 2:
		var pz2: float = pz + 14.0 * float(k + 1)
		_place("cn_fence", Vector3(px + 10.0, _ground_y(px + 10.0, pz2), pz2), PI * 0.5)
	# 墓地：城外 1.25 倍半径、偏离主路
	var ang: float = PI * 0.5 + PI * (0.55 + rng.randf() * 0.25)
	var gx: float = cx + cos(ang) * half * 1.28
	var gz: float = cz + sin(ang) * half * 1.28
	for i in 3:
		for j in 3:
			if rng.randf() < 0.25:
				continue
			var gxx: float = gx + 7.0 * float(i) - 7.0
			var gzz: float = gz + 7.0 * float(j) - 7.0
			_place("cn_grave", Vector3(gxx, _ground_y(gxx, gzz), gzz), rng.randf() * TAU)


## 足迹内最低地面高度：中心 + 四角各取一次，取最小（避免坡上的构件半悬空）
func _ground_min(wx: float, wz: float, hx: float, hz: float) -> float:
	var g: float = _ground_y(wx, wz)
	for dx in [-hx, hx]:
		for dz in [-hz, hz]:
			g = minf(g, _ground_y(wx + dx, wz + dz))
	return g


func _ground_y(wx: float, wz: float) -> float:
	var lon: float = _clon + (wx - _x) / _mdeg
	var lat: float = _clat - (wz - _z) / 110540.0
	return TGS.height_ll(lon, lat, 0.0)


func _yard_yaw(bx: float, bz: float, cx: float, cz: float) -> float:
	var dx: float = bx - cx
	var dz: float = bz - cz
	# 主街（东西向）两侧：门朝街
	if absf(dz) < 70.0:
		return 0.0 if dz > 0.0 else PI
	# 其余面向最近的南北巷道（64 m 网）
	var lane: float = roundf(dx / LANE_PITCH) * LANE_PITCH
	return PI * 0.5 if lane > dx else -PI * 0.5


# ---------------------------------------------------------------- 院落
func _courtyard_sized(cx: float, cz: float, h: float, w: float, d: float,
		yaw: float, rng: RandomNumberGenerator, is_du: bool) -> void:
	var gy: float = _ground_y(cx, cz)
	audit_yards.append([cx, cz, w * 0.5, d * 0.5, yaw])
	var keep_h: float = _h
	_h = gy
	var hw := w * 0.5
	var hd := d * 0.5
	var n_front: int = int(round((w - GATE_W) / (2.0 * WALL_LEN)))
	var n_side: int = int(round(d / WALL_LEN))
	var n_back: int = int(floor(w / WALL_LEN))

	_lp(cx, cz, yaw, "cn_yard_gate", 0.0, hd, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in n_front:
			_lp(cx, cz, yaw, "cn_yard_wall", sx * (GATE_W * 0.5 + WALL_LEN * (float(k) + 0.5)), hd, 0.0)
	for k in n_back:
		_lp(cx, cz, yaw, "cn_yard_wall",
				(float(k) - (float(n_back) - 1.0) * 0.5) * WALL_LEN, -hd, 0.0)
	var back_gap: float = w - WALL_LEN * float(n_back)
	if back_gap >= 3.0:
		_lp(cx, cz, yaw, "cn_fence", float(n_back) * WALL_LEN * 0.5 + back_gap * 0.5, -hd, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in n_side:
			_lp(cx, cz, yaw, "cn_yard_wall", sx * hw,
					(float(k) - (float(n_side) - 1.0) * 0.5) * WALL_LEN, PI * 0.5)
	for sx2: float in [-1.0, 1.0]:
		for sz2: float in [-1.0, 1.0]:
			var cyaw: float = 0.0
			if sx2 > 0.0 and sz2 > 0.0:
				cyaw = PI
			elif sx2 > 0.0 and sz2 < 0.0:
				cyaw = -PI * 0.5
			elif sx2 < 0.0 and sz2 > 0.0:
				cyaw = PI * 0.5
			_lp(cx, cz, yaw, "cn_yard_corner", sx2 * hw, sz2 * hd, cyaw)

	var hall_z: float = -hd + 8.0
	var r: float = rng.randf()
	var p_hall := 0.60 if is_du else 0.50
	var p_d := p_hall + 0.20
	var p_e := p_d + (0.10 if is_du else 0.15)
	if r < p_hall:
		_lp(cx, cz, yaw, "cn_hall", 0.0, hall_z, 0.0)
		_lc(cx, cz, yaw, Vector3(0.0, h + 2.2, hall_z), Vector3(12.0, 4.4, 8.0))
	elif r < p_d:
		_lp(cx, cz, yaw, "cn_house_d", 0.0, hall_z, 0.0)
		_lc(cx, cz, yaw, Vector3(0.0, h + 1.8, hall_z), Vector3(8.0, 3.6, 6.0))
	elif r < p_e:
		_lp(cx, cz, yaw, "cn_house_e", 0.0, hall_z, 0.0)
		_lc(cx, cz, yaw, Vector3(0.0, h + 1.7, hall_z), Vector3(6.0, 3.4, 5.0))
	else:
		var names := ["cn_house_a", "cn_house_b", "cn_house_c"]
		_lp(cx, cz, yaw, names[rng.randi_range(0, 2)], 0.0, hall_z, 0.0)
		_lc(cx, cz, yaw, Vector3(0.0, gy + 2.0, hall_z), Vector3(8.0, 4.0, 7.0))
	_h = keep_h


# ---------------------------------------------------------------- 组合建筑
## 都城：宫城（600×520）+ 御道（40 m）+ 东西市（300×300）+ 闾里（300 m 网格）
func _build_capital(city: Dictionary, x: float, z: float, half: float, rng: RandomNumberGenerator) -> void:
	var road_w := 40.0
	var pal_z: float = z - half * 0.30
	var pal_w := 608.0
	var pal_d := 512.0

	audit_fixed.append(["palace", x, pal_z, pal_w * 0.5, pal_d * 0.5])
	# —— 宫城 ——
	_wall_rect(x, pal_z, pal_w, pal_d, "cn_palace_wall", 16.0,
			[[0, 0.0, 4.8], [1, 0.0, 4.8], [2, 0.0, 4.8], [3, 0.0, 4.8]], "cn_palace_corner")
	var gy: float = _ground_y(x, pal_z + pal_d * 0.5)
	_lp_scaled(x, pal_z + pal_d * 0.5, 0.0, "cn_yard_gate", 2.4, 0.0, 0.0)
	_lp_scaled(x, pal_z - pal_d * 0.5, PI, "cn_yard_gate", 2.4, 0.0, 0.0)
	_lp_scaled(x - pal_w * 0.5, pal_z, -PI * 0.5, "cn_yard_gate", 2.4, 0.0, 0.0)
	_lp_scaled(x + pal_w * 0.5, pal_z, PI * 0.5, "cn_yard_gate", 2.4, 0.0, 0.0)
	# 阙楼：宫门两侧。净距 60 m（内侧各距中轴 30 m），高度不缩放（18 m）
	for sx: float in [-1.0, 1.0]:
		var qx: float = x + sx * 36.0
		var qz: float = pal_z + pal_d * 0.5 + 18.0
		_place("cn_que", Vector3(qx, _ground_min(qx, qz, 4.0, 4.0) - 0.05, qz), 0.0)
	# 正殿：后移，前面留 60 m 广场（门洞内侧到殿前）
	var hz: float = pal_z + pal_d * 0.5 - 72.0
	_place("cn_palace_hall", Vector3(x, _ground_y(x, hz), hz), 0.0)
	# 后寝：正殿 0.6 倍（24×14.4），贴正殿背后留 20 m 间距
	_lp_scaled(x, hz - 39.2, 0.0, "cn_palace_hall", 0.6, 0.0, 0.0)
	# 阙楼台基：3.5 m 夯土台，cn_steps 收边（两层 × 四边）。不拉高模型，免得斗拱/檐口比例走样
	for sx: float in [-1.0, 1.0]:
		var qx: float = x + sx * 36.0
		var qz: float = pal_z + pal_d * 0.5 + 18.0
		var qy: float = _ground_y(qx, qz)
		for lay in 2:
			var ring: float = 6.6 - 1.3 * float(lay)
			var ry: float = qy + 1.92 * float(lay)
			_place("cn_steps", Vector3(qx, ry, qz + ring), 0.0)
			_place("cn_steps", Vector3(qx, ry, qz - ring), PI)
			_place("cn_steps", Vector3(qx + ring, ry, qz), PI * 0.5)
			_place("cn_steps", Vector3(qx - ring, ry, qz), -PI * 0.5)
	# 东西配殿（面阔 30：两间 15 m 并排，缩放 1.25）+ 廊庑三面围合，中间留 60×80 广场
	for sx2: float in [-1.0, 1.0]:
		for k2 in 2:
			var hx: float = x + sx2 * (47.5 + 15.0 * float(k2))
			_lp_scaled(hx, hz, 0.0, "cn_hall", 1.25, 0.0, 0.0)
		# 北边：配殿 ↔ 正殿（柱列朝广场）
		for k3 in 4:
			var cx2: float = x + sx2 * (23.0 + 6.0 * float(k3))
			_place("cn_corridor", Vector3(cx2, _ground_y(cx2, hz), hz), 0.0)
		# 东/西边：沿广场两侧往南，到宫门内侧（柱列要能从地面看见，所以贴着 40 m 的广场边）
		var cz2: float = hz - 6.0
		var gz_edge2: float = pal_z + pal_d * 0.5
		while cz2 > gz_edge2 - 12.0:
			var cx3: float = x + sx2 * 40.0
			_place("cn_corridor", Vector3(cx3, _ground_y(cx3, cz2), cz2), PI * 0.5)
			cz2 -= 4.0
	# 御道两侧：石灯一排（±9.5 m，每 16 m）+ 城树一排（±14 m，错开 8 m）
	var lz3: float = pal_z + pal_d * 0.5 - 10.0
	while lz3 > hz + 14.0:
		for sxl: float in [-1.0, 1.0]:
			_place("cn_lantern", Vector3(x + sxl * 9.5, _ground_y(x + sxl * 9.5, lz3), lz3), 0.0)
		lz3 -= 16.0
	var tz3: float = pal_z + pal_d * 0.5 - 18.0
	var tk := 0
	while tz3 > hz + 14.0:
		for sxt2: float in [-1.0, 1.0]:
			var tnm: String = "cn_tree_city_huai" if (tk % 2 == 0) else "cn_tree_city_liu"
			_place(tnm, Vector3(x + sxt2 * 14.0, _ground_y(x + sxt2 * 14.0, tz3), tz3), 0.0)
		tk += 1
		tz3 -= 16.0
	# 廊庑：正殿前东西两列
	for sx: float in [-1.0, 1.0]:
		for k in 7:
			var czz: float = pal_z + pal_d * 0.10 + 6.0 * float(k)
			var cxx: float = x + sx * (pal_w * 0.5 - 40.0)
			_place("cn_corridor", Vector3(cxx, _ground_y(cxx, czz), czz), PI * 0.5)
	# 学宫：宫城北院
	_place("cn_school", Vector3(x, _ground_y(x, pal_z - pal_d * 0.42), pal_z - pal_d * 0.42), PI)

	# 官署
	for sxy: float in [-1.0, 1.0]:
		for kxy in 2:
			var yx: float = x + sxy * (140.0 + 60.0 * float(kxy))
			_place("cn_yamen", Vector3(yx, _ground_y(yx, hz), hz), PI)
	# 宫内东西厢：沿宫墙内侧各 4 座
	for sx5: float in [-1.0, 1.0]:
		for k5 in 4:
			var hx5: float = x + sx5 * (pal_w * 0.5 - 46.0)
			var hz5: float = pal_z - 150.0 + 100.0 * float(k5)
			_lp_scaled(hx5, hz5, sx5 * PI * 0.5, "cn_hall", 0.85, 0.0, 0.0)
	# 宫内四面廊庑围合
	for k6 in 20:
		var t6: float = -pal_w * 0.5 + 15.0 + 30.0 * float(k6)
		var zt6: float = pal_z - pal_d * 0.5 + 8.0
		_place("cn_corridor", Vector3(x + t6, _ground_y(x + t6, zt6), zt6), 0.0)
		var zb6: float = pal_z + pal_d * 0.5 - 8.0
		_place("cn_corridor", Vector3(x + t6, _ground_y(x + t6, zb6), zb6), PI)
	for k7 in 16:
		var z7: float = pal_z - pal_d * 0.5 + 20.0 + 30.0 * float(k7)
		for sx7: float in [-1.0, 1.0]:
			var x7: float = x + sx7 * (pal_w * 0.5 - 28.0)
			_place("cn_corridor", Vector3(x7, _ground_y(x7, z7), z7), sx7 * PI * 0.5)
	# 宫内四角库房
	for sx8: float in [-1.0, 1.0]:
		for sz8: float in [-1.0, 1.0]:
			var gx8: float = x + sx8 * (pal_w * 0.5 - 70.0)
			var gz8: float = pal_z + sz8 * (pal_d * 0.5 - 60.0)
			_place("cn_granary_l", Vector3(gx8, _ground_y(gx8, gz8), gz8), 0.0)
	# 登城马道：城门内侧（南门）
	for sx: float in [-1.0, 1.0]:
		var rx: float = x + sx * (road_w * 0.5 + 18.0)
		var rz: float = z + half - 26.0
		# 坡向 +X 是高端：转到 ±90° 后让高端贴城墙，低端朝城内
		_place("cn_ramp", Vector3(rx, _ground_y(rx, rz), rz), -PI * 0.5)

	# —— 城防/市政：马面、望楼、鼓楼 ——
	var h0: float = _ground_y(x, z)
	# 马面：四面墙外侧，每 100 m 一个（避开城门 ±40）
	for sd: float in [0.0, 1.0, 2.0, 3.0]:
		var tang: float = -half + 50.0
		while tang < half - 50.0:
			if absf(tang) > 40.0:
				var mx2: float
				var mz2: float
				var myaw: float
				if sd < 0.5:
					mx2 = x + tang; mz2 = z - (half + 2.0); myaw = PI
				elif sd < 1.5:
					mx2 = x + tang; mz2 = z + (half + 2.0); myaw = 0.0
				elif sd < 2.5:
					mx2 = x - (half + 2.0); mz2 = z + tang; myaw = -PI * 0.5
				else:
					mx2 = x + (half + 2.0); mz2 = z + tang; myaw = PI * 0.5
				_place("cn_mashan", Vector3(mx2, _ground_min(mx2, mz2, 6.0, 3.0) - 0.05, mz2), myaw)
			tang += 100.0
	# 望楼：四角
	for sxw: float in [-1.0, 1.0]:
		for szw: float in [-1.0, 1.0]:
			var wxp2: float = x + sxw * (half - 48.0)
			var wzp2: float = z + szw * (half - 48.0)
			_place("cn_watch_tower", Vector3(wxp2, _ground_min(wxp2, wzp2, 3.0, 3.0) - 0.05, wzp2), 0.0)
	# 传舍：南/东门内侧
	_place("cn_relay_station", Vector3(x - 120.0, h0, z + half - 60.0), PI)
	_place("cn_relay_station", Vector3(x + half - 60.0, h0, z + 120.0), -PI * 0.5)
	# 鼓楼：南门内侧
	var dz: float = z + 200.0
	var dx2: float = x + 200.0
	_place("cn_drum_tower", Vector3(dx2, _ground_y(dx2, dz), dz), 0.0)

	# —— 仓城：武库外用院墙围合，正面开仓城门 ——
	for sxc: float in [-1.0, 1.0]:
		var ccx: float = x + sxc * half * 0.30
		var ccz: float = z - half * 0.55
		_wall_rect(ccx, ccz, 130.0, 100.0, "cn_yard_wall", 6.0, [[0, 0.0, 5.0]])
		_place("cn_warehouse_gate", Vector3(ccx, _ground_y(ccx, ccz + 50.0), ccz + 50.0), 0.0)

	# —— 御道两侧：规整地块（三排铺面）——
	var gate_z: float = pal_z + pal_d * 0.5
	var south_z: float = z + half * 0.88
	_drum_at = Vector2(x + 200.0, z + 200.0)

	# 武库/仓
	for sx: float in [-1.0, 1.0]:
		var ax2: float = x + sx * half * 0.30
		var az2: float = z - half * 0.55
		_place("cn_armory", Vector3(ax2, _ground_y(ax2, az2), az2), 0.0)

	# —— 东西市：重建（用户 2026-12-12：旧集市整段删掉，按地块重建，不许压路）——
	# 地块 = 300 m 网格里的一格：路的中心线在 ±150、半宽 10 → 可用范围 ±140。
	# 取 MH=114（228 见方，12 m × 19 段，门正好居中），外沿 750+114=864，
	# 离 900 m 路的边（890）还有 26 m —— 不会压路。
	var MH := 114.0
	var mx: float = half * 0.50
	var mz: float = z + half * 0.10
	for sx: float in [-1.0, 1.0]:
		var cx: float = x + sx * mx
		var g0: float = _ground_y(cx, mz)
		audit_fixed.append(["market", cx, mz, MH, MH])
		# 4 座市署（13×7.3），围出十字广场
		for i in 2:
			for j in 2:
				var px: float = cx - 40.0 + 80.0 * float(i)
				var pz: float = mz - 40.0 + 80.0 * float(j)
				_place("cn_market", Vector3(px, _ground_y(px, pz), pz), 0.0)
		# 仓房 + 圆囷（西侧一组）、作坊（东侧）
		_place("cn_granary_l", Vector3(cx - 44.0, g0, mz - 84.0), 0.0)
		_place("cn_granary", Vector3(cx - 62.0, g0, mz - 84.0), PI * 0.5)
		_place("cn_workshop", Vector3(cx + 44.0, g0, mz + 84.0), 0.0)
		# 摊位：16 m 网格铺到 ±98，留十字通道 ±10，避让市署(24)/仓房(20)/圆囷(10)/作坊(12)
		var keepout: Array = []
		for hi in 2:
			for hj in 2:
				keepout.append([Vector2(cx - 40.0 + 80.0 * float(hi),
						mz - 40.0 + 80.0 * float(hj)), 24.0])
		keepout.append([Vector2(cx - 44.0, mz - 84.0), 20.0])
		keepout.append([Vector2(cx - 62.0, mz - 84.0), 10.0])
		keepout.append([Vector2(cx + 44.0, mz + 84.0), 12.0])
		var n_st := 0
		for gi in 13:
			for gj in 13:
				var sxw: float = cx - 96.0 + 16.0 * float(gi)
				var sz: float = mz - 96.0 + 16.0 * float(gj)
				if absf(sxw - cx) < 10.0 or absf(sz - mz) < 10.0:
					continue                      # 十字通道
				var blocked := false
				for kp in keepout:
					if Vector2(sxw, sz).distance_to(kp[0]) < float(kp[1]):
						blocked = true
						break
				if blocked:
					continue
				_place("cn_stall", Vector3(sxw, _ground_y(sxw, sz), sz),
						(PI * 0.5) if ((gi + gj) % 2 == 1) else 0.0)
				n_st += 1
		print("[集市] 重建：中心(%.1f, %.1f) MH=%.0f 外沿 %.0f 摊位 %d 个"
				% [cx, mz, MH, 750.0 + MH, n_st])
		_market_tint(cx, mz, MH - 6.0)
		# 市墙：19 段 × 12 m，门只留临城心一侧（西市东墙 / 东市西墙），居中是第 9 段
		var mh: float = MH
		for sd: int in 4:
			var yaw2: float = 0.0 if sd < 2 else PI * 0.5
			var gate_slot: int = -1
			if sd == 3 and sx < 0.0:
				gate_slot = 9
			elif sd == 2 and sx > 0.0:
				gate_slot = 9
			for k in 19:
				var off: float = -108.0 + 12.0 * float(k)
				var px2: float = cx + off
				var pz2: float = mz + off
				if sd < 2:
					pz2 = mz + (mh if sd == 0 else -mh)
				else:
					px2 = cx + (mh if sd == 3 else -mh)
				if k == gate_slot:
					# 真市楼（cn_market_tower，10 m 宽）放进 12 m 槽，两侧各补 1 m 耳墙
					_place("cn_market_tower", Vector3(px2, _ground_min(px2, pz2, 5.0, 3.0) - 0.08, pz2), yaw2)
					continue
				_place("cn_market_wall", Vector3(px2, _ground_y(px2, pz2), pz2), yaw2)
		if OS.get_cmdline_user_args().has("--marketdbg"):
			_market_debug(cx, mz, mh)
		# 清掉「贴着集市、但不在墙线上」的市楼（用户看到的多余建筑）
		if _inst.has("cn_market_tower"):
			var kept: Array = []
			var dropped := 0
			for it4 in (_inst["cn_market_tower"] as Array):
				if it4 is Array:
					kept.append(it4)
					continue
				var t4: Transform3D = it4 as Transform3D
				var on_wall := false
				for mcenter in [Vector2(x - mx, mz), Vector2(x + mx, mz)]:
					var ddx4: float = absf(t4.origin.x - mcenter.x)
					var ddz4: float = absf(t4.origin.z - mcenter.y)
					if (absf(ddx4 - mh) < 1.5 and ddz4 < mh) or (absf(ddz4 - mh) < 1.5 and ddx4 < mh):
						on_wall = true
						break
				if on_wall:
					kept.append(it4)
				else:
					dropped += 1
					print("[集市] 去掉多余市楼：世界 (%.1f, %.1f)" % [t4.origin.x, t4.origin.z])
			_inst["cn_market_tower"] = kept
			if dropped > 0:
				print("[集市] 共去掉 %d 个多余市楼" % dropped)
	# —— 御道：行道树 + 明沟 + 宫门踏道 + 宫内甬道 ——
	var trans_z: float = gate_z + 18.0
	var tree_k := 0
	while trans_z < south_z - 18.0:
		if absf(fposmod(trans_z - z, 300.0)) < 26.0 or absf(fposmod(trans_z - z, 300.0)) > 274.0:
			trans_z += 12.0
			continue
		for sxt: float in [-1.0, 1.0]:
			var tx: float = x + sxt * (road_w * 0.5 + 1.8)
			var tname: String = "cn_tree_city_huai" if (tree_k % 2 == 0) else "cn_tree_city_liu"
			_place(tname, Vector3(tx, _ground_y(tx, trans_z), trans_z), 0.0)
			# 明沟：贴着路缘，连续
			var dxx: float = x + sxt * (road_w * 0.5 + 0.7)
			_place("cn_drain", Vector3(dxx, _ground_y(dxx, trans_z), trans_z), PI * 0.5)
		tree_k += 1
		trans_z += 12.0
	# 宫前广场：门洞内侧到殿前 60 m、宽 80 m，先用 cn_palace_path 拼铺（cn_plaza 等甘补）
	var plz0: float = gate_z - 1.5
	var plz1: float = hz + 12.0
	var iz2: int = 0
	var pzp: float = plz0
	while pzp > plz1:
		var ixp: int = 0
		var pxp: float = x - 36.0
		while ixp < 13:
			_place("cn_palace_path", Vector3(pxp, _ground_y(pxp, pzp), pzp), 0.0)
			pxp += 6.0
			ixp += 1
		pzp -= 3.0
		iz2 += 1
		if iz2 > 20:
			break
	# 御道：中央 12 m 单独用 cn_palace_path 再铺一层、抬高 6 cm（自己的牙石边就是甬道线），
	# 不再靠 shader 给石板染色
	var lz4: float = plz0
	while lz4 > plz1:
		for sxl2: float in [-3.0, 3.0]:
			_place("cn_palace_path", Vector3(x + sxl2, _ground_y(x + sxl2, lz4) + 0.06, lz4), 0.0)
		lz4 -= 3.0
	# 宫内两列树（东西墙内）
	for sxp: float in [-1.0, 1.0]:
		var pzt: float = pal_z - pal_d * 0.5 + 30.0
		while pzt < pal_z + pal_d * 0.5 - 30.0:
			var pxt: float = x + sxp * (pal_w * 0.5 - 12.0)
			_place("cn_tree_city_huai", Vector3(pxt, _ground_y(pxt, pzt), pzt), 0.0)
			pzt += 16.0

	# —— 军营（东南）与 太庙/祠堂（西南）：静态片区的最后两块 ——
	var bar_x: float = x + half * 0.50
	var bar_z: float = z - half * 0.28
	_barracks_compound(bar_x, bar_z, 0.0, rng)
	var tpl_x2: float = x - half * 0.50
	var tpl_z2: float = z - half * 0.28
	_temple_compound(tpl_x2, tpl_z2, _ground_y(tpl_x2, tpl_z2), 0.25)
	audit_fixed.append(["barracks", bar_x, bar_z, 80.0, 60.0])
	audit_fixed.append(["temple", tpl_x2, tpl_z2, 55.0, 45.0])

	# 百戏台：集市空地 + 宫前广场
	for sxst: float in [-1.0, 1.0]:
		var stx2: float = x + sxst * (mx - 40.0)
		var stz2: float = mz - 40.0
		_place("cn_stage", Vector3(stx2, _ground_y(stx2, stz2), stz2), 0.0)
	_place("cn_stage", Vector3(x + 150.0, _ground_y(x + 150.0, gate_z + 120.0), gate_z + 120.0), PI * 0.5)
	# 市楼只在市墙门位上（集市块里已放在墙线上）；
	# 原来这里还有「集市南缘」两座墙外市楼（mz+130），用户 2026-12-12 要求删除

	# 粮仓：东西市各 2 座小仓
	for sxg: float in [-1.0, 1.0]:
		for szg: float in [-1.0, 1.0]:
			var gx2: float = x + sxg * (mx + 60.0)
			var gz2: float = mz + szg * 90.0
			_place("cn_granary", Vector3(gx2, _ground_y(gx2, gz2), gz2), 0.0)

	# 水井：主街与东西大街交叉口附近（不占房子）
	for k in 10:
		var wz2: float = z - half * 0.7 + half * 1.4 * float(k) / 9.0
		for sxw2: float in [-1.0, 1.0]:
			var wxp: float = x + sxw2 * (road_w * 0.5 + 5.0)
			_place("cn_well", Vector3(wxp, _ground_y(wxp, wz2), wz2), 0.0)
			_place("cn_well_pavilion", Vector3(wxp, _ground_y(wxp, wz2), wz2), 0.0)

	# 街灯：御道两侧每 40 m
	var lz2: float = gate_z + 20.0
	while lz2 < south_z - 20.0:
		if absf(fposmod(lz2 - z, 300.0)) < 26.0 or absf(fposmod(lz2 - z, 300.0)) > 274.0:
			lz2 += 40.0
			continue
		for sxl: float in [-1.0, 1.0]:
			var lxp: float = x + sxl * (road_w * 0.5 + 3.0)
			_place("cn_lantern", Vector3(lxp, _ground_y(lxp, lz2), lz2), 0.0)
		lz2 += 40.0

	# —— 闾里：300 m 网格，坊墙 + 坊门 + 内部院落 ——
	var pitch: float = 300.0
	var span: float = half - 30.0
	var kmax: int = int((span - 150.0) / pitch)
	var built := 0
	for iz in range(-kmax, kmax):
		for ix in range(-kmax, kmax):
			# 坊心 = 150 + 300k：坊边 10..290，路在 0/300 的缝里（不论格数是奇是偶）
			var wx: float = x + 150.0 + pitch * float(ix)
			var wz: float = z + 150.0 + pitch * float(iz)
			if absf(wx - x) < pal_w * 0.5 + 148.0 and absf(wz - pal_z) < pal_d * 0.5 + 148.0:
				continue
			if absf(wx - x) < 160.0:
				continue   # 御道两侧留给地块（三/四排铺面）
			if absf(absf(wx - x) - mx) < 295.0 and absf(wz - mz) < 295.0:
				continue
			if absf(maxf(absf(wx - x), absf(wz - z)) - half * 0.78) < 12.0:
				continue
			if absf(wx - bar_x) < 220.0 and absf(wz - bar_z) < 200.0:
				continue
			# 仓城（武库院）避让
			if absf(absf(wx - x) - half * 0.30) < 220.0 and absf(wz - (z - half * 0.55)) < 190.0:
				continue
			if absf(wx - tpl_x2) < 195.0 and absf(wz - tpl_z2) < 185.0:
				continue
			_ward(wx, wz, 240.0, rng)
			built += 1
	# 墙根补一圈 220 m 小坊：原来坊边只到 ±1190，墙在 ±1500，空 310 m
	var edge_c := 1350.0
	for k2 in range(-4, 4):
		var ecz: float = 150.0 + 300.0 * float(k2)
		if absf(ecz) > half - 200.0:
			continue
		for sgn: float in [-1.0, 1.0]:
			_ward(x + sgn * edge_c, z + ecz, 220.0, rng)
			built += 1
			_ward(x + ecz, z + sgn * edge_c, 220.0, rng)
			built += 1
	print("[城池] 闾里 %d 个" % built)
	var terr := get_parent()
	while terr != null and not terr.has_method("set_road_blocks"):
		terr = terr.get_parent()
	if terr != null:
		terr.set_road_blocks([[x, pal_z, pal_w * 0.5, pal_d * 0.5]], _market_rects)
	_forecourt_plots(x, z, gate_z, south_z, road_w)
	_capital_roads(x, z, half, span, pal_z, pal_w, pal_d, x + mx, mz, x - mx, mz, road_w,
			[[bar_x, bar_z, 80.0, 60.0, 0.0], [tpl_x2, tpl_z2, 55.0, 45.0, 0.0],
			[x, gate_z + 80.0, 120.0, 220.0, 0.0]])
	if terr != null and terr.has_method("set_palace_rect"):
		terr.set_palace_rect(Vector4(x, pal_z, pal_w * 0.5, pal_d * 0.5))
		terr.call_deferred("set_palace_rect", Vector4(x, pal_z, pal_w * 0.5, pal_d * 0.5))
	# 城门洞 + 门外引道铺石板：四门各一条，从墙内 40 m 一直到墙外 300 m（门洞净宽 24 m）
	if terr != null and terr.has_method("set_gate_pavement"):
		var grects: Array = []
		for gd in [[0.0, 1.0], [0.0, -1.0], [1.0, 0.0], [-1.0, 0.0]]:
			var gx: float = float(gd[0])
			var gz: float = float(gd[1])
			var back: float = 40.0        # 门洞内侧（和城内主路接上）
			var fwd: float = 300.0        # 门外引道
			var cxg: float = x + gx * (half + (fwd - back) * 0.5)
			var czg: float = z + gz * (half + (fwd - back) * 0.5)
			var ghx: float = 12.0 if absf(gz) > 0.5 else (fwd + back) * 0.5
			var ghz: float = 12.0 if absf(gx) > 0.5 else (fwd + back) * 0.5
			grects.append(Vector4(cxg, czg, ghx, ghz))
		terr.set_gate_pavement(grects)
		terr.call_deferred("set_gate_pavement", grects)
	_outside_props(x, z, half, road_w, rng)


## 坊间大街：沿 300 m 坊格边界铺 20 m 宽的土路，高度跟随城内起伏
func _market_tint(cx: float, cz: float, half_size: float) -> void:
	_market_rects.append([cx, cz, half_size, half_size])


## 御道两侧：地块 30 m 宽 × 三排（铺面 34 / 酒肆客栈 62 / 民居 92）
## 这栋建筑（z 半宽半宽 hz）会不会压到 300 m 岔路
func _hit_cross(pz: float, hz: float, z0: float, rz: float = 10.0) -> bool:
	var m: float = fposmod(pz - z0, 300.0)
	return m < rz + hz + 1.0 or m > 300.0 - (rz + hz + 1.0)


## 建筑落地：中心 + 四角取样取最低，再下埋 2 cm，保证不露底
func _place_ground(nm: String, wx: float, wz: float, yaw: float, hx: float, hz: float) -> void:
	# 若落点落在坊内，跳过（地块不能进坊）
	if _in_any_ward(wx, wz, hx, hz):
		return
	# 鼓楼四周留空
	if absf(wx - _drum_at.x) < 22.0 + hx and absf(wz - _drum_at.y) < 22.0 + hz:
		return
	_place(nm, Vector3(wx, _ground_y(wx, wz), wz), yaw)


func _in_any_ward(wx: float, wz: float, hw: float = 0.0, hd: float = 0.0) -> bool:
	for w in audit_wards:
		if absf(wx - float(w[0])) < float(w[2]) + hw and absf(wz - float(w[1])) < float(w[2]) + hd:
			return true
	return false


func _forecourt_plots(x: float, z: float, gate_z: float, south_z: float, road_w: float) -> void:
	var rh: float = road_w * 0.5
	var zi: float = gate_z + 48.0
	var idx := 0
	_lane_z.clear()
	while zi < south_z - 40.0:
		var near := absf(fposmod(zi - z, 300.0)) < 30.0 or absf(fposmod(zi - z, 300.0)) > 270.0
		_lane_z.append(zi - 16.0)
		for side: float in [-1.0, 1.0]:
			if near:
				continue
			# 第一排：2 间铺面（8 m 宽，16 m 间距 → 8 m 缝）
			for k in 2:
				var pz1: float = zi - 8.0 + 16.0 * float(k)
				if absf(pz1 - z) < 65.0 or _hit_cross(pz1, 4.0, z):
					continue
				var px1: float = x + side * (rh + 12.0)
				_place_ground("cn_shop", px1, pz1, -side * PI * 0.5, 3.5, 4.0)
			# 第二排：2 间（酒肆 10.6 / 客栈 12.4 / 铺面 8），16 m 间距
			var px2: float = x + side * (rh + 40.0)
			for k2 in 2:
				var pz2: float = zi - 8.0 + 16.0 * float(k2)
				if _hit_cross(pz2, 7.5, z):
					continue
				var slot: int = idx * 2 + k2
				if slot % 5 == 1:
					_place_ground("cn_wine_house", px2, pz2, -side * PI * 0.5, 4.0, 5.3)
					var fx: float = x + side * (rh + 28.0)
					_place("cn_wine_flag", Vector3(fx, _ground_y(fx, pz2), pz2), 0.0)
				elif slot % 5 == 3:
					_place_ground("cn_inn", px2, pz2, -side * PI * 0.5, 4.0, 6.2)
					var stx: float = x + side * (rh + 55.0)
					_place_ground("cn_stable", stx, pz2, -side * PI * 0.5, 3.0, 2.0)
				else:
					_place_ground("cn_shop", px2, pz2, -side * PI * 0.5, 3.5, 4.0)
			# 第三排：民居 b（14.8 宽，16 m 间距）
			for k3 in 2:
				var pz3: float = zi - 8.0 + 16.0 * float(k3)
				if _hit_cross(pz3, 8.0, z):
					continue
				var px3: float = x + side * (rh + 70.0)
				_place_ground("cn_house_b", px3, pz3, -side * PI * 0.5, 4.0, 7.4)
			# 第四/远排：民居 a（9.8 宽）
			# 后排混排：民居 / 作坊 / 仓廪，别整片都是民居
			var kinds: Array = ["cn_house_a", "cn_house_b", "cn_house_a", "cn_house_a",
					"cn_house_b", "cn_house_a"]
			for row_i in 6:
				var rx: float = rh + 100.0 + 30.0 * float(row_i)
				var nm4: String = String(kinds[row_i % kinds.size()])
				for k4 in 2:
					var pz4: float = zi - 8.0 + 16.0 * float(k4)
					if _hit_cross(pz4, 6.0, z):
						continue
					# 每排留一个空位，读得出院子/巷道
					if k4 == row_i % 2:
						continue
					var px4: float = x + side * rx
					_place_ground(nm4, px4, pz4, -side * PI * 0.5, 5.0, 4.5)
		zi += 32.0
		idx += 1
	_lane_z.append(zi - 16.0)


func _ward(cx: float, cz: float, size: float, rng: RandomNumberGenerator) -> void:
	_wards.append([cx, cz, size])
	audit_wards.append([cx, cz, size * 0.5])
	# 坊墙（土墙）+ 四面门
	_wall_rect(cx, cz, size, size, "cn_ward_wall", 6.0,
			[[0, 0.0, 3.0], [1, 0.0, 3.0], [2, 0.0, 3.0], [3, 0.0, 3.0]], "cn_ward_corner")
	var gy: float = _ground_y(cx, cz)
	_place("cn_ward_gate", Vector3(cx, _ground_y(cx, cz + size * 0.5), cz + size * 0.5), 0.0)
	_place("cn_ward_gate", Vector3(cx, _ground_y(cx, cz - size * 0.5), cz - size * 0.5), PI)
	_place("cn_ward_gate", Vector3(cx - size * 0.5, _ground_y(cx - size * 0.5, cz), cz), -PI * 0.5)
	_place("cn_ward_gate", Vector3(cx + size * 0.5, _ground_y(cx + size * 0.5, cz), cz), PI * 0.5)
	# 里社：坊内西北角
	var shx: float = cx - size * 0.5 + 14.0
	var shz: float = cz - size * 0.5 + 14.0
	_place("cn_shrine", Vector3(shx, _ground_y(shx, shz), shz), 0.0)
	# 内部院落
	for sxt2: float in [-1.0, 1.0]:
		var ttx: float = cx + sxt2 * (size * 0.5 - 10.0)
		var ttz: float = cz + sxt2 * (size * 0.5 - 10.0)
		_place("cn_tree_small", Vector3(ttx, _ground_y(ttx, ttz), ttz), 0.0)
	var hw: float = size * 0.5 - 8.0
	var step_x := 32.0
	var step_z := 28.0
	# 院心与御道地块统一：x = 16 + 32k、z = 14 + 28k
	# 这样坊内巷（32 的整数倍 / 28 的整数倍）正好落在两排院子中间的 4 m 缝里（院落 28 宽 → 缝 4 m，巷 2.2 m 居中）
	var nx: int = int((hw * 2.0 - 20.0) / step_x)
	var nz: int = int((hw * 2.0 - 20.0) / step_z)
	var pts: Array = []
	for ix in nx:
		for iz in nz:
			# 坊内空地：以前是 0（满铺），现在 26%
			if rng.randf() < 0.26:
				continue
			var bx: float = cx + 16.0 + (float(ix) - float(nx - 1) * 0.5) * step_x
			var bz: float = cz + 14.0 + (float(iz) - float(nz - 1) * 0.5) * step_z
			var yaw: float = 0.0 if (iz % 2 == 0) else PI
			_courtyard_sized(bx, bz, _ground_y(bx, bz), YARD_W, YARD_D, yaw, rng, false)
			pts.append(Vector2(bx, bz))
	_ward_pts[Vector2i(int(cx), int(cz))] = pts


## 墙圈；openings = [[侧(0=南1=北2=西3=东), 沿墙中心偏移, 半宽], ...] 用于开门洞
func _wall_rect(cx: float, cz: float, w: float, d: float, nm: String, seg: float,
		openings: Array = [], corner_nm: String = "cn_yard_corner") -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var inset: float = 0.6          # 端头让给转角
	var drop: float = 0.05
	# 每条边的开口半宽（没有开口 = 0）
	var oh := [0.0, 0.0, 0.0, 0.0]
	for op in openings:
		var si: int = int(op[0])
		if si >= 0 and si < 4:
			oh[si] = maxf(float(oh[si]), float(op[2]))
	# x 方向两条边（南=0，北=1）：沿 x 排
	for side_i in [0, 1]:
		var zline: float = cz + (hd if side_i == 0 else -hd)
		var ohw: float = float(oh[side_i])
		var spans: Array = []
		if ohw > 0.0:
			spans = [[-hw + inset, -ohw], [ohw, hw - inset]]
		else:
			spans = [[-hw + inset, hw - inset]]
		for sp in spans:
			var a: float = float(sp[0])
			var b: float = float(sp[1])
			var ln: float = b - a
			if ln <= 1.0:
				continue
			var n: int = maxi(1, int(round(ln / seg)))
			for k in n:
				var px: float = cx + a + ln * (float(k) + 0.5) / float(n)
				# 沿墙长多叠 4%：每段之间原来有 0.1–0.2 m 的缝（模型可见宽度 < AABB）
				var bxs := Basis(Vector3.UP, 0.0) * Basis.from_scale(Vector3(1.04, 1.0, 1.0))
				if not _inst.has(nm):
					_inst[nm] = []
				(_inst[nm] as Array).append(Transform3D(bxs,
						Vector3(px, _ground_y(px, zline) - drop, zline)))
	# z 方向两条边（西=2，东=3）
	for side_j in [2, 3]:
		var xline: float = cx + (-hw if side_j == 2 else hw)
		var ohd: float = float(oh[side_j])
		var spans2: Array = []
		if ohd > 0.0:
			spans2 = [[-hd + inset, -ohd], [ohd, hd - inset]]
		else:
			spans2 = [[-hd + inset, hd - inset]]
		for sp2 in spans2:
			var a2: float = float(sp2[0])
			var b2: float = float(sp2[1])
			var ln2: float = b2 - a2
			if ln2 <= 1.0:
				continue
			var n2: int = maxi(1, int(round(ln2 / seg)))
			for k2 in n2:
				var pz: float = cz + a2 + ln2 * (float(k2) + 0.5) / float(n2)
				var bzs := Basis(Vector3.UP, PI * 0.5) * Basis.from_scale(Vector3(1.04, 1.0, 1.0))
				if not _inst.has(nm):
					_inst[nm] = []
				(_inst[nm] as Array).append(Transform3D(bzs,
						Vector3(xline, _ground_y(xline, pz) - drop, pz)))
	# 四角
	for sx2: float in [-1.0, 1.0]:
		for sz2: float in [-1.0, 1.0]:
			var cyaw2: float = 0.0
			if sx2 > 0.0 and sz2 > 0.0:
				cyaw2 = PI
			elif sx2 > 0.0 and sz2 < 0.0:
				cyaw2 = -PI * 0.5
			elif sx2 < 0.0 and sz2 > 0.0:
				cyaw2 = PI * 0.5
			var cxp: float = cx + sx2 * (hw - inset * 0.5)
			var czp: float = cz + sz2 * (hd - inset * 0.5)
			_place(corner_nm, Vector3(cxp, _ground_y(cxp, czp) - drop, czp), cyaw2)


func _in_opening(openings: Array, side: int, along: float, margin: float = 0.0) -> bool:
	for op in openings:
		if int(op[0]) == side and absf(along - float(op[1])) < float(op[2]) + margin:
			return true
	return false
func _lp_scaled(cx: float, cz: float, yaw: float, nm: String, scl: float, lx: float, lz: float) -> void:
	var s := sin(yaw)
	var c := cos(yaw)
	var wx: float = cx + lx * c + lz * s
	var wz: float = cz - lx * s + lz * c
	var gy: float = _ground_y(wx, wz)
	if not _inst.has(nm + "@scale"):
		_inst[nm + "@scale"] = []
	(_inst[nm + "@scale"] as Array).append([Transform3D(Basis(Vector3.UP, yaw), Vector3(wx, gy, wz)), scl])


func _compound(cx: float, cz: float, w: float, d: float, yaw: float, with_gate: bool, gate_seg: int) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	if with_gate:
		_lp(cx, cz, yaw, "cn_yard_gate", 0.0, hd, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in gate_seg:
			_lp(cx, cz, yaw, "cn_yard_wall", sx * (GATE_W * 0.5 + WALL_LEN * (float(k) + 0.5)), hd, 0.0)
	var n_side: int = int(round(d / WALL_LEN))
	for sx: float in [-1.0, 1.0]:
		for k in n_side:
			_lp(cx, cz, yaw, "cn_yard_wall", sx * hw,
					(float(k) - (float(n_side) - 1.0) * 0.5) * WALL_LEN, PI * 0.5)
	var n_back: int = int(floor(w / WALL_LEN))
	for k in n_back:
		_lp(cx, cz, yaw, "cn_yard_wall", (float(k) - (float(n_back) - 1.0) * 0.5) * WALL_LEN, -hd, 0.0)
	_lp(cx, cz, yaw, "cn_hall", 0.0, -hd + 10.0, 0.0)
	_lp(cx, cz, yaw, "cn_yamen", 15.0, -hd + 12.0, 0.0)
	_lp(cx, cz, yaw, "cn_yamen", -15.0, -hd + 12.0, 0.0)
	_lc(cx, cz, yaw, Vector3(0.0, _h + 2.4, -hd + 10.0), Vector3(12.0, 4.8, 8.0))


func _yamen(cx: float, cz: float, h: float) -> void:
	_compound(cx, cz, 40.0, 30.0, 0.0, true, 3)
	_place("cn_office_hall", Vector3(cx, h, cz - 2.0), 0.0)


func _market_plaza(cx: float, cz: float, h: float, w: float, d: float, _rng: RandomNumberGenerator,
		with_store: bool = true) -> void:
	var hw := w * 0.5
	var hd := d * 0.5

	_place("cn_market", Vector3(cx - hw + 8.0, h, cz - hd + 8.0), 0.0)
	_place("cn_market", Vector3(cx + hw - 8.0, h, cz - hd + 8.0), PI)
	_place("cn_market", Vector3(cx - hw + 8.0, h, cz + hd - 8.0), PI * 0.5)
	if with_store:
		_place("cn_granary", Vector3(cx + hw - 8.0, h, cz + hd - 8.0), PI * 0.5)
		_place("cn_workshop", Vector3(cx + 6.0, h, cz), 0.0)
	_place("cn_well", Vector3(cx - 8.0, h, cz), 0.0)
	for k in 4:
		_place("cn_lantern", Vector3(cx - hw + 4.0 + 12.0 * float(k), h, cz + hd - 3.0), 0.0)
	_collider(Vector3(cx, h + 1.5, cz - hd + 8.0), Vector3(w - 6.0, 3.0, 6.0))


func _barracks(cx: float, cz: float, h: float, _rng: RandomNumberGenerator) -> void:
	var hw := 60.0
	var hd := 40.0
	for sx: float in [-1.0, 1.0]:
		for k in 13:
			_place("cn_fence", Vector3(cx + sx * hw, h, cz - hd + 6.0 + 6.0 * float(k)), PI * 0.5)
	for k in 20:
		_place("cn_fence", Vector3(cx - hw + 6.0 + 6.0 * float(k), h, cz - hd), 0.0)
	for k in 4:
		_place("cn_barracks", Vector3(cx - 24.0, h, cz - 20.0 + 14.0 * float(k)), PI * 0.5)
		_collider(Vector3(cx - 24.0, h + 1.8, cz - 20.0 + 14.0 * float(k)), Vector3(8.0, 3.6, 24.0))
	for k in 4:
		_place("cn_lantern", Vector3(cx + 30.0 + 6.0 * float(k), h, cz + 20.0), 0.0)


## 军营：140×100 栅栏围合 + 4 排营房 + 校场空地
func _barracks_compound(cx: float, cz: float, _g0: float, _rng: RandomNumberGenerator) -> void:
	var hw := 70.0
	var hd := 50.0
	for sx: float in [-1.0, 1.0]:
		for k in 16:
			_place("cn_fence", Vector3(cx + sx * hw, _ground_y(cx + sx * hw, cz - hd + 6.0 + 6.0 * float(k)),
					cz - hd + 6.0 + 6.0 * float(k)), PI * 0.5)
	for k in 23:
		_place("cn_fence", Vector3(cx - hw + 6.0 + 6.0 * float(k), _ground_y(cx - hw + 6.0 + 6.0 * float(k), cz - hd),
				cz - hd), 0.0)
		_place("cn_fence", Vector3(cx - hw + 6.0 + 6.0 * float(k), _ground_y(cx - hw + 6.0 + 6.0 * float(k), cz + hd),
				cz + hd), 0.0)
	for k in 4:
		var bz: float = cz - 30.0 + 20.0 * float(k)
		_place("cn_barracks", Vector3(cx - 30.0, _ground_y(cx - 30.0, bz), bz), PI * 0.5)
	# 校场：两排兵器架用灯柱代替
	for k in 4:
		_place("cn_lantern", Vector3(cx + 34.0, _ground_y(cx + 34.0, cz - 18.0 + 12.0 * float(k)),
				cz - 18.0 + 12.0 * float(k)), 0.0)


func _temple_compound(cx: float, cz: float, h: float, yaw: float) -> void:
	_compound(cx, cz, 28.0, 22.0, yaw, true, 2)
	_lp(cx, cz, yaw, "cn_temple", 0.0, -4.0, 0.0)
	_lc(cx, cz, yaw, Vector3(0.0, h + 2.6, -4.0), Vector3(12.0, 5.2, 9.0))


# ---------------------------------------------------------------- 摆放
func _lp(cx: float, cz: float, yaw: float, nm: String, lx: float, lz: float, extra_yaw: float) -> void:
	var s := sin(yaw)
	var c := cos(yaw)
	var wx: float = cx + lx * c + lz * s
	var wz: float = cz - lx * s + lz * c
	_place(nm, Vector3(wx, _h, wz), yaw + extra_yaw)


func _lc(cx: float, cz: float, yaw: float, lpos: Vector3, size: Vector3) -> void:
	var s := sin(yaw)
	var c := cos(yaw)
	var wx: float = cx + lpos.x * c + lpos.z * s
	var wz: float = cz - lpos.x * s + lpos.z * c
	_collider(Vector3(wx, lpos.y, wz), size, yaw)


func _place(name: String, pos: Vector3, yaw: float) -> void:
	if not _inst.has(name):
		_inst[name] = []
	(_inst[name] as Array).append(Transform3D(Basis(Vector3.UP, yaw), pos))


## 调试：集市各套尺寸的俯视线框（--marketdbg）
##   线：蓝=300 m 块边界  白=墙线  绿=摊位范围(±MH-12)
##   框：红=粮仓  黄=作坊  紫=市门  —— 全部读**实际摆放**的实例坐标，不是计划值
func _market_debug(cx: float, mz: float, mh: float) -> void:
	var y: float = _ground_y(cx, mz) + 2.0
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	_dbg_rect(im, cx, mz, y, 150.0, 150.0, Color(0.25, 0.55, 1.0))
	_dbg_rect(im, cx, mz, y, mh, mh, Color(1.0, 1.0, 1.0))
	_dbg_rect(im, cx, mz, y, mh - 12.0, mh - 12.0, Color(0.30, 1.0, 0.30))
	# 实际实例
	var specs: Array = [
		["cn_granary_l", 8.0, 5.8, Color(1.0, 0.15, 0.15)],
		["cn_workshop", 4.0, 3.6, Color(1.0, 0.90, 0.20)],
		["cn_granary", 5.2, 3.2, Color(1.0, 0.55, 0.10)],
		["cn_market_tower", 5.0, 3.05, Color(1.0, 0.20, 1.0)],
		["cn_market", 6.5, 3.65, Color(0.6, 0.7, 1.0)],
	]
	for sp in specs:
		var nm: String = sp[0]
		var hx: float = float(sp[1])
		var hz: float = float(sp[2])
		var col: Color = sp[3]
		for it in _inst.get(nm, []):
			var t: Transform3D = it as Transform3D
			if absf(t.origin.x - cx) > 200.0 or absf(t.origin.z - mz) > 200.0:
				continue          # 别的市的构件不画
			_dbg_rect(im, t.origin.x, t.origin.z, y, hx, hz, col)
			print("[集市调试]   %-16s 局部 dx=%.1f dz=%.1f" % [nm, t.origin.x - cx, t.origin.z - mz])
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	mi.material_override = mat
	add_child(mi)
	print("[集市调试] 中心 (%.1f, %.1f) 墙半宽 %.1f｜蓝=块边界 白=墙线 绿=摊位 红=粮仓 黄=作坊 紫=门 浅蓝=市署"
			% [cx, mz, mh])


func _dbg_rect(im: ImmediateMesh, cx: float, cz: float, y: float,
		hx: float, hz: float, col: Color) -> void:
	var pts: Array = [Vector3(cx - hx, y, cz - hz), Vector3(cx + hx, y, cz - hz),
			Vector3(cx + hx, y, cz + hz), Vector3(cx - hx, y, cz + hz)]
	for i in 4:
		im.surface_set_color(col)
		im.surface_add_vertex(pts[i])
		im.surface_set_color(col)
		im.surface_add_vertex(pts[(i + 1) % 4])


func _flush_instances() -> void:
	var total := 0
	for nm in _inst.keys():
		var list: Array = _inst[nm]
		if list.is_empty():
			continue
		var base_nm: String = String(nm)
		var scaled: bool = base_nm.ends_with("@scale")
		if scaled:
			base_nm = base_nm.trim_suffix("@scale")
		var mesh: Mesh = _mesh(base_nm + "_lod1") if _far else null
		if mesh == null:
			mesh = _mesh(base_nm)
		if mesh == null:
			continue
		# 按「离城心 150 m」分成近/远两组：近组全模、远组换 LOD1 且不投阴影。
		# 静态分组、建城时算一次（不每帧算、不随玩家移动重建）。
		# 玩家在城内时城心≈玩家脚下，所以这条距离就是「离玩家多远」；T27 第 2 件实测：
		# 阈值 700 → 150 后 draw 与 prim 明显下降（见提交里的 --perf 原始输出）。
		var lod1: Mesh = _mesh(base_nm + "_lod1")
		var near_list: Array = []
		var far_list: Array = []
		if lod1 != null and not scaled and not _far:
			for it in list:
				var tr0: Transform3D = it as Transform3D
				var ddx: float = tr0.origin.x - _x
				var ddz: float = tr0.origin.z - _z
				if ddx * ddx + ddz * ddz > 150.0 * 150.0:
					far_list.append(it)
				else:
					near_list.append(it)
		else:
			near_list = list
		if _far:
			total += _add_multimesh(mesh, list, scaled)
		else:
			total += _add_multimesh(mesh, near_list, scaled)
			if not far_list.is_empty():
				total += _add_multimesh(lod1, far_list, scaled, false)
		var tri := _mesh_tris_of(mesh)
		if OS.get_cmdline_user_args().has("--meshstats"):
			_mesh_tris[base_nm] = int(_mesh_tris.get(base_nm, 0)) + tri * list.size()
			_mesh_cnt[base_nm] = int(_mesh_cnt.get(base_nm, 0)) + list.size()
	print("[城池] 合批 %d 件 / %d 种，城内碰撞形状 %d 个" % [total, _inst.size(), _col_count])
	if OS.get_cmdline_user_args().has("--meshstats"):
		var rows: Array = []
		for k in _mesh_tris.keys():
			rows.append([k, int(_mesh_tris[k]), int(_mesh_cnt.get(k, 0))])
		rows.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
		print("[面数] 按构件排序（三角形总数 / 实例数）：")
		var acc := 0
		for r in rows:
			acc += int(r[1])
			print("[面数]   %-24s %10d 面  ×%5d 件" % [String(r[0]), int(r[1]), int(r[2])])
		print("[面数] 合计 %d 面" % acc)


## 建一个 MultiMeshInstance3D；返回实例数
func _add_multimesh(mesh: Mesh, list: Array, scaled: bool, shadow: bool = true) -> int:
	if mesh == null or list.is_empty():
		return 0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i in list.size():
		if scaled:
			var pair: Array = list[i]
			var tr: Transform3D = pair[0]
			var sc: float = float(pair[1])
			tr.basis = tr.basis.scaled(Vector3(sc, sc, sc))
			mm.set_instance_transform(i, tr)
		else:
			mm.set_instance_transform(i, list[i] as Transform3D)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	add_child(mmi)
	return list.size()


## 一个网格的三角形数
func _mesh_tris_of(mesh: Mesh) -> int:
	var tri := 0
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var idxs = arr[Mesh.ARRAY_INDEX]
		if idxs != null and (idxs as PackedInt32Array).size() > 0:
			tri += (idxs as PackedInt32Array).size() / 3
		else:
			var vs = arr[Mesh.ARRAY_VERTEX]
			if vs != null:
				tri += (vs as PackedVector3Array).size() / 3
	return tri


func _mesh(name: String) -> Mesh:
	if _mesh_cache.has(name):
		return _mesh_cache[name]
	var path := CITY_DIR + name + ".glb"
	if not ResourceLoader.exists(path):
		_mesh_cache[name] = null
		return null
	var ps: PackedScene = load(path)
	if ps == null:
		_mesh_cache[name] = null
		return null
	var inst := ps.instantiate()
	var mi := _find_mesh(inst)
	var m: Mesh = mi.mesh if mi != null else null
	inst.free()
	_mesh_cache[name] = m
	return m


func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return n as MeshInstance3D
	for c in n.get_children():
		var r := _find_mesh(c)
		if r != null:
			return r
	return null


var _col_count := 0

func _collider(pos: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	_col_count += 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	cs.rotation.y = yaw
	_body.add_child(cs)


# ---------------------------------------------------------------- 田畴
func _fields(city: Dictionary, x: float, z: float, half: float, is_du: bool, rng: RandomNumberGenerator) -> void:
	var n: int = 8 if is_du else 4
	var clon: float = float(city.get("lon", 0.0))
	var clat: float = float(city.get("lat", 0.0))
	var mdeg: float = 111320.0 * cos(deg_to_rad(clat))
	for i in n:
		var ang: float = TAU * float(i) / float(n) + rng.randf_range(-0.15, 0.15)
		if absf(sin(ang)) < 0.38:
			continue
		var dist: float = half * rng.randf_range(1.22, 1.55)
		var fx: float = x + cos(ang) * dist
		var fz: float = z + sin(ang) * dist
		var fw: float = rng.randf_range(40.0, 70.0)
		var fd: float = rng.randf_range(26.0, 40.0)
		if rng.randf() < 0.5:
			var tmp := fw
			fw = fd
			fd = tmp
		_fields_quad(fx, fz, fw, fd, clon, clat, mdeg, rng)


func _fields_quad(cx: float, cz: float, w: float, d: float, clon: float, clat: float,
		mdeg: float, rng: RandomNumberGenerator) -> void:
	var nx := 8
	var nz := 5
	var verts: Array[Vector3] = []
	verts.resize((nx + 1) * (nz + 1))
	for iz in nz + 1:
		for ix in nx + 1:
			var wx: float = cx - w * 0.5 + w * float(ix) / float(nx)
			var wz: float = cz - d * 0.5 + d * float(iz) / float(nz)
			var lon: float = clon + (wx - cx) / mdeg
			var lat: float = clat - (wz - cz) / 110540.0
			verts[iz * (nx + 1) + ix] = Vector3(wx, TGS.height_ll(lon, lat, 0.0) + 0.06, wz)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in nz:
		for ix in nx:
			var a: Vector3 = verts[iz * (nx + 1) + ix]
			var b: Vector3 = verts[iz * (nx + 1) + ix + 1]
			var c: Vector3 = verts[(iz + 1) * (nx + 1) + ix + 1]
			var e: Vector3 = verts[(iz + 1) * (nx + 1) + ix]
			for v in [a, b, c, a, c, e]:
				st.add_vertex(v)
	st.generate_normals()
	var mesh := st.commit()
	if mesh == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.33, 0.40, 0.19) if rng.randf() < 0.5 else Color(0.52, 0.47, 0.24)
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _well(cx: float, cz: float, h: float) -> void:
	_place("cn_well", Vector3(cx, h, cz), 0.0)
	_place("cn_well_pavilion", Vector3(cx, h, cz), 0.0)


func _lantern(cx: float, cz: float, h: float) -> void:
	_place("cn_lantern", Vector3(cx, h, cz), 0.0)
