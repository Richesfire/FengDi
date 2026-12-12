## 河道与地形的精确对接（预加载版本）
##
## 加载时：读 rivers.bin，按 0.05° 分桶；对每个端点用"不挖槽的地形"采样一次水位。
## 运行时：找最近河段 → 沿线段插值水位 → 生成抛物线横断面。
##
## 因为水位就是这条地形本身算出来的，河道天然贴合地形，不会再悬空或成墙。
extends RefCounted

const GP := preload("res://scripts/core/game_paths.gd")

static var RIVERS: String = GP.d("generated/rivers.bin")
## 水位缓存：66129 段 × 2 个端点。现算一次要 105 s（每段 6 次地形求值），
## 而水位只是"河网几何 + 确定性地形函数"的纯函数，跟地形中心无关 —— 算一次存盘即可。
## 版本号改了就重烘（地形函数或河网换了都要改）。
static var LEVELS_RES: String = GP.d("generated/river_levels.bin")
const LEVELS_USER := "user://river_levels.bin"
const LEVELS_MAGIC := "RVLV"
const LEVELS_VER := 8   # v7：段按 200 m 细分后重算水位       # v4：DEM 改动后重烘（v3 水位与现地形平均差 12.8 m、最大 1820 m）       # v3：水位采样窗放大到 ±2.7 倍半宽、再降 1.5 m（v2 是 ±1.1 倍、降 0.5 m）
const BUCKET := 0.05
const CARRY_MIN := 2.5      # 最窄的河：2.5 m（太浅时 40~80 m 的网格顶点会把河床顶出水面，河被截断）
const CARRY_MAX := 16.0     # 最宽的河：16 m
const CARRY_W_DIV := 70.0   # 深度 = 河宽 / 这个数（540 m 宽 → 7.7 m，接近真实平原大河）
const BANK_H := 1.6         # 岸顶比水面高多少米
const EDGE := 320.0         # 岸边过渡宽度（米）

static var _buckets := {}   # Vector2i -> Array[PackedFloat32Array: ax,ay,bx,by,half,la,lb]
static var _segs: Array = []   # 全部河段，按读入顺序（缓存文件的顺序基准）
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
			# 细分：>200 m 的段按 200 m 等分（保留原端点）。长段不细分，水位只能夹端点，
			# 段中间仍是几十上百米的落差（校验 B 最坏 253 m/100 m 就来自这里）。
			var dlon_m: float = (b.x - a.x) * 111320.0 * cos(deg_to_rad(a.y))
			var dlat_m: float = (b.y - a.y) * 110540.0
			var seg_len_m: float = sqrt(dlon_m * dlon_m + dlat_m * dlat_m)
			var n_sub: int = 1   # 不再细分：细分到 200 m 会变成 126 万段、启动 9 s；水位改成取点时按 DEM 直算
			for si in n_sub:
				var t0 := float(si) / float(n_sub)
				var t1 := float(si + 1) / float(n_sub)
				var pa := a.lerp(b, t0)
				var pb := a.lerp(b, t1)
				var seg := PackedFloat32Array([pa.x, pa.y, pb.x, pb.y, half, 0.0, 0.0])
				_segs.append(seg)   # 同一份缓冲（Packed 数组按引用写入），两处会一起更新
				# 长线段必须登记进它经过的**每一个**桶。只挂中点的话，_nearest() 的 ±1 桶搜索
				# （±5.5 km）看不到线段中段 —— 挖槽会漏掉中段，水面却照铺，
				# 看起来就是"平原被淹、岸比水面还低"。
				var span: float = maxf(absf(pb.x - pa.x), absf(pb.y - pa.y))
				var steps: int = int(ceil(span / (BUCKET * 0.5)))
				if steps < 1:
					steps = 1
				var seen := {}
				for t in range(steps + 1):
					var p := pa.lerp(pb, float(t) / float(steps))
					var key := Vector2i(int(floor(p.x / BUCKET)), int(floor(p.y / BUCKET)))
					if seen.has(key):
						continue
					seen[key] = true
					if not _buckets.has(key):
						_buckets[key] = []
					_buckets[key].append(seg)
	f.close()


