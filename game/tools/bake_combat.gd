extends "res://tools/bake_refined.gd"
## 与 export_combat.py 配套。复用已有的人物骨架和网格导入方式，无须重烘原有剑招。
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not data is Dictionary or not data.has("sha256"):
		quit(2)
		return
	var product: Resource
	var file := ""
	if data.has("mesh"):
		var mesh := _model("w_crossbow_t1", data.mesh)
		_check(mesh.get_aabb().size.x > 0.75 and mesh.get_aabb().size.y > 0.85, "弩臂尺寸")
		file = "w_crossbow_t1.res"
		product = mesh
		if data.has("unstrung"):
			var frame := _model("fd_crossbow_frame", data.unstrung)
			frame.set_meta("source_sha256", data.sha256)
			frame.set_meta("source_file", data.source)
			_check(ResourceSaver.save(frame, args[1].path_join("fd_crossbow_frame.res"), ResourceSaver.FLAG_COMPRESS) == OK, "弩身")
	else:
		var library := AnimationLibrary.new()
		var base := BASE.instantiate()
		var sk := base.get_node("ren/Skeleton3D") as Skeleton3D
		_check(data.bones.size() == sk.get_bone_count(), "骨架不一致")
		for bone in data.bones:
			_check(sk.find_bone(bone) >= 0, bone)
		base.free()
		for label: String in data.clips:
			var frames: Array = data.clips[label]
			_check(frames.size() >= 2, label)
			var anim := _make(label, data.bones, frames, data.fps)
			_check(library.add_animation(label, anim) == OK, label)
		file = "ias_combat.res"
		product = library
	product.set_meta("source_sha256", data.sha256)
	product.set_meta("source_file", data.source)
	if _errors == 0:
		_check(ResourceSaver.save(product, args[1].path_join(file), ResourceSaver.FLAG_COMPRESS) == OK, file)
	print("[战斗资源] ", file, " 错误 ", _errors)
	quit(0 if _errors == 0 else 1)
