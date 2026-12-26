extends Node3D
## 街区排布、宫城地标和城外田畴共用一套坐标与分区碰撞。
const Ramparts := preload("res://scripts/settlements/ramparts.gd")
const Districts := preload("res://scripts/settlements/street_districts.gd")
const Lamps := preload("res://scripts/settlements/town_lamps.gd")
var districts := Districts.new()
var _grade_extent := 0.0
var _grade := 0.0
var _landmarks := false
const Finish := preload("res://scripts/settlements/town_finish.gd")
const Blocks := preload("res://scripts/settlements/city_blocks.gd")
const CITY_DIR := "res://assets/city/"
const TGS := preload("res://scripts/terrain/terrain_gen.gd")

var _mesh_cache: Dictionary = {}
var _inst: Dictionary = {}
var _h := 0.0
var _x := 0.0
var _z := 0.0
var _market_rects: Array = []
var quarter := {}
var _clon := 0.0
var _clat := 0.0
var _mdeg := 111320.0


func build(city: Dictionary, x: float, z: float, half: float, h: float, _near_detail := false, bastions: Array = []) -> void:
	var t0 := Time.get_ticks_msec()
	_x = x
	_z = z
	_h = h
	_clon = float(city.get("lon", 0.0))
	_clat = float(city.get("lat", 0.0))
	_mdeg = 111320.0 * cos(deg_to_rad(_clat))
	_inst.clear()
	districts.setup(self,Vector2(x,z))
	Ramparts.outworks(districts,bastions)
	var grade := TGS.settlement_blend(_clon,_clat)
	if grade.x==1.:
		_grade = grade.y
		_grade_extent = half
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(city.get("id", str(city.get("name", ""))))) + 9173
	var is_du := String(city.get("kind", "城")) == "都"
	var road_w := 20.0 if is_du else 14.0
	quarter = Blocks.build(self, city, Vector3(x,h,z), half)
	_landmarks = true

	# ---------------- 都城：宫城 / 御道 / 东西市 / 闾里 ----------------
	if half >= 1200.0:
		_build_capital(city, x, z, half, rng)
		Blocks.Plan.landmarks(quarter.paving,Vector2(x,z),half,_inst)
		_fields(city, x, z, half, true, rng)
		_flush_instances()
		print("[城池] 都城组装用时 %d ms" % (Time.get_ticks_msec() - t0))
		return

	_outside_props(x, z, half, road_w, rng)
	_fields(city, x, z, half, is_du, rng)
	_flush_instances()
	print("[城池] 组装用时 %d ms" % (Time.get_ticks_msec() - t0))


## 城内铺地跟随街区规划一次栅格化。城墙以外只延长门道，避免临近另一座城时保留上一座的巷道。
func _approaches(terr: Node, cx: float, cz: float, half: float) -> void:
	if not terr.has_method("set_road_mask"):
		return
	var mask := Image.create_empty(1024,1024,false,Image.FORMAT_R8)
	var extent := half+320.
	var px := 512./extent
	for side in [-1,1]:
		var a := roundi(512.+side*(half+123.)*px)
		var len_m := roundi(190.*px)
		mask.fill_rect(Rect2i(a-len_m,509,2*len_m,6),Color.WHITE)
		mask.fill_rect(Rect2i(509,a-len_m,6,2*len_m),Color.WHITE)
	var seq := int(terr.get("build_seq"))
	terr.set_road_mask(mask,Vector4(cx,cz,extent,extent),seq)
	terr.call_deferred("set_road_mask",mask,Vector4(cx,cz,extent,extent),seq)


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
	if _grade_extent>0. and absf(wx-_x)<=_grade_extent and absf(wz-_z)<=_grade_extent:
		return _grade
	var lon: float = _clon + (wx - _x) / _mdeg
	var lat: float = _clat - (wz - _z) / 110540.0
	return TGS.height_ll(lon, lat, 0.0)


