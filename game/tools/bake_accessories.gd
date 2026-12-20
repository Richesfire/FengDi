extends "res://tools/bake_refined.gd"
## 与兵器共用顶点色与法线约定。只在重导美术时运行。
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	for id: String in ["javelin_case", "quiver_rear_ties", "quiver_side_ties", "parcel_linen"]:
		var model := _model(id, source[id])
		var box := model.get_aabb()
		_check(box.has_volume() and box.size.length()<2.0 and box.size.length()>.05, id+" 尺寸异常")
		model.resource_name = id
		print(id, " ", box, " triangles ", source[id].triangles.size())
		_check(ResourceSaver.save(model, args[1].path_join(id+".res"), ResourceSaver.FLAG_COMPRESS)==OK, id)
	if _errors == 0:
		print("[carry] PASS")
	quit(1 if _errors else 0)
