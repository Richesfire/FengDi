class_name City
extends Node3D

const GP := preload("res://scripts/core/game_paths.gd")
## 定居点 3D：按「文化配件包 + 等级尺度 + 随机种子」组合出城墙/城门/街巷/院落/宫署。
##
## 设计（用户 2026-11-29 定）：
##   - **不逐城设计**：每个文化一套配件（`settlement_kit.gd`），靠 tier 换尺寸、seed 换组合
##   - 先程序化到"能看"，甘以后做汉式/希腊式构件再替换
##   - 城门可进、街巷可走、墙体房屋都是实心障碍

const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Kit := preload("res://scripts/settlements/settlement_kit.gd")
const RecruitRoutes := preload("res://scripts/settlements/recruit_routes.gd")

const BUILD_RADIUS_KM := 36.0        # 只建玩家周围这个范围内的定居点
const SETTLE_KINDS := ["都", "城"]     # 县治暂时不建（数量太多，以后用极简版）

static var _setts: Array = []
static var _setts_loaded := false

## 城池构件（甘的第 1 批）：名字 → [lod0, lod1] 网格
static var _mods: Dictionary = {}
static var _mods_loaded := false
## 已建城池：城台尺寸、定居点身份、当前场景的城心和募兵出城路径，换区后全部重算。
static var platforms: Array = []


## 查询某点是否在某城 platform 内，返回 {lon, lat, half, h}；不在返回空字典
static func platform_at(lon: float, lat: float) -> Dictionary:
	for p in platforms:
		var mx: float = absf(lat - float(p["lat"])) * 111000.0
		var my: float = absf(lon - float(p["lon"])) * 111000.0 * cos(deg_to_rad(lat))
		if Vector2(mx, my).length() <= float(p["half"]):
			return p
	return {}


## 查询某点是否落在城台上，返回平台高度；不在城内返回 NAN
static func platform_height_at(lon: float, lat: float) -> float:
	for p in platforms:
		var d_lon: float = absf(lon - float(p["lon"]))
		var d_lat: float = absf(lat - float(p["lat"]))
		# 1 度纬度 ~111 km，经度按纬度收缩；用米判半径
		var mx: float = d_lat * 111000.0
		var my: float = d_lon * 111000.0 * cos(deg_to_rad(lat))
		if Vector2(mx, my).length() <= float(p["half"]):
			return float(p["h"])
	return NAN

var _rng := RandomNumberGenerator.new()


static func _load_modules() -> void:
	if _mods_loaded:
		return
	_mods_loaded = true
	var names: Array = []
	var dir := DirAccess.open("res://assets/city")
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".glb"):
				names.append(f)
	# 导出包里 res:// 只有导入后的 .scn，没有 .glb 源文件 → 目录列举为空，必须走清单
	if names.is_empty():
		var mf := FileAccess.open(GP.d("generated/city_assets.json"), FileAccess.READ)
		if mf != null:
			var mj: Variant = JSON.parse_string(mf.get_as_text())
			mf.close()
			if typeof(mj) == TYPE_DICTIONARY:
				for nm in mj.get("files", []):
					names.append(String(nm) + ".glb")
	for f in names:
		var base: String = f.get_basename()
		var lod := 0
		if base.ends_with("_lod1"):
			lod = 1
			base = base.substr(0, base.length() - 5)
		var ps: PackedScene = load("res://assets/city/" + f)
		if ps == null:
			continue
		var inst := ps.instantiate()
		var mi: MeshInstance3D = null
		if inst is MeshInstance3D:
			mi = inst
		else:
			for c in inst.get_children():
				if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
					mi = c
					break
		if mi != null and mi.mesh != null:
			if not _mods.has(base):
				_mods[base] = [null, null]
			(_mods[base] as Array)[lod] = mi.mesh
		# 缓存持有 Mesh 资源，取样用的临时场景不进入场景树。
		inst.free()
	if not _mods.is_empty():
		print("[城池] 构件 %d 种：%s" % [_mods.size(), ", ".join(_mods.keys())])


