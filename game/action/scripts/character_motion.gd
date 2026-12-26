extends RefCounted

const REFINED: AnimationLibrary = preload("res://action/animations/ias_refined.res")
const HIT_WEAPON := preload("res://action/animations/hit_weapon.tres")


static func _original(clip: StringName) -> Animation:
	return HIT_WEAPON if clip == &"hit_weapon" else REFINED.get_animation(clip)


static func install(ap: AnimationPlayer) -> AnimationLibrary:
	var library := ap.get_animation_library(&"").duplicate(false) as AnimationLibrary
	# 动画库已按角色复制。从动作源载入完整步态、骑乘和双手剑，受击仍使用独立的动态副本。
	for clip in REFINED.get_animation_list():
		if library.has_animation(clip):
			library.remove_animation(clip)
		library.add_animation(clip, REFINED.get_animation(clip))
	for clip: StringName in [&"hit_empty", &"hit_weapon"]:
		if library.has_animation(clip):
			library.remove_animation(clip)
		var local := _original(clip).duplicate() as Animation
		if clip == &"hit_empty":
			_blend_back_to_guard(local, library.get_animation(&"s_idle_weapon"))
		library.add_animation(clip, local)
	ap.remove_animation_library(&"")
	ap.add_animation_library(&"", library)
	return library


## 只改当前角色的动画库。衔接从收势中途开始，首帧必须采到原片段的实际姿势。
static func ensure_mid(library: AnimationLibrary, source: StringName, ratio: float) -> bool:
	var name := StringName(String(source) + "_mid")
	if library.has_animation(name):
		return true
	if not library.has_animation(source):
		return false
	var src := library.get_animation(source)
	var mid: float = src.length * clampf(ratio, 0.0, 0.95)
	var out: Animation = src.duplicate(true)
	for t in out.get_track_count():
		var count: int = out.track_get_key_count(t)
		if count == 0:
			continue
		# 裁切点不一定是关键帧。先采样原轨，保留仅一个键的位移或缩放，避免切入时复位。
		var first: Variant = null
		match src.track_get_type(t):
			Animation.TYPE_POSITION_3D: first = src.position_track_interpolate(t, mid)
			Animation.TYPE_ROTATION_3D: first = src.rotation_track_interpolate(t, mid)
			Animation.TYPE_SCALE_3D: first = src.scale_track_interpolate(t, mid)
		for k in range(count - 1, -1, -1):
			if out.track_get_key_time(t, k) < mid:
				out.track_remove_key(t, k)
		for k in out.track_get_key_count(t):
			out.track_set_key_time(t, k, out.track_get_key_time(t, k) - mid)
		if first != null:
			out.track_insert_key(t, 0.0, first)
	out.length = maxf(src.length - mid, 0.001)
	return library.add_animation(name, out) == OK


static func add_style(library: AnimationLibrary, clips: AnimationLibrary, prefix: String, ratio: float) -> void:
	for label in clips.get_animation_list():
		if not library.has_animation(label):
			library.add_animation(label, clips.get_animation(label))
		if String(label).begins_with(prefix + "_attack_combo_"):
			ensure_mid(library, label, ratio)


static func reversed_clip(src: Animation) -> Animation:
	var rev := Animation.new()
	rev.length = src.length
	rev.loop_mode = Animation.LOOP_NONE
	for t in src.get_track_count():
		var idx: int = rev.add_track(src.track_get_type(t))
		rev.track_set_path(idx, src.track_get_path(t))
		var kc: int = src.track_get_key_count(t)
		for k in kc:
			var sk: int = kc - 1 - k                      # 倒序取源键 → 插入时间递增，避免乱序
			var nt: float = src.length - src.track_get_key_time(t, sk)
			rev.track_insert_key(idx, nt, src.track_get_key_value(t, sk))
	return rev


static func prepare_mount(library: AnimationLibrary, base: StringName) -> void:
	var clip := library.get_animation(base)
	# 库按角色独立，未改动的片段仍共享。仅在需要取消循环时复制。
	if clip.loop_mode != Animation.LOOP_NONE:
		clip = clip.duplicate() as Animation
		clip.loop_mode = Animation.LOOP_NONE
		library.remove_animation(base)
		library.add_animation(base, clip)
	var reverse := StringName(String(base) + "_rev")
	if not library.has_animation(reverse):
		library.add_animation(reverse, reversed_clip(clip))


static func right_ride(src: Animation) -> Animation:
	# 右侧骑乘：镜像 Hips 的横向位置，匹配 SeatRight 上的右侧上马末帧
	var out: Animation = src.duplicate(true)
	for t in out.get_track_count():
		if not String(out.track_get_path(t)).ends_with("Skeleton3D:Hips"):
			continue
		if out.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		for k in out.track_get_key_count(t):
			var v: Vector3 = out.track_get_key_value(t, k)
			v.x = -v.x
			out.track_set_key_value(t, k, v)
	return out


## IAS 的三条骑姿是定姿。只在当前骑手的动画库中生成四档基础姿势，
## 对角起坐、随背送髋、腾跃离鞍由 RiderSeat 按马的实际步相叠加。
static func prepare_ride(library: AnimationLibrary) -> void:
	if library.has_animation(&"ride_canter"):
		return
	var upright := library.get_animation(&"ride_walk")
	var forward := library.get_animation(&"ride_trot")
	var crouch := library.get_animation(&"ride_gallop")
	if not upright or not forward or not crouch:
		return
	library.remove_animation(&"ride_trot")
	library.remove_animation(&"ride_gallop")
	library.add_animation(&"ride_trot", _ride_pose(upright, forward, 0.32))
	library.add_animation(&"ride_canter", _ride_pose(upright, forward, 0.68))
	library.add_animation(&"ride_gallop", _ride_pose(forward, crouch, 0.21))


static func _ride_pose(low: Animation, high: Animation, amount: float) -> Animation:
	var pose := low.duplicate(true) as Animation
	for i in pose.get_track_count():
		if pose.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var j := high.find_track(pose.track_get_path(i), Animation.TYPE_ROTATION_3D)
		if j < 0:
			continue
		for k in pose.track_get_key_count(i):
			var q: Quaternion = pose.track_get_key_value(i, k)
			var other := high.rotation_track_interpolate(j, pose.track_get_key_time(i, k))
			pose.track_set_key_value(i, k, q.slerp(other, amount).normalized())
	return pose


# Keep the original flinch, then match the equipped idle pose before layer release.
static func _blend_back_to_guard(anim: Animation, idle: Animation) -> void:
	for track in anim.get_track_count():
		var kind := anim.track_get_type(track)
		var target := idle.find_track(anim.track_get_path(track), kind)
		if target < 0:
			continue
		var begin := maxf(0.0, anim.length - 0.18)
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
	var original := _original(clip)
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