## 礼制建筑和两座大市保留独立的轮廓与门洞，街坊由同一份全城规划避让。
func _build_capital(city: Dictionary, x: float, z: float, half: float, rng: RandomNumberGenerator) -> void:
	var road_w := 40.0
	var pal_z: float = z - half * 0.30
	var pal_w := 608.0
	var pal_d := 512.0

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
	# 马面、门阙和登城马道随墙体装配，内城只负责独立望楼与官署。
	var h0: float = _ground_y(x, z)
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
		if absf(trans_z-z)<80. or absf(fposmod(trans_z - z, 300.0)) < 26.0 or absf(fposmod(trans_z - z, 300.0)) > 274.0:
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
	_temple_compound(tpl_x2, tpl_z2, _ground_y(tpl_x2, tpl_z2), 0.)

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
		if absf(wz2-z) < 128.:
			continue
		for sxw2: float in [-1.0, 1.0]:
			var wxp: float = x + sxw2 * (road_w * 0.5 + 5.0)
			_place("cn_well", Vector3(wxp, _ground_y(wxp, wz2), wz2), 0.0)
			_place("cn_well_pavilion", Vector3(wxp, _ground_y(wxp, wz2), wz2), 0.0)

	# 街灯：御道两侧每 40 m
	var lz2: float = gate_z + 20.0
	while lz2 < south_z - 20.0:
		if absf(lz2-z) < 128. or absf(fposmod(lz2 - z, 300.0)) < 26.0 or absf(fposmod(lz2 - z, 300.0)) > 274.0:
			lz2 += 40.0
			continue
		for sxl: float in [-1.0, 1.0]:
			var lxp: float = x + sxl * (road_w * 0.5 + 3.0)
			_place("cn_lantern", Vector3(lxp, _ground_y(lxp, lz2), lz2), 0.0)
		lz2 += 40.0

	var terr := get_parent()
	while terr != null and not terr.has_method("set_road_blocks"):
		terr = terr.get_parent()
	if terr != null:
		terr.set_road_blocks([[x, pal_z, pal_w * 0.5, pal_d * 0.5]], _market_rects)
		_approaches(terr,x,z,half)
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


func _lp_scaled(cx: float, cz: float, yaw: float, nm: String, scl: float, lx: float, lz: float) -> void:
	var s := sin(yaw)
	var c := cos(yaw)
	var wx: float = cx + lx * c + lz * s
	var wz: float = cz - lx * s + lz * c
	var gy: float = _ground_y(wx, wz)
	if not _inst.has(nm + "@scale"):
		_inst[nm + "@scale"] = []
	(_inst[nm + "@scale"] as Array).append([Transform3D(Basis(Vector3.UP, yaw), Vector3(wx, gy, wz)), scl])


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
		var bz: float = cz - 36.0 + 24.0 * float(k)
		_place("cn_barracks", Vector3(cx - 30.0, _ground_y(cx - 30.0, bz), bz), PI * 0.5)
	# 校场：两排兵器架用灯柱代替
	for k in 4:
		_place("cn_lantern", Vector3(cx + 34.0, _ground_y(cx + 34.0, cz - 18.0 + 12.0 * float(k)),
				cz - 18.0 + 12.0 * float(k)), 0.0)


func _temple_compound(cx: float, cz: float, h: float, yaw: float) -> void:
	_wall_rect(cx, cz, 48., 42., "cn_yard_wall", 6., [[0, 0., 2.]])
	_lp(cx, cz, yaw, "cn_yard_gate", 0., 21., 0.)
	_lp(cx, cz, yaw, "cn_temple", 0., -9., 0.)
	_lc(cx, cz, yaw, Vector3(0., h + 2.6, -9.), Vector3(10.3, 5.2, 9.2))
	for side: float in [-1.,1.]:
		_lp(cx, cz, yaw, "cn_tree_city_huai", side*11., 12., 0.)
		_lp(cx, cz, yaw, "cn_shrine", side*18., 0., -side * PI*.5)
		_lc(cx, cz, yaw, Vector3(side*18., h+1.9, 0.), Vector3(6., 3.8, 5.))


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


