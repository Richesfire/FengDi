extends SkeletonModifier3D

## 将源文件里四节颈椎相对首帧的偏转叠加到步态。松开倒放同一段，不会反复覆盖呼吸或移动鞍座。
class NeckTrack:
	var clip: Animation
	var index := -1
	var neutral := Quaternion.IDENTITY

	func _init(source: Animation, bone: String) -> void:
		clip = source
		for track in clip.get_track_count():
			if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D and clip.track_get_path(track).get_concatenated_subnames() == bone:
				index = track
				neutral = clip.rotation_track_interpolate(index, 0.0).inverse()
				break

	func sample(amount: float) -> Quaternion:
		if index < 0:
			return Quaternion.IDENTITY
		return (neutral * clip.rotation_track_interpolate(index, amount * clip.length)).normalized()


var _indices := PackedInt32Array()
var _left: Array[NeckTrack] = []
var _right: Array[NeckTrack] = []
var _amount := 0.0


func bind(rig: Skeleton3D, ap: AnimationPlayer) -> void:
	var left := ap.get_animation(&"turn_left")
	var right := ap.get_animation(&"turn_right")
	for i in range(1, 5):
		var bone := "neck.%03d" % i
		var index := rig.find_bone(bone)
		if index >= 0:
			_indices.append(index)
			_left.append(NeckTrack.new(left, bone))
			_right.append(NeckTrack.new(right, bone))
	active = false
	rig.add_child(self)


func steer(turn: float, delta: float, release: float) -> void:
	var duration := 0.17 if absf(turn) > absf(_amount) else release
	_amount = move_toward(_amount, clampf(turn, -1.0, 1.0), delta / maxf(duration, 0.01))
	active = not is_zero_approx(_amount)


func _process_modification() -> void:
	var rig := get_skeleton()
	var tracks := _left if _amount < 0.0 else _right
	for i in _indices.size():
		var b := _indices[i]
		var base := rig.get_bone_pose_rotation(b)
		rig.set_bone_pose_rotation(b, (base * tracks[i].sample(absf(_amount))).normalized())
