extends Node3D
## 定居点 3D：按「文化配件包 + 等级尺度 + 随机种子」组合出城墙/城门/街巷/院落/宫署。
##
## 设计（用户 2026-11-29 定）：
##   - **不逐城设计**：每个文化一套配件（`settlement_kit.gd`），靠 tier 换尺寸、seed 换组合
##   - 先程序化到"能看"，甘以后做汉式/希腊式构件再替换
##   - 城门可进、街巷可走、墙体房屋都是实心障碍

const TG := preload("res://scripts/terrain_gen.gd")
const Kit := preload("res://scripts/settlement_kit.gd")

const BUILD_RADIUS_KM := 36.0        # 只建玩家周围这个范围内的定居点
const SETTLE_KINDS := ["都", "城"]     # 县治暂时不建（数量太多，以后用极简版）

static var _setts: Array = []
static var _setts_loaded := false

var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _mats := {}


func _mat(key: String, c: Color, rough: float) -> Material:
	var k := key + "_" + c.to_html()
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	_mats[k] = m
	return m


## settlements.json → 只要 都/城（全球表，按需筛距离）
static func _load_settlements() -> Array:
	if _setts_loaded:
		return _setts
	_setts_loaded = true
	var f := FileAccess.open("res://data/generated/settlements.json", FileAccess.READ)
	if f == null:
		return _setts
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var rows: Array = []
	if typeof(js) == TYPE_DICTIONARY and js.has("settlements"):
		rows = js["settlements"]
	elif typeof(js) == TYPE_ARRAY:
		rows = js
	for r in rows:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var kind := str(r.get("kind", ""))
		if not SETTLE_KINDS.has(kind):
			continue
		_setts.append({
			"id": str(r.get("id", "")),
			"name": str(r.get("name", "")),
			"kind": kind,
			"faction": str(r.get("faction", "")),
			"lon": float(r.get("lon", 0.0)),
			"lat": float(r.get("lat", 0.0)),
		})
	print("[定居点] 3D 候选 %d 座（都/城）" % _setts.size())
	return _setts


func rebuild(clon: float, clat: float) -> void:
	for c in get_children():
		c.queue_free()
	_mats.clear()
	_body = StaticBody3D.new()
	add_child(_body)

	var built := 0
	for s in _load_settlements():
		var d := TG.distance_m(float(s["lon"]), float(s["lat"]), clon, clat) / 1000.0
		if d > BUILD_RADIUS_KM:
			continue
		_build_one(s, clon, clat)
		built += 1
	if built > 0:
		print("[定居点] 本次建了 %d 座" % built)


