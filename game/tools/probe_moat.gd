extends SceneTree
## 量测护城河：沿 +x 剖面看下挖深度，检查南北门通道是否留空。
## 用法：godot --headless --path game --script res://tools/probe_moat.gd

const TG := preload("res://scripts/world/terrain_gen.gd")


func _init() -> void:
	TG.ensure_loaded()
	var f := FileAccess.open("res://data/generated/settlements.json", FileAccess.READ)
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var target := {}
	for s in js.get("settlements", []):
		if String(s.get("name", "")) == "咸阳":
			target = s
			break
	if target.is_empty():
		print("找不到咸阳")
		quit()
		return
	var lon := float(target["lon"])
	var lat := float(target["lat"])
	var half := 760.0
	var mdeg := 111320.0 * cos(deg_to_rad(lat))
	var h0: float = TG.height_ll(lon, lat, 0.0)
	print("咸阳 h=%.1f half=%.0f 内缘=%.0f" % [h0, half, half * 1.03])
	print("-- 沿 +x 剖面（城墙外皮 → 环带外）--")
	var inner := half * 1.03
	for i in 9:
		var d: float = inner - 2.0 + float(i) * 2.0
		var h: float = TG.height_ll(lon + d / mdeg, lat, 0.0)
		print("  d=%.0f  m  h=%.1f  下挖=%.2f" % [d, h, h0 - h])
	print("-- 沿 +z（南门方向，应留通道）--")
	for i in 9:
		var d: float = inner - 2.0 + float(i) * 2.0
		var h: float = TG.height_ll(lon, lat - d / 110540.0, 0.0)
		print("  d=%.0f  m  h=%.1f  下挖=%.2f" % [d, h, h0 - h])
	quit()