func _mod(name: String) -> Mesh:
	if not _mods.has(name):
		return null
	var arr: Array = _mods[name]
	return arr[0] if arr[0] != null else arr[1]
var _body: StaticBody3D
var _mats := {}
var _extra := {}  # 走出初始建城圈后按距离加载的城市。与初始城市使用同一个投影原点。
var _near_detail := false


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
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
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
			"faction": str(r.faction) if r.get("faction") is String else "",
			"lon": float(r.get("lon", 0.0)),
			"lat": float(r.get("lat", 0.0)),
		})
	print("[定居点] 3D 候选 %d 座（都/城）" % _setts.size())
	return _setts


func rebuild(clon: float, clat: float) -> void:
	platforms.clear()          # 换区域重建时清掉旧城台登记（否则会跨区域累加）
	for c in get_children():
		c.queue_free()
	_mats.clear()
	_extra.clear()
	_body = StaticBody3D.new()
	add_child(_body)
	_load_modules()

	var built := 0
	for s in _load_settlements():
		var d := TG.distance_m(float(s["lon"]), float(s["lat"]), clon, clat) / 1000.0
		if d > BUILD_RADIUS_KM:
			continue
		_build_one(s, clon, clat)
		built += 1
	if built > 0:
		print("[定居点] 本次建了 %d 座" % built)






## 城市远近切换不动地形原点、马匹、时间和兵源。只在主线程安装场景。
func update_window(player_ll: Vector2, origin: Vector2) -> void:
	var present := {}
	for i in range(platforms.size() - 1, -1, -1):
		var p: Dictionary = platforms[i]
		if _extra.has(p.id) and TG.distance_m(p.lon, p.lat, player_ll.x, player_ll.y) > 8000.0:
			_extra[p.id].queue_free()
			_extra.erase(p.id)
			platforms.remove_at(i)
		else:
			present[p.id] = true
	for city in _load_settlements():
		if present.has(city.id) or absf(float(city.lat) - player_ll.y) > 0.05:
			continue
		if TG.distance_m(city.lon, city.lat, player_ll.x, player_ll.y) > 4500.0:
			continue
		var block: Node3D = get_script().new()
		add_child(block)
		block._body = StaticBody3D.new()
		block.add_child(block._body)
		block._near_detail = true
		block._build_one(city, origin.x, origin.y)
		_extra[city.id] = block


