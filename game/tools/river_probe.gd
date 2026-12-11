extends SceneTree
## 河深切面探针（只读）：把 height_ll 拆成各项打印出来 + 两条不变量校验。
## 用法：godot --headless --path game --script res://tools/river_probe.gd

func _init() -> void:
	var TG = load("res://scripts/world/terrain_gen.gd")
	var RS = load("res://scripts/world/river_surface.gd")
	TG.ensure_loaded()
	RS.ensure_loaded()
	RS.load_levels()

	# ① 切面：104.65,26.67 沿纬线 ±1 km，每 100 m 一行
	print("[剖面] lon        dem      macro    carve   disp    height   water   切深")
	var lat := 26.67
	var dlon := 0.001 / (111.320 * cos(deg_to_rad(lat)))
	for k in range(-10, 11):
		var lon: float = 104.65 + dlon * float(k)
		var dem: float = TG.dem_at(lon, lat)
		var macro: float = TG.macro_height(lon, lat)
		var carve: float = TG._carve_at(lon, lat)
		var hl: float = TG.height_ll(lon, lat, 24.0)
		var df: float = TG.detail_fine(lon, lat, dem)
		var rp: Vector3 = RS.profile(lon, lat)
		var water: float = rp.z if rp.z > -900.0 else 0.0
		var cut: float = dem - water if water > 0.0 else 0.0
		print("[剖面] %.5f  %7.1f  %7.1f  %5.1f  %6.1f  %7.1f  %7.1f  %6.1f"
				% [lon, dem, macro, carve, df, hl, water, cut])

	# ② 不变量校验（全线）
	#   A. 水面 <= height_ll - 1（否则该段异常，水会没过地面）
	#   B. 相邻段（同一行河、坐标连续）水面高差 <= 2 m / 100 m
	var bad_a := 0
	var bad_b := 0
	var segs: Array = RS._segs
	var worst_b := 0.0
	for i in segs.size():
		var s: PackedFloat32Array = segs[i]
		if s[5] < -900.0:
			continue
		var h0: float = TG.height_ll(float(s[0]), float(s[1]), 24.0)
		if s[5] > h0 - 1.0:
			bad_a += 1
		if i > 0:
			var p: PackedFloat32Array = segs[i - 1]
			if p[5] > -900.0:
				var gap := maxf(absf(p[2] - s[0]), absf(p[3] - s[1]))
				var dlen := maxf(absf(s[2] - s[0]), absf(s[3] - s[1]))
				if gap <= 0.01 and dlen > 1e-6:
					# 段长（米）→ 折算每 100 m 的高差
					var dm := dlen * 111320.0 * cos(deg_to_rad(float(s[1])))
					var dh := absf(s[5] - p[5]) / maxf(dm, 1.0) * 100.0
					worst_b = maxf(worst_b, dh)
					if dh > 2.0:
						bad_b += 1
						if bad_b <= 5:
							print("[校验B] 跳变 %.1f m/100m @ (%.4f,%.4f)" % [dh, s[0], s[1]])
	print("[校验A] 水面高于 height_ll-1 的段：%d / %d" % [bad_a, segs.size()])
	print("[校验B] 相邻高差 >2m/100m 的段：%d（最坏 %.1f m/100m）" % [bad_b, worst_b])
	quit()
