extends RefCounted
## 河道断面表 —— **一份来源**：地形挖槽和水面几何都只读这张表，不再各算一套。
##
## 沿每条河的中心线每 10 m 一个站点，字段：
##   x,z        世界平面坐标（米，相对地形中心）
##   level      水面标高（沿河单调不升 + 三tap平滑）
##   hw         水面半宽（地形反算：剖面等于 level 处，再收 0.4 m）
##   bed        河床高 = level − depth
##   bank       岸顶高（= 该处的自然地面高）
##   hw_out     断面外缘 = hw + BANK_W（这里回到自然地形）
##
## 剖面：
##   d <= hw        : bed → bank 的 smoothstep
##   hw < d <= hw_out : bank → 自然地形 h 的 smoothstep

const SPACING := 10.0        # 站间距（米）
const RADIUS := 12000.0      # 建表半径（再远挖槽本来就被 LOD 淡出，等于白算）
const BANK_W := 120.0        # 断面外缘过渡宽度（米）
const BUCKET_M := 200.0      # 空间哈希格边长（米）
const DEPTH_MIN := 2.0
const DEPTH_MAX := 8.0

static var _x := PackedFloat32Array()
static var _z := PackedFloat32Array()
static var _level := PackedFloat32Array()
static var _hw := PackedFloat32Array()
static var _bed := PackedFloat32Array()
static var _bank := PackedFloat32Array()
static var _line := PackedInt32Array()
static var _idx := PackedInt32Array()
static var _buckets := {}
static var _count := 0
static var _ready := false
static var _building := false
static var _clon := 0.0
static var _clat := 0.0


static func ready() -> bool:
	return _ready


static func building() -> bool:
	return _building


static func count() -> int:
	return _count


static func _clear() -> void:
	_x = PackedFloat32Array()
	_z = PackedFloat32Array()
	_level = PackedFloat32Array()
	_hw = PackedFloat32Array()
	_bed = PackedFloat32Array()
	_bank = PackedFloat32Array()
	_line = PackedInt32Array()
	_idx = PackedInt32Array()
	_buckets = {}
	_count = 0
	_ready = false


