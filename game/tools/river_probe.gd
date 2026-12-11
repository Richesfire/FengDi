extends SceneTree
## 河切取证探针（只读，不改数据）
## 用法：godot --headless --path game --script res://tools/river_probe.gd

func _init() -> void:
	var TG = load("res://scripts/world/terrain_gen.gd")
	var RS = load("res://scripts/world/river_surface.gd")
	TG.ensure_loaded()
	RS.ensure_loaded()
	var ok: bool = RS.load_levels()
	print("[探针] 水位缓存加载=%s 河段数=%d" % [str(ok), RS._segs.size()])

	# ① 用户报的那个点 + 一个平原对照点
	for p in [Vector2(104.65, 26.67), Vector2(114.30, 35.30)]:
		var h: float = TG.dem_at(p.x, p.y)
		var rp: Vector3 = RS.profile(p.x, p.y)
		if rp.z <= -900.0:
			print("[探针] 点(%.2f,%.2f) DEM=%.1f 无河（1 km 内无中心线）" % [p.x, p.y, h])
			continue
		var cut: float = h - rp.z
		print("[探针] 点(%.2f,%.2f) DEM=%.1f 水面=%.1f 差=%.1f m 距中心线=%.0f m 半宽=%.0f m"
				% [p.x, p.y, h, rp.z, cut, rp.x, rp.y])

	# ② 沿所有河段统计切深：>10 m / >20 m 的占比
	var n := 0
	var c10 := 0
	var c20 := 0
	var cneg := 0
	var mx := 0.0
	var mn := 0.0
	var sum := 0.0
	for s in RS._segs:
		var lon: float = (float(s[0]) + float(s[2])) * 0.5
		var lat: float = (float(s[1]) + float(s[3])) * 0.5
		var level: float = (float(s[5]) + float(s[6])) * 0.5
		if level <= -900.0:
			continue
		var h2: float = TG.dem_at(lon, lat)
		var d: float = h2 - level
		n += 1
		sum += d
		mx = maxf(mx, d)
		mn = minf(mn, d)
		if d > 10.0:
			c10 += 1
		if d > 20.0:
			c20 += 1
		if d < 0.0:
			cneg += 1
	if n > 0:
		print("[探针] 河段 %d 段：切深>10m %d (%.1f%%)，>20m %d (%.1f%%)，水面高于地形 %d (%.1f%%)"
				% [n, c10, 100.0 * c10 / n, c20, 100.0 * c20 / n, cneg, 100.0 * cneg / n])
		print("[探针] 切深 平均 %.1f m，最大 %.1f m，最小 %.1f m" % [sum / n, mx, mn])
	quit()
