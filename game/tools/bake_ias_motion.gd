extends SceneTree
## 由 tools/export_ias_motion.py 的临时文件烘焙。主角继续使用已有的角色和骨骼树。
const CHARACTER := preload("res://action/assets/models/character.glb")
const OUT := "res://action/animations/"
var _errors := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var pole: bool = data.get("library", "") == "pole"
	if pole and (not data.visuals.is_empty() or not data.clips.has("fd_pole_idle_weapon")):
		push_error("长杆动作库缺待机或混入挂件")
		quit(1)
		return
	var base := CHARACTER.instantiate()
	var sk := base.get_node("ren/Skeleton3D") as Skeleton3D
	if sk.get_bone_count() != data.bones.size():
		_errors += 1
	var pos_error := 0.0
	var rot_error := 0.0
	for i in data.bones.size():
		var idx := sk.find_bone(data.bones[i])
		if idx < 0:
			_errors += 1
			continue
		var rest := sk.get_bone_rest(idx)
		pos_error = maxf(pos_error, rest.origin.distance_to(_pos(data.rest[i])))
		rot_error = maxf(rot_error, rest.basis.get_rotation_quaternion().angle_to(_rot(data.rest[i])))
	base.free()
	print("[IAS] rest position=", pos_error, " rotation=", rot_error, " bones=", data.bones.size())
	if _errors > 0 or pos_error > 0.001 or rot_error > 0.005:
		push_error("骨骼与源文件不一致，停止烘焙")
		quit(1)
		return
	var library := AnimationLibrary.new()
	library.set_meta("source_sha256", data.sha256)
	library.set_meta("source_file", data.source)
	for label: String in data.clips:
		var clip := _make(label, data.bones, data.clips[label], float(data.fps))
		if library.add_animation(label, clip) != OK:
			_errors += 1
	for id: String in data.visuals:
		var model := _model(id, data.visuals[id])
		model.set_meta("bind", data.visuals[id].bind)
		if ResourceSaver.save(model, OUT + "ias_" + id + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
			_errors += 1
	var target := "ias_pole.res" if pole else "ias_single.res"
	if data.get("library") == "extra":
		target = "ias_extra.res"
		for id: String in data.props:
			var prop := _model(id, data.props[id])
			if ResourceSaver.save(prop, OUT + id + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
				_errors += 1
	if _errors > 0 or ResourceSaver.save(library, OUT + target, ResourceSaver.FLAG_COMPRESS) != OK:
		_errors += 1
	print("[IAS] ", library.get_animation_list().size(), " clips, ", data.visuals.size(), " visual attachments, errors=", _errors)
	quit(0 if _errors == 0 else 1)


func _pos(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])


func _rot(v: Array) -> Quaternion:
	return Quaternion(v[3], v[4], v[5], v[6]).normalized()


func _make(label: String, bones: Array, frames: Array, fps: float) -> Animation:
	var anim := Animation.new()
	anim.resource_name = label
	anim.length = (frames.size() - 1) / fps
	anim.step = 1.0 / fps
	if label.ends_with("_weapon") or label.ends_with("_hold"):
		anim.loop_mode = Animation.LOOP_LINEAR
	for i in bones.size():
		var path := NodePath("ren/Skeleton3D:" + str(bones[i]))
		var p := anim.add_track(Animation.TYPE_POSITION_3D)
		var q := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(p, path)
		anim.track_set_path(q, path)
		var first := _pos(frames[0][i])
		var moving := false
		for frame: Array in frames:
			if first.distance_squared_to(_pos(frame[i])) > 0.0000000001:
				moving = true
				break
		var prev := _rot(frames[0][i])
		for f in frames.size():
			var row: Array = frames[f][i]
			var rotation := _rot(row)
			if prev.dot(rotation) < 0.0:
				rotation = -rotation
			if moving or f == 0:
				anim.position_track_insert_key(p, f / fps, _pos(row))
			anim.rotation_track_insert_key(q, f / fps, rotation)
			prev = rotation
	return anim


func _model(id: String, data: Dictionary) -> ArrayMesh:
	var result := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri: Array in data.triangles:
		var a := _pos(data.vertices[tri[0]])
		var b := _pos(data.vertices[tri[1]])
		var c := _pos(data.vertices[tri[2]])
		var normal := (c - a).cross(b - a).normalized()
		var pigment: Color
		if tri[3] is Array:
			var rgb: Array = tri[3]
			pigment = Color(rgb[0], rgb[1], rgb[2]).linear_to_srgb()
		else:
			pigment = Color("a27542") if tri[3] < 6 else (Color("a7b7bf") if tri[3] < 16 else Color("513123"))
		if id == "off":
			pigment = Color("ad8448") if tri[3] < 2 else (Color("682d21") if tri[3] < 34 else Color("733d2d"))
		for vert in [a, b, c]:
			st.set_color(pigment)
			st.set_normal(normal)
			st.add_vertex(vert)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.52
	mat.metallic = 0.16 if id == "off" else 0.35
	st.set_material(mat)
	st.commit(result)
	return result
