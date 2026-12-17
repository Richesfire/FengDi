extends RefCounted

const REFINED: AnimationLibrary = preload("res://action/animations/ias_refined.res")
const CLIPS = {
	&"idle_empty": preload("res://action/animations/idle_empty.tres"),
	&"hit_empty": preload("res://action/animations/hit_empty.tres"),
	&"hit_weapon": preload("res://action/animations/hit_weapon.tres"),
}

static func install(ap: AnimationPlayer) -> void:
	var library := ap.get_animation_library(&"").duplicate(false) as AnimationLibrary
	# 动画库已按角色复制。只覆盖修过的步态和起手，受击仍使用独立的动态副本。
	for clip in REFINED.get_animation_list():
		if library.has_animation(clip):
			library.remove_animation(clip)
		library.add_animation(clip, REFINED.get_animation(clip))
	for clip in CLIPS:
		if library.has_animation(clip):
			library.remove_animation(clip)
		var local := CLIPS[clip].duplicate() as Animation
		if clip == &"hit_empty":
			_blend_back_to_guard(local, ap.get_animation(&"s_idle_weapon"))
		library.add_animation(clip, local)
	ap.remove_animation_library(&"")
	ap.add_animation_library(&"", library)

# Keep the original flinch, then match the equipped idle pose before layer release.
static func _blend_back_to_guard(anim: Animation, idle: Animation) -> void:
	for track in anim.get_track_count():
		var kind := anim.track_get_type(track)
		var target := idle.find_track(anim.track_get_path(track), kind)
		if target < 0:
			continue
		var begin := anim.length - 0.18
		if kind == Animation.TYPE_POSITION_3D:
			anim.position_track_insert_key(track, begin, anim.position_track_interpolate(track, begin))
			anim.position_track_insert_key(track, anim.length, idle.position_track_interpolate(target, 0.0))
		elif kind == Animation.TYPE_ROTATION_3D:
			var end := idle.rotation_track_interpolate(target, 0.0)
			for key in anim.track_get_key_count(track):
				var t := anim.track_get_key_time(track, key)
				if t >= begin:
					var q: Quaternion = anim.track_get_key_value(track, key)
					anim.track_set_key_value(track, key, q.slerp(end, smoothstep(begin, anim.length, t)))

# Blend the live pose into an instance-local clip. Never edit the source resource.
static func capture(ap: AnimationPlayer, sk: Skeleton3D, clip: StringName, idle := "s_idle_weapon") -> void:
	var anim := ap.get_animation(clip)
	var original: Animation = CLIPS[clip]
	# 受击尾帧回到本次手持的动作组。只改角色自己的副本，不累积上一次过渡。
	if clip == &"hit_empty" and ap.has_animation(idle) and anim.get_meta("stance", "s_idle_weapon") != idle:
		var next := original.duplicate() as Animation
		_blend_back_to_guard(next, ap.get_animation(idle))
		next.set_meta("stance", idle)
		var library := ap.get_animation_library(&"")
		library.remove_animation(clip)
		library.add_animation(clip, next)
		anim = next
	for track in anim.get_track_count():
		var bone := sk.find_bone(anim.track_get_path(track).get_subname(0))
		if bone < 0:
			continue
		var rotation := anim.track_get_type(track) == Animation.TYPE_ROTATION_3D
		var current: Variant = sk.get_bone_pose_rotation(bone) if rotation else sk.get_bone_pose_position(bone)
		if not rotation and anim.track_find_key(track, 0.13, Animation.FIND_MODE_EXACT) < 0:
			anim.position_track_insert_key(track, 0.13, original.track_get_key_value(track, 0))
		for key in anim.track_get_key_count(track):
			var t := anim.track_get_key_time(track, key)
			if t >= 0.13:
				break
			var weight := smoothstep(0.0, 0.13, t)
			if rotation:
				var q: Quaternion = current
				anim.track_set_key_value(track, key, q.slerp(original.track_get_key_value(track, key), weight))
			else:
				anim.track_set_key_value(track, key, current)