func _build_one(s: Dictionary, clon: float, clat: float) -> void:
	var lon := float(s["lon"])
	var lat := float(s["lat"])
	var x := (lon - clon) * 111320.0 * cos(deg_to_rad(clat))
	var z := -(lat - clat) * 110540.0
	# 城台取 footprint 内最高点：地形目前只给 16 座手工商城压平，
	# 定居点里的都/城还没参与，先按最高点放，避免扎进山坡
	# 城台高度取 footprint 最高点，四周用挡土墙补到地形 —— 不动地形，避免挖出悬崖
	var h := TG.height_ll(lon, lat, 0.0)
	var h_min := h
	var mdeg_lon := 111320.0 * cos(deg_to_rad(lat))
	for i in 5:
		for j in 5:
			var qx := (float(i) - 2.0) * 0.25 * 1500.0
			var qz := (float(j) - 2.0) * 0.25 * 1500.0
			var qh := TG.height_ll(lon + qx / mdeg_lon, lat - qz / 110540.0, 0.0)
			h = maxf(h, qh)
			h_min = minf(h_min, qh)
	var kit := Kit.kit_of(str(s["faction"]))
	var tier := Kit.tier_scale(str(s["kind"]))
	var half := float(tier["half"])
	var wall_h := float(kit["wall_h"]) * float(tier["wall_scale"])
	var wall_t := float(kit["wall_t"])

	_rng.seed = hash(str(s["id"])) + 729

	var wall_mat := _mat("wall", kit["wall_color"], float(kit["wall_rough"]))
	var bld_mat := _mat("bld", kit["bld_color"], 0.9)
	var roof_mat := _mat("roof", kit["roof_color"], 0.85)
	var road_mat := _mat("road", kit["road_color"], 1.0)
	var ground_mat := _mat("ground", kit["ground_color"], 1.0)
	var palace_mat := _mat("palace", kit["palace_color"], 0.9)

	# —— 地基：整块土台（顺带盖住坡地，避免城内地面穿出）——
	_add_box(Vector3(x, h - 2.0, z), Vector3(half * 2.06, 4.2, half * 2.06), ground_mat, false)
	_add_box(Vector3(x, h + 0.06, z), Vector3(half * 2.02, 0.12, half * 2.02), ground_mat, false)

	# —— 挡土墙：城台边缘补到最低地形 ——
	if h - h_min > 1.0:
		var skirt_h := h - h_min + 1.5
		var sk := Vector3(half * 2.1, skirt_h, 6.0)
		_add_box(Vector3(x, h - skirt_h * 0.5, z - half * 1.05), sk, wall_mat, false)
		_add_box(Vector3(x, h - skirt_h * 0.5, z + half * 1.05), sk, wall_mat, false)
		_add_box(Vector3(x - half * 1.05, h - skirt_h * 0.5, z),
				Vector3(6.0, skirt_h, half * 2.1), wall_mat, false)
		_add_box(Vector3(x + half * 1.05, h - skirt_h * 0.5, z),
				Vector3(6.0, skirt_h, half * 2.1), wall_mat, false)

	# —— 城墙：四面，南/北（或仅南）留门洞 ——
	var gates := int(kit["gates"])
	var gate_w := 26.0
	var sides := [
		{"dir": Vector3(0, 0, -1), "axis": "x"},   # 北
		{"dir": Vector3(0, 0, 1), "axis": "x"},    # 南
		{"dir": Vector3(-1, 0, 0), "axis": "z"},   # 西
		{"dir": Vector3(1, 0, 0), "axis": "z"},    # 东
	]
	var si := 0
	for sd in sides:
		var dir: Vector3 = sd["dir"]
		var has_gate := (si == 1) or (gates >= 2 and si == 0)
		var cx := x + dir.x * half
		var cz := z + dir.z * half
		if sd["axis"] == "x":
			if has_gate:
				var seg := (half * 2.0 - gate_w) * 0.5
				_add_box(Vector3(cx - (gate_w * 0.5 + seg * 0.5), h + wall_h * 0.5, cz),
						Vector3(seg, wall_h, wall_t), wall_mat, true)
				_add_box(Vector3(cx + (gate_w * 0.5 + seg * 0.5), h + wall_h * 0.5, cz),
						Vector3(seg, wall_h, wall_t), wall_mat, true)
				# 门楼：跨在门洞上方
				_add_box(Vector3(cx, h + wall_h + 3.0, cz), Vector3(gate_w + 14.0, 7.0, wall_t + 8.0),
						palace_mat, true)
				_add_roof(Vector3(cx, h + wall_h + 6.5, cz), Vector3(gate_w + 18.0, 5.0, wall_t + 12.0),
						roof_mat, str(kit["roof_style"]))
				# 门洞侧墩
				_add_box(Vector3(cx - gate_w * 0.5 - 3.0, h + wall_h * 0.42, cz),
						Vector3(6.0, wall_h * 0.84, wall_t + 6.0), palace_mat, true)
				_add_box(Vector3(cx + gate_w * 0.5 + 3.0, h + wall_h * 0.42, cz),
						Vector3(6.0, wall_h * 0.84, wall_t + 6.0), palace_mat, true)
			else:
				_add_box(Vector3(cx, h + wall_h * 0.5, cz), Vector3(half * 2.0, wall_h, wall_t),
						wall_mat, true)
		else:
			_add_box(Vector3(cx, h + wall_h * 0.5, cz), Vector3(wall_t, wall_h, half * 2.0),
					wall_mat, true)
		si += 1

	# —— 角楼 ——
	var tower_r := 16.0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var tp := Vector3(x + sx * half, h + wall_h * 0.75, z + sz * half)
			if str(kit["tower"]) == "round":
				_add_cyl(tp, tower_r, wall_h * 1.6, palace_mat, true)
			elif str(kit["tower"]) == "none":
				pass
			else:
				_add_box(tp, Vector3(tower_r * 2.0, wall_h * 1.5, tower_r * 2.0), palace_mat, true)
				_add_roof(Vector3(tp.x, h + wall_h * 1.5 + 2.0, tp.z),
						Vector3(tower_r * 2.4, 5.0, tower_r * 2.4), roof_mat, str(kit["roof_style"]))

	# —— 垛口（MultiMesh，沿墙顶）——
	if bool(kit["merlon"]):
		_add_merlons(x, z, half, h + wall_h, wall_t, gate_w, gates,
				_mat("merlon", kit["merlon_color"], 1.0))

	# —— 街道：十字主街 + 环路 ——
	var road_w := 20.0 if str(s["kind"]) == "都" else 14.0
	_add_box(Vector3(x, h + 0.14, z), Vector3(road_w, 0.1, half * 1.98), road_mat, false)
	_add_box(Vector3(x, h + 0.14, z), Vector3(half * 1.98, 0.1, road_w), road_mat, false)
	var ring := half * 0.80
	for d in [Vector3(0, 0, -1), Vector3(0, 0, 1)]:
		_add_box(Vector3(x + d.x * ring, h + 0.14, z + d.z * ring),
				Vector3(road_w * 0.7, 0.1, ring * 2.0), road_mat, false)
	for d in [Vector3(-1, 0, 0), Vector3(1, 0, 0)]:
		_add_box(Vector3(x + d.x * ring, h + 0.14, z + d.z * ring),
				Vector3(ring * 2.0, 0.1, road_w * 0.7), road_mat, false)

	# —— 街区：院落 + 房屋 ——
	var blocks := int(tier["blocks"])
	var cell := (half * 1.94) / float(blocks)
	var house_budget := int(tier["houses"])
	var placed := 0
	for ix in blocks:
		for iz in blocks:
			if placed >= house_budget:
				break
			var bx := x + (float(ix) - float(blocks - 1) * 0.5) * cell
			var bz := z + (float(iz) - float(blocks - 1) * 0.5) * cell
			# 避开主街
			if absf(bx - x) < road_w * 1.2 or absf(bz - z) < road_w * 1.2:
				continue
			# 北侧正中留给宫署/官署
			if bool(tier["palace"]) and iz == 0 and absf(bx - x) < cell:
				continue
			if _rng.randf() < 0.08:
				continue      # 空地/园圃
			_build_compound(Vector3(bx, h, bz), cell, bld_mat, roof_mat,
					str(kit["roof_style"]), wall_mat)
			placed += 1

	# —— 宫城 / 官署 ——
	if bool(tier["palace"]):
		var pz := z - half * 0.52
		_add_box(Vector3(x, h + 3.0, pz), Vector3(cell * 1.9, 6.0, cell * 1.4), ground_mat, true)
		_add_box(Vector3(x, h + 9.0, pz), Vector3(cell * 1.35, 6.5, cell * 0.95), palace_mat, true)
		_add_roof(Vector3(x, h + 14.2, pz), Vector3(cell * 1.7, 6.0, cell * 1.3),
				roof_mat, str(kit["roof_style"]))
	else:
		# 城的官署：西北角一座大屋
		var oz := z - half * 0.5
		_add_box(Vector3(x - half * 0.28, h + 3.5, oz), Vector3(cell * 0.9, 7.0, cell * 0.7),
				palace_mat, true)
		_add_roof(Vector3(x - half * 0.28, h + 8.5, oz), Vector3(cell * 1.15, 5.0, cell * 0.9),
				roof_mat, str(kit["roof_style"]))

	# —— 城外：田畴（几块色带）+ 通向城门的路 ——
	var field := _mat("field", kit["ground_color"].lightened(0.08), 1.0)
	for i in 6:
		var ang := _rng.randf() * TAU
		var dist := half * (1.25 + _rng.randf() * 0.55)
		var fx := x + cos(ang) * dist
		var fz := z + sin(ang) * dist
		var fw := 90.0 + _rng.randf() * 120.0
		var fd := 70.0 + _rng.randf() * 90.0
		var fh := TG.height_ll(lon + (fx - x) / (111320.0 * cos(deg_to_rad(lat))), lat - (fz - z) / 110540.0, 0.0)
		_add_box(Vector3(fx, fh + 0.05, fz), Vector3(fw, 0.12, fd), field, false)
	# 南门外的路
	_add_box(Vector3(x, h + 0.1, z + half * 1.35), Vector3(18.0, 0.1, half * 0.9), road_mat, false)


