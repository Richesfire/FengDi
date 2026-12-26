extends SceneTree
## 将 IAS 各组采样结果写到指定暂存目录。通过全部检查才生成六套动作和两件兵器。
## godot --headless --path game --script res://tools/bake_refined.gd -- INPUT.json STAGING
const BASE := preload("res://action/assets/models/character.glb")
const SOURCES := {
	"single": preload("res://action/animations/ias_single.res"),
	"extra": preload("res://action/animations/ias_extra.res"),
	"pole": preload("res://action/animations/ias_pole.res"),
}
const BASE_COUNT := 54
const NEW_SETS := {"polearm": 41, "lance": 23}
var _errors := 0

func _check(ok: bool, note: String) -> void:
	if not ok:
		_errors += 1
		push_error(note)

## 人物库的握点基准。游戏网格已包含初始握点，只叠加在 Blender 中校准的增量。
const REFERENCE := {
	"w_spear_t1": Vector3(-.00282141,-.00297133,.03211252),
	"w_polearm_t1": Vector3.ZERO, "w_lance_t1": Vector3.ZERO,
	"w_sword_t1": Vector3(.00717913,-.00622112,.03436287),
	"w_shield_t1": Vector3.ZERO,
	# 双手剑与 IAS 参考剑的顶点原点相同，网格中没有预先烘入掌心偏移。
	"w_greatsword_t1": Vector3.ZERO,
	"w_bow_t1": Vector3(.00282132,-.00297121,.03211282),
	"w_javelin_t1": Vector3(-.00282095,-.00297128,.03211296)
}


