extends Node3D
## 城池内部组装（第 2 代 · 样板块）
##
## 只负责“城内摆什么”：院落 / 官署 / 市集 / 军营 / 祠堂 / 牌坊 / 水井 / 灯柱。
## 城墙、城门、护城河、道路纹理仍归 city.gd / terrain 管。
##
## 尺寸全部按甘 2026-12-05 的「主体尺寸表」：
##   yard_wall 6.00×0.40×2.60(顶2.74) | yard_gate 4.00×0.40×3.60 | hall 12×8, 台明 0.3, 檐4.0/脊6.2
##   paifang 6.00×0.50×6.50 | temple 12×9(Z10.8) | workshop 8×6 | barracks 24×8 | fence 4.00×1.40 | lantern 0.6×3.70
##
## 拼接规则：院墙沿 X 每段正好 6.00；院落正面 = 院门 4.00 + 3 段院墙 = 22.00；
## 侧面 = 3 段 = 18.00；背面 = 3 段 + 栅栏 4.00 = 22.00。院落整体 22 × 18。

const CITY_DIR := "res://assets/city/"
const TGS := preload("res://scripts/world/terrain_gen.gd")

const WALL_LEN := 6.0
const GATE_W := 4.0
const YARD_W := 22.0
const YARD_D := 18.0

var _mesh_cache: Dictionary = {}
var _body: StaticBody3D
var _far := false
var _inst: Dictionary = {}


