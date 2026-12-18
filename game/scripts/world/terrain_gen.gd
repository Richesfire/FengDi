extends RefCounted

const GP := preload("res://scripts/core/game_paths.gd")
## 世界地形的唯一真源（single source of truth）。
##
## 策划案 3.2 的三层结构在这里落地：
##   ① 宏观底图   全球 2.4 km 等距圆柱高程，关中与太行叠加约 300 m 区域栅格
##   ② 山体特征   data/mountain_features.json（位置/峰顶/山脚/范围/走向/种子）
##   ③ 全球地貌   球面连续脊谷、风成地貌与双层置换。区域底图只参与第一层。
##
## 渲染、碰撞、植被、小地图、世界地图阴影全部调用本文件的函数，
## 不允许任何模块自己读 dem.bin 另行算高度。

const DEM2K_W := 16384
const DEM2K_H := 8192
const DEM_W := 4096
const DEM_H := 2048
const DEM_MIN := -11000.0
const DEM_MAX := 9000.0

static var FEATURES_PATH: String = GP.d("raw/mountain_features.json")
const BiomeLib := preload("res://scripts/world/biome_library.gd")
const LandformDb := preload("res://scripts/world/landform_db.gd")

# ---- 地貌类型：温度带(9) × 湿度带(5) = 45 类，高地变体再 +45 ----
const B_LAND_MAX := 90
const B_OCEAN := 90
const B_ICE := 91
const B_SNOW := 92
const B_ROCK := 93
const BIOME_COUNT := 94

const TEMP_NAMES := ["寒带", "亚寒带", "冷温带", "温带", "暖温带", "亚热带", "热带边缘", "热带", "赤道带"]
const MOIST_NAMES := ["荒漠", "半荒漠", "干草原", "草原", "湿润"]

static var _dem: PackedByteArray = PackedByteArray()
# 全球数据来自有纬度上限的源图，极地复制行必须在极点汇成同一个数值。
const POLAR_START := 85.05
static var _use_caps := false
static var _north_cap := 0.0
static var _south_cap := 0.0
static var _gw: int = 0
static var _gh: int = 0
static var _lon0: float = -180.0
static var _lon1: float = 180.0
static var _lat0: float = 90.0
static var _lat1: float = -90.0
static var _mask: PackedByteArray = PackedByteArray()
# 近场高程补丁（局部高度图）
static var _ov: PackedByteArray = PackedByteArray()
static var _ov_w: int = 0
static var _ov_h: int = 0
static var _ov_lon0: float = 0.0
static var _ov_lon1: float = 0.0
static var _ov_lat0: float = 90.0
static var _ov_lat1: float = -90.0
static var _ov_blend: float = 6.0
static var _ov_ready: bool = false
static var _ov_disabled: bool = false
const Relief := preload("res://scripts/world/regional_relief.gd")
static var _regions: Array[Relief] = []
static var _cities: Array = []
const MASK_W := 4096
const MASK_H := 2048
static var _loaded: bool = false
static var _features: Array = []
static var _fa: Array = []                    # 打包特征（热路径）
static var _fseed: PackedInt32Array = PackedInt32Array()
static var _latmin: PackedFloat32Array = PackedFloat32Array()
static var _latmax: PackedFloat32Array = PackedFloat32Array()
static var _load_ms: int = 0
const WorldRelief := preload("res://scripts/world/world_relief.gd")
const DISP_PX := WorldRelief.PX
static var _disp: Array = []
static var _relief: WorldRelief
const CONTROL_DENSITY := 200


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var t0 := Time.get_ticks_msec()
	_load_dem()
	_load_features()
	_load_overlay_manifest()
	_load_cities()
	_load_mask()       # 以前是 bake_map 的副作用，跳过那张图就没加载了 → is_water 永远 false
	_load_ms = Time.get_ticks_msec() - t0
	print("[地形] 真源就绪：底图 %d 字节，山体特征 %d 条，用时 %d ms"
			% [_dem.size(), _features.size(), _load_ms])


