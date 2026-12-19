extends SceneTree
## 咸阳城几何审计：院落重叠 / 跨坊墙 / 压路 / 越界
const TG := preload("res://scripts/terrain/terrain_gen.gd")

func _init() -> void:
	TG.ensure_loaded()
	var half := 1500.0
	var lon := 108.71
	var lat := 34.33
	var h: float = TG.height_ll(lon, lat, 0.0)
	var kit = load("res://scripts/settlements/city_kit2.gd").new()
	root.add_child(kit)
	var city := {"name": "咸阳", "kind": "都", "lon": lon, "lat": lat, "id": "audit"}
	kit.build(city, 0.0, 0.0, half, h)
	var out: Dictionary = kit.audit_layout(half)
	print("[审计] 院落=%d 重叠=%d 跨坊墙=%d 压路=%d 越界=%d 坊压集市=%d"
			% [out["yards"], out["overlap"], out["ward_cross"], out["road_hit"], out["outside"], out["ward_fixed"]])
	print("[分布] 坊范围 min=%s max=%s 四象限(东南/西南/西北/东北)=%s 越墙=%d"
			% [out["ward_box"][0], out["ward_box"][1], out["quad"], out["ward_over_wall"]])
	var cov: Dictionary = kit.audit_coverage(half)
	print("[空地] 50m 空格 %d 个 ≈ %.0f m²；样本 %s" % [cov["empty_cells"], cov["area_m2"], cov["samples"]])
	var intr: Array = kit.audit_ward_intrude()
	print("[进坊建筑] %d 个" % intr.size())
	for b in intr:
		print("   ", b)
	var ring: Array = kit.audit_ring(half)
	print("[巡逻道建筑] %d 个" % ring.size())
	for b in ring:
		print("   ", b)
	var ov: Array = kit.audit_pair_overlap()
	print("[建筑互相重叠] %d 对" % ov.size())
	for b in ov:
		print("   ", b)
	var mix: Dictionary = kit.audit_zone_mix(half)
	for g in mix:
		var r: Dictionary = mix[g]
		print("[分类] %s  宫城=%d 集市=%d 坊内=%d 城墙带=%d 城外=%d" % [g, r["palace"], r["market"], r["ward"], r["wall"], r["outside"]])
		for smp in r["samples"]:
			print("     ", smp)
	var bad: Array = kit.audit_buildings(half)
	print("[压路建筑] %d 个" % bad.size())
	for b in bad:
		print("   ", b)
	for s in out["samples"]:
		print("   ", s)
	# 每种构件实际摆了多少
	var inst: Dictionary = kit.get("_inst")
	var used := {}
	for nm in inst.keys():
		var key := String(nm)
		if key.begins_with("__"):
			continue
		used[key] = (inst[nm] as Array).size()
	var names: Array = used.keys()
	names.sort_custom(func(a, b): return used[a] > used[b])
	print("构件使用（种类=%d）：" % names.size())
	for nm in names:
		print("   %-18s %d" % [nm, used[nm]])
	# 未使用的资产
	var placed := {}
	for nm in inst.keys():
		placed[String(nm).trim_suffix("@scale")] = true
	var mf := FileAccess.open("res://data/generated/city_assets.json", FileAccess.READ)
	if mf != null:
		var mj: Variant = JSON.parse_string(mf.get_as_text())
		mf.close()
		var unused: Array = []
		if typeof(mj) == TYPE_DICTIONARY:
			for f in mj.get("files", []):
				var n2 := String(f).trim_suffix("_lod1")
				if not placed.has(n2) and not unused.has(n2):
					unused.append(n2)
		print("未使用资产：", ", ".join(unused))
	quit()