func _grips(sockets: Dictionary) -> Dictionary:
	var result := {}
	for id: String in REFERENCE:
		var row: Dictionary = sockets.get(id, {})
		var hand := "LeftHand" if id == "w_bow_t1" else ("LeftUpperArm" if id == "w_shield_t1" else "RightHand")
		if row.get("bone") != hand or row.get("transform", []).size() != 7:
			_check(false, "缺少武器挂点或基准骨不符 " + id)
			continue
		var value: Array = row.transform
		var local := Transform3D(Basis(_rot(value)), _pos(value))
		var delta := local * Transform3D(Basis.IDENTITY, REFERENCE[id]).affine_inverse()
		_check(delta.is_finite(), "挂点数值无效 " + id)
		if delta.origin.length() < .00001 and delta.basis.get_rotation_quaternion().angle_to(Quaternion.IDENTITY) < .00001:
			delta = Transform3D.IDENTITY
		result[id] = delta
	return result


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("需要采样文件和暂存目录")
		quit(2)
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not data is Dictionary or data.get("libraries", {}).size() != 6 or data.get("fps") != 24.0:
		push_error("无法识别动作文件")
		quit(2)
		return
	var root_model := BASE.instantiate()
	var sk := root_model.get_node("ren/Skeleton3D") as Skeleton3D
	var ap := root_model.get_node("AnimationPlayer") as AnimationPlayer
	_check(sk.get_bone_count() == data.bones.size(), "骨数与人物不符")
	for i in data.bones.size():
		var idx := sk.find_bone(data.bones[i])
		_check(idx >= 0, data.bones[i])
		if idx < 0:
			continue
		var rest := sk.get_bone_rest(idx)
		_check(rest.origin.distance_to(_pos(data.rest[i])) < 0.001, "静置偏移 %s" % data.bones[i])
		_check(rest.basis.get_rotation_quaternion().angle_to(_rot(data.rest[i])) < 0.005, "静置角度 %s" % data.bones[i])
	var builds := {}
	for key: String in ["refined", "single", "extra", "pole", "polearm", "lance"]:
		var from_glb := key == "refined"
		var generated := NEW_SETS.has(key)
		var original: AnimationLibrary = ap.get_animation_library(&"") if from_glb else SOURCES.get(key)
		var source: Dictionary = data.libraries.get(key, {})
		var lib := AnimationLibrary.new()
		lib.set_meta("source_sha256", data.sources[key].sha256)
		lib.set_meta("source_file", data.sources[key].source)
		var count: int = NEW_SETS[key] if generated else (BASE_COUNT if from_glb else original.get_animation_list().size())
		_check(source.size() == count, "片段数不符 " + key)
		for label: String in source:
			if generated:
				var poses: Array = source[label]
				_check(label.begins_with("fd_" + key + "_") and poses.size() >= 2, "长杆组名和帧长 " + label)
				var clip := _make(label, data.bones, poses, 24.0)
				_check(lib.add_animation(label, clip) == OK, label)
				continue
			_check(original.has_animation(label), "没有原始动作 " + label)
			if not original.has_animation(label):
				continue
			var previous := original.get_animation(label)
			var frames: Array = source[label]
			var minimum := 1 if label in ["ride_walk", "ride_trot", "ride_gallop"] else 2
			_check(frames.size() >= minimum, "动作帧数不足 " + label)
			if frames.size() < minimum:
				continue
			var anim := _make(label, data.bones, frames, 24.0)
			if key == "pole":
				var grips: Array = data.get("pole_grips", {}).get(label, [])
				_check(grips.size() == frames.size(), "单手矛挂点帧数 " + label)
				if grips.size() == frames.size():
					_add_grip(anim, grips)
			# 基础与双手剑按原时间线保留最后一帧的停留，其他组由实际起止键决定时长。
			if from_glb:
				anim.length = frames.size() / 24.0
			# 冷导入时 GLB 不一定带有编辑器的循环选项。保留 _make 的步态规则。
			if previous.loop_mode != Animation.LOOP_NONE and label != "jump":
				anim.loop_mode = previous.loop_mode
			anim.step = previous.step
			_check(lib.add_animation(label, anim) == OK, label)
		if from_glb:
			lib.set_meta("grip_offsets", _grips(data.get("sockets", {})))
		builds[key] = lib
	root_model.free()
	if _errors == 0:
		DirAccess.make_dir_recursive_absolute(args[1])
		for key: String in builds:
			var dest := args[1].path_join("ias_%s.res" % key)
			_check(ResourceSaver.save(builds[key], dest, ResourceSaver.FLAG_COMPRESS) == OK, dest)
			print("[动作] ", key, " ", builds[key].get_animation_list().size())
		for id: String in ["w_polearm_t1", "w_lance_t1"]:
			var mesh := _model(id, data.weapons[id])
			_check(mesh.get_aabb().size.x > 1.8, "长杆尺寸 " + id)
			_check(ResourceSaver.save(mesh, args[1].path_join(id + ".res"), ResourceSaver.FLAG_COMPRESS) == OK, id)
	print("[动作] 检查失败 ", _errors)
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
	if label.ends_with("_weapon") or label.ends_with("_hold") or label in [
			"idle_empty", "walk_forward_empty", "walk_back_empty", "run_forward_empty",
			"run_back_empty", "ride_walk", "ride_trot", "ride_gallop"]:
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


## 与手骨同一时间轴，交给 AnimationTree 一起混合，保留沿杆滑握和转腕。
func _add_grip(anim: Animation, grips: Array) -> void:
	var p := anim.add_track(Animation.TYPE_POSITION_3D)
	var q := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(p, ^"ren/Skeleton3D/PoleGrip")
	anim.track_set_path(q, ^"ren/Skeleton3D/PoleGrip")
	var prev := Quaternion.IDENTITY
	for f in grips.size():
		var rotation := _rot(grips[f])
		if prev.dot(rotation) < 0.0:
			rotation = -rotation
		anim.position_track_insert_key(p, f / 24.0, _pos(grips[f]))
		anim.rotation_track_insert_key(q, f / 24.0, rotation)
		prev = rotation


func _model(id: String, data: Dictionary) -> ArrayMesh:
	var result := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri: Array in data.triangles:
		var a := _pos(data.vertices[tri[0]])
		var b := _pos(data.vertices[tri[1]])
		var c := _pos(data.vertices[tri[2]])
		var normal := (c - a).cross(b - a).normalized()
		var rgb: Array = tri[3]
		var pigment := Color(rgb[0], rgb[1], rgb[2]).linear_to_srgb()
		for vert in [a, b, c]:
			st.set_color(pigment)
			st.set_normal(normal)
			st.add_vertex(vert)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.52
	mat.metallic = 0.23
	st.set_material(mat)
	st.commit(result)
	return result
