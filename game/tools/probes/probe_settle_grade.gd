extends SceneTree

const GP := preload("res://scripts/core/game_paths.gd")
## 量测：定居点（都/城）城台高度 vs 压平后的地形高度。
## 用法：godot --headless --path game --script res://tools/probes/probe_settle_grade.gd
##
## 输出每座城的：城台高 h、footprint 内地形 min/max、平台四角地形与城台的高差、
## 旧算法会需要的裙墙高度（h - h_min + 0.8，封顶 3）。

const TG := preload("res://scripts/terrain/terrain_gen.gd")


func _init() -> void:
	TG.ensure_loaded()
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if f == null:
		print("打不开 settlements.json")
		quit()
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var rows: Array = []
	if typeof(js) == TYPE_DICTIONARY:
		rows = js.get("settlements", [])
	var worst: Array = []
	var total := 0
	for s in rows:
		var kind := String(s.get("kind", ""))
		if kind != "都" and kind != "城":
			continue
		var lon := float(s.get("lon", 0.0))
		var lat := float(s.get("lat", 0.0))
		var half := 760.0 if kind == "都" else 420.0
		var mdeg_lon := 111320.0 * cos(deg_to_rad(lat))
		var h := TG.height_ll(lon, lat, 0.0)
		var h_min := h
		var h_max := h
		for i in 5:
			for j in 5:
				var qx := (float(i) - 2.0) * 0.5 * half
				var qz := (float(j) - 2.0) * 0.5 * half
				var qh := TG.height_ll(lon + qx / mdeg_lon, lat - qz / 110540.0, 0.0)
				h_max = maxf(h_max, qh)
				h_min = minf(h_min, qh)
		var h_plat := maxf(h, h_max + 0.2)
		var skirt := clampf(h_plat - h_min + 0.8, 0.0, 3.0)
		# 平台四角与地形的高差（正值=地形高于台面，会顶出来）
		var worst_corner := 0.0
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var cx: float = sx * half * 1.01
				var cz: float = sz * half * 1.01
				var gh := TG.height_ll(lon + cx / mdeg_lon, lat - cz / 110540.0, 0.0)
				worst_corner = maxf(worst_corner, gh - h_plat)
		total += 1
		worst.append({"name": String(s.get("name", "")), "kind": kind,
				"skirt": skirt, "corner": worst_corner,
				"rise": h_max - h_min, "h": h_plat})
	print("======== 定居点地形平整量测（%d 座）========" % total)
	worst.sort_custom(func(a, b): return a["skirt"] > b["skirt"])
	var bad := 0
	for w in worst:
		var flag := ""
		if w["skirt"] > 3.5 or w["corner"] > 0.6:
			bad += 1
			flag = "  <== 超差"
		print("  %-8s %s  台面 %.1f m  内高差 %.2f m  裙墙 %.2f m  角部顶出 %.2f m%s"
				% [w["name"], w["kind"], w["h"], w["rise"], w["skirt"], w["corner"], flag])
		if w["skirt"] < 1.0 and w["corner"] <= 0.6 and bad >= 0:
			pass
	print("超差座数: %d / %d" % [bad, total])
	quit()
