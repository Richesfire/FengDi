extends SceneTree
## 冷读本次生成的动作库。按骨名逐帧对照 IAS 采样，防止把预览或旧动作当成导出成功。
const BASE := preload("res://action/assets/models/character.glb")
var _failed := false
var _count := 0
var _sampled := 0
var _digits := 0


func _require(ok: bool, reason: String) -> bool:
	if not ok and not _failed:
		push_error(reason)
		_failed = true
	return ok


func _compare(clip: Animation, name_: String, frames: Array, bones: Array, grips: Array = []) -> void:
	var pole := name_.begins_with("fd_pole_")
	if not _require(clip != null and clip.get_track_count() == (42 if pole else 40), name_ + " 轨道不完整"):
		return
	if pole:
		var pos := clip.find_track(^"ren/Skeleton3D/PoleGrip", Animation.TYPE_POSITION_3D)
		var rot := clip.find_track(^"ren/Skeleton3D/PoleGrip", Animation.TYPE_ROTATION_3D)
		if not _require(pos >= 0 and rot >= 0 and grips.size() == frames.size(), "缺少参考矛 " + name_):
			return
		for f in grips.size():
			var g: Array = grips[f]
			var v := Vector3(g[0],g[1],g[2])
			var q := Quaternion(g[3],g[4],g[5],g[6]).normalized()
			_require(clip.position_track_interpolate(pos, f/24.0).distance_to(v) < .00003 and
					absf(clip.rotation_track_interpolate(rot, f/24.0).dot(q)) > .999998, "%s 第 %d 帧参考矛不符" % [name_,f+1])
	for i in bones.size():
		var path := NodePath("ren/Skeleton3D:" + str(bones[i]))
		var p := clip.find_track(path, Animation.TYPE_POSITION_3D)
		var q := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		if not _require(p >= 0 and q >= 0 and clip.track_get_key_count(p) in [1, frames.size()] and clip.track_get_key_count(q) == frames.size(), name_ + " 骨名或键数不符 " + str(path)):
			return
		for frame in frames.size():
			var values: Array = frames[frame][i]
			var time := frame / 24.0
			var point := Vector3(values[0],values[1],values[2])
			var angle := Quaternion(values[3], values[4], values[5], values[6]).normalized()
			var actual := clip.rotation_track_interpolate(q, time)
			var actual_pos := clip.position_track_interpolate(p, time)
			if not actual_pos.is_finite() or not actual.is_finite() or point.distance_to(actual_pos) > .00003 or absf(angle.dot(actual)) < .999998:
				_require(false, "%s %s 第 %d 帧姿势不符" % [name_,path,frame + 1])
				return
			_sampled += 1
	_count += 1



## 取盾只叠加左臂和盾面，同时核对交接标记及相对胸骨的背挂姿势。
func _shield(clip: Animation, src: Dictionary) -> void:
	if not _require(clip and clip.get_track_count() == 6, "取盾轨道不完整"):
		return
	var seat: Array = src.seat
	var anchor := Transform3D(Basis(Quaternion(seat[3],seat[4],seat[5],seat[6]).normalized()),Vector3(seat[0],seat[1],seat[2]))
	var contact := float(clip.get_meta("contact", -1.0))
	_require(contact > 0.0 and contact < clip.length and is_equal_approx(contact, src.contact / 24.0), "盾交接帧")
	_require(anchor.is_equal_approx(clip.get_meta("seat", Transform3D.IDENTITY)), "盾背挂位置")
	for i in 5:
		var path := NodePath("ren/Skeleton3D:" + src.bones[i]) if i < 4 else ^"Shield"
		var r := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		var p := clip.find_track(path, Animation.TYPE_POSITION_3D)
		if not _require(r >= 0 and (i < 4 or p >= 0) and clip.track_get_key_count(r) == src.frames.size(), "取盾轨道 " + str(path)):
			return
		for f in src.frames.size():
			var v: Array = src.frames[f][i]
			var q := Quaternion(v[3],v[4],v[5],v[6]).normalized()
			var valid := absf(q.dot(clip.rotation_track_interpolate(r, f / 24.0))) >= .999998
			if i == 4:
				valid = valid and Vector3(v[0],v[1],v[2]).distance_to(clip.position_track_interpolate(p, f / 24.0)) <= .00003
			if not _require(valid, "取盾 %s 第 %d 帧" % [path,f+1]):
				return
	_count += 1


## 单独核对静态握姿和动态松手指节，防止只改手指时误用了上一版动作。
func _fingers(hands: AnimationLibrary, raw: Dictionary) -> void:
	for id: String in raw.clips:
		if not _require(hands.has_animation(id), "分指动作缺失 " + id):
			return
		var clip := hands.get_animation(id)
		var entry: Dictionary = raw.clips[id]
		if not _require(clip.get_track_count() == 30 and is_equal_approx(clip.length, maxf(1.0,entry.n-1) / 24.0), "分指长度 " + id):
			return
		for i in raw.bones.size():
			var path := NodePath("ren/Skeleton3D:" + raw.bones[i])
			var r := clip.find_track(path, Animation.TYPE_ROTATION_3D)
			var keys: Array = entry.rotations[i]
			if not _require(r >= 0 and clip.track_get_key_count(r) == keys.size(), id + " 分指键数 " + str(path)):
				return
			for f in keys.size():
				var v: Array = keys[f]
				var q := Quaternion(v[0],v[1],v[2],v[3]).normalized()
				if not _require(absf(q.dot(clip.rotation_track_interpolate(r, f / 24.0))) >= .999998, "%s %s 第 %d 帧指姿" % [id,path,f+1]):
					return
				_digits += 1


func _initialize() -> void:
	var stage := OS.get_cmdline_user_args()[0]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stage.path_join("refined.json")))
	var combat: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stage.path_join("combat.json")))
	var hands := load(stage.path_join("ren_hands.res")) as AnimationLibrary
	var study := (load(stage.path_join("ren_study.scn")) as PackedScene).instantiate()
	var body := BASE.instantiate()
	var actor := body.get_node("AnimationPlayer") as AnimationPlayer
	_require((study.get_node("ren/Skeleton3D") as Skeleton3D).get_bone_count() == 50, "检查演武 50 骨")
	_require((body.get_node("ren/Skeleton3D") as Skeleton3D).get_bone_count() == 20, "检查主场景 20 骨")
	data.libraries.combat = combat.clips
	for key: String in data.libraries:
		var lib := load(stage.path_join("ias_%s.res" % key)) as AnimationLibrary
		if key == "refined":
			_require(lib.get_meta("grip_offsets",{}).size() == 8, "整组挂点缺失")
		for clip: String in data.libraries[key]:
			if _failed:
				break
			_require(hands.has_animation(clip), "分指 " + clip)
			if key == "refined":
				_require(actor.has_animation(clip), "人物 " + clip)
			_compare(lib.get_animation(clip), clip, data.libraries[key][clip], data.bones, data.get("pole_grips", {}).get(clip, []))
	var shield := load(stage.path_join("switch_shield.res")) as Animation
	_shield(shield, JSON.parse_string(FileAccess.get_file_as_string(stage.path_join("shield.json"))))
	_fingers(hands, JSON.parse_string(FileAccess.get_file_as_string(stage.path_join("hands.json"))))
	_require(_count == 245 and hands.get_animation_list().size() == 245, "共同动作数量")
	body.free()
	study.free()
	if not _failed:
		print("[回读] PASS 245  身体采样 ", _sampled, "  指节采样 ", _digits, "  盾与交接通过")
	quit(1 if _failed else 0)