static func _load_overlay_manifest() -> void:
	if _ov_disabled:
		return
	var fixes_path := GP.d("generated/relief_fixes.json")
	if FileAccess.file_exists(fixes_path):
		var fixes: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixes_path))
		if fixes is Dictionary:
			for src: String in [GP.d("generated/region_guanzhong_300m.bin"),GP.d("generated/test_taihang_300m.bin")]:
				var area := Relief.new()
				if area.setup(src,fixes.get(src.get_file(),{})):
					_regions.append(area)
				else:
					push_warning("区域高程缺失或与修正表不符，使用全球底图 "+src)
	var f := FileAccess.open(GP.d("raw/overlay.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	var p := String(js.get("path", ""))
	if p == "":
		return
	load_overlay(p, float(js.get("blend_km", 6.0)))


static func _load_dem() -> void:
	var f := FileAccess.open(GP.d("raw/dem2k.bin"), FileAccess.READ)
	if f != null:
		_dem = f.get_buffer(f.get_length())
		f.close()
		_gw = DEM2K_W
		_gh = DEM2K_H
		_prepare_caps()
		print("[地形] 2.4km 底图 %d 字节（等距圆柱 %dx%d）" % [_dem.size(), _gw, _gh])
		return
	f = FileAccess.open(GP.d("raw/dem.bin"), FileAccess.READ)
	if f == null:
		print("[地形] 没有高程数据，用平地")
		return
	_dem = f.get_buffer(f.get_length())
	f.close()
	_gw = DEM_W
	_gh = DEM_H
	_prepare_caps()
	print("[地形] 9.8km 底图 %d 字节" % _dem.size())


static func _prepare_caps() -> void:
	_use_caps = _dem.size() == _gw*_gh*2
	if not _use_caps:
		return
	var n := 0
	var s := 0
	for i in _gw:
		n += _dem.decode_u16(i*2)
		s += _dem.decode_u16(((_gh-1)*_gw+i)*2)
	var scale := (DEM_MAX-DEM_MIN)/(65535.0*_gw)
	_north_cap = DEM_MIN+n*scale
	_south_cap = DEM_MIN+s*scale


## 载入区域底图（同目录同名 .json 给出 w/h/lon0/lat0/lon1/lat1）
## 用于「300m 真值 vs 2.4km/1.2km 生成」的 A/B/C 对照。
static func load_custom(path: String) -> bool:
	var meta_path := path.get_basename() + ".json"
	if not FileAccess.file_exists(meta_path):
		meta_path = path + ".json"
	var jf := FileAccess.open(meta_path, FileAccess.READ)
	if jf == null:
		print("[地形] 缺少区域元数据：", meta_path)
		return false
	var meta: Variant = JSON.parse_string(jf.get_as_text())
	jf.close()
	if typeof(meta) != TYPE_DICTIONARY:
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	_dem = f.get_buffer(f.get_length())
	f.close()
	_use_caps = false
	_tl_caches.clear() # 自定义底图仅在单线程测试切换，不能沿用上一张图的配方。
	_gw = int(meta.get("w", 0))
	_gh = int(meta.get("h", 0))
	_lon0 = float(meta.get("lon0", -180.0))
	_lon1 = float(meta.get("lon1", 180.0))
	_lat0 = float(meta.get("lat0", 90.0))
	_lat1 = float(meta.get("lat1", -90.0))
	_loaded = true
	if _features.is_empty():
		_load_features()
	print("[地形] 区域底图 %s  %dx%d  lon %.2f..%.2f lat %.2f..%.2f"
			% [path.get_file(), _gw, _gh, _lon0, _lon1, _lat0, _lat1])
	return true


static func _load_features() -> void:
	var f := FileAccess.open(FEATURES_PATH, FileAccess.READ)
	if f == null:
		print("[地形] 没有山体特征表，只用地形底图")
		return
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if typeof(js) != TYPE_DICTIONARY:
		print("[地形] 山体特征表解析失败")
		return
	var arr: Array = js.get("features", [])
	for d in arr:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var flon := float(d.get("lon", 0.0))
		var flat := float(d.get("lat", 0.0))
		var halflen := maxf(float(d.get("length_km", 200.0)) * 0.5, 1.0)
		var halfwid := maxf(float(d.get("width_km", 60.0)) * 0.5, 1.0)
		var az := deg_to_rad(float(d.get("azimuth", 0.0)))
		var su := sin(az)
		var cu := cos(az)
		var radius := sqrt(halflen * halflen + halfwid * halfwid)
		# 主峰在走向坐标系里的位置（可给真实峰顶坐标，缺省取山系中心）
		var plon := float(d.get("peak_lon", flon))
		var plat := float(d.get("peak_lat", flat))
		var pdx := (plon - flon) * 111.32 * cos(deg_to_rad(flat))
		var pdy := (plat - flat) * 110.54
		var pk := float(d.get("peak", 2000.0))
		var ft := float(d.get("foot", 200.0))
		var shp := maxf(float(d.get("shape", 1.35)), 0.2)
		var gr := clampf(float(d.get("grain", 0.12)), 0.0, 0.5)
		var sd := int(d.get("seed", 1))
		var pu := clampf(pdx * su + pdy * cu, -halflen * 0.9, halflen * 0.9)
		var pv := clampf(pdx * cu - pdy * su, -halfwid * 0.6, halfwid * 0.6)
		var cosl := maxf(cos(deg_to_rad(flat)), 0.02)
		_features.append({
			"name": String(d.get("name", "")),
			"lon": flon, "lat": flat, "cosl": cosl,
			"peak": pk, "foot": ft,
			"halflen": halflen, "halfwid": halfwid,
			"su": su, "cu": cu,
			"shape": shp, "grain": gr, "seed": sd,
			"pu": pu, "pv": pv,
			"dlat": radius / 110.54 + 0.15,
			"radius": radius,
		})
		var packed := PackedFloat64Array([
			flon, flat, cosl, pk, ft, halflen, halfwid,
			su, cu, shp, gr, pu, pv,
		])
		_fa.append(packed)
		_fseed.append(sd)
		_latmin.append(flat - radius / 110.54 - 0.2)
		_latmax.append(flat + radius / 110.54 + 0.2)
	print("[地形] 山体特征 %d 条" % _features.size())


static func feature_names() -> Array:
	ensure_loaded()
	var out: Array = []
	for f in _features:
		out.append(f["name"])
	return out


# =====================================================================
#  ① 宏观底图
# =====================================================================
static func dem_at(lon: float, lat: float) -> float:
	if _dem.is_empty():
		return 0.0
	var gw := _gw
	var gh := _gh
	var fx := ((lon - _lon0) / (_lon1 - _lon0) * float(gw)) - 0.5
	var fy := ((_lat0 - lat) / (_lat0 - _lat1) * float(gh)) - 0.5
	var x0 := int(floor(fx))
	var y0 := int(floor(fy))
	var tx := fx - float(x0)
	var ty := fy - float(y0)
	var acc := 0.0
	var dem := _dem
	var size := dem.size()
	for dy in 2:
		var py := clampi(y0 + dy, 0, gh - 1) * gw
		var wy := ty if dy == 1 else 1.0 - ty
		for dx in 2:
			var col := posmod(x0+dx,gw) if _lon1-_lon0 == 360.0 else clampi(x0+dx,0,gw-1)
			var i := (py+col)*2
			if i + 1 >= size:
				continue
			var raw := float(dem[i]) + float(dem[i + 1]) * 256.0
			acc += (raw / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN) * wy * (tx if dx == 1 else 1.0 - tx)
	if _use_caps and absf(lat)>POLAR_START:
		var pole := _north_cap if lat>0.0 else _south_cap
		return lerpf(acc,pole,smoothstep(POLAR_START,90.0,absf(lat)))
	return acc


# =====================================================================
#  ② 山体特征层
# =====================================================================
## 在底图之上按“替换目标高度”抬升，而不是把峰顶海拔直接加上去，
## 因此重叠的多个山体不会重复抬升（只会向更高的目标收敛）。
static func _raise(lon: float, lat: float, h: float,
		flon: float, flat: float, cosl: float, peak: float, foot: float,
		halflen: float, halfwid: float, su: float, cu: float,
		shape: float, grain: float, seed: int, pu: float, pv: float) -> float:
	var dlon := lon - flon
	if dlon > 180.0:
		dlon -= 360.0
	elif dlon < -180.0:
		dlon += 360.0
	var dx := dlon * 111.32 * cosl
	var dy := (lat - flat) * 110.54
	var u := dx * su + dy * cu
	if absf(u) > halflen:
		return h
	var v := dx * cu - dy * su
	if absf(v) > halfwid:
		return h
	# 已经高于这条山脉能抬到的上限，直接跳过（省掉两次噪声）
	if h >= peak * 1.15:
		return h

	# 主峰 / 山脊补高：以真实峰顶为中心，沿走向拉长的高斯。
	# 底图已经把山脉画出来了，这里只补“被平滑掉的高度”，所以窗口很小，
	# 山脚和平原不会被整体垫高。
	var sgu := clampf(halfwid * 0.8, 3.0, 12.0)
	var sgv := clampf(halfwid * 0.4, 2.5, 8.0)
	var du := (u - pu) / sgu
	var dv := (v - pv) / sgv
	var hub := exp(-(du * du + dv * dv))
	if hub < 0.002:
		return h
	var target := h + (peak - h) * hub
	# 主峰附近的脊状起伏
	var g := _vnoise(u * 0.045 + 11.3, v * 0.055 - 7.7, seed + 91) * 2.0 - 1.0
	g = 1.0 - absf(g) * 1.6
	target += (peak - h) * hub * grain * g
	target = minf(target, peak)
	if target <= h:
		return h
	return target


static func _raise_packed(lon: float, lat: float, h: float, f: PackedFloat64Array, seed: int) -> float:
	return _raise(lon, lat, h, f[0], f[1], f[2], f[3], f[4], f[5], f[6],
			f[7], f[8], f[9], f[10], seed, f[11], f[12])


static func _feature_raise(f: Dictionary, lon: float, lat: float, h: float) -> float:
	return _raise(lon, lat, h, float(f['lon']), float(f['lat']), float(f['cosl']),
			float(f['peak']), float(f['foot']), float(f['halflen']), float(f['halfwid']),
			float(f['su']), float(f['cu']), float(f['shape']), float(f['grain']),
			int(f['seed']), float(f['pu']), float(f['pv']))


static func _load_mask() -> void:
	var f := FileAccess.open(GP.d("raw/land_mask.bin"), FileAccess.READ)
	if f == null:
		return
	_mask = f.get_buffer(f.get_length())
	f.close()
	print("[地形] 海陆掩膜 %d 字节" % _mask.size())


## 预烘焙地貌编号（landform_id.bin）的快速查询：撒点/装饰用。
## 一次查表 0.5 µs，比 landform_kind 的 31 µs 便宜 60 倍；分辨率 2.3 km，够撒点用。
## 注意：地图配色、地形网格仍然必须走 landform_kind（实时分类），别混。
static var _kind_bin := PackedByteArray()


static func _load_kind_bin() -> void:
	if not _kind_bin.is_empty():
		return
	var f := FileAccess.open(GP.d("generated/landform_id.bin"), FileAccess.READ)
	if f == null:
		return
	_kind_bin = f.get_buffer(f.get_length())
	f.close()
	print("[地形] 编号图查表 %d KB（撒点用）" % int(_kind_bin.size() / 1024))


static func kind_baked(lon: float, lat: float, h: float = 0.0) -> int:
	_load_kind_bin()
	if _kind_bin.is_empty():
		return landform_kind(lon, lat, h if h != 0.0 else dem_at(lon, lat))
	var bh := int(sqrt(float(_kind_bin.size()) / 2.0))
	var bw := bh * 2
	var x := clampi(int((lon + 180.0) / 360.0 * float(bw)), 0, bw - 1)
	var y := clampi(int((90.0 - lat) / 180.0 * float(bh)), 0, bh - 1)
	return _kind_bin[y * bw + x]


## 掩膜判定是否水域（世界地图用；三维地形用高度判断即可）
static func is_water(lon: float, lat: float) -> bool:
	if _mask.is_empty():
		return false
	var x := clampi(int((lon + 180.0) / 360.0 * MASK_W), 0, MASK_W - 1)
	var y := clampi(int((90.0 - lat) / 180.0 * MASK_H), 0, MASK_H - 1)
	return _mask[y * MASK_W + x] <= 127


## 手工城市（策划案 3.2：城市保护范围内地表不受程序置换影响）
static func _load_cities() -> void:
	var f := FileAccess.open(GP.d("raw/cities.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	for c in js.get("cities", []):
		_cities.append({
			"id": String(c.get("id", "")),
			"name": String(c.get("name", "")),
			"lon": float(c.get("lon", 0.0)),
			"lat": float(c.get("lat", 0.0)),
			"radius": float(c.get("radius_km", 1.5)),
			"blend": maxf(float(c.get("blend_km", 4.0)), 0.2),
			"height": float(c.get("height", 0.0)),
			"coslat": maxf(cos(deg_to_rad(float(c.get("lat", 0.0)))), 0.05),
		})
	# height 为 0 的按底图自动取（dem_at 不依赖城市，不会递归）
	for i in _cities.size():
		var c2: Dictionary = _cities[i]
		if float(c2["height"]) <= 0.001:
			c2["height"] = dem_at(float(c2["lon"]), float(c2["lat"])) + 3.0
			_cities[i] = c2
	if not _cities.is_empty():
		print("[地形] 手工城市 %d 座" % _cities.size())


## 秦汉关城/邑/要地表（sites_han.json）
static var _sites: Array = []
static var _sites_loaded := false

static func sites() -> Array:
	if not _sites_loaded:
		_sites_loaded = true
		var f := FileAccess.open(GP.d("raw/sites_han.json"), FileAccess.READ)
		if f != null:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary and j.has("sites"):
				_sites = j["sites"]
	return _sites


## 汉书·地理志（元始二年，公元 2 年）县治点位。
## 数据源 CHGIS V6 Time Series County Points（CC0），由 ias/tools/import_chgis_counties.py 生成。
## 返回 [{ll: Vector2, n: 名称, t: 类型, loc: 今地}]
static var _counties: Array = []
static var _counties_loaded := false

static func counties() -> Array:
	if not _counties_loaded:
		_counties_loaded = true
		var f := FileAccess.open(GP.d("raw/counties_han.json"), FileAccess.READ)
		if f != null:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary and j.has("counties"):
				for c in j["counties"]:
					_counties.append({
						"ll": Vector2(float(c["lon"]), float(c["lat"])),
						"n": String(c["n"]),
						"t": String(c.get("t", "县")),
						"loc": String(c.get("loc", "")),
					})
				print("[地图] 汉书县 %d 处（元始二年）" % _counties.size())
	return _counties


static func cities() -> Array:
	ensure_loaded()
	return _cities


## 域外定居点（world_settlements.json）：tier 1 = 城邦/大城，tier 2 = 附邑/镇。
## 只做地图层，不进 3D 手工城市，也不影响地形与撒点。改 JSON 即可生效，不用重烘。
static var _world: Array = []
static var _world_loaded := false

static func world_settlements() -> Array:
	if _world_loaded:
		return _world
	_world_loaded = true
	var f := FileAccess.open(GP.d("raw/world_settlements.json"), FileAccess.READ)
	if f == null:
		return _world
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return _world
	var t1 := 0
	var t2 := 0
	var t3 := 0
	for c in js.get("settlements", []):
		var lon := float(c.get("lon", 0.0))
		var lat := float(c.get("lat", 0.0))
		var tier := int(c.get("tier", 1))
		if tier <= 1:
			t1 += 1
		elif tier == 2:
			t2 += 1
		else:
			t3 += 1
		_world.append({
			"name": String(c.get("name", "")),
			"lon": lon, "lat": lat,
			"tier": tier,
			"region": String(c.get("region", "")),
			"parent": String(c.get("parent", "")),
			"note": String(c.get("note", "")),
			"ll": Vector2(lon, lat),
		})
	if not _world.is_empty():
		print("[地图] 域外定居点 %d 处（城 %d / 镇 %d / 邑 %d）" % [_world.size(), t1, t2, t3])
	return _world


# =====================================================================
#  定居点地形平整（都/城）
#  —— 与 city_blend 同构，但覆盖 settlements.json 里所有「都/城」，用网格索引加速
# =====================================================================
const GRADE_BLEND_M := 260.0     # 城台边缘向自然地形过渡的距离（米）
const GRADE_CELL := 0.02         # 空间网格（度，约 2 km）

static var _grade: Array = []
static var _grade_cells: Dictionary = {}
static var _grade_ready := false


static func _grade_key(lon: float, lat: float) -> Vector2i:
	return Vector2i(int(floor(lon / GRADE_CELL)), int(floor(lat / GRADE_CELL)))


static func _ensure_grade() -> void:
	if _grade_ready:
		return
	_grade_ready = true
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	var rows: Array = js.get("settlements", [])
	var n := 0
	for s in rows:
		var kind := String(s.get("kind", ""))
		if kind != "都" and kind != "城":
			continue
		var lon := float(s.get("lon", 0.0))
		var lat := float(s.get("lat", 0.0))
		if lon == 0.0 and lat == 0.0:
			continue
		var half := 760.0 if kind == "都" else 420.0
		var is_capital: bool = String(s.get("name", "")) == "咸阳"
		if is_capital:
			half = 1500.0          # 咸阳按都城放大到 3 km
		# 目标高程：用宏高程（含手工城压平），不要再走 height_ll（会递归）
		var cb := city_blend(lon, lat)
		var h := _macro(lon, lat, cb)
		# 都城：城台高度取「城外一圈自然地形中位数 + 2 m」，
		# 否则城心比周围高一二十米，城墙就坐在土山顶上，城外看不见城门
		if is_capital:
			var ring_r: float = half * 1.05
			var mdeg_l: float = 111320.0 * cos(deg_to_rad(lat))
			var hs: Array = []
			for k in 8:
				var a: float = TAU * float(k) / 8.0
				var sl: float = lon + cos(a) * ring_r / mdeg_l
				var sb: float = lat + sin(a) * ring_r / 110540.0
				hs.append(_macro(sl, sb, Vector2.ZERO))
			hs.sort()
			h = float(hs[4]) + 2.0
		var idx := _grade.size()
		var blend_m: float = 240.0 if is_capital else GRADE_BLEND_M
		# 粗网格也要跨过墙脚。索引外界必须包括完整的缓冲带，否则城外出现直坎。
		_grade.append({"lon": lon, "lat": lat, "half": half, "h": h,
				"cos": cos(deg_to_rad(lat)), "lim": half + 80.0 + blend_m, "blend": blend_m})
		var key := _grade_key(lon, lat)
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				var k := key + Vector2i(dx, dy)
				if not _grade_cells.has(k):
					_grade_cells[k] = PackedInt32Array()
				var arr: PackedInt32Array = _grade_cells[k]
				arr.append(idx)
				_grade_cells[k] = arr
		n += 1
	if n > 0:
		print("[地形] 定居点平整 %d 座（都/城）" % n)


## 返回 (权重 0..1, 目标高程)
static func settlement_blend(lon: float, lat: float) -> Vector2:
	_ensure_grade()
	var k := _grade_key(lon, lat)
	if not _grade_cells.has(k):
		return Vector2.ZERO
	var best_w := 0.0
	var best_h := 0.0
	for idx in (_grade_cells[k] as PackedInt32Array):
		var g: Dictionary = _grade[idx]
		# 米制平方距离（避免每点 sqrt / cos）
		var dx: float = (lon - float(g["lon"])) * 111320.0 * float(g["cos"])
		var dy: float = (lat - float(g["lat"])) * 110540.0
		# 城台是方形：用切比雪夫距离，保证四角也在压平区内
		var d: float = maxf(absf(dx), absf(dy))
		if d >= float(g["lim"]):
			continue
		var r: float = float(g["half"]) + 80.0
		var bm: float = float(g.get("blend", GRADE_BLEND_M))
		var w: float = 1.0 - smoothstep(r, r + bm, d)
		if w > best_w:
			best_w = w
			best_h = float(g["h"])
	return Vector2(best_w, best_h)


## 城镇遮罩：都/城 的圆域（0.1° 网格索引），植被撒点要跳过
static var _town_cells: Dictionary = {}
static var _towns_ready := false

static func _ensure_towns() -> void:
	if _towns_ready:
		return
	_towns_ready = true
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if f == null:
		return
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
		var rad := 0.0
		if kind == "都":
			rad = 800.0
		elif kind == "城":
			rad = 450.0
		else:
			continue
		var lon := float(r.get("lon", 0.0))
		var lat := float(r.get("lat", 0.0))
		var key := Vector2i(int(floor(lat / 0.1)), int(floor(lon / 0.1)))
		if not _town_cells.has(key):
			_town_cells[key] = []
		(_town_cells[key] as Array).append(Vector3(lon, lat, rad))


## 该经纬度是否落在某座都/城内（含 10% 余量）
static func in_town(lon: float, lat: float) -> bool:
	_ensure_towns()
	var key := Vector2i(int(floor(lat / 0.1)), int(floor(lon / 0.1)))
	for di in [-1, 0, 1]:
		for dj in [-1, 0, 1]:
			var k := key + Vector2i(di, dj)
			if not _town_cells.has(k):
				continue
			for v in (_town_cells[k] as Array):
				var d: float = distance_m(lon, lat, float(v.x), float(v.y))
				if d < float(v.z) * 1.1:
					return true
	return false


static func city_blend(lon: float, lat: float) -> Vector2:
	var best_w := 0.0
	var best_h := 0.0
	for i in _cities.size():
		var c: Dictionary = _cities[i]
		var cosl: float = c["coslat"]
		var dx := (lon - float(c["lon"])) * 111.32 * cosl
		var dy := (lat - float(c["lat"])) * 110.54
		var d := sqrt(dx * dx + dy * dy)
		var r := float(c["radius"])
		var b := float(c["blend"])
		if d >= r + b:
			continue
		var w := 1.0 - smoothstep(r, r + b, d)
		if w > best_w:
			best_w = w
			best_h = float(c["height"])
	return Vector2(best_w, best_h)


## 载入近场补丁（同目录同名 .json 给边界）
static func load_overlay(path: String, blend_km: float = 6.0) -> bool:
	var meta_path := path.get_basename() + ".json"
	if not FileAccess.file_exists(meta_path):
		meta_path = path + ".json"
	var jf := FileAccess.open(meta_path, FileAccess.READ)
	if jf == null:
		print("[地形] 近场补丁缺少元数据：", meta_path)
		return false
	var meta: Variant = JSON.parse_string(jf.get_as_text())
	jf.close()
	if typeof(meta) != TYPE_DICTIONARY:
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	_ov = f.get_buffer(f.get_length())
	f.close()
	_ov_w = int(meta.get("w", 0))
	_ov_h = int(meta.get("h", 0))
	_ov_lon0 = float(meta.get("lon0", -180.0))
	_ov_lon1 = float(meta.get("lon1", 180.0))
	_ov_lat0 = float(meta.get("lat0", 90.0))
	_ov_lat1 = float(meta.get("lat1", -90.0))
	_ov_blend = maxf(blend_km, 0.5)
	_ov_ready = _ov.size() == _ov_w * _ov_h * 2
	print("[地形] 近场补丁 %s  %dx%d  lon %.2f..%.2f lat %.2f..%.2f  融合 %.1f km"
			% [path.get_file(), _ov_w, _ov_h, _ov_lon0, _ov_lon1, _ov_lat0, _ov_lat1, _ov_blend])
	return _ov_ready


static func disable_overlay() -> void:
	_ov_ready = false
	_ov_disabled = true
	_regions.clear()
	_ov = PackedByteArray()
	print("[地形] 近场补丁已关闭")


## 补丁内双线性采样
static func overlay_at(lon: float, lat: float) -> float:
	if not _ov_ready:
		return 0.0
	var fx := ((lon - _ov_lon0) / (_ov_lon1 - _ov_lon0) * float(_ov_w)) - 0.5
	var fy := ((_ov_lat0 - lat) / (_ov_lat0 - _ov_lat1) * float(_ov_h)) - 0.5
	var x0 := int(floor(fx))
	var y0 := int(floor(fy))
	var tx := fx - float(x0)
	var ty := fy - float(y0)
	var acc := 0.0
	var ov := _ov
	var size := ov.size()
	for dy in 2:
		var py := clampi(y0 + dy, 0, _ov_h - 1) * _ov_w
		var wy := ty if dy == 1 else 1.0 - ty
		for dx in 2:
			var i := (py + clampi(x0 + dx, 0, _ov_w - 1)) * 2
			if i + 1 >= size:
				continue
			var raw := float(ov[i]) + float(ov[i + 1]) * 256.0
			acc += (raw / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN) * wy * (tx if dx == 1 else 1.0 - tx)
	return acc


## 补丁权重：越靠近补丁边缘越小，0 表示完全不用补丁
static func overlay_weight(lon: float, lat: float) -> float:
	if not _ov_ready:
		return 0.0
	if lon < _ov_lon0 or lon > _ov_lon1 or lat > _ov_lat0 or lat < _ov_lat1:
		return 0.0
	var cosl := maxf(cos(deg_to_rad(lat)), 0.05)
	var d_w := (lon - _ov_lon0) * 111.32 * cosl
	var d_e := (_ov_lon1 - lon) * 111.32 * cosl
	var d_n := (_ov_lat0 - lat) * 110.54
	var d_s := (lat - _ov_lat1) * 110.54
	var d := minf(minf(d_w, d_e), minf(d_n, d_s))
	return smoothstep(0.0, _ov_blend, d)


## 底图（有近场补丁时按权重混合）
static func base_height(lon: float, lat: float) -> float:
	var h := dem_at(lon, lat)
	for area in _regions:
		var amount := area.weight(lon,lat)
		if amount>0.0:
			h = lerpf(h,area.sample(lon,lat),amount)
	if _ov_ready:
		var w := overlay_weight(lon, lat)
		if w > 0.0:
			h = lerpf(h, overlay_at(lon, lat), w)
	return h


## 只叠山体特征（不含底图与细节）
static func _features_only(h: float, lon: float, lat: float) -> float:
	for i in _fa.size():
		if lat < _latmin[i] or lat > _latmax[i]:
			continue
		h = _raise_packed(lon, lat, h, _fa[i], _fseed[i])
	return h


## 宏观地势：底图（含近场补丁）+ 山体特征（不含细节噪声）—— 地图阴影用的就是它
static func macro_height(lon: float, lat: float) -> float:
	ensure_loaded()
	return _macro(lon, lat, city_blend(lon, lat))


static func _macro(lon: float, lat: float, cb: Vector2) -> float:
	var h := _features_only(base_height(lon, lat), lon, lat)
	if cb.x > 0.0:
		h = lerpf(h, cb.y, cb.x)
	return h


## 同上，但强制不用近场补丁（接缝对照用）
static func macro_height_no_ov(lon: float, lat: float) -> float:
	ensure_loaded()
	return _features_only(dem_at(lon, lat), lon, lat)


# =====================================================================
#  ③ 局部高度图（全局坐标确定性噪声）
# =====================================================================
static func _hash(ix: int, iy: int, seed: int) -> float:
	var n: int = (ix * 73856093) ^ (iy * 19349663) ^ (seed * 83492791)
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFFFF) / 16777215.0


static func _vnoise(x: float, y: float, seed: int) -> float:
	var ix := int(floor(x))
	var iy := int(floor(y))
	var fx := x - float(ix)
	var fy := y - float(iy)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sy := fy * fy * (3.0 - 2.0 * fy)
	var a := _hash(ix, iy, seed)
	var b := _hash(ix + 1, iy, seed)
	var c := _hash(ix, iy + 1, seed)
	var d := _hash(ix + 1, iy + 1, seed)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sy)


static func _fbm(x: float, y: float, seed: int, octaves: int) -> float:
	var amp := 0.5
	var freq := 1.0
	var acc := 0.0
	var norm := 0.0
	for i in octaves:
		acc += (_vnoise(x * freq, y * freq, seed + i * 131) * 2.0 - 1.0) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.03
	if norm <= 0.0:
		return 0.0
	return acc / norm


## 可平铺的 2D 值噪声：period 为格点数，超出即回绕 → 贴图无缝
static func _tile_vnoise(x: float, y: float, period: int, seed: int) -> float:
	var ix := int(floor(x))
	var iy := int(floor(y))
	var fx := x - float(ix)
	var fy := y - float(iy)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sy := fy * fy * (3.0 - 2.0 * fy)
	var x0 := ((ix % period) + period) % period
	var y0 := ((iy % period) + period) % period
	var x1 := (x0 + 1) % period
	var y1 := (y0 + 1) % period
	var a := _hash(x0, y0, seed)
	var b := _hash(x1, y0, seed)
	var c := _hash(x0, y1, seed)
	var d := _hash(x1, y1, seed)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sy)


static func _tile_fbm(x: float, y: float, period: int, seed: int, ridged: bool) -> float:
	var v := _tile_vnoise(x, y, period, seed) * 0.65
	v += _tile_vnoise(x * 2.0, y * 2.0, period * 2, seed + 7) * 0.35
	if ridged:
		v = 1.0 - absf(v * 2.0 - 1.0)
	return clampf(v, 0.0, 1.0)


## 可循环的置换图案。运行时按地貌配置取两张，中心值由实际图案求得。
static func _build_disp() -> void:
	if not _disp.is_empty():
		return
	var seeds := [1101, 2203, 3307, 4409, 5519, 6607, 7717, 8803, 9901, 12007, 13043]
	var ridged := [false, false, true, false, false, true, true, false, true, true, false]
	var total := 11
	for k in total:
		var buf := PackedByteArray()
		buf.resize(DISP_PX * DISP_PX)
		for y in DISP_PX:
			for x in DISP_PX:
				var u := float(x) / float(DISP_PX)
				var v := float(y) / float(DISP_PX)
				var val := _tile_fbm(u * 8.0, v * 8.0, 8, seeds[k], ridged[k])
				if k == 3:
					# 沙丘：叠一条低频波
					val = clampf(val * 0.55 + 0.45 * (0.5 + 0.5 * sin(u * TAU * 3.0 + val * 2.0)), 0.0, 1.0)
				elif k == 4:
					# 水面/湿地的缓波
					val = clampf(val * 0.6 + 0.4 * (0.5 + 0.5 * sin(v * TAU * 2.0 + val * 3.0)), 0.0, 1.0)
				elif k == 6:
					# 喀斯特：溶蚀洼地 + 石芽
					var pit := _tile_vnoise(u * 26.0, v * 26.0, 26, seeds[k])
					val = clampf(val * 0.55 + 0.45 * (1.0 - smoothstep(0.42, 0.75, pit)), 0.0, 1.0)
				elif k == 7:
					# 雅丹：平行风蚀垄
					val = clampf(val * 0.5 + 0.5 * (0.5 + 0.5 * sin(u * TAU * 7.0 + val * 2.4)), 0.0, 1.0)
				elif k == 8:
					# 黄土：树枝状沟壑
					var gx := _tile_vnoise(u * 14.0, v * 14.0, 14, seeds[k])
					val = clampf(1.0 - absf(gx * 2.0 - 1.0) * 1.6, 0.0, 1.0) * 0.75 + val * 0.25
				elif k == 9:
					# 冰裂/碎石：多组方向交错的裂隙
					var c1 := _tile_vnoise(u * 11.0, v * 11.0, 11, seeds[k])
					var c2 := _tile_vnoise(u * 17.0 + 5.0, v * 17.0 - 3.0, 17, seeds[k] + 1)
					var cr := minf(c1, c2)
					val = clampf(1.0 - smoothstep(0.16, 0.42, cr) * 1.25 + val * 0.30, 0.0, 1.0)
				elif k == 10:
					# 缓波：低频大起伏（平原/盆地用）
					val = clampf(0.35 + 0.65 * _tile_fbm(u * 2.0, v * 2.0, 2, seeds[k], false), 0.0, 1.0)
				buf[y * DISP_PX + x] = int(clampf(val, 0.0, 1.0) * 255.0)
		_disp.append(buf)
	print("[地形] 全球地貌置换 %d 张，%d px" % [_disp.size(), DISP_PX])


## 发布给地块线程前把噪声参数、地貌配置和置换图全部准备好。
static func prepare_relief() -> void:
	if _relief != null:
		return
	_build_disp()
	var field := WorldRelief.new()
	field.setup(_disp)
	_relief = field


static func _control(col: int, row: int, cache: Dictionary) -> Vector2:
	var x := wrapi(col,-180*CONTROL_DENSITY,180*CONTROL_DENSITY)
	var y := clampi(row,-90*CONTROL_DENSITY,90*CONTROL_DENSITY)
	if absi(y) == 90*CONTROL_DENSITY:
		x = 0
	var key := Vector2i(x,y)
	if cache.has(key):
		return cache[key]
	var lon := float(x)/CONTROL_DENSITY
	var lat := float(y)/CONTROL_DENSITY
	var h := dem_at(lon,lat)
	var kind := landform_kind(lon,lat,h)
	# 等米距四邻域。控制点始终取全球底图，不看本区有没有高分辨率栅格。
	var dx := 1300.0/(111320.0*maxf(0.02,cos(deg_to_rad(lat))))
	var dy := 1300.0/110540.0
	# 第二圈识别宽阔山群的肩坡和分水岭，避免把高原中心仅按海拔拔成山峰。
	var span := 3.0
	var breadth := maxf(absf(dem_at(lon+span*dx,lat)-h),absf(dem_at(lon-span*dx,lat)-h))
	breadth = maxf(breadth,maxf(absf(dem_at(lon,lat+span*dy)-h),absf(dem_at(lon,lat-span*dy)-h)))
	var value := _relief.control(kind,dem_at(lon+dx,lat),dem_at(lon-dx,lat),
			dem_at(lon,lat+dy),dem_at(lon,lat-dy),h,breadth)
	cache[key] = value
	return value


static func relief_at(lon: float, lat: float) -> float:
	if _relief == null:
		prepare_relief()
	var x := lon*CONTROL_DENSITY
	var y := lat*CONTROL_DENSITY
	var i := floori(x)
	var j := floori(y)
	var cache := _tl("relief")
	if cache.size() > 32768:
		cache.clear()
	var a := _control(i,j,cache)
	var b := _control(i+1,j,cache)
	var c := _control(i,j+1,cache)
	var d := _control(i+1,j+1,cache)
	return _relief.sample(lon,lat,a,b,c,d,smoothstep(0.0,1.0,x-i),smoothstep(0.0,1.0,y-j))


# =====================================================================
#  地貌形态分类（《地貌分类系统》第三节的 12 个一级地貌）
# =====================================================================
const LF_PLAIN := 0
const LF_HILL := 1
const LF_MOUNTAIN := 2
const LF_PLATEAU := 3
const LF_BASIN := 4
const LF_VALLEY := 5
const LF_DESERT := 6
const LF_STEPPE := 7
const LF_FOREST := 8
const LF_WETLAND := 9
const LF_ICE := 10
const LF_COAST := 11
const LF_KARST := 12
const LF_YARDANG := 13
const LF_LOESS := 14
const LF_DUNE := 15
const LF_GLACIAL := 16
const LF_DELTA := 17
const LF_MTN_GRANITE := 18
const LF_MTN_KARST := 19
const LF_MTN_LOESS := 20
const LF_MTN_VOLCANIC := 21
const LF_MTN_ICE := 22
const LF_HILL_RED := 23
const LF_HILL_LOESS := 24
const LF_HILL_DANXIA := 25
const LF_DESERT_SAND := 26
const LF_DESERT_GOBI := 27
const LF_DESERT_SALT := 28
const LF_TAIGA := 29        # 亚寒带针叶林（西伯利亚/加拿大/北欧）
const LF_TUNDRA := 30       # 苔原（极地边缘、高山苔原）
const LF_COUNT := LandformDb.COUNT

## 地貌代表色：表在 landform_db.gd（唯一事实表）
const LF_COLORS := LandformDb.COLORS


static func landform_color(kind: int) -> Color:
	return LF_COLORS[clampi(kind, 0, LF_COLORS.size() - 1)]


const MAT_NAMES := ["壤土", "砂质", "岩质"]


## 地貌材质：0 壤土 / 1 砂质 / 2 岩质（低频噪声，成片分布）
static func landform_material(lon: float, lat: float) -> int:
	var v := _vnoise(lon * 2.3 + 41.0, lat * 2.3 - 17.0, 8081)
	if v > 0.66:
		return 2
	if v < 0.34:
		return 1
	return 0


## 地貌名字：表在 landform_db.gd
const LF_NAMES := LandformDb.NAMES


## 地貌形态：由海拔、坡度、相对起伏和气候代理共同决定。
## 只用于选近景资源，不参与宏观高度。
## 坡度/起伏的取样半径（度）：试过 0.0225（底图一格），分类结果几乎不变，
## 说明现在 2 km 尺度上的“散点”就是坡度过阈值的真实轮廓，不是采样噪声，故保持原值。
const LF_SLOPE_DD := 0.0135


## 线程本地缓存：工作线程各算各的，不共享、不加锁（GDScript 容器非线程安全）
static var _tl_caches := {}
static var _tl_mutex: Mutex = null

static func _tl(name: String) -> Dictionary:
	if _tl_mutex == null:
		_tl_mutex = Mutex.new()
	_tl_mutex.lock()
	var tid := OS.get_thread_caller_id()
	var key := "%s@%d" % [name, tid]
	if not _tl_caches.has(key):
		_tl_caches[key] = {}
	var d: Dictionary = _tl_caches[key]
	_tl_mutex.unlock()
	return d

static func landform_kind(lon: float, lat: float, h: float) -> int:
	# 按 0.005°（约 500 m）格子缓存：地貌类型在公里尺度上才变，
	# 逐点重算 4 次 dem_at + 2 次 vnoise + moist_at 是最大的热点（实测 40.7 µs）
	var key := int(round(lon * 200.0)) * 1000003 + int(round(lat * 200.0))
	var c := _tl("lf")
	if c.has(key):
		return int(c[key])
	if c.size() > 200000:
		c.clear()
	var cx := roundf(lon * 200.0) / 200.0
	var cy := roundf(lat * 200.0) / 200.0
	var k := _landform_kind_raw(cx, cy, dem_at(cx, cy))
	c[key] = k
	return k


static func _landform_kind_raw(lon: float, lat: float, h: float) -> int:
	# 极端纬度：等距圆柱投影在这里把整行拉成一条线，统一按冰盖处理，避免出现拉伸色块
	if lat > 84.0 or lat < -84.0:
		return LF_ICE
	# 水：按高程判（海岸线跟 DEM 等高线走，任何倍率都平滑）。
	# 曾经用 10 km 海陆掩膜判浅水 → 60 倍以上海岸是台阶、还和水线错位。
	# 低于海平面的内陆洼地（约旦河谷/死海/死亡谷/阿法尔/盖塔拉/吐鲁番）用名单排除。
	if h < -2.0 and not _in_deep_basin(lon, lat):
		return LF_COAST
	var alat := absf(lat)
	# 极地冰盖：边界按经度起伏（真实冰缘受洋流影响，大西洋侧更北、太平洋侧更南）
	var edge_n := _vnoise(lon * 0.055 + 11.0, 0.0, 4242) - 0.5
	var edge_n2 := _vnoise(lon * 0.17 - 3.0, 1.7, 5151) - 0.5
	var ice_north := 71.0 + edge_n * 9.0 + edge_n2 * 3.0
	var ice_south := -59.0 + edge_n * 7.0 + edge_n2 * 3.0
	if lat > ice_north:
		return LF_COAST if is_water(lon, lat) else LF_ICE
	if lat < ice_south:
		return LF_COAST if is_water(lon, lat) else LF_ICE
	if alat > 73.0 and h < 500.0:
		return LF_ICE
	if h > 5800.0 - maxf(alat - 30.0, 0.0) * 110.0:
		return LF_ICE
	# 注意：低地（0–8 m）不再算海岸。以前 h<8 一律算 id 11，而 id 11 在着色器里
	# 就是海水蓝，于是江苏/渤海那种 2–5 米的平原整片变成海。现在低地按
	# 平原/三角洲/湿地走，id 11 只表示真正的水。

	# 坡度与相对起伏（用 2.5 km 邻域的高低差近似，约等于底图一个格子）
	var dd := LF_SLOPE_DD
	var h_e := dem_at(lon + dd, lat)
	var h_w := dem_at(lon - dd, lat)
	var h_n := dem_at(lon, lat + dd)
	var h_s := dem_at(lon, lat - dd)
	var km := dd * 111.0
	var slope := sqrt(pow((h_e - h_w) / (2.0 * km), 2.0) + pow((h_n - h_s) / (2.0 * km), 2.0))
	var hi := maxf(maxf(h_e, h_w), maxf(h_n, h_s))
	var lo := minf(minf(h_e, h_w), minf(h_n, h_s))
	var relief := hi - lo

	var m := moist_at(lon, lat)
	# 分类用的温度不带高频噪声，否则逐顶点在阈值上来回跳，地表会出同心环带
	var t := 28.0 - 0.42 * absf(lat) - 0.0062 * maxf(h, 0.0)

	# 喀斯特排在山区判定之前：峰丛本来就陡，但成因不同
	# 喀斯特只在中国西南（桂黔滇）与中南半岛北部出现，不再全球热带都算
	# 喀斯特区：边界用噪声抖动，避免出现矩形
	# 区域边界抖动：单层噪声是圆斑，边界会变成"人工圆"；改用 3–4 层 fbm，边界是碎的
	var kj := _fbm(lon * 0.9, lat * 0.9, 6061, 2) * 1.8
	var karst_region := (lon + kj > 104.0 and lon + kj < 112.5 and lat + kj > 21.0 and lat + kj < 29.0)
	if karst_region and m > 0.45 and h > 60.0 and h < 1800.0 and relief < 700.0:
		return LF_KARST

	# 黄土高原：区域优先（水热条件不适用，这里是风积黄土堆积区）
	var lj := _fbm(lon * 0.7 + 3.0, lat * 0.7 - 2.0, 7072, 2) * 2.2
	if lat + lj > 33.5 and lat + lj < 40.5 and lon + lj > 100.0 and lon + lj < 114.5 \
			and h > 200.0 and h < 1900.0 and relief < 800.0:
		return LF_LOESS if slope < 12.0 else LF_MTN_LOESS

	# 干旱区优先判定（否则低平的沙漠会被判成丘陵/平原）
	# 盐碱：只在极干、极平的内陆盆地（柴达木、死海、盐湖周边），不能泛化到三大沙漠
	if m < 0.10 and relief < 120.0 and h < 4500.0 and slope < 2.0:
		return LF_DESERT_SALT
	if m < 0.38 and h < 2200.0 and relief < 400.0:
		if m < 0.24:
			return LF_DESERT_GOBI
		if m < 0.31:
			return LF_DESERT_SAND
		return LF_DUNE if slope < 6.0 else LF_DESERT_GOBI

	# 起伏大 → 山地；中等 → 丘陵
	if slope > 22.0 or relief > 700.0:
		# 高海拔山谷 → 冰川谷
		if h > 4500.0:
			return LF_GLACIAL
		# 山地按岩性/成因细分
		if h > 3200.0:
			return LF_MTN_ICE
		if karst_region and m > 0.45:
			return LF_MTN_KARST
		if lat > 33.0 and lat < 40.5 and lon > 100.0 and lon < 114.5 and m > 0.18 and m < 0.46 and h < 2200.0:
			return LF_MTN_LOESS
		if _vnoise(lon * 0.21 + 13.0, lat * 0.21 - 5.0, 9917) > 0.90:
			return LF_MTN_VOLCANIC
		return LF_MTN_GRANITE
	if slope > 7.0 or relief > 220.0:
		# 红壤只在中国南方与中南半岛（以前是全球热带，亚马逊/印度/东南亚全变红点）
		var rj := _fbm(lon * 0.9 + 5.0, lat * 0.9 - 3.0, 5150, 2) * 1.8
		var red_region := (lon + rj > 100.0 and lon + rj < 125.0 and lat + rj > 15.0 and lat + rj < 33.0)
		if red_region and t > 15.0 and m > 0.50:
			return LF_HILL_RED
		if lat > 33.0 and lat < 40.5 and lon > 100.0 and lon < 114.5 and m > 0.18 and m < 0.46:
			return LF_HILL_LOESS
		if relief > 180.0 and slope > 12.0 and h < 900.0:
			return LF_HILL_DANXIA
		return LF_HILL

	# —— 特殊地貌（都是相对平坦但成因不同的区域）——
	# 雅丹/风蚀垄：极干旱、低平
	if m < 0.14 and h < 1400.0 and slope < 3.0:
		return LF_YARDANG
	# 沙丘：干旱、平坦、低海拔
	if m < 0.20 and h < 900.0 and slope < 1.5:
		return LF_DUNE
	# 黄土：中纬半干旱、台地边缘
	if lat > 33.0 and lat < 40.5 and lon > 100.0 and lon < 114.5 and m > 0.20 and m < 0.46 and h > 250.0 and h < 1700.0 and slope < 5.0:
		return LF_LOESS
	# 三角洲：只留真正贴着海/大湖的低平河口（以前"h<25 且湿润"把整个渤海平原
	# 判成三角洲，地图上东部看起来像海）
	if h < 20.0 and slope < 1.0 and m > 0.55 and _near_sea(lon, lat, 0.5):
		return LF_DELTA
	# 高而平 → 高原
	if h > 1200.0:
		return LF_PLATEAU
	# 局部低洼 → 盆地
	if h < (h_e + h_w + h_n + h_s) * 0.25 - 25.0:
		return LF_BASIN
	# 干旱区
	if m < 0.12 and h < 1200.0:
		return LF_DESERT_SALT
	if m < 0.18:
		return LF_DESERT_GOBI
	if m < 0.24:
		return LF_DESERT_SAND
	if m < 0.30 and absf(lat) > 24.0 and absf(lat) < 45.0:
		return LF_DESERT_GOBI
	# 湿地：必须是真正的低洼积水（比四周平均低），不能把整片湿润平原都算进来
	if m > 0.75 and slope < 0.8 and h < 120.0 and relief < 40.0 \
			and h < (h_e + h_w + h_n + h_s) * 0.25 - 1.5:
		return LF_WETLAND
	# 高纬蒸发弱 → 有效湿度更高（以前按同一套湿度判，西伯利亚/加拿大全被画成草原）
	var m2 := clampf(m + maxf(absf(lat) - 40.0, 0.0) * 0.0065, 0.0, 1.0)
	# 平坦低地：先看冷不冷（苔原 / 针叶林），再按干湿分草原 / 平原
	if slope < 1.5 and relief < 30.0 and h < 600.0:
		if t < -3.0:
			return LF_TUNDRA
		if t < 5.0 and m2 > 0.40:
			return LF_TAIGA
		if t < 10.0 or m2 < 0.42:
			return LF_STEPPE
		if m2 < 0.80:
			return LF_PLAIN
	# 温度带区分苔原 / 针叶林 / 草原 / 森林
	if t < -3.0:
		return LF_TUNDRA
	if t < 5.0 and m2 > 0.40:
		return LF_TAIGA
	if m2 < 0.45:
		return LF_STEPPE
	return LF_FOREST


## 低于海平面、但不是海的内陆洼地（按高程判水后必须排除，否则会被涂成海）
const DEEP_LAND_BOXES := [
	[34.7, 36.3, 29.4, 33.6],     # 约旦河谷 / 死海 / 加利利海
	[-117.6, -115.9, 34.8, 37.2], # 加州死亡谷
	[40.3, 42.6, 10.6, 14.2],     # 埃塞俄比亚阿法尔
	[25.8, 29.2, 28.8, 31.2],     # 埃及盖塔拉洼地
	[88.6, 89.9, 41.6, 43.4],     # 吐鲁番盆地
]


static func _in_deep_basin(lon: float, lat: float) -> bool:
	for b in DEEP_LAND_BOXES:
		if lon > b[0] and lon < b[1] and lat > b[2] and lat < b[3]:
			return true
	return false


## 附近（半径 deg 度，8 个方向）有没有水：给"三角洲"用。
## 用高程判（h < -2），不用 10 km 海陆掩膜——掩膜会把三角洲切成方块（60 倍以上很明显）。
static func _near_sea(lon: float, lat: float, deg: float = 0.5) -> bool:
	var cosl := maxf(cos(deg_to_rad(lat)), 0.2)
	for k in 8:
		var a := TAU * float(k) / 8.0
		if dem_at(lon + cos(a) * deg / cosl, lat + sin(a) * deg) < -2.0:
			return true
	return false


## spacing 为网格顶点间距（米）：间距多大，就只保留能分辨的尺度，避免混叠。
## spacing <= 0 表示全精度（玩家位置、植被、小地图）。
## 河槽深度（m）：由 tools/map/build_river_carve.py 生成，16384x8192，单位 0.05 m
static var _carve: PackedByteArray = PackedByteArray()
static var _carve_loaded := false

static func _carve_at(lon: float, lat: float) -> float:
	if not _carve_loaded:
		_carve_loaded = true
		var f := FileAccess.open(GP.d("generated/river_carve.bin"), FileAccess.READ)
		if f != null:
			_carve = f.get_buffer(f.get_length())
			f.close()
	if _carve.is_empty():
		return 0.0
	var x := int((lon + 180.0) / 360.0 * 16384.0)
	var y := int((90.0 - lat) / 180.0 * 8192.0)
	if x < 0 or x >= 16384 or y < 0 or y >= 8192:
		return 0.0
	var v := _carve[y * 16384 + x]
	return float(v) * 0.05 if v > 0 else 0.0


const RiverSurface := preload("res://scripts/world/river_surface.gd")


## 预加载用：不挖槽的地形高度
static func height_no_river(lon: float, lat: float) -> float:
	return height_ll_base(lon, lat, 0.0)


## 启动时调用一次：算好所有河段水位
static func preload_river_levels() -> void:
	var _t_all := Time.get_ticks_msec()
	RiverSurface.ensure_loaded()
	# 先试缓存：命中就省掉 6.6 万段 × 6 次地形求值（实测 105 s）
	if RiverSurface.load_levels():
		print("[水系] 水位载入缓存：%d 段，用时 %d ms"
				% [RiverSurface._segs.size(), Time.get_ticks_msec() - _t_all])
		if OS.get_cmdline_user_args().has("--dbgwater"):
			print("[水系] 校验和 %.1f" % _levels_checksum())
		return
	var _t_load := Time.get_ticks_msec() - _t_all
	var b: Dictionary = RiverSurface._buckets
	var n := 0
	for key in b.keys():
		for s in b[key]:
			if s[5] != 0.0 or s[6] != 0.0:
				continue
			var ax: float = s[0]
			var ay: float = s[1]
			var bx: float = s[2]
			var by: float = s[3]
			var half: float = s[4]
			var ddx := bx - ax
			var ddy := by - ay
			var ln := sqrt(ddx * ddx + ddy * ddy)
			if ln < 1e-9:
				ln = 1e-9
			# 垂直于河线的单位向量（度）
			var px := -ddy / ln
			var py := ddx / ln
			var dgx := half / (111320.0 * maxf(cos(deg_to_rad(ay)), 0.15))
			var dgy := half / 110540.0
			# 水位取**走廊**最低点：横断面 3 点 + 两侧更远（0.6/1.1 倍半宽）都算进去。
			# 以前只取 3 点再减 2 m，等于凭空造一条 1.5 m 的堤：旁边真实地形还在 ±4 m 抖动，
			# 于是岸和水一样高、有的地方比水面还低。取走廊最低点后，水面落在河谷底，
			# 岸顶回到自然地形，河道才能真正比岸低。
			s[5] = _corridor_min(ax, ay, px, py, dgx, dgy) - 1.5
			s[6] = _corridor_min(bx, by, px, py, dgx, dgy) - 1.5
			n += 1
	RiverSurface._levels_ready = true
	var _saved := RiverSurface.save_levels()
	print("[水系] 预加载水位：%d 段（横断面最低点）；载入 %d ms，算水位 %d ms，校验和 %.1f，缓存 → %s"
			% [n, _t_load, Time.get_ticks_msec() - _t_all, _levels_checksum(),
			_saved if _saved != "" else "写失败"])


## 走廊最低点：横断面中心 + 两侧 0.9/1.8/2.7 倍半宽处共 7 点取最低。
## 采样窗必须比"看得见的河岸"宽得多：否则紧邻河槽的平原若低于水位，
## 水面就会浮在地面之上、露出边缘（站岸上看就是"河和岸之间空了"）。
static func _corridor_min(lon: float, lat: float, px: float, py: float,
		dgx: float, dgy: float) -> float:
	var m := height_no_river(lon, lat)
	for k in [0.9, 1.8, 2.7]:
		m = minf(m, height_no_river(lon + px * dgx * k, lat + py * dgy * k))
		m = minf(m, height_no_river(lon - px * dgx * k, lat - py * dgy * k))
	return m


## 所有水位的总和的简单校验（对比"现算"与"读缓存"是否一致）
static func _levels_checksum() -> float:
	var acc := 0.0
	for s in RiverSurface._segs:
		acc += float(s[5]) + float(s[6])
	return acc


## 是否落在任一已平整的定居点范围内（城内不长野树）
static func in_settlement(lon: float, lat: float) -> bool:
	_ensure_grade()
	var key := _grade_key(lon, lat)
	if not _grade_cells.has(key):
		return false
	for idx in (_grade_cells[key] as PackedInt32Array):
		var g: Dictionary = _grade[idx]
		var dl: float = (lon - float(g["lon"])) * float(g["cos"]) * 111320.0
		var db: float = (lat - float(g["lat"])) * 110540.0
		if absf(dl) < float(g["half"]) + 12.0 and absf(db) < float(g["half"]) + 12.0:
			return true
	return false


## 地图缩放、视距和地块精度只决定采样点的数量。同一位置共享同一个高度。
static func height_ll_base(lon: float, lat: float, _spacing: float) -> float:
	var cb := city_blend(lon, lat)
	var sb := settlement_blend(lon, lat)
	var h := _macro(lon, lat, cb)
	if sb.x > 0.0:
		h = lerpf(h, sb.y, sb.x)
	var weight := (1.0-cb.x)*(1.0-sb.x)
	# 海面附近连续收小振幅，保留内陆低于海平面的盆地。河床和岸坡由下游统一塑形。
	if h < 12.0 and not _in_deep_basin(lon,lat):
		weight *= smoothstep(0.0,12.0,h)
	if weight > 0.0:
		var delta := relief_at(lon,lat)*weight
		if h > 0.0 and delta < 0.0:
			delta = maxf(delta,-0.90*h)
		h += delta
	return h


## 河谷走廊（标准 L2）：只在这里挖一次，基准取 height_ll_base（不含河）
static func height_ll(lon: float, lat: float, spacing: float) -> float:
	return carved_height(lon,lat,RiverSurface.profile(lon,lat))


static func carved_height(lon:float,lat:float,rp:Vector3) -> float:
	var h := height_ll_base(lon,lat,0.0)
	if rp.y <= 0.0 or rp.z <= -900.0:
		return h
	var width := maxf(6.0*rp.y,700.0)
	if rp.x > width or city_blend(lon,lat).x >= 0.02 or in_town(lon,lat) or in_settlement(lon,lat):
		return h
	var depth := clampf(rp.y/35.0,2.0,8.0)
	var radius := RiverSurface.bank_radius(lon,lat,rp.y)
	var slope := clampf(radius*0.33,22.0,62.0)
	var lip := radius+slope
	# 连续河床、浅滩和岸坡。越过岸坡后经自然河漫滩过渡回原地表。
	if rp.x < lip:
		var t := smoothstep(radius-slope,lip,rp.x)
		return rp.z+lerpf(-depth,2.3,t)
	var fade := smoothstep(lip,width,rp.x)
	var terrace := rp.z+2.3+minf(4.0,maxf(0.0,h-rp.z-2.3))*smoothstep(lip,lip+200.0,rp.x)
	return lerpf(terrace,h,fade)


# =====================================================================
#  坐标
# =====================================================================
static func lonlat_of(x: float, z: float, clon: float, clat: float) -> Vector2:
	return Vector2(clon + x / (111320.0 * cos(deg_to_rad(clat))), clat - z / 110540.0)


static func height_xyz(x: float, z: float, clon: float, clat: float, detail_fade: float) -> float:
	var ll := lonlat_of(x, z, clon, clat)
	return height_ll(ll.x, ll.y, detail_fade)


## 两点间大圆距离（米）
static func distance_m(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
	var p1 := deg_to_rad(lat1)
	var p2 := deg_to_rad(lat2)
	var dp := deg_to_rad(lat2 - lat1)
	var dl := deg_to_rad(lon2 - lon1)
	var a := sin(dp * 0.5) * sin(dp * 0.5) + cos(p1) * cos(p2) * sin(dl * 0.5) * sin(dl * 0.5)
	return 6371000.0 * 2.0 * atan2(sqrt(a), sqrt(maxf(1.0 - a, 0.0)))


# =====================================================================
#  地貌分类
# =====================================================================
## 只用现有数据（纬度、海拔、低频湿度噪声）做的近似分类。
## 后续接入真实气候/降水/植被数据时替换本函数即可，调用方不用改。
## 温度代理：基准 28℃，纬度递减，海拔每千米约 -6.2℃
static func temp_at(lon: float, lat: float, h: float) -> float:
	var tn := (_vnoise(lon * 0.12, lat * 0.12, 4242) - 0.5) * 7.0
	return 28.0 - 0.42 * absf(lat) - 0.0062 * maxf(h, 0.0) + tn


## 湿度代理：低频噪声 + 副热带干旱带（撒哈拉/阿拉伯/澳洲中部）
## 季风区湿润加成：这些地方在 10-40 度依然多雨，不能被副高判成沙漠
## 每个矩形给出 [lon0, lon1, lat0, lat1]，返回 0..1 的接近程度
const ARID_BOXES := [
	[74.0, 92.0, 36.0, 42.0],     # 塔克拉玛干
	[88.0, 112.0, 40.0, 48.0],    # 戈壁
	[40.0, 66.0, 25.0, 38.0],     # 伊朗高原
	[55.0, 70.0, 36.0, 45.0],     # 卡拉库姆
	[-72.0, -68.0, -28.0, -18.0], # 阿塔卡马
	[-72.0, -66.0, -50.0, -40.0], # 巴塔哥尼亚
	[18.0, 26.0, -30.0, -22.0],   # 卡拉哈里
	[120.0, 142.0, -30.0, -20.0], # 澳洲中部
]

const MONSOON_BOXES := [
	[100.0, 128.0, 8.0, 42.0],     # 东亚（中国东南、日本）
	[65.0, 100.0, 5.0, 35.0],      # 南亚（印度季风，含恒河平原）
	[-100.0, -72.0, 24.0, 40.0],   # 美国东南
	[-75.0, -32.0, -35.0, 5.0],    # 南美（亚马逊—巴西高原）
	[143.0, 156.0, -40.0, -12.0],  # 澳洲东岸
	[22.0, 42.0, -35.0, -5.0],     # 非洲东南
	[95.0, 112.0, 4.0, 24.0],      # 中南半岛
	[96.0, 106.0, 19.0, 30.0],     # 中国西南（云南、川西）
]


static func _monsoon(lon: float, lat: float) -> float:
	var best := 0.0
	# 抖动噪声与盒子无关，算一次即可（原先在循环里算了 8 次）
	var wob := _fbm(lon * 1.5 + 5.0, lat * 1.5, 9191, 2) * 0.24
	for b in MONSOON_BOXES:
		var cx: float = (b[0] + b[1]) * 0.5
		var cy: float = (b[2] + b[3]) * 0.5
		var hx: float = (b[1] - b[0]) * 0.5
		var hy: float = (b[3] - b[2]) * 0.5
		var dx: float = absf(lon - cx) / hx
		var dy: float = absf(lat - cy) / hy
		var d: float = maxf(dx, dy) + wob
		if d < 1.0:
			best = maxf(best, 1.0 - smoothstep(0.30, 1.0, d))
	return best


static func moist_at(lon: float, lat: float) -> float:
	var m := _vnoise(lon * 0.42 + 100.0, lat * 0.42 - 30.0, 2027) * 0.5 + 0.5
	var belt := clampf(1.0 - absf(absf(lat) - 25.0) / 13.0, 0.0, 1.0)
	var dyn := m * (1.0 - 0.78 * belt)
	# 季风区：把湿度抬回 0.45 以上，避免被判成荒漠
	var mon := _monsoon(lon, lat)
	var abslat := absf(lat)
	if mon > 0.0:
		# 季风区：越靠近赤道越湿（华北 0.44 干草原，越南/印度 0.65+ 湿润）
		var wet := 0.34 + 0.34 * mon + 0.45 * mon * clampf(1.0 - abslat / 45.0, 0.0, 1.0)
		dyn = maxf(dyn, wet)
	# 赤道多雨带：低纬低地本来就湿（雨林），别被判成干草原
	if abslat < 10.0:
		dyn = maxf(dyn, 0.92 - abslat * 0.02)
	# 大陆内部沙漠（塔克拉玛干、戈壁、伊朗、卡拉库姆、阿塔卡马、巴塔哥尼亚、卡拉哈里、澳洲中部）
	# 抖动噪声与盒子无关，循环外算一次（原来每个盒子算一遍，8 倍浪费）
	var wob2 := _fbm(lon * 1.5, lat * 1.5, 8181, 2) * 0.26
	for b in ARID_BOXES:
		var cx2: float = (b[0] + b[1]) * 0.5
		var cy2: float = (b[2] + b[3]) * 0.5
		var hx2: float = (b[1] - b[0]) * 0.5
		var hy2: float = (b[3] - b[2]) * 0.5
		var d2: float = maxf(absf(lon - cx2) / hx2, absf(lat - cy2) / hy2) + wob2
		var w2: float = 1.0 - smoothstep(0.30, 1.0, d2)
		if w2 > 0.0:
			dyn = lerpf(dyn, minf(dyn, 0.14), w2)
	return clampf(dyn, 0.0, 1.0)


static func biome_at(lon: float, lat: float, h: float) -> int:
	if h < -8.0:
		return B_OCEAN
	var alat := absf(lat)
	if alat > 73.0 and h < 500.0:
		return B_ICE
	var snowline := 5800.0 - maxf(alat - 30.0, 0.0) * 110.0
	if h > snowline:
		return B_SNOW
	var t := temp_at(lon, lat, h)
	if h > 3400.0 and t < 6.0:
		return B_ROCK
	var m := moist_at(lon, lat)
	var tb := clampi(int(floor((t + 12.0) / 6.0)), 0, 8)
	var mb := clampi(int(floor(m * 5.0)), 0, 4)
	var idx := tb * 5 + mb
	if h > 1200.0:
		idx += 45
	return idx


## 解出 (温度带, 湿度带)
static func _bands(b: int) -> Vector2i:
	if b >= B_LAND_MAX:
		return Vector2i(-1, -1)
	var highland := b >= 45
	var k := b - 45 if highland else b
	return Vector2i(int(k / 5), k % 5)


static func biome_name(b: int) -> String:
	match b:
		B_OCEAN:
			return "海洋"
		B_ICE:
			return "冰盖"
		B_SNOW:
			return "雪线以上"
		B_ROCK:
			return "高山裸岩"
	var bd := _bands(b)
	if bd.x < 0:
		return "未知"
	var nm: String = TEMP_NAMES[bd.x] + MOIST_NAMES[bd.y]
	if b >= 45:
		nm += "（高地）"
	return nm


static func biome_color(b: int) -> Color:
	match b:
		B_OCEAN:
			return Color(0.09, 0.17, 0.25)
		B_ICE:
			return Color(0.91, 0.94, 0.96)
		B_SNOW:
			return Color(0.92, 0.93, 0.94)
		B_ROCK:
			return Color(0.49, 0.46, 0.41)
	var bd := _bands(b)
	if bd.x < 0:
		return Color(0.3, 0.3, 0.3)
	var t01 := float(bd.x) / 8.0
	var m01 := float(bd.y) / 4.0
	var dry := Color(0.60, 0.55, 0.38)
	var wet := Color(0.19, 0.32, 0.15)
	var c := dry.lerp(wet, pow(m01, 0.85))
	var cold := clampf(1.0 - t01 * 1.7, 0.0, 1.0)
	c = c.lerp(Color(0.46, 0.48, 0.42), cold * 0.42)
	if b >= 45:
		c = c.lerp(Color(0.40, 0.38, 0.33), 0.22)
	var j := (0.93 + 0.14 * _vnoise(float(b) * 3.1, float(b) * 7.7, 88)) * 0.84
	return Color(clampf(c.r * j, 0.0, 1.0), clampf(c.g * j, 0.0, 1.0), clampf(c.b * j, 0.0, 1.0))


static func biome_map_color(b: int) -> Color:
	var c := biome_color(b)
	var lum := c.r * 0.35 + c.g * 0.45 + c.b * 0.20
	var paper := Color(lum + 0.16, lum * 0.92 + 0.11, lum * 0.72 + 0.04)
	return c.lerp(paper, 0.55)


## 植被密度权重（0..1.2）
static func tree_density(b: int) -> float:
	if b >= B_LAND_MAX:
		return 0.0
	var bd := _bands(b)
	var t01 := float(bd.x) / 8.0
	var m01 := float(bd.y) / 4.0
	var d := clampf((m01 - 0.22) * 1.75, 0.0, 1.2)
	d *= 1.0 - clampf((t01 - 0.72) * 1.4, 0.0, 1.0) * 0.35
	if b >= 45:
		d *= 0.45
	return d


## 针叶还是阔叶：冷带 / 高地用针叶
static func is_conifer(b: int) -> bool:
	if b >= B_LAND_MAX:
		return false
	var bd := _bands(b)
	return bd.x <= 2 or b >= 45


# =====================================================================
#  世界地图烘焙（1024×512）：底图 + 山体特征 + 地貌配色 + 地势阴影
# =====================================================================
static func bake_map(w: int, hgt: int) -> Array:
	ensure_loaded()
	if _mask.is_empty():
		_load_mask()
	var n := w * hgt
	if _dem.is_empty():
		return []

	var gw := _gw
	var gh := _gh
	var lon_step := 360.0 / float(w)
	var lat_step := 180.0 / float(hgt)

	# 列索引 / 行索引只算一次
	var cols := PackedInt32Array()
	cols.resize(w)
	for x in w:
		var lon := -180.0 + (float(x) + 0.5) * lon_step
		cols[x] = clampi(int((lon + 180.0) / 360.0 * float(gw)), 0, gw - 1) * 2

	var rows := PackedInt32Array()
	var lats := PackedFloat32Array()
	rows.resize(hgt)
	lats.resize(hgt)
	for y in hgt:
		var lat := 90.0 - (float(y) + 0.5) * lat_step
		lats[y] = lat
		var fy := (90.0 - lat) / 180.0 * float(gh)
		rows[y] = clampi(int(fy), 0, gh - 1) * gw * 2

	# ① 底图
	var heights := PackedFloat32Array()
	heights.resize(n)
	var dem := _dem
	var dem_size := dem.size()
	for y in hgt:
		var base: int = rows[y]
		var o: int = y * w
		for x in w:
			var i: int = base + cols[x]
			if i + 1 >= dem_size:
				continue
			var raw := float(dem[i]) + float(dem[i + 1]) * 256.0
			heights[o + x] = raw / 65535.0 * (DEM_MAX - DEM_MIN) + DEM_MIN

	# ①.5 近场补丁（只影响补丁覆盖的几十个像素，代价可忽略）
	if _ov_ready:
		var ox0 := int(floor((_ov_lon0 + 180.0) / lon_step))
		var ox1 := int(ceil((_ov_lon1 + 180.0) / lon_step))
		var oy0 := clampi(int(floor((90.0 - _ov_lat0) / lat_step)), 0, hgt - 1)
		var oy1 := clampi(int(ceil((90.0 - _ov_lat1) / lat_step)), 0, hgt - 1)
		for oy in range(oy0, oy1 + 1):
			var olat := lats[oy]
			for oxc in range(ox0, ox1 + 1):
				var oxm := ((oxc % w) + w) % w
				var olon := -180.0 + (float(oxm) + 0.5) * lon_step
				var ow := overlay_weight(olon, olat)
				if ow > 0.0:
					var oidx := oy * w + oxm
					heights[oidx] = lerpf(heights[oidx], overlay_at(olon, olat), ow)

	# ② 山体特征：只遍历每条山脉自己的包围盒，代价很小
	for fi in _fa.size():
		var f: PackedFloat64Array = _fa[fi]
		var seed: int = _fseed[fi]
		var flon: float = f[0]
		var flat: float = f[1]
		var cosl: float = f[2]
		var rad: float = sqrt(f[5] * f[5] + f[6] * f[6])
		var dlat := rad / 110.54
		var dlon := rad / (111.32 * maxf(cosl, 0.05))
		var y0 := clampi(int(floor((90.0 - (flat + dlat)) / lat_step)), 0, hgt - 1)
		var y1 := clampi(int(ceil((90.0 - (flat - dlat)) / lat_step)), 0, hgt - 1)
		var x0 := int(floor((flon - dlon + 180.0) / lon_step))
		var x1 := int(ceil((flon + dlon + 180.0) / lon_step))
		for y in range(y0, y1 + 1):
			var lat := lats[y]
			var o := y * w
			for xc in range(x0, x1 + 1):
				var xm := ((xc % w) + w) % w
				var lon := -180.0 + (float(xm) + 0.5) * lon_step
				var idx := o + xm
				var hh := heights[idx]
				var nv := _raise_packed(lon, lat, hh, f, seed)
				if nv > hh:
					heights[idx] = nv

	var sea_c := biome_map_color(B_OCEAN)
	var sea_lum := sea_c.r * 0.35 + sea_c.g * 0.45 + sea_c.b * 0.20
	var sea_paper := Color(sea_lum * 1.00 + 0.16, sea_lum * 0.92 + 0.11, sea_lum * 0.72 + 0.04)
	sea_c = sea_c.lerp(sea_paper, 0.55)
	var sea_rgb := Vector3i(int(sea_c.r * 255.0), int(sea_c.g * 255.0), int(sea_c.b * 255.0))

	# ③ 配色（1/4 分辨率，地貌是大色块，放到全分辨率算只是浪费）+ 地势阴影（全分辨率）
	var cw := maxi(w / 2, 1)
	var ch := maxi(hgt / 2, 1)
	var colbuf := PackedByteArray()
	colbuf.resize(cw * ch * 3)
	for cy in ch:
		var clat := 90.0 - (float(cy) + 0.5) / float(ch) * 180.0
		for cx in cw:
			var clon := -180.0 + (float(cx) + 0.5) / float(cw) * 360.0
			# 高度直接取全分辨率结果，别再算一遍山体特征
			var hsrc: float = heights[mini(cy * 2, hgt - 1) * w + mini(cx * 2, w - 1)]
			var bid := B_OCEAN if is_water(clon, clat) else biome_at(clon, clat, hsrc)
			var c := biome_map_color(bid)
			var lum := c.r * 0.35 + c.g * 0.45 + c.b * 0.20
			var paper := Color(lum * 1.00 + 0.16, lum * 0.92 + 0.11, lum * 0.72 + 0.04)
			c = c.lerp(paper, 0.55)
			var ci := (cy * cw + cx) * 3
			colbuf[ci] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			colbuf[ci + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			colbuf[ci + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)

	var sb := PackedByteArray()
	sb.resize(n)
	for y in hgt:
		var lat := lats[y]
		var km_x := 40075.0 * maxf(cos(deg_to_rad(lat)), 0.02) / float(w)
		var km_y := 20004.0 / float(hgt)
		var o := y * w
		var ym := maxi(y - 1, 0) * w
		var yp := mini(y + 1, hgt - 1) * w
		for x in w:
			var idx := o + x
			var hxm := heights[o + (x - 1 + w) % w]
			var hxp := heights[o + (x + 1) % w]
			var sx := (hxp - hxm) * 0.5 / km_x
			var sy := (heights[yp + x] - heights[ym + x]) * 0.5 / km_y
			var shade := 0.60 - (sx * 0.60 + sy * 0.80) * 0.0032
			shade = clampf(shade, 0.22, 1.0)
			sb[idx] = int(shade * 255.0)


	var img := Image.create_from_data(cw, ch, false, Image.FORMAT_RGB8, colbuf)
	var sh := Image.create_from_data(w, hgt, false, Image.FORMAT_L8, sb)
	return [img, sh, heights]


# =====================================================================
#  验收用：山体统计
# =====================================================================
## 在一条山系自己的“走向矩形”内采样，返回
##   底图峰顶 / 该山系抬升后的峰顶 / 山脚（两侧山麓平均）/ 峰顶坐标
## 只统计这条山系自己的作用范围，不会被相邻山系（如横断山）干扰。
static func feature_stats(nm: String) -> Dictionary:
	ensure_loaded()
	for f in _features:
		if String(f["name"]) != nm:
			continue
		var flon := float(f["lon"])
		var flat := float(f["lat"])
		var halflen := float(f["halflen"])
		var halfwid := float(f["halfwid"])
		var su := float(f["su"])
		var cu := float(f["cu"])
		var peak_h := float(f["peak"])
		var foot_h := float(f["foot"])
		var shape := float(f["shape"])
		var grain := float(f["grain"])
		var seed := int(f["seed"])
		var pu := float(f["pu"])
		var pv := float(f["pv"])
		var cosl := maxf(cos(deg_to_rad(flat)), 0.05)
		# 真实峰顶坐标
		var plon := flon + (pu * su + pv * cu) / (111.32 * cosl)
		var plat := flat + (pu * cu - pv * su) / 110.54

		# 峰顶附近 ±0.15°（约 15km）扫 31×31
		var pdem := -99999.0
		var pfin := -99999.0
		var blon := plon
		var blat := plat
		for iy in 31:
			for ix in 31:
				var lon := plon - 0.15 + 0.30 * float(ix) / 30.0
				var lat := plat - 0.15 + 0.30 * float(iy) / 30.0
				var hd := dem_at(lon, lat)
				pdem = maxf(pdem, hd)
				var hf := _raise(lon, lat, hd, flon, flat, cosl, peak_h, foot_h,
						halflen, halfwid, su, cu, shape, grain, seed, pu, pv)
				if hf > pfin:
					pfin = hf
					blon = lon
					blat = lat

		# 山脚：山体两侧 |v| = halfwid 一线的平均
		var foot_sum := 0.0
		var foot_n := 0
		for iu in 21:
			for side in [-1.0, 1.0]:
				var u := -halflen * 0.6 + 1.2 * halflen * float(iu) / 20.0
				var v: float = side * halfwid
				var dx := u * su + v * cu
				var dy := u * cu - v * su
				var lon := flon + dx / (111.32 * cosl)
				var lat := flat + dy / 110.54
				foot_sum += _raise(lon, lat, dem_at(lon, lat), flon, flat, cosl,
						peak_h, foot_h, halflen, halfwid, su, cu, shape, grain, seed, pu, pv)
				foot_n += 1
		return {
			"name": nm, "dem_peak": pdem, "peak": pfin,
			"foot": foot_sum / maxf(float(foot_n), 1.0),
			"lon": blon, "lat": blat,
		}
	return {}