func _build_one(s: Dictionary, clon: float, clat: float) -> void:
	var lon := float(s["lon"])
	var lat := float(s["lat"])
	var x := (lon - clon) * 111320.0 * cos(deg_to_rad(clat))
	var z := -(lat - clat) * 110540.0
	# 城台取 footprint 内最高点：地形目前只给 16 座手工商城压平，
	# 定居点里的都/城还没参与，先按最高点放，避免扎进山坡
	# 城台：以中心高程为准；如果 footprint 里有明显高处，最多抬到"最高点 − 2.5 m"，
	# 挡土墙封顶 2.5 m —— 这样站在城外能看到整面墙身，而不是一堵土台
	var kit := Kit.kit_of(str(s["faction"]))
	var tier := Kit.tier_scale(str(s["kind"]))
	var half := float(tier["half"])
	if String(s.get("name", "")) == "咸阳":
		half = 1500.0          # 都城样板块：3 km

	# 城台高度：地形已经在 footprint 内被压平（settlement_blend），
	# 这里只在**平台范围内**采样，取高差做挡土墙，不再用 1500 m 的远采样（那是旧裙墙 60 m 的来源）
	var h := TG.height_ll(lon, lat, 0.0)
	var h_min := h
	var h_max := h
	var mdeg_lon := 111320.0 * cos(deg_to_rad(lat))
	for i in 5:
		for j in 5:
			var qx := (float(i) - 2.0) * 0.5 * half
			var qz := (float(j) - 2.0) * 0.5 * half
			var qh := TG.height_ll(lon + qx / mdeg_lon, lat - qz / 110540.0, 0.0)
			h_max = maxf(h_max, qh)
			h_min = minf(h_min, qh)
	h = maxf(h, h_max + 0.2)
	# 挡土墙：压平后只剩很小的高差，封顶 3 m
	var skirt := clampf(h - h_min + 0.8, 0.0, 3.0)
	var wall_h := float(kit["wall_h"]) * float(tier["wall_scale"])
	var platform := {"lon": lon, "lat": lat, "half": half, "h": h,
			"id": s["id"], "name": s["name"], "kind": s["kind"], "faction": s["faction"],
			"center": Vector3(x, h, z)}
	platforms.append(platform)
	var wall_t := float(kit["wall_t"])
	var road_w_pre := 18.0 if str(s["kind"]) == "都" else 13.0
	_rng.seed = hash(str(s["id"])) + 729

	# 对比度：地面暗、房屋亮、屋顶深（不然远看全是同一片土色）
	var gc: Color = kit["ground_color"]
	var bc: Color = kit["bld_color"]
	var rc: Color = kit["roof_color"]
	var wc: Color = kit["wall_color"]
	var wall_mat := _mat("wall", wc.darkened(0.10), float(kit["wall_rough"]))
	var bld_mat := _mat("bld", bc.lightened(0.10), 0.9)
	var roof_mat := _mat("roof", rc.darkened(0.22), 0.85)
	var road_mat := _mat("road", kit["road_color"], 1.0)
	var ground_mat := _mat("ground", gc.darkened(0.16), 1.0)
	var palace_mat := _mat("palace", kit["palace_color"], 0.9)

	# 不做平台/挡土墙：城内地面就是压平后的地形，城墙向下延伸埋进地里
	const WALL_EMBED := 12.0
	var box_wall_h := wall_h + WALL_EMBED
	var box_wall_y := h + (wall_h - WALL_EMBED) * 0.5

	# —— 城墙：四面，南/北（或仅南）留门洞 ——
	var gates := int(kit["gates"])
	var capital_city: bool = half >= 1200.0
	if capital_city:
		gates = 4
	print("[城池] 城门 %d 座（都城=%s half=%.0f）" % [gates, str(capital_city), half])
	var wall_mesh: Mesh = _mod("cn_wall_a")
	var gate_mesh: Mesh = _mod("cn_gate")
	var gate_w := 24.0   # 与 cn_gate 实测宽度一致（LOD1 24.0），瓮城内宽也是 24
	var sides := [
		{"dir": Vector3(0, 0, -1), "axis": "x"},   # 北
		{"dir": Vector3(0, 0, 1), "axis": "x"},    # 南
		{"dir": Vector3(-1, 0, 0), "axis": "z"},   # 西
		{"dir": Vector3(1, 0, 0), "axis": "z"},    # 东
	]
	var si := 0
	for sd in sides:
		var dir: Vector3 = sd["dir"]
		var has_gate := (si == 1) or (gates >= 2 and si == 0) or capital_city
		if wall_mesh != null:
			_place_side(yaw_of(dir), x, z, half, wall_h, has_gate, wall_mesh, gate_mesh, s, wall_mat, palace_mat, h)
			si += 1
			continue
		var cx := x + dir.x * half
		var cz := z + dir.z * half
		if sd["axis"] == "x":
			if has_gate:
				var seg := (half * 2.0 - gate_w) * 0.5
				_add_box(Vector3(cx - (gate_w * 0.5 + seg * 0.5), box_wall_y, cz),
						Vector3(seg, box_wall_h, wall_t), wall_mat, true)
				_add_box(Vector3(cx + (gate_w * 0.5 + seg * 0.5), box_wall_y, cz),
						Vector3(seg, box_wall_h, wall_t), wall_mat, true)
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
				_add_box(Vector3(cx, box_wall_y, cz), Vector3(half * 2.0, box_wall_h, wall_t),
						wall_mat, true)
		else:
			_add_box(Vector3(cx, box_wall_y, cz), Vector3(wall_t, box_wall_h, half * 2.0),
					wall_mat, true)
		si += 1

	# —— 城墙顶步道（cn_wall_walk，12 m 段）——
	var walk_mesh: Mesh = _mod("cn_wall_walk")
	if walk_mesh != null and capital_city:
		var wy: float = h + wall_h
		for sd2 in sides:
			var d2: Vector3 = sd2["dir"]
			var wyaw: float = yaw_of(d2)
			var t2: float = -half + 6.0
			while t2 < half - 6.0:
				var p2 := Vector3(x + d2.x * (half - wall_t * 0.5), wy,
						z + d2.z * (half - wall_t * 0.5))
				if sd2["axis"] == "x":
					p2.x = x + t2
				else:
					p2.z = z + t2
				_place_module(walk_mesh, p2, wyaw, 1.0)
				t2 += 12.0

	# —— 角楼 ——
	var tower_r := 16.0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var tp := Vector3(x + sx * half, h + wall_h * 0.75, z + sz * half)
			var corner_mesh: Mesh = _mod("cn_corner")
			if corner_mesh != null:
				# cn_corner 的 L 形占 -X/-Z 象限；四个角按需旋转让它朝城内
				var cyaw := 0.0
				if sx > 0.0 and sz < 0.0:
					cyaw = PI * 0.5
				elif sx > 0.0 and sz > 0.0:
					cyaw = PI
				elif sx < 0.0 and sz > 0.0:
					cyaw = PI * 1.5
				_place_module(corner_mesh, Vector3(x + sx * half, h - 2.0, z + sz * half), cyaw,
						wall_h / 11.5)
				var tower_mesh: Mesh = _mod("cn_tower")
				if tower_mesh != null:
					_place_module(tower_mesh, Vector3(x + sx * half, h + 3.0, z + sz * half),
							cyaw, 1.0)
				_add_collider(tp, Vector3(16.0, wall_h * 1.4, 16.0))
			elif str(kit["tower"]) == "round":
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

	# —— 瓮城：秦式都城（咸阳）没有翁城，四门一律不做，南门改「门阙」——
	# 普通城仍按老规矩做 U 形瓮城；甘的 cn_wengcheng_side 不删，留给别的文化/别的城用。
	var weng_side: Mesh = _mod("cn_wengcheng_side")
	var weng_mesh: Mesh = _mod("cn_wengcheng")
	var south_exit := PackedVector3Array([Vector3(x, h, z + half)])
	if capital_city or weng_mesh == null:
		south_exit.append(Vector3(x, h, z + half + 72.0))
	if capital_city:
		# 南门门道两侧各一座阙楼，间距 24 m 夹住门道，高度略高于城墙
		var que_mesh: Mesh = _mod("cn_que")
		if que_mesh != null:
			var n0 := get_child_count()
			for sgn: float in [-1.0, 1.0]:
				var qx: float = x + sgn * 12.0
				var qz: float = z + half + 16.0
				# 手动装配：cn_que 的 glb 表面没有材质，走 _place_module 会「有节点但不出现」，
				# 这里直接给它挂宫殿材质
				var qm := MeshInstance3D.new()
				qm.mesh = que_mesh
				qm.position = Vector3(qx, h, qz)
				qm.rotation.y = PI
				qm.scale = Vector3.ONE
				add_child(qm)
			# （调试标记已在定位后移除）
			print("[城池] 南门阙楼 2 座（间距 24 m，高 18.3 m > 城墙 %.1f m），秦式无瓮城" % wall_h)
	if weng_mesh != null and not capital_city:
		var gate_poses: Array = [[Vector3(0, 0, 1), 0.0], [Vector3(0, 0, -1), PI]]
		if gates >= 2:
			pass
		for gp in gate_poses:
			var gdir: Vector3 = gp[0]
			var gyaw: float = float(gp[1])
			var wx: float = x + gdir.x * (half + wall_t * 0.5)
			var wz: float = z + gdir.z * (half + wall_t * 0.5)
			var is_south: bool = gdir.z > 0.5          # 南门：世界 +Z
			var use_side: bool = is_south and weng_side != null
			var wi := MeshInstance3D.new()
			wi.mesh = weng_side if use_side else weng_mesh
			wi.position = Vector3(wx, h, wz)
			wi.rotation.y = gyaw
			# U 形：模型 36×20，宽度不缩放（内宽 24 与 cn_gate 门洞对齐），只拉深度和高度
			# 侧开版：模型 37×48，尺寸已经是成品，只把整体下沉交给模型自带（底部 −6）
			const WS := Vector3(1.0, 1.05, 2.40)
			wi.scale = Vector3.ONE if use_side else WS
			add_child(wi)
			var basis := Basis(Vector3.UP, gyaw)
			if use_side:
				# 侧门两段碰撞止于 26 m、始于 28 m，走正中再向东出瓮城。
				south_exit.append(Vector3(wx, h, wz + 27.0))
				south_exit.append(Vector3(wx + 35.0, h, wz + 27.0))
				# 侧开版：外门在 +X 侧墙、门洞中心距外端 18 m（= 模型局部 z≈30）。
				# -X 整面封死；+X 只在门洞处留 8 m 缺口，其余补实心
				var end2 := basis * Vector3(0.0, 0.0, 45.0)
				_add_collider(Vector3(wx + end2.x, h + 6.0, wz + end2.z),
						Vector3(37.0, 15.0, 6.0))
				for sx: float in [-1.0, 1.0]:
					if sx < 0.0:
						var offw := basis * Vector3(-15.5, 0.0, 24.0)
						_add_collider(Vector3(wx + offw.x, h + 6.0, wz + offw.z),
								Vector3(6.0, 15.0, 48.0))
					else:
						for seg in 2:
							var zz: float = 13.0 if seg == 0 else 41.0
							var off2 := basis * Vector3(15.5, 0.0, zz)
							_add_collider(Vector3(wx + off2.x, h + 6.0, wz + off2.z),
									Vector3(6.0, 15.0, 26.0))
			else:
				# 碰撞：左右墙 + 端墙（按放大后的尺寸）
				if is_south:
					# 缺少侧开构件时旧瓮城有封闭端墙，在主城门外、端墙前集合。
					south_exit.append(Vector3(wx, h, wz + 32.0))
				for sx: float in [-1.0, 1.0]:
					var off := basis * Vector3(sx * 15.0 * WS.x, 0.0, 10.0 * WS.z)
					_add_collider(Vector3(wx + off.x, h + 6.0, wz + off.z),
							Vector3(6.0 * WS.x, 15.0, 20.0 * WS.z))
				var end_off := basis * Vector3(0.0, 0.0, 20.0 * WS.z)
				_add_collider(Vector3(wx + end_off.x, h + 6.0, wz + end_off.z),
						Vector3(36.0 * WS.x, 15.0, 6.0 * WS.z))

	# 城内由 city_kit2 组装（院落 / 官署 / 市集 / 军营 / 祠堂 / 牌坊 / 水井 / 灯柱）
	var kit2: Node3D = load("res://scripts/settlements/city_kit2.gd").new()
	add_child(kit2)
	kit2.build(s, x, z, half, h, _near_detail)
	for i in south_exit.size():
		south_exit[i].y = kit2._ground_y(south_exit[i].x, south_exit[i].z)
	platform["shops"] = kit2.quarter.shops
	platform["wards"] = []
	platform["routes"] = RecruitRoutes.build(kit2, platform["center"], half, south_exit, platform.wards)
	return
