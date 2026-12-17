extends SkeletonModifier3D
## IAS 取物覆盖右臂，盾牌独用一条正反播的左臂片。行走、跳跃和骑乘保留原动作，挂件在源片的取物帧交接。
const SET: AnimationLibrary = preload("res://action/animations/ias_single.res")
const POLE_SET: AnimationLibrary = preload("res://action/animations/ias_pole.res")
const POLEARM_SET: AnimationLibrary = preload("res://action/animations/ias_polearm.res")
const LANCE_SET: AnimationLibrary = preload("res://action/animations/ias_lance.res")
const POLE_LIBRARIES := {"pole": POLE_SET, "polearm": POLEARM_SET, "lance": LANCE_SET}
const Ranged := preload("res://action/scripts/ranged_motion.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const ARM := ["RightShoulder","RightUpperArm","RightLowerArm","RightHand"]
const LEFT_ARM := ["LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand"]
const SHIELD_CLIP := Rig.SHIELD_CLIP
const SHIELD := "switch_shield"
const FADE := 0.13
const REACH := Profile.REACH
signal transferred(kind: String)
signal finished(kind: String)

var held := "empty"
var shield := false
var target := "empty"
var current_id := ""
var current_off := ""
var _want_id := ""
var _want_off := ""
var _arrows := ""
var _rack: Array = []
var _quiver := "waist"
var rig := Rig.new()
var ranged := Ranged.new()
var active_clip := ""
var action := ""
var _elapsed := 0.0
var _duration := 0.0
var _transferred := false
var _actor: CharacterBody3D
var _ap: AnimationPlayer
var _moves: AnimationNodeStateMachine
var _attacks: AnimationNodeStateMachine
var _nodes := {}
var _tracks := {}
var _sk: Skeleton3D
var _long: Node3D
var _swing_shape: CapsuleShape3D
var _base_height := 0.0
var _base_center := 0.0
var _overlay := 0.0
var _pose_time := 0.0
var _pose: Animation
var _prior := {}
var _crossfade := 0.0
var _traces := false
var _off_item := ""
var _off_gap := 0.0
var _face_track := -1
var _pivot_track := -1


func setup(actor: CharacterBody3D, skeleton: Skeleton3D, tree: AnimationTree) -> void:
	_actor = actor
	_sk = skeleton
	name = "LoadoutMotion"
	skeleton.add_child(self)
	_ap = tree.get_node(tree.anim_player)
	_moves = tree.tree_root.get_node("move_state")
	_attacks = tree.tree_root.get_node("attack_state")
	var library := _ap.get_animation_library(&"")
	for label in SET.get_animation_list():
		if not library.has_animation(label):
			library.add_animation(label, SET.get_animation(label))
		if String(label).begins_with("dsj_attack_combo_"):
			actor.call("_make_mid_animation", String(label) + "_mid")
		if String(label).begins_with("switch_"):
			_tracks[label] = []
			for key: String in ARM:
				var path := NodePath("ren/Skeleton3D:" + key)
				var track := SET.get_animation(label).find_track(path, Animation.TYPE_ROTATION_3D)
				_tracks[label].append(Vector2i(_sk.find_bone(key), track))
	_tracks[SHIELD] = []
	for key: String in LEFT_ARM:
		var track := SHIELD_CLIP.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
		_tracks[SHIELD].append(Vector2i(_sk.find_bone(key), track))
	_face_track = SHIELD_CLIP.find_track(^"Shield", Animation.TYPE_ROTATION_3D)
	_pivot_track = SHIELD_CLIP.find_track(^"Shield", Animation.TYPE_POSITION_3D)
	for style: String in POLE_LIBRARIES:
		var motions: AnimationLibrary = POLE_LIBRARIES[style]
		for label in motions.get_animation_list():
			if not library.has_animation(label):
				library.add_animation(label, motions.get_animation(label))
			if String(label).begins_with("fd_" + style + "_attack_combo_"):
				actor.call("_make_mid_animation", String(label) + "_mid")
	for label in Ranged.LIB.get_animation_list():
		if not library.has_animation(label):
			library.add_animation(label, Ranged.LIB.get_animation(label))
		if String(label).begins_with("fd_fist_attack_combo_"):
			actor.call("_make_mid_animation", String(label) + "_mid")
	for label in library.get_animation_list():
		var clip := String(label)
		if not clip.begins_with("dsj_"):
			continue
		var state := clip.trim_prefix("dsj_")
		for sm in [_moves, _attacks]:
			if sm.has_node(state):
				var n := sm.get_node(state) as AnimationNodeAnimation
				if n == null:
					continue
				if not _nodes.has(state):
					_nodes[state] = []
				_nodes[state].append(n)
	# 盾没有单独的收势片。按该方向的盾挡逆放，避免突然跳到双手或剑挡姿势。
	for dir in ["up","down","left","right"]:
		var key := "dun_block_" + str(dir)
		if not library.has_animation(key + "_recover"):
			var reverse: Animation = actor.call("_make_reversed", library.get_animation(key))
			library.add_animation(key + "_recover", reverse)
	rig.setup(_sk)
	ranged.setup(actor, _sk, rig)
	_long = _sk.get_node("WeaponSocket/Weapon")
	_long.visible = false
	var hit: CollisionShape3D = _actor.get("weapon_hitbox")
	_swing_shape = hit.shape.duplicate() as CapsuleShape3D
	hit.shape = _swing_shape
	_base_height = _swing_shape.height
	_base_center = hit.position.z
	_bind_style("", "", false)
	_traces = OS.get_cmdline_user_args().has("--trace-loadout")


func busy() -> bool:
	return action != "" or ranged.phase != ""


func unarmed() -> bool:
	return held == "empty" and not shield


func start_ranged() -> bool:
	if busy() or held not in ["bow", "throw"] or not ranged.consume.is_valid():
		return false
	if held == "bow" and not retrieve_arrow(_quiver):
		return false
	ranged.begin(held == "bow")
	return true


func interrupt_ranged(immediate := false) -> void:
	if ranged.phase == "" or ranged.committed:
		return
	if immediate or ranged.phase == "fetch":
		cancel()
	else:
		ranged.abort(held)


func single() -> bool:
	return Profile.accepts_shield(current_id)


func permits_melee() -> bool:
	return not busy() and (unarmed() or held in ["pole", "back", "side"])


func permits_guard() -> bool:
	return permits_melee() or (shield and not busy())


func thrust_only() -> bool:
	return held == "pole" and Profile.thrust_only(current_id)


func clip_for(state: String) -> String:
	if shield and state.begins_with("block_"):
		return "dun_" + state
	if held == "empty":
		if state.begins_with("block_"):
			return "fd_fist_block_recover" if state.ends_with("_recover") else "fd_fist_block"
		return "fd_fist_" + state
	if held in ["bow", "throw"] and state == "idle_weapon":
		return "fd_" + held + "_idle_weapon"
	if held == "pole":
		var style := Profile.pole_style(current_id)
		var target := state
		if thrust_only() and state.begins_with("attack_"):
			# 两向武器保留左右格挡。横向进攻节点和连招的两端均改到本组下刺。
			target = state.replace("_left", "_thrust").replace("_right", "_thrust")
		return "fd_" + style + "_" + target
	if not single():
		return "s_" + state
	return "dsj_" + state


func _bind_style(id: String, off: String, smooth: bool) -> void:
	current_id = id
	held = Profile.kind(id) if id != "" else "empty"
	current_off = off if (id == "" or Profile.accepts_shield(id)) and off in _rack and Profile.kind(off) == "shield" else ""
	shield = current_off != ""
	rig.present(_visible_rack(), current_id, current_off, _quiver, smooth)
	for state: String in _nodes:
		var clip := clip_for(state)
		if not _ap.has_animation(clip):
			continue
		for node: AnimationNodeAnimation in _nodes[state]:
			if node.animation != clip:
				node.animation = clip
	_actor.set("has_weapon", held not in ["empty", "bow", "throw"])
	var hit: CollisionShape3D = _actor.get("weapon_hitbox")
	var area: Area3D = _actor.get("weapon_area")
	if not _actor.get("is_attacking") and not _actor.get("is_blocking"):
		hit.disabled = true
		area.set("damage", 0.0)
	var reach := rig.reach(current_id)
	_swing_shape.height = _base_height if held == "back" else maxf(0.12, reach - 0.052)
	hit.position.z = _base_center if held == "back" else (reach + 0.052) * 0.5
	area.set("weapon_type", Profile.pole_style(id) if held == "pole" else ("onehand" if single() else "greatsword"))
	area.set("visual_reach", reach)
	area.set("_has_prev_xform", false)
	if not _actor.get("riding") and not _actor.get("is_mounting") and not _actor.get("is_dismounting"):
		var playback: AnimationNodeStateMachinePlayback = _actor.get("move_sm")
		if playback and _actor.get("initialized"):
			var old := String(playback.get_current_node())
			if old != "jump":
				var stance := old.trim_suffix("_weapon").trim_suffix("_empty")
				var goal := stance + ("_weapon" if _actor.get("has_weapon") else "_empty")
				if _moves.has_node(goal) and old != goal:
					playback.start(goal)
					_actor.set("last_anim_state", goal)


func equip(items: Array, main: String, off: String, arrows: String, place: String, animate: bool) -> void:
	_rack = items.duplicate()
	_want_id = main if main in items and Profile.primary(main) else ""
	_want_off = off if off in items and Profile.kind(off) == "shield" and (_want_id == "" or Profile.accepts_shield(_want_id)) else ""
	_arrows = arrows if arrows in items and Profile.kind(arrows) == "arrows" else ""
	target = Profile.kind(_want_id) if _want_id != "" else "empty"
	if _quiver != place or _arrows == "" or current_id != _want_id:
		rig.fetched.visible = false
	_quiver = place
	if not animate or _actor.is_defeated() or ranged.phase != "":
		cancel()
		return
	if busy():
		return
	if current_id == _want_id and current_off == _want_off:
		_bind_style(current_id, current_off, true)
		return
	rig.present(_visible_rack(), current_id, current_off, _quiver, true)
	_continue()


func _visible_rack() -> Array:
	# 衣箱中卸下的旧物要保留到各自的交接帧。
	var visible := _rack.duplicate()
	for id in [current_id, current_off]:
		if id != "" and id not in visible:
			visible.append(id)
	return visible


func _continue() -> void:
	if current_off != "" and current_off != _want_off:
		_start("put", "shield")
	elif current_id != _want_id:
		if current_id != "":
			_start("put", held)
		else:
			_start("take", target)
	elif current_off != _want_off:
		_start("take", "shield")
	else:
		_bind_style(current_id, current_off, true)
		finished.emit(held)


func retrieve_arrow(source: String) -> bool:
	if busy() or held != "bow" or _arrows == "" or source != _quiver:
		return false
	rig.fetched.visible = false
	_start("arrow", source)
	return true


func _start(verb: String, kind: String) -> void:
	action = verb
	if kind == "shield":
		active_clip = SHIELD
		_pose = SHIELD_CLIP
		_off_item = current_off if verb == "put" else _want_off
		_off_gap = 0.0
		for id in _visible_rack():
			if id == _off_item:
				break
			if Profile.kind(id) == "shield":
				_off_gap += .066
	else:
		active_clip = REACH[kind]
		_pose = SET.get_animation(active_clip)
	_elapsed = 0.0
	_duration = _pose.length + FADE * 2.0
	_transferred = false
	_overlay = 0.0
	_pose_time = _pose.length if verb == "put" else 0.0
	if _traces:
		print("[换装] ", action, " ", kind, " ", active_clip, " ", _duration, "s")


func cancel() -> void:
	ranged.reset(current_id)
	_elapsed = 0.0
	action = ""
	active_clip = ""
	_overlay = 0.0
	_crossfade = 0.0
	_prior.clear()
	rig.fetched.visible = false
	_bind_style(_want_id, _want_off, false)


func _handoff() -> void:
	_transferred = true
	if active_clip == SHIELD:
		_bind_style(current_id, _off_item if action == "take" else "", false)
		return
	if action == "arrow":
		rig.fetched.visible = true
		transferred.emit("arrow")
		return
	_prior.clear()
	for bone_name in ["LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand", "Spine", "Chest", "UpperChest"]:
		var idx := _sk.find_bone(bone_name)
		_prior[idx] = _sk.get_bone_pose_rotation(idx)
	_crossfade = FADE
	_bind_style("" if action == "put" else _want_id, current_off, true)
	transferred.emit(held)


func advance(delta: float) -> void:
	rig.advance(delta)
	ranged.advance(self, delta)
	_crossfade = maxf(0.0, _crossfade - delta)
	if action == "":
		return
	_elapsed = minf(_elapsed + delta, _duration)
	var reverse := action == "put"
	var t := clampf(_elapsed - FADE, 0.0, _pose.length)
	_pose_time = _pose.length - t if reverse else t
	_overlay = smoothstep(0.0, FADE, minf(_elapsed, _duration - _elapsed))
	var contact := float(_pose.get_meta("contact")) if active_clip == SHIELD else 0.0
	if not _transferred and _elapsed >= FADE + (_pose.length - contact if reverse else contact):
		_handoff()
	if active_clip == SHIELD and current_off == _off_item:
		# 仅在盾已扣上左臂时读相对姿势。松扣后盾锁在背上，空手继续回位。
		var turn := _pose.rotation_track_interpolate(_face_track, _pose_time)
		var pos := _pose.position_track_interpolate(_pivot_track, _pose_time)
		var xf := Transform3D(Basis(turn), pos)
		if _off_gap > 0.0:
			var gap := _off_gap * (1.0 - smoothstep(contact, contact + .25, _pose_time))
			xf = xf.translated_local(Vector3(0, 0, -gap))
		rig.parts[current_off].transform = xf
	if _elapsed >= _duration:
		var arrow := action == "arrow"
		action = ""
		active_clip = ""
		_overlay = 0.0
		if arrow:
			if ranged.phase == "fetch":
				ranged._enter("ready")
			else:
				finished.emit("arrow")
		else:
			_continue()


func _process_modification() -> void:
	ranged.apply(held)
	if _crossfade > 0.0:
		for idx: int in _prior:
			var initial: Quaternion = _prior[idx]
			_sk.set_bone_pose_rotation(idx, initial.slerp(_sk.get_bone_pose_rotation(idx), 1.0 - _crossfade / FADE))
	if _overlay <= 0.0 or active_clip == "":
		return
	for link: Vector2i in _tracks[active_clip]:
		var pose := _pose.rotation_track_interpolate(link.y, _pose_time)
		_sk.set_bone_pose_rotation(link.x, _sk.get_bone_pose_rotation(link.x).slerp(pose, _overlay))