## 缓存指纹：河网文件变了，旧水位就作废
static func _levels_key() -> String:
	return FileAccess.get_md5(RIVERS)


## 读水位缓存。成功返回 true（_levels_ready 也就位）；缺失/过期返回 false，交给现算。
static func load_levels() -> bool:
	if _levels_ready:
		return true
	if not _loaded:
		_load_geometry()
	var f := FileAccess.open(LEVELS_RES, FileAccess.READ)
	if f == null:
		f = FileAccess.open(LEVELS_USER, FileAccess.READ)
	if f == null:
		return false
	if f.get_buffer(4).get_string_from_ascii() != LEVELS_MAGIC:
		f.close()
		return false
	var ver := f.get_32()
	var cnt := f.get_32()
	var key := f.get_buffer(32).get_string_from_ascii()
	if ver != LEVELS_VER or cnt != _segs.size() or key != _levels_key():
		f.close()
		print("[水系] 水位缓存作废（版本 %d/%d，段 %d/%d）" % [ver, LEVELS_VER, cnt, _segs.size()])
		return false
	for s in _segs:
		s[5] = f.get_float()
		s[6] = f.get_float()
	f.close()
	_levels_ready = true
	return true


## 存水位缓存。res:// 在编辑器/导出的可写包里能写；写不了就退到 user://。
static func save_levels() -> String:
	var path := LEVELS_RES
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		path = LEVELS_USER
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(LEVELS_MAGIC.to_ascii_buffer())
	f.store_32(LEVELS_VER)
	f.store_32(_segs.size())
	f.store_buffer(_levels_key().to_ascii_buffer())
	for s in _segs:
		f.store_float(s[5])
		f.store_float(s[6])
	f.close()
	return path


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
## 半宽按**平方反距离**把所有 3 km 内的河段加权平均：不同等级（宽度）的河在汇流口
## 原来是硬切（1.7 倍一档），现在是一条很长很软的过渡带。
static func _nearest(lon: float, lat: float) -> Vector3:
	var cx := int(floor(lon / BUCKET))
	var cy := int(floor(lat / BUCKET))
	var coslat := cos(deg_to_rad(lat))
	var best := 1e12
	var bw := 0.0
	var bl := -999.0
	var wsum := 0.0
	var bwsum := 0.0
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
					best = d
					bl = lerpf(s[5], s[6], t)
				if d < 3000.0:
					var w := 1.0 / ((d + 60.0) * (d + 60.0))
					wsum += w
					bwsum += float(s[4]) * w
	if wsum <= 0.0:
		return Vector3(1e12, 0.0, -999.0)
	bw = bwsum / wsum
	return Vector3(best, bw, bl)


## 水位（米）：没有河返回 -999
static func level(lon: float, lat: float) -> float:
	if not _loaded:
		_load_geometry()
	return _nearest(lon, lat).z


## 全部河段（[ax, ay, bx, by, 半宽, 水位A, 水位B]），供建水面用：
## 水面和挖槽必须是同一份数据，否则会出现"水面铺到河外的坑里"
static func segments() -> Array:
	if not _loaded:
		_load_geometry()
	return _segs


## 河宽按网格精度放宽：远处顶点间距 60~200 m，比窄河本身还宽，河槽落在一两个三角形里
## 就会被插值抹掉（河看起来被陆地截断）。让河槽至少占 1.5 个格子，但最多放宽到 3 倍 + 60 m。
static func lod_half(half: float, spacing: float) -> float:
	if spacing <= 0.0:
		return half
	return minf(maxf(half, spacing * 0.75), half * 3.0 + 60.0)


## 主入口：给地形高度，返回被河槽替换后的高度。spacing 是该点地形网格的顶点间距
static func apply(lon: float, lat: float, h: float, spacing: float = 0.0) -> float:
	if not _loaded:
		_load_geometry()
	if not _levels_ready:
		return h
	var r := _nearest(lon, lat)
	if r.y <= 0.0 or r.z < -900.0:
		return h
	var half: float = lod_half(r.y, spacing)
	# 限深切（真正动手的一层就在这）：水面来自 river_levels 的插值，长河段会离本地地形很远，
	# 直接按它造河床就是 265 m 的竖井。把水面夹在「地形下方 2~8 m」，水自然贴地形。
	var lv: float = h - 1.5   # 水面永远比本地地形低 1.5 m（这样水必贴地形，不再依赖 river_levels 烘焙）
	var top: float = section_height(half, half, lv)
	var d: float = r.x
	var blend: float = minf(half * 0.2, 80.0)   # 从岸顶过渡回自然地形的水平距离（贴岸：别拖太远）
	if d <= half + blend:
		var target: float = section_height(d, half, lv)
		if d <= half:
			return target
		var k: float = (d - half) / blend
		return lerpf(top, h, k * k * (3.0 - 2.0 * k))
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


