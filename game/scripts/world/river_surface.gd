## 离线烘焙的 WRN1 河网同时供地形、水面和舆图使用。
## 地表采样按经纬度分桶，在局部米制平面投影到河段并插值端点水位。
extends RefCounted

const GP := preload("res://scripts/core/game_paths.gd")

# 舆图与 3D 直接共用同一批线段。按 4 度块聚合，低倍图抽稀时保留链首尾和汇流点。
class MapCell:
	var detail := PackedVector2Array()
	var regional := PackedVector2Array()
	var overview := PackedVector2Array()


static var map_cells := {}
const CELL := 4.0
static var RIVERS: String = GP.d("generated/water_network.bin")
## 水位缓存：66129 段 × 2 个端点。现算一次要 105 s（每段 6 次地形求值），
## 而水位只是"河网几何 + 确定性地形函数"的纯函数，跟地形中心无关 —— 算一次存盘即可。
## 版本号改了就重烘（地形函数或河网换了都要改）。
static var LEVELS_RES: String = GP.d("generated/river_levels.bin")
const LEVELS_USER := "user://river_levels.bin"
const LEVELS_MAGIC := "RVLV"
const LEVELS_VER := 3       # v3：水位采样窗放大到 ±2.7 倍半宽、再降 1.5 m（v2 是 ±1.1 倍、降 0.5 m）
const BUCKET := 0.05
const CARRY_MIN := 2.5      # 最窄的河：2.5 m（太浅时 40~80 m 的网格顶点会把河床顶出水面，河被截断）
const CARRY_MAX := 16.0     # 最宽的河：16 m
const CARRY_W_DIV := 70.0   # 深度 = 河宽 / 这个数（540 m 宽 → 7.7 m，接近真实平原大河）
const BANK_H := 1.6         # 岸顶比水面高多少米
const EDGE := 320.0         # 岸边过渡宽度（米）
const BANK_W := 120.0       # 河槽到自然地形的过渡宽度（米）：地形位移用这个
const LEVEL_DROP_MAX := 8.0 # 水位相对本地地形最多压低多少米（防 265 m 那种深井）
const LEVEL_DROP_MIN := 2.0 # 至少要低这么多，河才看得见

static var _buckets := {}   # Vector2i -> Array[PackedFloat32Array: ax,ay,bx,by,half,la,lb]
static var _segs: Array = []   # 全部河段，按读入顺序（缓存文件的顺序基准）
static var _loaded := false
static var _levels_ready := false
static var load_ms := 0


static func _load_geometry() -> void:
	_loaded = true
	var t0 := Time.get_ticks_msec()
	var f := FileAccess.open(RIVERS, FileAccess.READ)
	if f == null:
		print("[水系] 打不开 %s" % RIVERS)
		return
	if f.get_buffer(4).get_string_from_ascii() != "WRN1":
		print("[水系] 不是 WRN1 格式")
		f.close()
		return
	var _ver := f.get_32()
	var count := f.get_32()
	var _npts := f.get_32()
	var _nriv := f.get_32()
	# 整块读 + 一次性转 float32（逐段 get_float 74 万次会到 2 s 以上）
	var payload := f.get_buffer(count * 7 * 4)
	var flat := payload.to_float32_array()
	var n := flat.size() / 7
	var start := Vector2.ZERO
	var run := 0
	for i in n:
		var o := i * 7
		var seg := PackedFloat32Array([flat[o], flat[o + 1], flat[o + 2], flat[o + 3],
				flat[o + 4], flat[o + 5], flat[o + 6], float(i)])
		_segs.append(seg)
		var ax: float = seg[0]
		var ay: float = seg[1]
		var bx: float = seg[2]
		var by: float = seg[3]
		var cell_id := Vector2i(floori(ax/CELL),floori(ay/CELL))
		if not map_cells.has(cell_id):
			map_cells[cell_id] = MapCell.new()
		var cell: MapCell = map_cells[cell_id]
		var a := Vector2(ax,ay)
		var b := Vector2(bx,by)
		cell.detail.append(a)
		cell.detail.append(b)
		if run == 0:
			start = a
		run += 1
		if run >= 6 or i+1 == n or flat[o+7]!=bx or flat[o+8]!=by or flat[o+11]!=seg[4]:
			if seg[4] >= 75.0:
				cell.regional.append(start)
				cell.regional.append(b)
			if seg[4] >= 210.0:
				cell.overview.append(start)
				cell.overview.append(b)
			run = 0
		var span: float = maxf(absf(bx - ax), absf(by - ay))
		var steps: int = int(ceil(span / (BUCKET * 0.5)))
		if steps < 1:
			steps = 1
		var seen := {}
		for k in range(steps + 1):
			var u := float(k) / float(steps)
			var px: float = ax + (bx - ax) * u
			var py: float = ay + (by - ay) * u
			var key := Vector2i(int(floor(px / BUCKET)), int(floor(py / BUCKET)))
			if seen.has(key):
				continue
			seen[key] = true
			if not _buckets.has(key):
				_buckets[key] = []
			_buckets[key].append(seg)
	f.close()
	# 水位直接来自 bin：不再需要 river_levels.bin 缓存、不再逐段采地形
	_levels_ready = true
	load_ms = Time.get_ticks_msec() - t0
	print("[水系] 载入 water_network.bin：%d 段（%d 点 / %d 河）｜%d ms"
			% [count, _npts, _nriv, load_ms])