## 一组院落：四面矮墙 + 正屋 + 屋顶（院落尺寸随格子）
func _build_compound(p: Vector3, cell: float, bld_mat: Material, roof_mat: Material,
		roof_style: String, wall_mat: Material) -> void:
	var w := cell * (0.72 + _rng.randf() * 0.18)
	var d := cell * (0.72 + _rng.randf() * 0.18)
	var yard_h := 2.0
	var t := 1.2
	# 院墙
	_add_box(Vector3(p.x, p.y + yard_h * 0.5, p.z - d * 0.5), Vector3(w, yard_h, t), wall_mat, true)
	_add_box(Vector3(p.x, p.y + yard_h * 0.5, p.z + d * 0.5), Vector3(w, yard_h, t), wall_mat, true)
	_add_box(Vector3(p.x - w * 0.5, p.y + yard_h * 0.5, p.z), Vector3(t, yard_h, d), wall_mat, true)
	_add_box(Vector3(p.x + w * 0.5, p.y + yard_h * 0.5, p.z), Vector3(t, yard_h, d), wall_mat, true)
	# 正屋（偏北）
	var bw := w * 0.72
	var bd := d * 0.46
	var bh := 4.2 + _rng.randf() * 2.2
	var bz := p.z - d * 0.22
	_add_box(Vector3(p.x, p.y + bh * 0.5, bz), Vector3(bw, bh, bd), bld_mat, true)
	_add_roof(Vector3(p.x, p.y + bh + 0.1, bz), Vector3(bw * 1.18, bh * 0.42, bd * 1.25),
			roof_mat, roof_style)
	# 侧屋（有些院落有）
	if _rng.randf() < 0.55:
		var sw := w * 0.28
		var sd := d * 0.4
		var sh := bh * 0.8
		_add_box(Vector3(p.x + w * 0.28, p.y + sh * 0.5, p.z + d * 0.12),
				Vector3(sw, sh, sd), bld_mat, true)
		_add_roof(Vector3(p.x + w * 0.28, p.y + sh + 0.1, p.z + d * 0.12),
				Vector3(sw * 1.2, sh * 0.4, sd * 1.2), roof_mat, roof_style)


