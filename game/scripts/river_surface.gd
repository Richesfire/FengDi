## 河道与地形的精确对接（预加载版本）
##
## 加载时：读 rivers.bin，按 0.05° 分桶；对每个端点用"不挖槽的地形"采样一次水位。
## 运行时：找最近河段 → 沿线段插值水位 → 生成抛物线横断面。
##
## 因为水位就是这条地形本身算出来的，河道天然贴合地形，不会再悬空或成墙。
extends RefCounted

const RIVERS := "res://data/generated/rivers.bin"
const BUCKET := 0.05
const CARRY_MIN := 1.2      # 最窄的河：1.2 m
const CARRY_MAX := 6.0      # 最宽的河：6 m
const CARRY_W_DIV := 200.0  # 深度 = 河宽 / 这个数
const EDGE := 320.0         # 岸边过渡宽度（米）

static var _buckets := {}   # Vector2i -> Array[PackedFloat32Array: ax,ay,bx,by,half,la,lb]
static var _loaded := false
static var _levels_ready := false


static func _load_geometry() -> void:
	_loaded = true
	var f := FileAccess.open(RIVERS, FileAccess.READ)
	if f == null:
		return
	if f.get_buffer(4).get_string_from_ascii() != "RVBN":
		f.close()
		return
	var _v := f.get_32()
	var count := f.get_32()
	for _i in count:
		var n := f.get_32()
		for _k in 4:
			f.get_float()
		var lv := int(f.get_float())
		var pts := PackedVector2Array()
		pts.resize(n)
		for k in n:
			pts[k] = Vector2(f.get_float(), f.get_float())
		var half := clampf(110.0 * pow(1.7, 6.0 - float(lv)), 60.0, 1200.0) * 0.5
		for k in range(n - 1):
			var a := pts[k]
			var b := pts[k + 1]
			var key := Vector2i(int(floor((a.x + b.x) * 0.5 / BUCKET)), int(floor((a.y + b.y) * 0.5 / BUCKET)))
			if not _buckets.has(key):
				_buckets[key] = []
			_buckets[key].append(PackedFloat32Array([a.x, a.y, b.x, b.y, half, 0.0, 0.0]))
	f.close()


static func ensure_loaded() -> void:
	if not _loaded:
		_load_geometry()


## 预加载：用 terrain_gen 提供的"不挖槽"采样函数，给每个端点算水位
static func build_levels(hfunc: Callable) -> void:
	if _levels_ready:
		return
	if not _loaded:
		_load_geometry()
	for key in _buckets.keys():
		var arr: Array = _buckets[key]
		for s in arr:
			if s[5] == 0.0 and s[6] == 0.0:
				s[5] = float(hfunc.call(s[0], s[1]))
				s[6] = float(hfunc.call(s[2], s[3]))
	_levels_ready = true


## 最近河段：返回 (距离米, 半宽米, 水位米)
static func _nearest(lon: float, lat: float) -> Vector3:
	var cx := int(floor(lon / BUCKET))
	var cy := int(floor(lat / BUCKET))
	var coslat := cos(deg_to_rad(lat))
	var best := 1e12
	var bw := 0.0
	var bl := -999.0
	var d2 := 1e12
	var h2 := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var arr: Variant = _buckets.get(Vector2i(cx + dx, cy + dy))
			if arr == null:
				continue
			for s in arr:
				var ax: float = s[0]
				var ay: float = s[1]
				var vx: float = s[2] - ax
				var vy: float = s[3] - ay
				var wx: float = lon - ax
				var wy: float = lat - ay
				var len2: float = vx * vx + vy * vy
				var t: float = 0.0
				if len2 > 1e-12:
					t = clampf((wx * vx + wy * vy) / len2, 0.0, 1.0)
				var ddx := (wx - vx * t) * 111320.0 * coslat
				var ddy := (wy - vy * t) * 110540.0
				var d: float = sqrt(ddx * ddx + ddy * ddy)
				if d < best:
					d2 = best
					h2 = bw
					best = d
					bw = float(s[4])
					bl = lerpf(s[5], s[6], t)
				elif d < d2:
					d2 = d
					h2 = float(s[4])
	if bw <= 0.0:
		return Vector3(1e12, 0.0, -999.0)
	# 两条不同等级的河在接头处宽度突变：按反距离加权平滑
	if h2 > 0.0 and d2 < best * 2.5:
		var w1 := 1.0 / (best + 80.0)
		var w2 := 1.0 / (d2 + 80.0)
		bw = (bw * w1 + h2 * w2) / (w1 + w2)
	return Vector3(best, bw, bl)


## 水位（米）：没有河返回 -999
static func level(lon: float, lat: float) -> float:
	if not _loaded:
		_load_geometry()
	return _nearest(lon, lat).z


## 主入口：给地形高度，返回被河槽替换后的高度
## 断面：河心最深 → 靠岸 40 m 内陡升到岸顶 → 岸外 60 m 平滑回真实地形
static func apply(lon: float, lat: float, h: float) -> float:
	if not _loaded:
		_load_geometry()
	if not _levels_ready:
		return h
	var r := _nearest(lon, lat)
	if r.y <= 0.0 or r.z < -900.0:
		return h
	var half: float = r.y
	var lv := r.z                      # 水位（已取横断面最低点并降低）
	var carry: float = clampf(half * 2.0 / CARRY_W_DIV, CARRY_MIN, CARRY_MAX)
	var bed: float = lv - carry
	var d: float = r.x
	var lip: float = maxf(half - 40.0, half * 0.55)   # 陡岸起点
	if d <= lip:
		return bed                       # 河床：平的
	if d <= half:
		# 陡岸：40 m 内从河床升到岸顶
		var t: float = (d - lip) / maxf(half - lip, 1.0)
		return lerpf(bed, lv, t * t * (3.0 - 2.0 * t))
	if d <= half + 60.0:
		# 岸外：从水位平滑回到真实地形
		var k: float = (d - half) / 60.0
		return lerpf(lv, h, k * k * (3.0 - 2.0 * k))
	return h


## 细节权重：河道内 0，离岸 60 m 渐到 1
static func detail_weight(lon: float, lat: float) -> float:
	if not _loaded:
		_load_geometry()
	var r := _nearest(lon, lat)
	if r.y <= 0.0:
		return 1.0
	if r.x >= r.y + 60.0:
		return 1.0
	if r.x <= r.y:
		return 0.0
	return clampf((r.x - r.y) / 60.0, 0.0, 1.0)

## 该点河宽的一半（米），供 3D 河面带逐点取宽
static func half_at(lon: float, lat: float) -> float:
	if not _loaded:
		_load_geometry()
	return _nearest(lon, lat).y


## 河道断面高度：给定（距中线, 半宽, 水位），返回该处地形应处的高度
static func section_height(d: float, half: float, lv: float) -> float:
	var carry: float = clampf(half * 2.0 / CARRY_W_DIV, CARRY_MIN, CARRY_MAX)
	var bed: float = lv - carry
	var lip: float = maxf(half - 40.0, half * 0.55)
	if d <= lip:
		return bed
	if d <= half:
		var t: float = (d - lip) / maxf(half - lip, 1.0)
		return lerpf(bed, lv, t * t * (3.0 - 2.0 * t))
	return lv


## 供 detail_fine 用：该点是否在河道影响范围内
static func profile(lon: float, lat: float) -> Vector3:
	if not _loaded:
		_load_geometry()
	if not _levels_ready:
		return Vector3(1e12, 0.0, -999.0)
	return _nearest(lon, lat)
