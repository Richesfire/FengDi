extends SceneTree
## 咸阳城几何审计：院落重叠 / 跨坊墙 / 压路 / 越界
const TG := preload("res://scripts/world/terrain_gen.gd")

func _init() -> void:
	TG.ensure_loaded()
	var half := 1500.0
	var lon := 108.71
	var lat := 34.33
	var h: float = TG.height_ll(lon, lat, 0.0)
	var kit = load("res://scripts/world/city_kit2.gd").new()
	root.add_child(kit)
	var city := {"name": "咸阳", "kind": "都", "lon": lon, "lat": lat, "id": "audit"}
	kit.build(city, 0.0, 0.0, half, h)
	var out: Dictionary = kit.audit_layout(half)
	print("[审计] 院落=%d 重叠=%d 跨坊墙=%d 压路=%d 越界=%d 坊压集市=%d"
			% [out["yards"], out["overlap"], out["ward_cross"], out["road_hit"], out["outside"], out["ward_fixed"]])
	for s in out["samples"]:
		print("   ", s)
	quit()