func _add_merlons(x: float, z: float, half: float, top_y: float, wall_t: float,
		gate_w: float, gates: int, mat: Material) -> void:
	var trs: Array = []
	var step := 5.5
	var mw := 2.6
	var mh := 1.8
	var md := wall_t * 0.55
	var n := int(half * 2.0 / step)
	for i in n:
		var t := -half + step * 0.5 + float(i) * step
		# 南北墙
		for side in [-1.0, 1.0]:
			if (side > 0.0 or gates >= 2) and absf(t) < gate_w * 0.5 + 3.0:
				continue
			trs.append(Transform3D(Basis(), Vector3(x + t, top_y + mh * 0.5, z + side * half)))
		# 东西墙
		for side in [-1.0, 1.0]:
			trs.append(Transform3D(Basis(), Vector3(x + side * half, top_y + mh * 0.5, z + t)))
	if trs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(mw, mh, md)
	mm.mesh = bm
	mm.instance_count = trs.size()
	for i in trs.size():
		mm.set_instance_transform(i, trs[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	add_child(node)


func _add_box(pos: Vector3, size: Vector3, mat: Material, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	if collide and _body != null:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.position = pos
		_body.add_child(cs)


func _add_cyl(pos: Vector3, radius: float, height: float, mat: Material, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.92
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	if collide and _body != null:
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = height
		cs.shape = shape
		cs.position = pos
		_body.add_child(cs)


func _add_roof(pos: Vector3, size: Vector3, mat: Material, style: String) -> void:
	var mi := MeshInstance3D.new()
	if style == "flat":
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x, maxf(size.y * 0.18, 0.6), size.z)
		mi.mesh = bm
	elif style == "tent":
		var cm := CylinderMesh.new()
		cm.top_radius = 0.2
		cm.bottom_radius = maxf(size.x, size.z) * 0.55
		cm.height = size.y
		mi.mesh = cm
	else:
		var pm := PrismMesh.new()
		pm.size = Vector3(size.x, size.y, size.z)
		mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
