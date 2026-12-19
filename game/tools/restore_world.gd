extends SceneTree

func _initialize() -> void:
	quit(0 if preload("res://scripts/core/world_package.gd").restore() else 1)