## 从 rivers.bin 的段表重建整张表（换区域时调用）
static func rebuild(clon: float, clat: float) -> void:
	if _building:
		return
	_building = true
	_clear()
	_clon = clon
	_clat = clat
	var RS = load("res://scripts/world/river_surface.gd")
	var TG = load("res://scripts/world/terrain_gen.gd")
	RS.ensure_loaded()
	RS.load_levels()
	var segs: Array = RS.segments()
	var coslat := cos(deg_to_rad(clat))
	# 1) 把段按折线串起来（rivers.bin 里同一河的段是连续的）
	var chains: Array = []
	var cur: Array = []
	for i in segs.size():
		var s: PackedFloat32Array = segs[i]
		if cur.is_empty():
			cur.append(i)
			continue
		var p: PackedFloat32Array = segs[cur[cur.size() - 1]]
		if absf(float(p[2]) - float(s[0])) < 1e-7 and absf(float(p[3]) - float(s[1])) < 1e-7:
			cur.append(i)
		else:
			chains.append(cur)
			cur = [i]
	if not cur.is_empty():
		chains.append(cur)
	# 2) 每条链按 10 m 采样站点
	for ci in chains.size():
		var chain: Array = chains[ci]
		# 先用包围盒筛掉离地形中心很远的整条河 —— 不筛的话等于把全中国按 10 m 采样一遍
		var mnx := 1.0e18
		var mxx := -1.0e18
		var mnz := 1.0e18
		var mxz := -1.0e18
		for si0 in chain:
			var s0: PackedFloat32Array = segs[si0]
			for q2 in 2:
				var lon0: float = float(s0[q2 * 2])
				var lat0: float = float(s0[q2 * 2 + 1])
				var xx: float = (lon0 - clon) * 111320.0 * coslat
				var zz: float = (lat0 - clat) * 110540.0
				mnx = minf(mnx, xx)
				mxx = maxf(mxx, xx)
				mnz = minf(mnz, zz)
				mxz = maxf(mxz, zz)
		var bdx := 0.0
		if mxx < 0.0:
			bdx = -mxx
		elif mnx > 0.0:
			bdx = mnx
		var bdz := 0.0
		if mxz < 0.0:
			bdz = -mxz
		elif mnz > 0.0:
			bdz = mnz
		if sqrt(bdx * bdx + bdz * bdz) > RADIUS + 300.0:
			continue
		if _count > 260000:
			break
		# 段长（米）
		var lens: Array = []
		var total := 0.0
		for si in chain:
			var s: PackedFloat32Array = segs[si]
			var dx := (float(s[2]) - float(s[0])) * 111320.0 * coslat
			var dz := (float(s[3]) - float(s[1])) * 110540.0
			var ln := sqrt(dx * dx + dz * dz)
			lens.append(ln)
			total += ln
		if total < 1.0:
			continue
		var n: int = maxi(2, int(ceil(total / SPACING)) + 1)
		if n > 200000:
			continue
		var lv := PackedFloat32Array()
		lv.resize(n)
		var px := PackedFloat32Array()
		px.resize(n)
		var pz := PackedFloat32Array()
		pz.resize(n)
		var phw := PackedFloat32Array()
		phw.resize(n)
		var acc := 0.0
		var si2 := 0
		for k in n:
			var want: float = float(k) * (total / float(n - 1))
			while si2 < chain.size() - 1 and acc + float(lens[si2]) < want:
				acc += float(lens[si2])
				si2 += 1
			var s2: PackedFloat32Array = segs[chain[si2]]
			var seg_len: float = maxf(float(lens[si2]), 0.001)
			var t: float = clampf((want - acc) / seg_len, 0.0, 1.0)
			var lon: float = lerpf(float(s2[0]), float(s2[2]), t)
			var lat: float = lerpf(float(s2[1]), float(s2[3]), t)
			px[k] = (lon - clon) * 111320.0 * coslat
			pz[k] = (lat - clat) * 110540.0
			lv[k] = lerpf(float(s2[5]), float(s2[6]), t)
			phw[k] = float(s2[4])
		# 3) 水位：先平滑（三tap），再沿河单调不升（下游只会更低）
		var sm := lv.duplicate()
		for k in range(1, n - 1):
			sm[k] = (lv[k - 1] + lv[k] * 2.0 + lv[k + 1]) * 0.25
		var mono := sm.duplicate()
		for k in range(1, n):
			mono[k] = minf(mono[k], mono[k - 1])
		# 4) 站点地面：取**断面最低点**（中心 + 两侧各一处取 min）。
		# 只取中心的话，斜坡上低的一侧岸会低于水位 → 水从岸边漏出去。
		var gs := PackedFloat32Array()
		gs.resize(n)
		for k in n:
			var kp: int = mini(k + 1, n - 1)
			var km: int = maxi(k - 1, 0)
			var tx: float = px[kp] - px[km]
			var tz: float = pz[kp] - pz[km]
			var tl := sqrt(tx * tx + tz * tz)
			var nx := 0.0
			var nz := 0.0
			if tl > 1e-6:
				nx = -tz / tl
				nz = tx / tl
			var off: float = maxf(phw[k] * 0.6, 8.0)
			var lo := _ll_of(px[k], pz[k], clon, clat)
			var gl: float = TG.height_no_river(lo.x, lo.y)
			var l1 := _ll_of(px[k] + nx * off, pz[k] + nz * off, clon, clat)
			var l2 := _ll_of(px[k] - nx * off, pz[k] - nz * off, clon, clat)
			gs[k] = minf(gl, minf(TG.height_no_river(l1.x, l1.y), TG.height_no_river(l2.x, l2.y)))
		var base := _count
		var keep := 0
		# 水位**两头都要夹**：上界 ≤ 地面−2（否则河悬在地面上），
		# 下界 ≥ 地面−10（river_levels 是长河插出来的，104.65 处比地面低 265 m，
		# 只夹上界的话仍然是一个 265 m 的漏斗）。
		var cl := PackedFloat32Array()
		cl.resize(n)
		for k in n:
			var g0: float = gs[k]
			# 水位数据可信时（离地面 2~8 m）就用它；否则说明 river_levels 在这条河上不可信
			# （插出来的值比地面低几百米），退回「水面比本地地面低 2.5 m」。
			var lv0: float = mono[k]
			if lv0 < g0 - 8.0 or lv0 > g0 - DEPTH_MIN:
				lv0 = g0 - 2.5
			cl[k] = lv0
		# 夹完再平滑一次，避免夹紧把单调性/连续性打断
		var cl2 := cl.duplicate()
		for k in range(1, n - 1):
			cl2[k] = (cl[k - 1] + cl[k] * 2.0 + cl[k + 1]) * 0.25
		for k in n:
			var r := sqrt(px[k] * px[k] + pz[k] * pz[k])
			if r > RADIUS:
				continue
			var g: float = gs[k]
			var lvl: float = cl2[k]
			var half: float = phw[k]
			# 水面半宽：用解析断面求「剖面 == level」的位置，再收 0.4 m
			var hw := _water_hw(half, lvl, g)
			hw = maxf(hw - 0.4, 0.5)
			var depth: float = clampf(hw * 2.0 / 70.0, DEPTH_MIN, DEPTH_MAX)
			var bed: float = lvl - depth
			var bank: float = g
			_x.append(px[k])
			_z.append(pz[k])
			# **存相对深度**：绝对值在两侧地形比站点高几十米时会把地形拉出坑
			_level.append(lvl - g)
			_hw.append(hw)
			_bed.append(bed - g)
			_bank.append(0.0)
			_line.append(ci)
			_idx.append(k)
			var bk := Vector2i(int(floor(px[k] / BUCKET_M)), int(floor(pz[k] / BUCKET_M)))
			if _buckets.has(bk):
				_buckets[bk].append(_count)
			else:
				_buckets[bk] = [_count]
			_count += 1
		keep += 0
	_building = false
	_ready = true
	print("[河道] 断面站 %d（%.0f m 间距，半径 %.0f km）" % [_count, SPACING, RADIUS / 1000.0])


