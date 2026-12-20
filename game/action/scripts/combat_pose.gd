extends RefCounted
## 补充动作与原有角色用同一套骨架。仅混合指定部位，保留骑姿、原武器握法或移动步态。
const LIB: AnimationLibrary = preload("res://action/animations/ias_combat.res")
const LOWER := 1
const TORSO := 2
const RIGHT := 4
const LEFT := 8
const UPPER := TORSO | LEFT | RIGHT
const ALL := UPPER | LOWER

var _sk: Skeleton3D
var _tracks := {}


func setup(sk: Skeleton3D) -> void:
	_sk = sk
	_tracks.clear()


func _links(label: StringName) -> Array:
	if _tracks.has(label):
		return _tracks[label]
	var clip := LIB.get_animation(label)
	var links: Array[Vector4i] = []
	for i in _sk.get_bone_count():
		var bone := String(_sk.get_bone_name(i))
		var group := TORSO
		if bone == "Hips" or bone.ends_with("Leg") or bone.ends_with("Foot") or "Toe" in bone:
			group = LOWER
		elif bone.begins_with("Right"):
			group = RIGHT
		elif bone.begins_with("Left"):
			group = LEFT
		var path := NodePath("ren/Skeleton3D:" + bone)
		var rotation := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		var position := clip.find_track(path, Animation.TYPE_POSITION_3D) if bone == "Hips" else -1
		if rotation >= 0:
			links.append(Vector4i(i, rotation, position, group))
	_tracks[label] = links
	return links


func apply(label: StringName, time: float, amount: float, mask := ALL) -> void:
	if amount <= 0.0:
		return
	var anim := LIB.get_animation(label)
	var t := clampf(time, 0, anim.length)
	for link: Vector4i in _links(label):
		if (link.w & mask) == 0:
			continue
		var to := anim.rotation_track_interpolate(link.y, t)
		_sk.set_bone_pose_rotation(link.x, _sk.get_bone_pose_rotation(link.x).slerp(to, amount))
		if link.z >= 0:
			var pos := anim.position_track_interpolate(link.z, t)
			_sk.set_bone_pose_position(link.x, _sk.get_bone_pose_position(link.x).lerp(pos, amount))
