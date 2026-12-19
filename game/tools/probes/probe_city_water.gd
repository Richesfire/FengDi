extends SceneTree

const GP := preload("res://scripts/core/game_paths.gd")
## 量测：定居点（都/城）footprint 内是否压到水面 / 低于海平面。
## 用法：godot --headless --path game --script res://tools/probes/probe_city_water.gd

const TG := preload("res://scripts/terrain/terrain_gen.gd")


func _init() -> void:
	TG.ensure_loaded()
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var rows: Array = js.get("settlements", [])
	var bad: Array = []
	var total := 0
	for s in rows:
		var kind := String(s.get("kind", ""))
		if kind != "都" and kind != "城":
			continue
		total += 1
		var lon := float(s.get("lon", 0.0))
		var lat := float(s.get("lat", 0.0))
		var half := 760.0 if kind == "都" else 420.0
		var mdeg := 111320.0 * cos(deg_to_rad(lat))
		var water_hits := 0
		var low_hits := 0
		var min_h := 1e9
		var max_h := -1e9
		for i in 5:
			for j in 5:
				var qx: float = (float(i) - 2.0) * 0.48 * half
				var qz: float = (float(j) - 2.0) * 0.48 * half
				var qlon: float = lon + qx / mdeg
				var qlat: float = lat - qz / 110540.0
				if TG.is_water(qlon, qlat):
					water_hits += 1
				var h: float = TG.height_ll(qlon, qlat, 0.0)
				min_h = minf(min_h, h)
				max_h = maxf(max_h, h)
				if h < 1.0:
					low_hits += 1
		if water_hits > 0 or low_hits > 0:
			bad.append({"name": String(s.get("name", "")), "kind": kind,
					"water": water_hits, "low": low_hits, "min": min_h, "max": max_h})
	print("======== 城址压水量测（%d 座）========" % total)
	bad.sort_custom(func(a, b): return a["water"] + a["low"] > b["water"] + b["low"])
	for b in bad:
		print("  %-10s %s  水面点 %d/25  低于1m %d/25  地形 %.1f..%.1f m"
				% [b["name"], b["kind"], b["water"], b["low"], b["min"], b["max"]])
	print("有问题的城址: %d / %d" % [bad.size(), total])
	quit()
