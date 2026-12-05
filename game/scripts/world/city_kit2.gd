extends Node3D
## 城池内部组装（第 3 代）：
##   - 方形环路 + 64 m 巷道网（与地形着色器一致），不再用圆形环路
##   - 分区：宫城 / 官署 / 市集（广场 + 摊位 + 粮仓 + 作坊）/ 军营（栅栏 + 校场）/ 祠堂
##   - 院落：28 宽（门 4 + 两侧各 12），纵深 18/24；按所在街区朝向旋转
##   - 10% 空地、位置 ±1.5 m 抖动，打散"棋盘感"
##   - 全部构件按类型合批成 MultiMesh

const CITY_DIR := "res://assets/city/"
const TGS := preload("res://scripts/world/terrain_gen.gd")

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


func build(city: Dictionary, x: float, z: float, half: float, h: float) -> void:
	var t0 := Time.get_ticks_msec()
	_x = x
	_z = z
	_h = h
	_inst.clear()
	_body = StaticBody3D.new()
	add_child(_body)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(city.get("id", str(city.get("name", ""))))) + 9173
	var is_du := String(city.get("kind", "城")) == "都"
	var road_w := 20.0 if is_du else 14.0
	var ring_r: float = half * RING_SCALE
	_far = Vector2(x, z).length() > 1500.0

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
		_market_plaza(m2x, m2z, h, 48.0, 36.0, rng)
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
	var span: float = half * 0.88
	var pitch_x := 34.0
	var pitch_z := 28.0
	var per_x := int(span * 2.0 / pitch_x)
	var per_z := int(span * 2.0 / pitch_z)
	var max_court: int = 1400 if is_du else 620

	var cand: Array = []
	for iz in per_z:
		for ix in per_x:
			# 对齐巷道：中心在 16 + 32k，64 m 巷道正好落在两个街区之间的 4 m 缝
			var bx: float = x + 17.0 + (float(ix) - float(per_x - 1) * 0.5) * pitch_x
			var bz: float = z + 14.0 + (float(iz) - float(per_z - 1) * 0.5) * pitch_z
			var dx: float = absf(bx - x)
			var dz: float = absf(bz - z)
			# 院子外框：半宽 14（28/2）、半深 9（18/2）
			var fw := YARD_W * 0.5 + 2.0
			var fd := 18.0 * 0.5 + 2.0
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
			if rng.randf() < 0.10:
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
		_lc(cx, cz, yaw, Vector3(0.0, h + 2.0, hall_z), Vector3(8.0, 4.0, 7.0))


# ---------------------------------------------------------------- 组合建筑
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
	_compound(cx, cz, 32.0, 22.0, 0.0, true, 2)
	_place("cn_yamen_s", Vector3(cx, h, cz + 2.0), 0.0)


func _market_plaza(cx: float, cz: float, h: float, w: float, d: float, _rng: RandomNumberGenerator) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(cx - hw, h + 0.05, cz - hd), Vector3(cx + hw, h + 0.05, cz - hd),
			Vector3(cx + hw, h + 0.05, cz + hd), Vector3(cx - hw, h + 0.05, cz + hd)]:
		st.add_vertex(v)
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.42, 0.35)
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	_place("cn_market", Vector3(cx - hw + 8.0, h, cz - hd + 8.0), 0.0)
	_place("cn_market", Vector3(cx + hw - 8.0, h, cz - hd + 8.0), PI)
	_place("cn_market", Vector3(cx - hw + 8.0, h, cz + hd - 8.0), PI * 0.5)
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


func _flush_instances() -> void:
	var total := 0
	for nm in _inst.keys():
		var list: Array = _inst[nm]
		if list.is_empty():
			continue
		var mesh: Mesh = _mesh(String(nm) + "_lod1") if _far else null
		if mesh == null:
			mesh = _mesh(String(nm))
		if mesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mmi)
		total += list.size()
	print("[城池] 合批 %d 件 / %d 种" % [total, _inst.size()])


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


func _collider(pos: Vector3, size: Vector3, yaw: float = 0.0) -> void:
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


func _lantern(cx: float, cz: float, h: float) -> void:
	_place("cn_lantern", Vector3(cx, h, cz), 0.0)
