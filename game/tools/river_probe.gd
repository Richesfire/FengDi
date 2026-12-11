extends SceneTree
## 河深切面探针（只读）：分段剖面 + 两条不变量校验。
## 用法：godot --headless --path game --script res://tools/river_probe.gd

func _init() -> void:
	var TG = load("res://scripts/world/terrain_gen.gd")
	var RS = load("res://scripts/world/river_surface.gd")
	TG.ensure_loaded()
	RS.ensure_loaded()
	RS.load_levels()
	var segs: Array = RS._segs
	print("[段数] 细分后总段数 %d" % segs.size())

	# ① 切面：104.65,26.67 沿纬线 ±1 km
	print("[剖面] lon        dem      water    切深")
	var lat := 26.67
	var dlon := 0.001 / (111.320 * cos(deg_to_rad(lat)))
	for k in range(-10, 11, 2):
		var lon: float = 104.65 + dlon * float(k)
		var dem: float = TG.dem_at(lon, lat)
		var rp: Vector3 = RS.profile(lon, lat)
		var water: float = rp.z if rp.z > -900.0 else 0.0
		print("[剖面] %.5f  %7.1f  %7.1f  %6.1f" % [lon, dem, water, dem - water])

	# ② 校验 A：水面 <= dem_at - 0.5
	var bad_a := 0
	for s in segs:
		var f: PackedFloat32Array = s
		if f[5] < -900.0:
			continue
		if f[5] > TG.dem_at(float(f[0]), float(f[1])) - 0.5:
			bad_a += 1
	print("[校验A] 水面高于 dem_at-0.5 的段：%d / %d" % [bad_a, segs.size()])

	# ③ 校验 B：水面坡度 <= 1.5 × DEM 坡度 + 1 m/100m
	var bad_b := 0
	var worst: Array = []      # [比值超额, lon, lat, 水面坡度, DEM 坡度]
	for i in range(1, segs.size()):
		var p: PackedFloat32Array = segs[i - 1]
		var c: PackedFloat32Array = segs[i]
		if p[5] < -900.0 or c[5] < -900.0:
			continue
		if maxf(absf(p[2] - c[0]), absf(p[3] - c[1])) > 0.01:
			continue
		var dm := maxf(absf(c[2] - c[0]), absf(c[3] - c[1])) * 111320.0 * cos(deg_to_rad(float(c[1])))
		if dm < 1.0:
			continue
		var w_slope := absf(c[5] - p[5]) / dm * 100.0
		var d0 := TG.dem_at(float(p[0]), float(p[1]))
		var d1 := TG.dem_at(float(c[0]), float(c[1]))
		var d_slope := absf(d1 - d0) / dm * 100.0
		var limit := 1.5 * d_slope + 1.0
		if w_slope > limit:
			bad_b += 1
			worst.append([w_slope - limit, float(c[0]), float(c[1]), w_slope, d_slope])
	worst.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	print("[校验B] 水面坡度超标的段：%d / %d" % [bad_b, segs.size()])
	for i in mini(10, worst.size()):
		var w: Array = worst[i]
		print("[校验B] 最坏%d (%.4f,%.4f) 水面 %.1f m/100m  DEM %.1f m/100m 超额 %.1f"
				% [i + 1, float(w[1]), float(w[2]), float(w[3]), float(w[4]), float(w[0])])
	quit()
