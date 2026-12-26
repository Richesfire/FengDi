extends SkeletonModifier3D
## 主手和盾各自推进，接触实物时才切挂点。行走、跳跃和骑乘保留原动作。
const Sounds := preload("res://action/scripts/sound_events.gd")
const SET: AnimationLibrary = preload("res://action/animations/ias_single.res")
const POLE_SET: AnimationLibrary = preload("res://action/animations/ias_pole.res")
const POLEARM_SET: AnimationLibrary = preload("res://action/animations/ias_polearm.res")
const LANCE_SET: AnimationLibrary = preload("res://action/animations/ias_lance.res")
const POLE_LIBRARIES := {"pole": POLE_SET, "polearm": POLEARM_SET, "lance": LANCE_SET}
const CharacterMotion := preload("res://action/scripts/character_motion.gd")
const Ranged := preload("res://action/scripts/ranged_motion.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const ARM := ["RightShoulder","RightUpperArm","RightLowerArm","RightHand"]
const LEFT_ARM := ["LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand"]
const SHIELD_CLIP := Rig.SHIELD_CLIP
const SHIELD := "switch_shield"
const FADE := 0.13
const BODY_FADE := .19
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
var _resume_throw := false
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
var _overlay := 0.0
var _pose_time := 0.0
var _prior := {}
var _crossfade := 0.0
var _traces := false
var _face_track := -1
var _pivot_track := -1


# 每只手只保留正在做的这一件事。time 沿同一条「空手 → 接触 → 握持」时间轴，
# 改主意时只改方向，不重播起手，也不把中途滚过的武器排成队。
class Reach:
	var item := ""
	var kind := ""
	var clip := ""
	var pose: Animation
	var taking := false
	var attached := false
	var time := 0.0
	var contact := 0.0
	var duration := 0.0
	var start := {}
	var gap := 0.0
	var grip := Vector3.ZERO
	var turns := {}
	var links: Array[Vector2i] = []

	# 走动时起点也在更新。跨过 180 度仍沿上一帧的旋向，不在半途改走另一侧。
	func blend(slot: int, a: Basis, b: Basis, u: float) -> Basis:
		var delta := (b * a.inverse()).get_rotation_quaternion()
		var previous: Quaternion = turns.get(slot, Quaternion.IDENTITY)
		if delta.dot(previous) < 0.0:
			delta = -delta
		turns[slot] = delta
		return Basis(Quaternion.IDENTITY.slerpni(delta, u)) * a

	func remaining() -> float:
		if attached != taking:
			return absf(time - contact)
		return duration - time if taking else time

	# 两种起手行程不同。交接后沿同一段原片取样，总时长与出箭节奏保持一致。
	func arrow_time() -> float:
		return (time - contact) * (pose.length + FADE) / (duration - contact)

	func sample() -> float:
		if kind in ["shield", "bow"]:
			return time * pose.length / duration
		if kind == "arrow":
			return clampf(arrow_time(), 0.0, pose.length)
		var t := maxf(0.0, (time - contact) / (duration - contact))
		# 背取片中段转腕快，首尾有停留。把时间留给越过肩峰的弧线。
		if clip == "switch_up":
			t += .048 * sin(TAU * t)
		return t * pose.length

	func weight() -> float:
		if kind == "arrow":
			return smoothstep(0.0, contact, time) * (1.0 - smoothstep(pose.length, pose.length + FADE, arrow_time()))
		if kind in ["shield", "bow"]:
			return smoothstep(0.0, .135, minf(time, duration - time))
		return smoothstep(0.0, contact, time) * smoothstep(0.0, .142, duration - time)

var _main: Reach
var _off: Reach
var _last := {}
var _upper: Array[int] = []
var _chest: int


func setup(actor: CharacterBody3D, skeleton: Skeleton3D, tree: AnimationTree, combo_ratio: float) -> void:
	_actor = actor
	_sk = skeleton
	_chest = _sk.find_bone(Rig.CHEST)
	for bone in Ranged.UPPER:
		_upper.append(_sk.find_bone(bone))
	name = "LoadoutMotion"
	skeleton.add_child(self)
	_ap = tree.get_node(tree.anim_player)
	_moves = tree.tree_root.get_node("move_state")
	_attacks = tree.tree_root.get_node("attack_state")
	var library := _ap.get_animation_library(&"")
	CharacterMotion.add_style(library, SET, "dsj", combo_ratio)
	for label in SET.get_animation_list():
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
		CharacterMotion.add_style(library, POLE_LIBRARIES[style], "fd_" + style, combo_ratio)
	CharacterMotion.add_style(library, Ranged.LIB, "fd_fist", combo_ratio)
	for family in Ranged.TYPES:
		var idle := "fd_" + str(family) + "_idle_weapon"
		if not library.has_animation(idle):
			library.add_animation(idle, Ranged.Pose.LIB.get_animation(idle) if family == "crossbow" else Ranged.LIB.get_animation(idle))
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
			var reverse: Animation = CharacterMotion.reversed_clip(library.get_animation(key))
			library.add_animation(key + "_recover", reverse)
	rig.setup(_sk, actor)
	ranged.setup(actor, _sk, rig)
	_long = _sk.get_node("WeaponSocket/Weapon")
	_long.visible = false
	var hit: CollisionShape3D = _actor.get("weapon_hitbox")
	hit.shape = hit.shape.duplicate()
	_bind_style("", "", false)
	_traces = OS.get_cmdline_user_args().has("--trace-loadout")


func busy() -> bool:
	return _resume_throw or action != "" or ranged.phase != ""


func unarmed() -> bool:
	return held == "empty" and not shield


func start_ranged() -> bool:
	if busy() or held not in Ranged.TYPES or not ranged.consume.is_valid():
		return false
	if (held == "crossbow" and _arrows == "") or (_actor.get("riding") and not Profile.mounted(current_id)):
		return false
	if held == "bow" and not retrieve_arrow(_quiver):
		return false
	ranged.begin(held, current_id, _actor.melee.mastery)
	return true


func interrupt_ranged(immediate := false) -> void:
	if ranged.phase == "" or ranged.committed:
		return
	if immediate or ranged.phase in ["fetch", "reload"]:
		cancel()
	else:
		ranged.abort(held)


func single() -> bool:
	return Profile.style(current_id, shield) in ["side", "pole"]


func permits_melee() -> bool:
	return not busy() and (not _actor.get("riding") or Profile.mounted(current_id)) and (unarmed() or held in ["pole", "back", "side"])


func permits_guard() -> bool:
	return permits_melee() or (shield and not busy())


func thrust_only() -> bool:
	return held == "pole" and Profile.thrust_only(current_id, shield)


func clip_for(state: String) -> String:
	return Profile.clip(current_id, shield, state)


func _bind_style(id: String, off: String, smooth: bool) -> void:
	current_id = id
	held = Profile.kind(id) if id != "" else "empty"
	current_off = off if (id == "" or Profile.accepts_shield(id)) and (off in _rack or off == current_off) and Profile.kind(off) == "shield" else ""
	shield = current_off != ""
	rig.present(_visible_rack(), current_id, current_off, _quiver, smooth)
	for state: String in _nodes:
		var clip := clip_for(state)
		if not _ap.has_animation(clip):
			continue
		for node: AnimationNodeAnimation in _nodes[state]:
			if node.animation != clip:
				node.animation = clip
	_actor.set("has_weapon", held not in ["empty", "bow", "throw", "crossbow"])
	var hit: CollisionShape3D = _actor.get("weapon_hitbox")
	var area: Area3D = _actor.get("weapon_area")
	if not _actor.get("is_attacking") and not _actor.get("is_blocking"):
		hit.disabled = true
		area.set("damage", 0.0)
	rig.bind_blade(id, current_off, area)
	if not _actor.get("riding") and not _actor.get("is_mounting") and not _actor.get("is_dismounting"):
		var playback: AnimationNodeStateMachinePlayback = _actor.get("move_sm")
		if playback and _actor.get("initialized"):
			var old := String(playback.get_current_node())
			if old != "jump":
				var stance := old.trim_suffix("_weapon").trim_suffix("_empty")
				var goal := stance + ("_weapon" if _actor.get("has_weapon") else "_empty")
				if _moves.has_node(goal) and old != goal:
					if smooth:
						# 同步到当前步态相位，不让换武器把跑步重置到第一帧。
						if not _moves.has_transition(old, goal):
							var edge := AnimationNodeStateMachineTransition.new()
							edge.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_SYNC
							edge.xfade_time = FADE
							edge.reset = false
							_moves.add_transition(old, goal, edge)
						playback.travel(goal)
					else:
						playback.start(goal)
					_actor.set("last_anim_state", goal)


func equip(items: Array, main: String, off: String, arrows: String, place: String, animate: bool, bags := []) -> void:
	_resume_throw = false
	var changed := _rack != items or _quiver != place or rig.bags != bags
	rig.bags = bags
	_rack = items.duplicate()
	_want_id = main if main in items and Profile.primary(main) else ""
	_want_off = off if off in items and Profile.kind(off) == "shield" and (_want_id == "" or Profile.accepts_shield(_want_id)) else ""
	_arrows = arrows if arrows in items and Profile.kind(arrows) == "arrows" else ""
	rig.select_missile(_arrows)
	if ranged.loaded not in _rack or _arrows == "":
		ranged.loaded = ""
	target = Profile.kind(_want_id) if _want_id != "" else "empty"
	if _quiver != place or _arrows == "" or current_id != _want_id:
		rig.fetched.visible = false
	_quiver = place
	if not animate or _actor.is_defeated() or ranged.phase != "":
		cancel()
		return
	if busy():
		if changed:
			rig.present(_visible_rack(), current_id, current_off, _quiver, true)
		if _main and _main.kind != "arrow":
			_main.taking = _main.item == _want_id
		if _off:
			_off.taking = _off.item == _want_off
		_plan()
		return
	if current_id == _want_id and current_off == _want_off:
		_bind_style(current_id, current_off, true)
		return
	rig.present(_visible_rack(), current_id, current_off, _quiver, true)
	_plan()


func _visible_rack() -> Array:
	# 衣箱中卸下的旧物要保留到各自的交接帧。
	var visible := _rack.duplicate()
	for id in [current_id, current_off, _main.item if _main and _main.kind != "arrow" else "", _off.item if _off else ""]:
		if id != "" and id not in visible:
			visible.append(id)
	return visible


static func arrow_reach(place: String, arrows: String) -> Reach:
	var arrow := Reach.new()
	arrow.kind = "arrow"
	arrow.item = arrows
	arrow.taking = true
	arrow.attached = false
	arrow.clip = REACH["rear" if place == "rear" else "waist"]
	arrow.pose = SET.get_animation(arrow.clip)
	arrow.contact = 0.20 if place == "rear" else 0.17
	arrow.duration = arrow.pose.length + FADE * 2.0
	return arrow


func _reach(kind: String, id: String, taking: bool, chain := false) -> Reach:
	if kind == "throw" and taking and not chain:
		return spear_reach(rig,id)
	var r := Reach.new()
	r.kind = kind
	r.item = id
	r.taking = taking
	r.attached = not taking
	if kind in ["shield", "bow"]:
		# 背弓也交给左手。借用同一条探背轨迹，手掌对准弓把，不读盾面的转动。
		r.clip = SHIELD
		r.pose = SHIELD_CLIP
		r.duration = .81 if kind == "shield" else .72
		r.contact = float(r.pose.get_meta("contact")) * r.duration / r.pose.length
		if kind == "shield":
			for entry in _visible_rack():
				if entry == id:
					break
				if Profile.kind(entry) == "shield":
					r.gap += .066
	else:
		r.clip = REACH[kind]
		r.pose = SET.get_animation(r.clip)
		r.grip = rig.grip_for(id)
		r.contact = .20 if kind == "side" else .25
		r.duration = r.contact + (.355 if kind == "side" else .465)
	if chain:
		r.start = _last.duplicate()
		if kind == "side":
			r.contact += .035
			r.duration += .035
	r.time = 0.0 if taking else r.duration
	if _traces:
		print("[换装] ", "take " if taking else "put ", id, " ", r.clip, " ", r.duration, "s")
	return r


func _plan() -> void:
	# 左右手能各自收放。弓和盾共用左手，双手武器等盾离臂后才能上手。
	if _main and not _main.taking and not _main.attached and _want_id != "" and _main.item != _want_id \
			and _main.kind != "bow" and target != "bow" and (current_off == "" or Profile.accepts_shield(_want_id)):
		# 同手换装直接从松手姿势接过去，不先放下再重新举起。
		_main = _reach(target, _want_id, true, true)
	if _main == null and current_id != _want_id:
		if current_id != "":
			_main = _reach(held, current_id, false)
		elif (current_off == "" or Profile.accepts_shield(_want_id)) and (target != "bow" or _off == null):
			_main = _reach(target, _want_id, true)
	if _off == null and current_off != _want_off:
		if current_off != "":
			_off = _reach("shield", current_off, false)
		elif _can_reach_shield():
			_off = _reach("shield", _want_off, true)
	_sync_action()


func _can_reach_shield() -> bool:
	# 弓和盾共用左手。双手剑、戟和长枪则能由右手独自归背。
	if _main and _main.kind == "bow":
		return false
	if current_id == "" or Profile.accepts_shield(current_id):
		return true
	return _main != null and not _main.taking and _main.kind in ["back","pole"]


func _sync_action() -> void:
	rig.transferring_main = _main != null
	var r := _main if _main else _off
	if not r:
		action = ""
		active_clip = ""
		_overlay = 0.0
		return
	action = "arrow" if r.kind == "arrow" else ("take" if r.taking else "put")
	active_clip = r.clip
	_elapsed = r.time if r.taking else r.duration - r.time
	_duration = r.duration
	_overlay = r.weight()
	_pose_time = r.sample()
	_transferred = r.attached == r.taking


func retrieve_arrow(source: String) -> bool:
	if busy() or held != "bow" or _arrows == "" or source != _quiver:
		return false
	rig.fetched.visible = false
	_main = arrow_reach(source, _arrows)
	_sync_action()
	return true


func cancel(on_hit := false) -> void:
	# 已离手的标枪不会在受击时补回手心。硬直结束再探背，阵亡和上马期间不执行。
	var released := held == "throw" and ranged.committed
	var reaching := _main != null and _main.kind == "throw" and _main.taking and not _main.attached
	_resume_throw = on_hit and target == "throw" and _want_id in _rack and (released or reaching or _resume_throw)
	ranged.reset(current_id)
	_main = null
	_off = null
	_sync_action()
	_crossfade = 0.0
	_prior.clear()
	_last.clear()
	rig.fetched.visible = false
	_bind_style("" if _resume_throw else _want_id, _want_off, false)


func _handoff(r: Reach) -> void:
	if r.kind in ["shield", "arrow"]:
		Sounds.at(_actor, "gear", -2.0)
	else:
		Sounds.at(_actor, "draw" if r.taking else "sheathe")
	r.attached = r.taking
	r.start.clear()
	if r.kind == "shield":
		_bind_style(current_id, r.item if r.taking else "", true)
	elif r.kind == "arrow":
		rig.fetched.visible = true
		transferred.emit("arrow")
	else:
		# 骨架修饰器执行后会恢复底层姿势，必须从上一帧真正画出来的姿势过渡。
		_prior = _last.duplicate()
		for bone: Vector2i in _tracks[r.clip]:
			_prior.erase(bone.x)
		if _off:
			# 左臂已由取盾片驱动，不将这一帧再叠回左臂。
			for bone: Vector2i in _tracks[_off.clip]:
				_prior.erase(bone.x)
		_crossfade = BODY_FADE
		_bind_style(r.item if r.taking else "", current_off, true)
		transferred.emit(held)
	if not r.attached and r.item not in _rack and rig.parts.has(r.item):
		rig.parts[r.item].hide()


func _step(r: Reach, dt: float) -> void:
	r.time = clampf(r.time + (dt if r.taking else -dt), 0.0, r.duration)
	if r.remaining() > .000001:
		return
	if r.attached != r.taking:
		r.time = r.contact
		_handoff(r)
		return
	if r == _off:
		_off = null
	else:
		_main = null


func advance(delta: float) -> void:
	if _resume_throw:
		if _actor.is_hit_stunned() or _actor.is_defeated() or _actor.get("health") <= 0.0 \
				or _actor.get("is_mounting") or _actor.get("is_dismounting"):
			return
		_resume_throw = false
		_plan()
	ranged.advance(self, delta)
	# 在交接点切开本帧时间，剩余部分交给下一段，低帧率也不吞掉动作时间。
	while delta > 0.0 and (_main or _off):
		var dt := delta
		if _main:
			dt = minf(dt, _main.remaining())
		# 两臂同时探背。只把较短的取盾前段放慢到右手松剑的时刻，
		# 盾离背后恢复原速。反向或改选时从当下的余量重算，不回跳。
		var shield_rate := 1.0
		if _off:
			var until_contact := _off.remaining()
			if _off.taking and not _off.attached and _main and _main.attached and not _main.taking \
					and not Profile.accepts_shield(_main.item) and _main.remaining() > until_contact:
				shield_rate = until_contact / _main.remaining()
			else:
				dt = minf(dt, until_contact)
		_blend_step(dt)
		var arrow := action == "arrow"
		# 同帧交接先卸下占用双手的物品，再把另一件挂上。
		if _off and not _off.taking:
			_step(_off, dt)
			if _main:
				_step(_main, dt)
		else:
			if _main:
				_step(_main, dt)
			if _off:
				_step(_off, dt * shield_rate)
		delta -= dt
		_plan()
		if not _main and not _off:
			# 末帧可能正好跨过片尾。强制落回精确的握持/背挂姿势，不遗留弓的局部腕角。
			if not arrow:
				rig.present(_rack, current_id, current_off, _quiver, true)
			if arrow and ranged.phase == "fetch":
				ranged._enter("ready")
			else:
				finished.emit("arrow" if arrow else held)
	_blend_step(delta)


func _blend_step(delta: float) -> void:
	rig.advance(delta)
	_crossfade = maxf(0.0, _crossfade - delta)


# 原骨架的肩、肘、掌分别位于 Shoulder、UpperArm、Hand。只转关节，保留骨长和原片腕向。
static func _place_hand(sk: Skeleton3D, links: Array, target_pos: Vector3, start: Array = [], weight := 1.0, guide := Vector3.ZERO, r: Reach = null) -> void:
	var root: int = links[0].x
	var elbow: int = links[1].x
	var palm: int = links[3].x
	var a := sk.get_bone_global_pose(root)
	var b := sk.get_bone_global_pose(elbow)
	var c := sk.get_bone_global_pose(palm)
	var u := b.origin - a.origin
	var v := c.origin - b.origin
	var axis := (target_pos - a.origin).normalized()
	var bend := u.slide(axis).normalized()
	if not start.is_empty():
		var from_elbow: Transform3D = start[1]
		var elbow_axis := from_elbow.origin.lerp(b.origin, weight) - a.origin
		var travel := smoothstep(0.0, .31, guide.length())
		if r.clip == "switch_up" or not r.start.is_empty():
			guide += axis.cross(guide) * .94
		bend = elbow_axis.lerp(guide, travel).slide(axis).normalized()
	if axis.is_zero_approx() or bend.is_zero_approx():
		return
	var d := clampf(a.origin.distance_to(target_pos), absf(u.length() - v.length()) + .001, u.length() + v.length() - .001)
	var along := (u.length_squared() - v.length_squared() + d * d) / (2.0 * d)
	var arm := axis * along + bend * sqrt(maxf(0.0, u.length_squared() - along * along))
	a.basis = Basis(Quaternion(u.normalized(), arm.normalized())) * a.basis
	b.origin = a.origin + arm
	b.basis = Basis(Quaternion(v.normalized(), (axis * d - arm).normalized())) * b.basis
	c.origin = a.origin + axis * d
	if not start.is_empty():
		# 两端都对准同一根肢段后只剩扭转。用原肘位引导，避免肘部掠过轴线时翻面。
		var first: Transform3D = start[0]
		var second: Transform3D = start[1]
		var last: Transform3D = start[2]
		var turn_a := Quaternion((second.origin - first.origin).normalized(), arm.normalized())
		var turn_b := Quaternion((last.origin - second.origin).normalized(), (c.origin - b.origin).normalized())
		a.basis = r.blend(0, Basis(turn_a) * first.basis, a.basis, weight)
		b.basis = r.blend(1, Basis(turn_b) * second.basis, b.basis, weight)
		c.basis = r.blend(2, last.basis, c.basis, weight)
	sk.set_bone_global_pose(root, a)
	sk.set_bone_global_pose(elbow, b)
	sk.set_bone_global_pose(palm, c)


static func _draw_part(_sk: Skeleton3D, rig: Rig, _chest: int, r: Reach, links: Array, base: Transform3D, start: Array) -> void:
	var palm: int = links[3].x
	var hand := _sk.get_bone_global_pose(palm)
	var seat := rig.seat_for(r.item)
	var t := clampf((r.time - r.contact) / (r.duration - r.contact), 0.0, 1.0)
	var shaft := not r.grip.is_zero_approx()
	var body := _sk.get_bone_global_pose(_chest).basis * _sk.get_bone_global_rest(_chest).basis.inverse()
	var goal := hand.origin
	if not start.is_empty():
		_place_hand(_sk, links, seat * r.grip)
		# 空手往返时绕开胸口和头侧，不让几根骨骼各自的最短旋转把手甩到身后。
		var u := r.weight()
		var arc := Vector3(0, .03, .13)
		var guide := Vector3(-.15, -.08, 0)
		var distance := base.origin.distance_to(seat * r.grip)
		if r.clip == "switch_up" or not r.start.is_empty():
			arc = Vector3(-.17 if r.start.is_empty() else -.31, .12, .26)
			guide = Vector3(-.48, .0, .0)
		var sweep := sin(PI * u) * smoothstep(0.0, .55, distance)
		goal = base.origin.lerp(seat * r.grip, u) + body * arc * sweep
		_place_hand(_sk, links, goal, start, u, body * guide * sweep, r)
		return
	else:
		var reach := 1.0 - smoothstep(0.0, .38, t)
		if r.kind == "bow":
			reach *= smoothstep(r.contact - .13, r.contact, r.time)
		goal = hand.origin.lerp(seat * r.grip, reach)
		if shaft:
			# 杆长超过臂展。先向右让开头肩，再转杆和滑手。
			goal += body * Vector3.LEFT * (.36 * sin(PI * t) * smoothstep(0.0, .26, 1.0 - t))
	if not goal.is_equal_approx(hand.origin):
		_place_hand(_sk, links, goal)
		hand = _sk.get_bone_global_pose(palm)
	if not r.attached:
		return
	var part: Node3D = rig.parts[r.item]
	var release := smoothstep(0.0, .84 if shaft else .32, t)
	var basis := seat.basis.slerp(hand.basis, release)
	if shaft:
		# 不能照搬背剑片中刀尖向下翻转的轨迹。先让杆身直立，离肩后再向持握方向倾斜。
		var axis := seat.basis.x.slerp(body.y, smoothstep(0.0, .44, t))
		axis = axis.slerp(hand.basis.x, smoothstep(.52, .92, t))
		basis = Basis(Quaternion(basis.x.normalized(), axis.normalized())) * basis
	elif r.kind == "bow":
		# 盾片只借探背的臂形。弓身沿原挂向转入持弓姿势，不跟随空手的翻腕。
		basis = seat.basis.slerp(base.basis, smoothstep(.31, .94, t))
	var pivot := hand.origin.lerp(seat * r.grip, 1.0 - smoothstep(0.0, .10, t))
	var at := Transform3D(basis, pivot - basis * r.grip * (1.0 - release))
	part.transform = hand.affine_inverse() * at * Transform3D.IDENTITY.interpolate_with(rig.held_grip(r.item), release)


## 实战、野战弓手和演武共用同一伸手曲线。只在手指接触箭杆前后校正右臂，保留步态与骑姿。
static func apply_arrow(sk: Skeleton3D, carry: Rig, r: Reach) -> void:
	if r.links.is_empty():
		for key: String in ARM:
			var track := r.pose.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
			r.links.append(Vector2i(sk.find_bone(key), track))
	var amount := r.weight()
	var sample := r.sample()
	for link: Vector2i in r.links:
		var pose := r.pose.rotation_track_interpolate(link.y, sample)
		sk.set_bone_pose_rotation(link.x, sk.get_bone_pose_rotation(link.x).slerp(pose, amount))
	if not carry.parts.has(r.item):
		return
	var delta := r.arrow_time()
	var grip := carry.arrow_grip(r.item)
	var hand := sk.get_bone_global_pose(r.links[3].x)
	# 手掌先捏住露在袋口外的箭，沿袋轴提起，随后交还原片的肩肘轨迹。
	var align := smoothstep(r.contact * 0.57, r.contact, r.time) * (1.0 - smoothstep(0.035, 0.205, delta))
	if align > 0.0:
		var away := carry.seat_for(r.item).basis.x.normalized()
		var target := grip + away * (0.19 * smoothstep(0.0, 0.16, delta))
		_place_hand(sk, r.links, hand.origin.lerp(target, align))
		hand = sk.get_bone_global_pose(r.links[3].x)
	if delta >= 0.0:
		carry.guide_arrow(r.item, hand, delta)


static func spear_reach(carry: Rig, id: String) -> Reach:
	var r := Reach.new()
	r.item = id
	r.kind = "throw"
	r.clip = REACH.throw
	r.pose = SET.get_animation(r.clip)
	r.taking = true
	r.grip = carry.grip_for(id)
	r.contact = .25
	r.duration = .715
	return r


## 野战和玩家共用探背原片、触杆位置、转腕与滑握过程。
static func apply_spear(sk: Skeleton3D, carry: Rig, r: Reach) -> void:
	if r.links.is_empty():
		for key: String in ARM:
			var track := r.pose.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
			r.links.append(Vector2i(sk.find_bone(key), track))
	var base := sk.get_bone_global_pose(r.links[3].x)
	var start := []
	if r.time < r.contact:
		start = [sk.get_bone_global_pose(r.links[0].x),sk.get_bone_global_pose(r.links[1].x),base]
	for link: Vector2i in r.links:
		var pose := r.pose.rotation_track_interpolate(link.y,r.sample())
		var amount := r.weight() if start.is_empty() or link.x == r.links[2].x else 1.0
		sk.set_bone_pose_rotation(link.x,sk.get_bone_pose_rotation(link.x).slerp(pose,amount))
	_draw_part(sk,carry,sk.find_bone("UpperChest"),r,r.links,base,start)


func _apply_reach(r: Reach) -> void:
	if r.kind == "throw" and r.start.is_empty():
		apply_spear(_sk, rig, r)
		return
	if r.kind == "arrow":
		apply_arrow(_sk, rig, r)
		return
	var links: Array = _tracks[r.clip]
	var sample := r.sample()
	var amount := r.weight()
	var base := {}
	for link: Vector2i in links:
		var original := _sk.get_bone_pose_rotation(link.x)
		if r.time < r.contact and r.start.has(link.x):
			var snapshot: Quaternion = r.start[link.x]
			original = snapshot if r.taking else original.slerp(snapshot, smoothstep(0.0, r.contact, r.time))
			_sk.set_bone_pose_rotation(link.x, original)
		base[link.x] = original
	var idle_hand := _sk.get_bone_global_pose(links[3].x)
	var start := []
	if r.kind not in ["bow", "shield"] and r.time < r.contact:
		start = [_sk.get_bone_global_pose(links[0].x), _sk.get_bone_global_pose(links[1].x), idle_hand]
		amount = 1.0
	for link: Vector2i in links:
		var target_pose := r.pose.rotation_track_interpolate(link.y, sample)
		var current: Quaternion = base[link.x]
		var mix := r.weight() if link.x == links[2].x else amount
		_sk.set_bone_pose_rotation(link.x, current.slerp(target_pose, mix))
	if r.kind == "shield":
		if r.attached:
			var turn := r.pose.rotation_track_interpolate(_face_track, sample)
			var pos := r.pose.position_track_interpolate(_pivot_track, sample)
			var xf := Transform3D(Basis(turn), pos)
			if r.gap > 0.0:
				var contact := float(r.pose.get_meta("contact"))
				var gap := r.gap * (1.0 - smoothstep(contact, contact + .25, sample))
				xf = xf.translated_local(Vector3(0, 0, -gap))
			var grip_weight := smoothstep(float(r.pose.get_meta("contact")), r.pose.length, sample)
			rig.parts[r.item].transform = xf * Transform3D.IDENTITY.interpolate_with(Rig.in_hand(r.item), grip_weight)
	else:
		_draw_part(_sk, rig, _chest, r, links, idle_hand, start)


func _process_modification() -> void:
	ranged.apply(held)
	if _crossfade > 0.0:
		var mix := smoothstep(0.0, BODY_FADE, BODY_FADE - _crossfade)
		for idx: int in _prior:
			var initial: Quaternion = _prior[idx]
			_sk.set_bone_pose_rotation(idx, initial.slerp(_sk.get_bone_pose_rotation(idx), mix))
	if _main:
		_apply_reach(_main)
	if _off:
		_apply_reach(_off)
	if held == "bow" and ranged.phase not in ["", "fetch"]:
		rig.draw_string(current_id, ranged.pull())
	if _main or _off:
		for idx: int in _upper:
			_last[idx] = _sk.get_bone_pose_rotation(idx)