func yaw_of(dir: Vector3) -> float:
	if dir.z > 0.5:
		return 0.0
	if dir.z < -0.5:
		return PI
	if dir.x > 0.5:
		return PI * 0.5
	return -PI * 0.5


## 用构件拼一面墙：从门洞（若有）到两侧墙角，按 16 m 排墙段
func _place_side(yaw: float, x: float, z: float, half: float, wall_h: float,
		has_gate: bool, wall_mesh: Mesh, gate_mesh: Mesh, s: Dictionary,
		wall_mat: Material, palace_mat: Material, h: float) -> void:
	var scale := wall_h / 11.0
	var seg_len := 16.0 * scale
	var gate_w := 24.0 * scale
	var dir := Vector3(sin(yaw), 0.0, cos(yaw))
	var tangent := Vector3(cos(yaw), 0.0, -sin(yaw))
	var base := Vector3(x, 0.0, z) + dir * half
	if has_gate and gate_mesh != null:
		print("[城池] 城门朝向 yaw=%.0f (%.0f,%.0f)" % [rad_to_deg(yaw), base.x, base.z])
		_place_module(gate_mesh, base + Vector3(0, h, 0), yaw, scale)
		# 门洞两侧的碰撞（中间留 6 m 通道，上方有楼）
		for sgn in [-1.0, 1.0]:
			var side_c: Vector3 = base + tangent * (sgn * (gate_w * 0.5 - 4.0 * scale))
			_add_collider(Vector3(side_c.x, h + wall_h * 0.5, side_c.z),
					Vector3(8.0 * scale, wall_h, 12.0 * scale), yaw)
		_add_collider(Vector3(base.x, h + wall_h + 1.5, base.z),
				Vector3(gate_w, 7.0, 14.0 * scale), yaw)
	var free := half - (gate_w * 0.5 if has_gate else 0.0)
	var n := int(free / seg_len)
	# 碰撞合并：以前每一段墙一个 Box（都城四面合计 2000+ 个碰撞形状，物理 12–15 ms），
	# 现在整面墙只留一个长条 Box，形状数量按段数缩到 1/100 级别，手感不变（墙面本来就是平的）
	var t_begin: float = (gate_w * 0.5 if has_gate else 0.0)
	if half > t_begin + 1.0:
		var t_len: float = half - t_begin
		for sgn2: float in [-1.0, 1.0]:
			var cmid: Vector3 = base + tangent * (sgn2 * (t_begin + t_len * 0.5))
			_add_collider(Vector3(cmid.x, h + wall_h * 0.5, cmid.z),
					Vector3(t_len, wall_h, 12.0 * scale), yaw)
	for i in n:
		var tpos := (gate_w * 0.5 if has_gate else 0.0) + seg_len * (float(i) + 0.5)
		for sgn in [-1.0, 1.0]:
			var c: Vector3 = base + tangent * (sgn * tpos)
			if c.distance_to(base) > half - seg_len * 0.5:
				continue
			_place_module(wall_mesh, Vector3(c.x, h, c.z), yaw, scale)
			# 马面：每 4 段换成 cn_wall_b（自带马面）
			if i % 4 == 2 and _mod("cn_wall_b") != null:
				_place_module(_mod("cn_wall_b"), Vector3(c.x, h, c.z), yaw, scale)
			# 后备：程序化凸台
			if i % 4 == 2 and _mod("cn_wall_b") == null:
				var out := Vector3(sin(yaw), 0.0, cos(yaw))
				var mp: Vector3 = c + out * (6.0 * scale + 6.0 * scale)
				_add_box(Vector3(mp.x, h + wall_h * 0.5, mp.z),
						Vector3(8.0 * scale, wall_h, 12.0 * scale), wall_mat, true)