func build(city: Dictionary, x: float, z: float, half: float, h: float) -> void:
	_body = StaticBody3D.new()
	add_child(_body)
	var t0 := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(city.get("id", str(city.get("name", ""))))) + 9173
	var is_du := String(city.get("kind", "城")) == "都"
	var road_w := 20.0 if is_du else 14.0
	_far = Vector2(x, z).length() > 1500.0            # 远处用 lod1，省面数
	var court_target := 16 if is_du else 8
	var well_n := 8 if is_du else 4
	var market_n := 3 if is_du else 1
	var temple_n := 2 if is_du else 1
	var paifang_n := 2 if is_du else 1
	var lantern_step := 40.0 if is_du else 60.0

	# 主街 / 环路占位（与地形着色器一致）
	var cross_margin := road_w * 0.5 + YARD_W * 0.5 + 2.0
	var ring_r := half * 0.80
	var ring_margin := 7.0 + YARD_D * 0.5 + 2.0

	# 宫城（北半中央，240×240）
	var palace_c := z - half * 0.42
	if is_du:
		_palace(x, palace_c, h)
	else:
		_yamen(x, palace_c, h)

	# —— 街区：填满（32 × 26 m 街区，28 宽 / 18 或 24 深院落）——
	var span := half * 0.88
	var pitch_x := 32.0
	var pitch_z := 26.0
	var per_x := int(span * 2.0 / pitch_x)
	var per_z := int(span * 2.0 / pitch_z)
	var max_court: int = 1500 if is_du else 650

	var mkt_pos: Array = [Vector2(x + road_w * 0.5 + 22.0, z)]
	if market_n >= 2:
		mkt_pos.append(Vector2(x - road_w * 0.5 - 22.0, z))
	if market_n >= 3:
		mkt_pos.append(Vector2(x, z + road_w * 0.5 + 40.0))
	var bar_pos := Vector2(x + half * 0.45, z + half * 0.42)
	var tpl_pos: Array = [Vector2(x - half * 0.42, z + half * 0.30)]
	if temple_n >= 2:
		tpl_pos.append(Vector2(x + half * 0.40, z - half * 0.36))

	var keep: Array = [[x, palace_c, 62.0, 46.0]]
	for mp in mkt_pos:
		keep.append([mp.x, mp.y, 30.0, 26.0])
	if is_du:
		keep.append([bar_pos.x, bar_pos.y, 62.0, 62.0])
	for tp in tpl_pos:
		keep.append([tp.x, tp.y, 20.0, 18.0])

	var cand: Array = []
	for iz in per_z:
		for ix in per_x:
			var bx: float = x - span + pitch_x * (float(ix) + 0.5)
			var bz: float = z - span + pitch_z * (float(iz) + 0.5)
			var dx: float = absf(bx - x)
			var dz: float = absf(bz - z)
			if dx < cross_margin * 0.6 and dz > YARD_D:
				continue
			if dz < cross_margin * 0.6 and dx > YARD_W:
				continue
			if absf(Vector2(dx, dz).length() - ring_r) < ring_margin * 0.55:
				continue
			var blocked := false
			for kp in keep:
				if absf(bx - float(kp[0])) < float(kp[2]) and absf(bz - float(kp[1])) < float(kp[3]):
					blocked = true
					break
			if blocked:
				continue
			cand.append({"x": bx, "z": bz, "d": dx + dz, "depth": 18.0 if (iz % 2 == 0) else 24.0})
	cand.sort_custom(func(a, b): return a["d"] < b["d"])
	var built := 0
	for c in cand:
		if built >= max_court:
			break
		_courtyard_sized(float(c["x"]), float(c["z"]), h, 28.0, float(c["depth"]), rng, is_du)
		built += 1
	print("[城池] 院落 %d 个" % built)

	# 市集：主街旁 3 处（用市场 + 粮仓 + 作坊）
	_market(x + road_w * 0.5 + 22.0, z, h, 0.0)
	if market_n >= 2:
		_market(x - road_w * 0.5 - 22.0, z, h, 0.0)
	if market_n >= 3:
		_market(x, z + road_w * 0.5 + 40.0, h, PI * 0.5)

	# 军营 + 校场（东南角）
	if is_du:
		_barracks(x + half * 0.45, z + half * 0.42, h, rng)

	# 祠堂 2 座
	_temple(x - half * 0.42, z + half * 0.30, h, 0.0)
	if temple_n >= 2:
		_temple(x + half * 0.40, z - half * 0.36, h, PI)

	# 牌坊 2 座：主街南北口
	_paifang(x, z + half * 0.62, h, 0.0)
	if paifang_n >= 2:
		_paifang(x, z - half * 0.62, h, 0.0)

	# 水井：沿主街 8 处
	for k in well_n:
		var side := 1.0 if k % 2 == 0 else -1.0
		var wx := x + side * (road_w * 0.5 + 6.0)
		var wz := z - half * 0.55 + half * 1.1 * float(k / 2) / 3.0
		_well(wx, wz, h)

	# 灯柱：主街两侧每 40 m 一根
	var n_lan := int(half * 1.6 / lantern_step)
	for k in n_lan:
		var lz := z - half * 0.8 + lantern_step * float(k)
		_lantern(x + road_w * 0.5 + 3.0, lz, h)
		_lantern(x - road_w * 0.5 - 3.0, lz, h)

	# 城外田畴：贴地形（采样高度），避开城门主路方向
	_fields(city, x, z, half, is_du, rng)

	_flush_instances()
	print("[城池] 组装用时 %d ms" % (Time.get_ticks_msec() - t0))


# ---------------------------------------------------------------- 单元
func _courtyard(cx: float, cz: float, h: float, yaw: float, rng: RandomNumberGenerator, is_du: bool) -> void:
	_courtyard_sized(cx, cz, h, 28.0, YARD_D, rng, is_du)