func _place(name: String, pos: Vector3, yaw: float, scale_x := 1.0) -> void:
	if _landmarks:
		var footprint: Vector3 = Blocks.Plan.SOLIDS.get(name,Vector3.ZERO)
		if name in ["cn_palace_wall","cn_market_wall"]:
			footprint = Vector3((16. if name=="cn_palace_wall" else 12.)*scale_x,5.,1.15)
		elif name=="cn_que":
			footprint = Vector3(9.18,14.,9.18)
		elif name=="cn_palace_hall":
			footprint = Vector3(36.,12.,18.)
		elif name=="cn_stage":
			footprint = Vector3(10.,4.,9.)
		elif name in ["cn_yard_wall","cn_fence"]:
			footprint = Vector3((6. if name=="cn_yard_wall" else 4.)*scale_x,1.85,.35)
		if footprint!=Vector3.ZERO:
			_collider(pos+Vector3.UP*(footprint.y*.5-.08),footprint,yaw)
	if not _inst.has(name):
		_inst[name] = []
	var basis := Basis(Vector3.UP, yaw).scaled_local(Vector3(scale_x, 1., 1.))
	(_inst[name] as Array).append(Transform3D(basis, pos))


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


## 按街区合批。建筑从同一份布置生成，高低精度跟随人物换区，不固定在城心。
func _flush_instances() -> void:
	var lamps := {}
	quarter["lamps"] = lamps
	var total := 0
	var batches := 0
	var stats := OS.get_cmdline_user_args().has("--meshstats")
	for nm: String in _inst:
		var list: Array = _inst[nm]
		var scaled := nm.ends_with("@scale")
		var key: String = nm.trim_suffix("@scale")
		var full := _mesh(key)
		if full==null or list.is_empty():
			continue
		var cheap := _mesh(key+"_lod1")
		if cheap==null:
			cheap = full
		var by_district := {}
		var split := list.size()>=20
		for item in list:
			var pose: Transform3D = item[0] if scaled else item
			if scaled:
				pose.basis = pose.basis.scaled(Vector3.ONE*float(item[1]))
			var cell := Vector2i.ZERO
			if split:
				cell = Vector2i(((Vector2(pose.origin.x-_x,pose.origin.z-_z))/240.).floor())
			by_district.get_or_add(cell,[]).append(pose)
		for cell: Vector2i in by_district:
			var instances: Array = by_district[cell]
			Lamps.collect(lamps,key,instances)
			var center := Vector3(_x+cell.x*240.+120.,_h,_z+cell.y*240.+120.) if split else (instances[0] as Transform3D).origin
			_batch(key,instances,center,full,cheap)
			batches += 1
		total += list.size()
		if stats:
			print("[面数] %s ×%d　近 %d　远 %d"%[key,list.size(),_mesh_tris_of(full),_mesh_tris_of(cheap)])
	districts.update(Vector2.ZERO)
	print("[城池] 合批 %d 件 / %d 种 / %d 组，碰撞 %d，当前 %d"%[total,_inst.size(),batches,districts.total,districts.active])
	_inst.clear()


func _batch(key: String, parts: Array, center: Vector3, full: Mesh, cheap: Mesh) -> void:
	full = Finish.model(key,full)
	cheap = Finish.model(key,cheap,true)
	var n := MultiMeshInstance3D.new()
	n.multimesh = Finish.batch(key,cheap,parts)
	Finish.dress(n,key,full)
	if key.begins_with("street_"):
		n.visibility_range_end = 275.
	elif key in ["cn_lantern","cn_stele","cn_drain","cn_well","cn_wine_flag","cn_tree_small"]:
		n.visibility_range_end = 475.
	elif key in ["cn_yard_wall","cn_ward_wall","cn_fence","cn_yard_gate"]:
		n.visibility_range_end = 1100.
	if n.visibility_range_end>0.:
		n.visibility_range_end_margin = 15.
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	districts.add_batch(n,full,cheap,center)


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
	if name.begins_with("street_"):
		return Blocks.Plan.goods(name)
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
	if name.trim_suffix("_lod1") in Ramparts.PIECES:
		Ramparts.dress(m)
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
	districts.add_box(pos,size,yaw)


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