static func _ll_of(x: float, z: float, clon: float, clat: float) -> Vector2:
	return Vector2(clon + x / (111320.0 * cos(deg_to_rad(clat))), clat - z / 110540.0)


## 剖面在 d 处 = level 的解（先用平滑近似：hw 由河宽给，再按 (level-bed)/(bank-bed) 反解比例）
static func _water_hw(half: float, lvl: float, bank: float) -> float:
	var bed: float = lvl - clampf(half * 2.0 / 70.0, DEPTH_MIN, DEPTH_MAX)
	if bank <= bed + 0.001:
		return half * 0.5
	var t: float = clampf((lvl - bed) / (bank - bed), 0.0, 1.0)
	var lo := 0.0
	var hi := 1.0
	for k in 18:
		var m := (lo + hi) * 0.5
		if m * m * (3.0 - 2.0 * m) < t:
			lo = m
		else:
			hi = m
	return half * (lo + hi) * 0.5


## 查询：返回 [dist, level, hw, bed, bank]（dist < 0 表示不在河道带内）
static func query(lon: float, lat: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([-1.0, 0.0, 0.0, 0.0, 0.0])
	if not _ready or _count == 0:
		return out
	var x := (lon - _clon) * 111320.0 * cos(deg_to_rad(_clat))
	var z := (lat - _clat) * 110540.0
	var bx := int(floor(x / BUCKET_M))
	var bz := int(floor(z / BUCKET_M))
	var best := 1.0e18
	var bi := -1
	for dz2 in range(-1, 2):
		for dx2 in range(-1, 2):
			var arr: Variant = _buckets.get(Vector2i(bx + dx2, bz + dz2))
			if arr == null:
				continue
			for k in arr:
				var ddx: float = _x[k] - x
				var ddz: float = _z[k] - z
				var dd := ddx * ddx + ddz * ddz
				if dd < best:
					best = dd
					bi = k
	if bi < 0:
		return out
	# 用同一条线上相邻两站插值（最近两站）
	var bd := sqrt(best)
	var best_d := bd
	var t := 0.0
	var a := bi
	var b := bi
	var j := bi
	if j + 1 < _count and _line[j + 1] == _line[bi]:
		var dd2 := _seg_dist(x, z, j, j + 1)
		if dd2.x < best_d:
			best_d = dd2.x
			a = j
			b = j + 1
			t = dd2.y
	if j - 1 >= 0 and _line[j - 1] == _line[bi]:
		var dd3 := _seg_dist(x, z, j - 1, j)
		if dd3.x < best_d:
			best_d = dd3.x
			a = j - 1
			b = j
			t = dd3.y
	out[0] = best_d
	out[1] = lerpf(_level[a], _level[b], t)
	out[2] = lerpf(_hw[a], _hw[b], t)
	out[3] = lerpf(_bed[a], _bed[b], t)
	out[4] = lerpf(_bank[a], _bank[b], t)
	return out


## 点到站点 i→j 线段的距离与参数 t（返回 Vector2(dist, t)）
static func _seg_dist(x: float, z: float, i: int, j: int) -> Vector2:
	var ax: float = _x[i]
	var az: float = _z[i]
	var vx: float = _x[j] - ax
	var vz: float = _z[j] - az
	var l2 := vx * vx + vz * vz
	var t := 0.0
	if l2 > 1e-9:
		t = clampf(((x - ax) * vx + (z - az) * vz) / l2, 0.0, 1.0)
	var px := ax + vx * t
	var pz := az + vz * t
	var dx := x - px
	var dz := z - pz
	return Vector2(sqrt(dx * dx + dz * dz), t)


## 站点数据（给水面几何用；越界返回空）
static func station(i: int) -> PackedFloat32Array:
	if i < 0 or i >= _count:
		return PackedFloat32Array()
	return PackedFloat32Array([_x[i], _z[i], _level[i], _hw[i], _bed[i], _bank[i],
			float(_line[i]), float(_idx[i])])


static func station_count() -> int:
	return _count
