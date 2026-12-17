extends SceneTree
## 读取 14 号源文件的一条左臂动作。背挂点也来自同一交接帧。
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var clip := Animation.new()
	clip.resource_name = "switch_shield"
	clip.length = (data.frames.size() - 1) / 24.0
	clip.step = 1.0 / 24.0
	clip.set_meta("source_sha256", data.sha256)
	clip.set_meta("source_file", data.source)
	clip.set_meta("contact", data.contact / 24.0)
	clip.set_meta("seat", Transform3D(Basis(_rotation(data.seat)), _position(data.seat)))
	var rig := preload("res://action/assets/models/character.glb").instantiate()
	var sk := rig.get_node("ren/Skeleton3D") as Skeleton3D
	for i in 5:
		var node := "ren/Skeleton3D:" + str(data.bones[i]) if i < 4 else "Shield"
		var q := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(q, NodePath(node))
		var p := -1
		if i == 4:
			p = clip.add_track(Animation.TYPE_POSITION_3D)
			clip.track_set_path(p, ^"Shield")
		var prev := Quaternion.IDENTITY
		for f in data.frames.size():
			var value: Array = data.frames[f][i]
			var turn := _rotation(value)
			var pos := _position(value)
			if prev.dot(turn) < 0.0:
				turn = -turn
			prev = turn
			clip.rotation_track_insert_key(q, f / 24.0, turn)
			if i == 4:
				clip.position_track_insert_key(p, f / 24.0, pos)
			elif pos.distance_to(sk.get_bone_rest(sk.find_bone(data.bones[i])).origin) > .001:
				push_error("左臂骨长或原点有变化：" + node)
				rig.free()
				quit(2)
				return
	rig.free()
	var err := ResourceSaver.save(clip, args[1], ResourceSaver.FLAG_COMPRESS)
	print("[盾] ", clip.resource_name, " 时长 ", clip.length, " 交接 ", clip.get_meta("contact"), " 轨道 ", clip.get_track_count(), " 写入 ", err)
	quit(err)


func _rotation(a: Array) -> Quaternion:
	return Quaternion(a[3], a[4], a[5], a[6]).normalized()


func _position(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
