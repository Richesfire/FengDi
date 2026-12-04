extends SceneTree
const GP := preload("res://scripts/core/game_paths.gd")
func _init() -> void:
	print("[路径] data_root=", GP.data_root())
	for rel in ["raw/dem2k.bin", "generated/settlements.json", "textures/ground_atlas.png"]:
		var p := GP.d(rel)
		print("  ", rel, " -> ", p, "  存在=", FileAccess.file_exists(p))
	quit()
