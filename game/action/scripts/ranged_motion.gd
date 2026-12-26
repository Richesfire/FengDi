extends "res://action/scripts/shot_cycle.gd"

const Flight := preload("res://action/scripts/carry_flight.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const UPPER := ["Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm",
		"LeftLowerArm", "LeftHand", "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]
var _pose := Pose.new()
var consume: Callable
var _idle_time := 0.0
var _tracks := {}
var _actor: CharacterBody3D
var _sk: Skeleton3D
var _rig: Rig
var _cancel_from := {}
var _gain := 0.0


func setup(actor: CharacterBody3D, sk: Skeleton3D, rig: Rig) -> void:
	_actor = actor
	_sk = sk
	_rig = rig
	_pose.setup(sk)
	for clip in Array(LIB.get_animation_list()) + Array(Pose.LIB.get_animation_list()):
		if not String(clip).begins_with("fd_bow_") and not String(clip).begins_with("fd_throw_") and not String(clip).begins_with("fd_crossbow_"):
			continue
		var anim := _anim(clip)
		_tracks[clip] = []
		for key in UPPER:
			var track := anim.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
			_tracks[clip].append(Vector2i(sk.find_bone(key), track))


func reset(id: String) -> void:
	clear()
	_cancel_from.clear()
	_rig.fetched.visible = false
	_rig.draw_string(id, 0.0)


func abort(kind: String) -> void:
	if committed or phase not in ["ready", "hold", "release"]:
		return
	_cancel_from.clear()
	var anim := _anim(_name(kind))
	for link: Vector2i in _tracks[_name(kind)]:
		_cancel_from[link.x] = anim.rotation_track_interpolate(link.y, _time)
	withdraw()


func advance(kit, delta: float) -> void:
	var kind: String = kit.held
	var active: bool = kind in TYPES and not _actor.is_hit_stunned() and not _actor.is_defeated() \
			and not _actor.get("is_mounting") and not _actor.get("is_dismounting")
	_gain = move_toward(_gain, 1.0 if active else 0.0, delta * 8.0) if active else 0.0
	if not active:
		return
	_idle_time = fmod(_idle_time + delta, _anim("fd_" + kind + "_idle_weapon").length)
	if kind == "crossbow":
		_rig.crossbow(kit.current_id, loaded == kit.current_id, progress())
	if phase in ["", "fetch"]:
		return
	var event := tick(kind, kit.current_id, delta)
	match event:
		LOADED:
			reset(kit.current_id)
			_rig.crossbow(kit.current_id, true)
			kit.finished.emit("loaded")
		RELEASED:
			var arrow := kind != "throw"
			var source: String = kit.current_id
			# 余量结算可能自动换袋，离弦的这支箭仍由原袋决定外观、伤害和初速。
			var quiver: String = kit._arrows
			var model: Mesh = Rig.missile_for(quiver) if arrow else Rig.mesh_for(source)
			var origin := _rig.hand()
			if kind == "crossbow":
				origin = (_rig.parts[source] as Node3D).to_global(Flight.bolt_offset(model))
			var damage := float(_actor.get("_weapon_damage")) * Profile.ammo_power(source, quiver)
			var speed := Profile.shot_speed(source, quiver)
			var receipt: Dictionary = consume.call(source, kit._arrows) if consume.is_valid() else {}
			if receipt.is_empty():
				kit.cancel()
				return
			if kind == "crossbow":
				loaded = ""
				_rig.crossbow(source, false)
			kit._rack = receipt.rack
			kit._arrows = receipt.arrows
			_rig.select_missile(kit._arrows)
			_rig.bags = receipt.get("bags", [])
			if not arrow:
				kit._want_id = source if receipt.get("main","")==source and source in kit._rack else ""
				kit.target = "throw" if kit._want_id != "" else "empty"
				_rig.parts[source].visible = false
			else:
				_rig.fetched.visible = false
				_rig.present(kit._rack, source, "", kit._quiver)
			Flight.new().launch(_actor, model, origin, kind, damage, speed)
		FINISHED:
			var spent := committed
			reset(kit.current_id)
			if spent:
				# 先让手空下来，真正探背接触下一支后再绑定手掌。
				kit._bind_style("" if kind=="throw" else kit._want_id, kit._want_off, false)
				if kind=="throw" and kit._want_id!="":
					kit._plan()
				kit.finished.emit("spent")
			return


func apply(kind: String) -> void:
	if _gain <= 0.0 or kind not in TYPES:
		return
	var clip := _name(kind)
	var anim := _anim(clip)
	var sample := _idle_time if phase in ["", "fetch"] else minf(_time, anim.length)
	if phase == "reload" and not _actor.get("riding") and not _actor.get("is_moving") and not _actor.get("crouching"):
		_pose.apply(clip, sample, _gain * smoothstep(0, 0.2, minf(sample, anim.length - sample)), Pose.LOWER)
	for link: Vector2i in _tracks[clip]:
		var q := anim.rotation_track_interpolate(link.y, sample)
		if phase == "cancel" and _time < 0.16:
			var from: Quaternion = _cancel_from[link.x]
			q = from.slerp(q, smoothstep(0, 0.16, _time))
		_sk.set_bone_pose_rotation(link.x, _sk.get_bone_pose_rotation(link.x).slerp(q, _gain))
