## 河道与地形的精确对接：顶点级查询（替代 2.4km 栅格）
##
## 两个数据源分工：
##   - 河段折线（rivers.bin，米级）→ 决定"哪里是河、河多宽"，按 0.05° 分桶索引
##   - 水位表（river_water.bin，2km）→ 决定"水面多高"，沿河变化慢，粗一点够用
##
## 用法：把地形高度传进来，返回被河槽钳制后的高度。
extends RefCounted

const RIVERS := "res://data/generated/rivers.bin"
const WATER := "res://data/generated/river_water.bin"
const BUCKET := 0.05        # 河段分桶（度，约 5 km）
const BLOCK := 1.0          # 水位表分块
const WATER_STEP := 0.02    # 水位表格子
const CARRY := 1.5          # 河床比水面低多少米

static var _buckets := {}   # Vector2i -> Array[[ax,ay,bx,by,half_w]]
static var _loaded := false
static var _blocks := {}    # Vector2i -> PackedByteArray
static var _wsize := {}     # Vector2i -> Vector2i(w,h)


static func _load() -> void:
	_loaded = true
	var f := FileAccess.open(RIVERS, FileAccess.READ)
	if f != null and f.get_buffer(4).get_string_from_ascii() == "RVBN":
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
			var w := clampf(110.0 * pow(1.7, 6.0 - float(lv)), 60.0, 1200.0) * 0.5
			for k in range(n - 1):
				var a := pts[k]
				var b := pts[k + 1]
				var key := Vector2i(int(floor((a.x + b.x) * 0.5 / BUCKET)), int(floor((a.y + b.y) * 0.5 / BUCKET)))
				if not _buckets.has(key):
					_buckets[key] = []
				_buckets[key].append([a.x, a.y, b.x, b.y, w])
		f.close()

	var w := FileAccess.open(WATER, FileAccess.READ)
	if w != null and w.get_buffer(4).get_string_from_ascii() == "RWTR":
		var _ver := w.get_32()
		var nb := w.get_32()
		for _i in nb:
			var bx := w.get_16()
			var by := w.get_16()
			var gw := w.get_16()
			var gh := w.get_16()
			var key := Vector2i(bx, by)
			_blocks[key] = w.get_buffer(gw * gh * 2)
			_wsize[key] = Vector2i(gw, gh)
		w.close()


## 最近河段：返回 (距离米, 半宽米)
static func _nearest(lon: float, lat: float) -> Vector2:
	var cx := int(floor(lon / BUCKET))
	var cy := int(floor(lat / BUCKET))
	var coslat := cos(deg_to_rad(lat))
	var best := 1e12
	var bw := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var arr: Variant = _buckets.get(Vector2i(cx + dx, cy + dy))
			if arr == null:
				continue
			for s in arr:
				var ax := float(s[0])
				var ay := float(s[1])
				var vx := float(s[2]) - ax
				var vy := float(s[3]) - ay
				var wx := lon - ax
				var wy := lat - ay
				var len2 := vx * vx + vy * vy
				var t := 0.0
				if len2 > 1e-12:
					t = clampf((wx * vx + wy * vy) / len2, 0.0, 1.0)
				var ddx := (wx - vx * t) * 111320.0 * coslat
				var ddy := (wy - vy * t) * 110540.0
				var d := sqrt(ddx * ddx + ddy * ddy)
				if d < best:
					best = d
					bw = float(s[4])
	if bw <= 0.0:
		return Vector2(1e12, 0.0)
	return Vector2(best, bw)


## 水位（米）：查稀疏表，没有返回 -999
static func level(lon: float, lat: float) -> float:
	var key := Vector2i(int(floor(lon / BLOCK)), int(floor(lat / BLOCK)))
	if not _blocks.has(key):
		return -999.0
	var sz: Vector2i = _wsize[key]
	var buf: PackedByteArray = _blocks[key]
	var gx := int((lon - float(key.x) * BLOCK) / WATER_STEP)
	var gy := int((lat - float(key.y) * BLOCK) / WATER_STEP)
	if gx < 0 or gx >= sz.x or gy < 0 or gy >= sz.y:
		return -999.0
	var idx := (gy * sz.x + gx) * 2
	var v := buf[idx] | (buf[idx + 1] << 8)
	if v == 0:
		return -999.0
	return (float(v) - 10000.0) / 10.0


## 主入口：给地形高度，返回钳制后的高度
static func apply(lon: float, lat: float, h: float) -> float:
	if not _loaded:
		_load()
	var r := _nearest(lon, lat)
	if r.x > r.y + 3.0:
		return h
	var lv := level(lon, lat)
	if lv < -900.0:
		return h
	var bed := lv - CARRY
	if r.x <= r.y:
		return bed                       # 河道内：强制铺平成河床（低了也抬起来，否则水面悬空）
	if h > bed:
		# 岸边 3 m 过渡，避免硬边
		var t: float = clampf(1.0 - (r.x - r.y) / 3.0, 0.0, 1.0)
		return lerpf(h, bed, t)
	return h


## 细节权重：河道内 0（河床要干净），离开岸边 60 m 渐到 1（避免硬边）
static func detail_weight(lon: float, lat: float) -> float:
	if not _loaded:
		_load()
	var r := _nearest(lon, lat)
	if r.y <= 0.0:
		return 1.0
	if r.x >= r.y + 60.0:
		return 1.0
	if r.x <= r.y:
		return 0.0
	return clampf((r.x - r.y) / 60.0, 0.0, 1.0)
