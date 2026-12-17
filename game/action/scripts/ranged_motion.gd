extends RefCounted
## 蓄势、保持、松开和恢复。持有状态只属于这次操作，实物在交接帧由行囊确认。
const LIB: AnimationLibrary = preload("res://action/animations/ias_extra.res")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const UPPER := ["Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm",
		"LeftLowerArm", "LeftHand", "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]
var phase := ""
var committed := false
var pending := false
var consume: Callable
var _time := 0.0
var _idle_time := 0.0
var _tracks := {}
var _actor: CharacterBody3D
var _sk: Skeleton3D
var _rig: Rig
var _cancel_from := {}
var _cancel_pull := 0.0
var _gain := 0.0


func setup(actor: CharacterBody3D, sk: Skeleton3D, rig: Rig) -> void:
	_actor = actor
	_sk = sk
	_rig = rig
	for clip in LIB.get_animation_list():
		if String(clip).begins_with("fd_fist_"):
			continue
		var anim := LIB.get_animation(clip)
		_tracks[clip] = []
		for key in UPPER:
			var track := anim.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
			_tracks[clip].append(Vector2i(sk.find_bone(key), track))


func _enter(next: String) -> void:
	_time = 0.0
	phase = next


func begin(bow: bool) -> void:
	pending = false
	committed = false
	_enter("fetch" if bow else "ready")


func reset(id: String) -> void:
	_enter("")
	pending = false
	committed = false
	_cancel_from.clear()
	_rig.fetched.visible = false
	_rig.draw_string(id, 0.0)


func let_go() -> void:
	if phase in ["fetch", "ready", "hold"]:
		pending = true


func abort(kind: String) -> void:
	if committed or phase not in ["ready", "hold", "release"]:
		return
	_cancel_pull = pull()
	_cancel_from.clear()
	var anim := LIB.get_animation(_name(kind))
	for link: Vector2i in _tracks[_name(kind)]:
		_cancel_from[link.x] = anim.rotation_track_interpolate(link.y, _time)
	pending = false
	_enter("cancel")


func _name(kind: String) -> String:
	return "fd_" + kind + "_" + ("idle_weapon" if phase in ["", "fetch"] else phase)


func pull() -> float:
	match phase:
		"ready": return smoothstep(0.09, 0.55, _time)
		"hold": return 1.0
		"release": return 0.0 if committed else 1.0
		"cancel": return _cancel_pull * (1.0 - smoothstep(0.0, 0.39, _time))
	return 0.0


func advance(kit, delta: float) -> void:
	var kind: String = kit.held
	var active: bool = kind in ["bow", "throw"] and not _actor.is_hit_stunned() and not _actor.is_defeated() \
			and not _actor.get("is_mounting") and not _actor.get("is_dismounting")
	_gain = move_toward(_gain, 1.0 if active else 0.0, delta * 8.0) if active else 0.0
	if not active:
		return
	_idle_time = fmod(_idle_time + delta, LIB.get_animation("fd_" + kind + "_idle_weapon").length)
	if phase in ["", "fetch"]:
		return
	var bow := kind == "bow"
	_time += delta
	var length := LIB.get_animation(_name(kind)).length
	match phase:
		"ready":
			if _time >= length:
				_enter("release" if pending else "hold")
		"hold":
			_time = fmod(_time, length)
			if pending:
				_enter("release")
		"release":
			if not committed and _time >= (2.0 if bow else 6.0) / 24.0:
				var source: String = kit.current_id
				var model: Mesh = Rig.ARROW if bow else Rig.mesh_for(source)
				var receipt: Dictionary = consume.call(source, kit._arrows) if consume.is_valid() else {}
				if receipt.is_empty():
					kit.cancel()
					return
				committed = true
				kit._rack = receipt.rack
				kit._arrows = receipt.arrows
				if not bow:
					kit._want_id = ""
					kit.target = "empty"
					_rig.parts[source].visible = false
				else:
					_rig.fetched.visible = false
					_rig.present(kit._rack, source, "", kit._quiver)
				Flight.new().launch(_actor, model, _rig.hand(), bow, float(_actor.get("_weapon_damage")))
			if _time >= length:
				_enter("recover")
		"recover", "cancel":
			if _time >= length:
				var spent := committed
				reset(kit.current_id)
				if spent:
					kit._bind_style(kit._want_id, kit._want_off, false)
					kit.finished.emit("spent")
				return
	if bow:
		_rig.draw_string(kit.current_id, pull())


func apply(kind: String) -> void:
	if _gain <= 0.0 or kind not in ["bow", "throw"]:
		return
	var clip := _name(kind)
	var anim := LIB.get_animation(clip)
	var sample := _idle_time if phase in ["", "fetch"] else minf(_time, anim.length)
	for link: Vector2i in _tracks[clip]:
		var q := anim.rotation_track_interpolate(link.y, sample)
		if phase == "cancel" and _time < 0.16:
			var from: Quaternion = _cancel_from[link.x]
			q = from.slerp(q, smoothstep(0, 0.16, _time))
		_sk.set_bone_pose_rotation(link.x, _sk.get_bone_pose_rotation(link.x).slerp(q, _gain))