func _place_module(mesh: Mesh, pos: Vector3, yaw: float, scale: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(scale, scale, scale))
	# 甘的模块原点在 AABB 的角上（X: -16..0, Z: -12..0），这里把 AABB 的水平中心对到 pos，
	# Y 保持底部不偏移
	var a: AABB = mesh.get_aabb()
	var c := a.position + a.size * 0.5
	var local := Vector3(-c.x, 0.0, -c.z)
	var off := Basis(Vector3.UP, yaw) * (local * scale)
	mi.transform = Transform3D(b, pos + off)
	add_child(mi)


## 一组院落：院墙 + 甘的民居模型（没有模型时退回方块）
func _build_compound(p: Vector3, cell: float, bld_mat: Material, roof_mat: Material,
		roof_style: String, wall_mat: Material) -> void:
	var house_a: Mesh = _mod("cn_house_a")
	var house_b: Mesh = _mod("cn_house_b")
	# 院落尺寸收小：格子太大时房子会显得像空地上的一粒米
	var plot := minf(cell * 0.86, 40.0)
	var w := plot
	var d := plot * 0.92
	var yard_h := 2.0
	var t := 1.2
	_add_box(Vector3(p.x, p.y + yard_h * 0.5, p.z - d * 0.5), Vector3(w, yard_h, t), wall_mat, true)
	_add_box(Vector3(p.x, p.y + yard_h * 0.5, p.z + d * 0.5), Vector3(w, yard_h, t), wall_mat, true)
	_add_box(Vector3(p.x - w * 0.5, p.y + yard_h * 0.5, p.z), Vector3(t, yard_h, d), wall_mat, true)
	_add_box(Vector3(p.x + w * 0.5, p.y + yard_h * 0.5, p.z), Vector3(t, yard_h, d), wall_mat, true)
	if house_a != null:
		# 正屋朝 +Z（院门方向），随机带厢房的变体
		var mesh: Mesh = house_a
		if house_b != null and _rng.randf() < 0.45:
			mesh = house_b
		var yaw := 0.0 if _rng.randf() < 0.72 else PI
		var hpos := Vector3(p.x, p.y, p.z - d * 0.18)
		_place_module_at(mesh, hpos, yaw, 1.0)
		_add_collider(hpos + Vector3(0, 2.8, 0), Vector3(9.6, 5.6, 7.4))
		# 另一侧偶尔再放一间小屋
		if _rng.randf() < 0.35 and house_a != null:
			var h2 := Vector3(p.x + w * 0.22, p.y, p.z + d * 0.22)
			_place_module_at(house_a, h2, PI, 0.85)
			_add_collider(h2 + Vector3(0, 2.2, 0), Vector3(8.0, 4.6, 6.2))
		return
	# 后备：原来的方块房
	var bw := w * 0.62
	var bd := d * 0.42
	var bh := 4.2 + _rng.randf() * 2.2
	var bz := p.z - d * 0.22
	_add_box(Vector3(p.x, p.y + bh * 0.5, bz), Vector3(bw, bh, bd), bld_mat, true)
	_add_roof(Vector3(p.x, p.y + bh + 0.1, bz), Vector3(bw * 1.18, bh * 0.42, bd * 1.25),
			roof_mat, roof_style)


## 把构件放到指定点（和 _place_module 相同，但保留独立名字便于以后区分对齐策略）
func _place_module_at(mesh: Mesh, pos: Vector3, yaw: float, scale: float) -> void:
	_place_module(mesh, pos, yaw, scale)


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


## 只加碰撞、不画网格（给已用模型表示的部件用，例如墙段/门墩）
var _col_n := 0

func _add_collider(pos: Vector3, size: Vector3, yaw := 0.0) -> void:
	_col_n += 1
	if _body == null:
		return
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	cs.rotation.y = yaw
	_body.add_child(cs)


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
		bm.size = Vector3(size.x, maxf(size.y * 0.42, 1.2), size.z)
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
