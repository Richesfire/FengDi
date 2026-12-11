extends SceneTree
## 河深切面探针（只读）：把 height_ll 拆成各项打印出来，定位是谁造出的深沟。
## 用法：godot --headless --path game --script res://tools/river_probe.gd

func _init() -> void:
	var TG = load("res://scripts/world/terrain_gen.gd")
	var RS = load("res://scripts/world/river_surface.gd")
	TG.ensure_loaded()
	RS.ensure_loaded()
	RS.load_levels()
	print("[剖面] 中心 104.65,26.67，沿纬线每 100 m 一行（±1 km）")
	print("[剖面] lon        dem      macro    carve   disp    height   water   切深")
	var lat := 26.67
	var dlon := 0.001 / (111.320 * cos(deg_to_rad(lat)))   # 经度方向 100 m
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
	quit()