## 断面几何的**单一来源**：岸坡水平宽度与岸高。
## 水面求根（water_half）和地形挖槽（section_height）必须用同一套，
## 以前两处各写一份（carry*2 / carry*3），水面边界就落在地形之外——看起来是一条露出来的硬边。
static func _rise(carry: float) -> float:
	return clampf(carry * 2.0, 30.0, 120.0)


## 岸顶高出水面多少米：小支流 2.5 m、大江 6 m。
## 比原来（1.5~4）抬高，让水面明显低于两岸，也给水面边缘留出埋进去的余量。
static func _bank(half: float) -> float:
	return clampf(half * 2.0 / 220.0, 2.5, 6.0)


## 河道断面高度：给定（距中线, 半宽, 水位），返回该处地形应处的高度
## 岸顶 = 水位本身：水位已经取"走廊最低点"，所以岸就是自然地形，不再凭空造堤。
## 河床比水位低 5~16 m（按河宽），水面于是明显低于两岸 —— 真实河道就是这个关系。
static func section_height(d: float, half: float, lv: float) -> float:
	var carry: float = clampf(half * 2.0 / CARRY_W_DIV, CARRY_MIN, CARRY_MAX)
	var bed: float = lv - carry
	var bank: float = _bank(half)
	var top: float = lv + bank
	var rise: float = _rise(carry)
	var lip: float = maxf(half - rise, half * 0.45)
	if d <= lip:
		return bed
	if d <= half:
		var t: float = (d - lip) / maxf(half - lip, 1.0)
		return lerpf(bed, top, t * t * (3.0 - 2.0 * t))
	return top


## 水面半宽：断面高度刚好等于水位处的距离（解析解，只依赖本段半宽与水位，沿河稳定）
## spacing 与 apply() 用同一条 lod_half 规则，保证"水面不超出河槽"
static func water_half(half: float, lv: float, spacing: float = 0.0) -> float:
	if lv < -900.0:
		return half          # 没水位（数据缺失）时退回整幅河宽
	half = lod_half(half, spacing)
	var carry: float = clampf(half * 2.0 / CARRY_W_DIV, CARRY_MIN, CARRY_MAX)
	var bank: float = _bank(half)
	var lip: float = maxf(half - _rise(carry), half * 0.45)
	# 断面在 (lip..half) 上从 bed 升到 top，解 smoothstep(t) = carry/(carry+bank)
	var want: float = clampf(carry / (carry + bank), 0.0, 1.0)
	var lo := 0.0
	var hi := 1.0
	for k in 20:
		var t := (lo + hi) * 0.5
		if t * t * (3.0 - 2.0 * t) < want:
			lo = t
		else:
			hi = t
	var edge: float = lip + (lo + hi) * 0.5 * (half - lip)
	# 水面**伸进岸里**，不是缩进河道。
	# 从 edge 再往外，地形一路升到岸顶（lv+bank），所以多出来的这段水面是埋在岸坡里的；
	# 埋的深度按网格间距放大，远处的粗网格把岸坡插值抹平时也盖得住。
	# 以前是 edge − inset（往回收），结果水面边界正好停在地形脊线上，LOD 一抖就露出来。
	var tuck: float = minf(clampf(spacing * 0.5, 6.0, 30.0), half * 0.15)
	return edge + tuck


## 供 detail_fine 用：该点是否在河道影响范围内
static func profile(lon: float, lat: float) -> Vector3:
	if not _loaded:
		_load_geometry()
	if not _levels_ready:
		return Vector3(1e12, 0.0, -999.0)
	return _nearest(lon, lat)