static func _levels_key() -> String:
	return FileAccess.get_md5(RIVERS)


## 读水位缓存。成功返回 true（_levels_ready 也就位）；缺失/过期返回 false，交给现算。
static func load_levels() -> bool:
	if _levels_ready:
		return true
	if not _loaded:
		_load_geometry()
	if _levels_ready:
		return true          # water_network.bin 自带水位，不需要 river_levels 缓存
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
	var metres_x := 111320.0*cos(deg_to_rad(lat))
	var visited := {}
	var best := 1e12
	var bw := 0.0
	var bl := -999.0
	var wsum := 0.0
	var bwsum := 0.0
	var lwsum := 0.0
	var blsum := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var arr: Variant = _buckets.get(Vector2i(cx + dx, cy + dy))
			if arr == null:
				continue
			for s in arr:
				# 空间索引的同一段可能在邻桶重复，不能重复加权。
				var index := int(s[7])
				if visited.has(index):
					continue
				visited[index] = true
				var ax: float = s[0]
				var ay: float = s[1]
				var vx: float = (s[2] - ax)*metres_x
				var vy: float = (s[3] - ay)*110540.0
				var wx: float = (lon - ax)*metres_x
				var wy: float = (lat - ay)*110540.0
				var len2 := vx*vx+vy*vy
				var t := clampf((wx*vx+wy*vy)/maxf(len2,0.001),0.0,1.0)
				var ddx := wx-vx*t
				var ddy := wy-vy*t
				var d: float = sqrt(ddx * ddx + ddy * ddy)
				if d < best:
					best = d
				if d < 3000.0:
					var w := 1.0 / ((d + 60.0) * (d + 60.0))
					wsum += w
					bwsum += float(s[4]) * w
					# 水位也按段混合（原来只取最近那一段，折线转角处/两段等距处水位一跳，
					# 地形就出现一条"生硬的折角"）。指数 4 + 25 m 偏移：只影响最近的百米级，
					# 不会把 3 km 外的水位拉进来。
					var wl := 1.0 / pow(d + 25.0, 4.0)
					lwsum += wl
					blsum += lerpf(s[5], s[6], t) * wl
	if wsum <= 0.0:
		return Vector3(1e12, 0.0, -999.0)
	bw = bwsum / wsum
	if lwsum > 0.0:
		bl = blsum / lwsum
	# 使用中心线烘好的高程。沿河岸逐点重新压低水位会让河床与同一横断面的水面分离。
	return Vector3(best, bw, bl)


## 水位（米）：没有河返回 -999
static func level(lon: float, lat: float) -> float:
	if not _loaded:
		_load_geometry()
	return _nearest(lon, lat).z


## 只读查询。序号只附在内存中的第八列，不改变七列二进制文件。
## 保持原来的链顺序，一段跨多个桶也只取一次。
static func nearby_segments(center: Vector2, half_span: Vector2) -> Array:
	var lo := Vector2i(((center - half_span) / BUCKET).floor()) - Vector2i.ONE
	var hi := Vector2i(((center + half_span) / BUCKET).floor()) + Vector2i.ONE
	var found := {}
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var key := Vector2i(x, y)
			if _buckets.has(key):
				for segment in _buckets[key]:
					found[int(segment[7])] = true
	var ids := found.keys()
	ids.sort()
	var result := []
	for id in ids:
		result.append(_segs[id])
	return result


## 每段为 [ax, ay, bx, by, 半宽, 水位A, 水位B, 原序号]。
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
	var lv: float = clampf(r.z, h - 8.0, h - 2.0)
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
## 细节位移的权重：河道现在**完全由近场位移成型**（不再有 apply 挖槽那一套），
## 断面自己在过渡带里淡回地形，所以这里恒为 1；保留函数是为了不改调用方签名。
static func detail_weight(_lon: float, _lat: float) -> float:
	return 1.0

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
	var h_raw: float = half          # 原始半宽（LOD 放宽前的）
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
	# 水面半宽绝不超出该断面的半宽（LOD 放宽也不行），否则水会盖住岸
	return minf(edge + tuck, h_raw * 0.9)


## 渲染水面延伸至岸坡下方，最终水线由地形决定。
static func shore_half(lon: float, lat: float) -> float:
	var rp := profile(lon, lat)
	if rp.y <= 0.0 or rp.z <= -900.0:
		return 0.0
	return render_half(rp.y)


static func render_half(half:float) -> float:
	return maxf(half,48.0) + clampf(half*0.32,34.0,85.0)


static func bank_radius(lon:float,lat:float,half:float) -> float:
	# 两侧各按地理坐标取样，避免整条河等宽、两岸镜像平行。
	var n := sin(deg_to_rad(lon)*6371.0*4.17+sin(lat*127.0)*1.4)
	var f := sin(lat*541.0 + lon*273.0 + n*2.3)
	return maxf(half,48.0)*(0.89+0.064*n+0.045*f)


static func profile(lon: float, lat: float) -> Vector3:
	if not _loaded:
		_load_geometry()
	if not _levels_ready:
		return Vector3(1e12, 0.0, -999.0)
	return _nearest(lon, lat)