func _courtyard_sized(cx: float, cz: float, h: float, w: float, d: float, rng: RandomNumberGenerator, is_du: bool) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var n_front := int(round((w - GATE_W) / (2.0 * WALL_LEN)))
	var n_side := int(round(d / WALL_LEN))
	var n_back := int(floor(w / WALL_LEN))
	# 正面（+Z）：门 4 + 两侧各 n_front 段
	_gate(cx, cz + hd, h, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in n_front:
			var off: float = GATE_W * 0.5 + WALL_LEN * (float(k) + 0.5)
			_wall(cx + sx * off, cz + hd, h, 0.0)
	# 背面（-Z）：n_back 段居中 + 栅栏补右端
	for k in n_back:
		_wall(cx + (float(k) - (float(n_back) - 1.0) * 0.5) * WALL_LEN, cz - hd, h, 0.0)
	var back_gap: float = w - WALL_LEN * float(n_back)
	if back_gap >= 3.0:
		_fence(cx + float(n_back) * WALL_LEN * 0.5 + back_gap * 0.5, cz - hd, h, 0.0)
	# 两侧（±X）
	for sx: float in [-1.0, 1.0]:
		for k in n_side:
			_wall(cx + sx * hw, cz + (float(k) - (float(n_side) - 1.0) * 0.5) * WALL_LEN, h, PI * 0.5)
	# 四角转角件
	for sx2: float in [-1.0, 1.0]:
		for sz2: float in [-1.0, 1.0]:
			var cyaw: float = 0.0
			if sx2 > 0.0 and sz2 > 0.0:
				cyaw = PI
			elif sx2 > 0.0 and sz2 < 0.0:
				cyaw = -PI * 0.5
			elif sx2 < 0.0 and sz2 > 0.0:
				cyaw = PI * 0.5
			_place("cn_yard_corner", Vector3(cx + sx2 * hw, h, cz + sz2 * hd), cyaw)

	# 正堂：靠后，台明 12×8 居中
	var hall_z := cz - hd + 4.0 + 4.0
	# 抽签：正堂 / d / e / a-c（都 60/20/10/10，城 50/20/15/15）
	var r: float = rng.randf()
	var p_hall := 0.60 if is_du else 0.50
	var p_d := p_hall + 0.20
	var p_e := p_d + (0.10 if is_du else 0.15)
	if r < p_hall:
		_hall(cx, hall_z, h, 0.0)
	elif r < p_d:
		_place("cn_house_d", Vector3(cx, h, hall_z), 0.0)
		_collider(Vector3(cx, h + 1.8, hall_z), Vector3(8.0, 3.6, 6.0), 0.0)
	elif r < p_e:
		_place("cn_house_e", Vector3(cx, h, hall_z), 0.0)
		_collider(Vector3(cx, h + 1.7, hall_z), Vector3(6.0, 3.4, 5.0), 0.0)
	else:
		_house(cx, hall_z, h, 0.0, rng)


func _hall(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_hall", Vector3(cx, h, cz), yaw)
	_collider(Vector3(cx, h + 2.2, cz), Vector3(12.0, 4.4, 8.0), yaw)


func _house(cx: float, cz: float, h: float, yaw: float, rng: RandomNumberGenerator) -> void:
	var names := ["cn_house_a", "cn_house_b", "cn_house_c"]
	var nm: String = names[rng.randi_range(0, 2)]
	_place(nm, Vector3(cx, h, cz), yaw)
	_collider(Vector3(cx, h + 2.0, cz), Vector3(8.0, 4.0, 7.0), yaw)


func _wall(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_yard_wall", Vector3(cx, h, cz), yaw)


func _gate(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_yard_gate", Vector3(cx, h, cz), yaw)
	# 门洞两侧各留 0.8 m 走人：只给门框加碰撞
	_collider(Vector3(cx - 1.9, h + 1.8, cz), Vector3(0.4, 3.6, 0.5), yaw)
	_collider(Vector3(cx + 1.9, h + 1.8, cz), Vector3(0.4, 3.6, 0.5), yaw)


func _fence(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_fence", Vector3(cx, h, cz), yaw)


func _well(cx: float, cz: float, h: float) -> void:
	_place("cn_well", Vector3(cx, h, cz), 0.0)


func _lantern(cx: float, cz: float, h: float) -> void:
	_place("cn_lantern", Vector3(cx, h, cz), 0.0)


func _paifang(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_paifang", Vector3(cx, h, cz), yaw)
	_collider(Vector3(cx - 2.9, h + 3.0, cz), Vector3(0.6, 6.0, 0.6), yaw)
	_collider(Vector3(cx + 2.9, h + 3.0, cz), Vector3(0.6, 6.0, 0.6), yaw)


func _temple(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_temple", Vector3(cx, h, cz), yaw)
	_collider(Vector3(cx, h + 2.6, cz), Vector3(12.0, 5.2, 9.0), yaw)


func _market(cx: float, cz: float, h: float, yaw: float) -> void:
	_place("cn_market", Vector3(cx, h, cz), yaw)
	_place("cn_granary", Vector3(cx + 10.0, h, cz + 8.0), yaw)
	_place("cn_workshop", Vector3(cx - 9.0, h, cz + 7.0), 0.0)
	_collider(Vector3(cx, h + 1.8, cz), Vector3(12.0, 3.6, 9.0), yaw)


func _barracks(cx: float, cz: float, h: float, _rng: RandomNumberGenerator) -> void:
	# 校场：60×100 空地，四周栅栏；营房 4 排（24×8）
	for k in 4:
		var bz := cz - 30.0 + 20.0 * float(k)
		_place("cn_barracks", Vector3(cx, h, bz), PI * 0.5)
		_collider(Vector3(cx, h + 1.8, bz), Vector3(8.0, 3.6, 24.0), 0.0)
	for k in 6:
		var fz := cz - 45.0 + 18.0 * float(k)
		_place("cn_fence", Vector3(cx - 32.0, h, fz), PI * 0.5)
		_place("cn_fence", Vector3(cx + 32.0, h, fz), PI * 0.5)


func _yamen(cx: float, cz: float, h: float) -> void:
	# 城的官署：24×16 小院，门朝南
	var hw := 12.0
	var hd := 8.0
	_gate(cx, cz + hd, h, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			_wall(cx + sx * (GATE_W * 0.5 + WALL_LEN * (float(k) + 0.5)), cz + hd, h, 0.0)
		for k in 2:
			_wall(cx + sx * hw, cz + (float(k) - 0.5) * WALL_LEN, h, PI * 0.5)
	_hall(cx, cz - hd + 5.0, h, 0.0)


## 城外田畴：4~8 块，40~70 × 26~40 m，细分后逐点采样地形高度（坡地也贴地）
func _fields(city: Dictionary, x: float, z: float, half: float, is_du: bool, rng: RandomNumberGenerator) -> void:
	var n: int = 8 if is_du else 4
	var clon: float = float(city.get("lon", 0.0))
	var clat: float = float(city.get("lat", 0.0))
	var mdeg: float = 111320.0 * cos(deg_to_rad(clat))
	for i in n:
		var ang: float = TAU * float(i) / float(n) + rng.randf_range(-0.15, 0.15)
		# 城门在 ±Z：避开主路 60 m 宽的扇区
		if absf(sin(ang)) < 0.38:
			continue
		var dist: float = half * rng.randf_range(1.22, 1.55)
		var fx: float = x + cos(ang) * dist
		var fz: float = z + sin(ang) * dist
		var fw: float = rng.randf_range(40.0, 70.0)
		var fd: float = rng.randf_range(26.0, 40.0)
		# 田垄朝向随机（0 或 90°）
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


func _palace(cx: float, cz: float, h: float) -> void:
	# 宫城：大院落（44×36）：正面门 + 四面墙 + 正堂 + 两侧厢房
	var hw := 22.0
	var hd := 18.0
	_gate(cx, cz + hd, h, 0.0)
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			var off: float = GATE_W * 0.5 + WALL_LEN * (float(k) + 0.5)
			_wall(cx + sx * off, cz + hd, h, 0.0)
		for k in 5:
			_wall(cx + sx * hw, cz + (float(k) - 2.0) * WALL_LEN, h, PI * 0.5)
	for k in 7:
		_wall(cx + (float(k) - 3.0) * WALL_LEN, cz - hd, h, 0.0)
	_hall(cx, cz - hd + 8.0, h, 0.0)
	_place("cn_yamen", Vector3(cx + 14.0, h, cz - hd + 10.0), 0.0)
	_place("cn_yamen", Vector3(cx - 14.0, h, cz - hd + 10.0), 0.0)


# ---------------------------------------------------------------- 摆放
func _place(name: String, pos: Vector3, yaw: float) -> void:
	if not _inst.has(name):
		_inst[name] = []
	(_inst[name] as Array).append(Transform3D(Basis(Vector3.UP, yaw), pos))


## 按构件类型合并成 MultiMesh（每种构件 1 个 draw call）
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


func _collider(pos: Vector3, size: Vector3, yaw: float) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	cs.rotation.y = yaw
	_body.add_child(cs)
