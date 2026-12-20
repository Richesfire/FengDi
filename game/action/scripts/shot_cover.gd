extends RefCounted
## 只观察正面看得见的抬弓、举弩和投掷准备。一次准备只作一次决定，不查在途飞行物。
const Shot := preload("res://action/scripts/shot_cycle.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Motion := preload("res://action/scripts/loadout_motion.gd")
const WATCH_RANGE := 46.0
const STEP := &"cover/advance"
static var _steps: AnimationLibrary
var _shooter := 0
var _attempt := -1
var _delay := 0.0
var _decided := false
var _respond := false
var _check_sight := 0.0
var _visible := false
var active := false


static func sight(actor: CharacterBody3D, other: CharacterBody3D) -> bool:
	var start := Flight.aim_center(actor)
	var q := PhysicsRayQueryParameters3D.create(start, Flight.aim_center(other),
			Flight.Trace.BODY_MASK, Flight.Trace.exclusions(actor))
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider == other or (other.is_in_group("player") and other.get("mount_horse") == hit.collider)


func notice(actor: CharacterBody3D, other: CharacterBody3D, distance: float, dt: float,
		reaction: float, chance: float, rng: RandomNumberGenerator) -> float:
	if distance > WATCH_RANGE or not other.has_method("prepared_shot"):
		return 0.0
	var shot: Shot = other.prepared_shot()
	if not shot or shot.committed or shot.phase not in ["ready", "hold", "release"]:
		return 0.0
	var axis := other.global_position - actor.global_position
	axis.y = 0.0
	axis = axis.normalized()
	if actor.global_basis.z.dot(axis) < 0.48:
		return 0.0
	if other.is_in_group("player"):
		# 使用肩后相机实际瞄准线，朝天、瞄地或转向其它目标时不要保持举盾。
		var camera: Camera3D = other.camera_3d
		if (-camera.global_basis.z).dot(camera.global_position.direction_to(Flight.aim_center(actor))) < 0.94:
			return 0.0
	elif other.global_basis.z.dot(-axis) < 0.94:
		return 0.0
	var who := other.get_instance_id()
	if _shooter != who or _attempt != shot.attempt:
		_shooter = who
		_attempt = shot.attempt
		_check_sight = 0.0
		_decided = false
	if _decided and not _respond:
		return 0.0
	# 还没看见对方的兵也要限制查线频率。第一次真正看见后才掷一次反应概率。
	_check_sight -= dt
	if _check_sight <= 0.0:
		_visible = sight(actor, other)
		_check_sight = 0.14
	if not _visible:
		return 0.0
	if not _decided:
		_decided = true
		_delay = reaction + rng.randf_range(0.0, 0.06)
		_respond = rng.randf() < chance
	_delay -= dt
	if not _respond or _delay > 0.0:
		return 0.0
	# 松手后仍要留出箭飞到身前的时间。对手撤招、转向或逼近后就会放下。
	return clampf(distance / float(Flight.SPEED[shot.weapon_kind]) + 0.12, 0.28, 1.40)


func interrupt() -> void:
	active = false
	_respond = false


## 上身保持原来盾防片的末帧，下身复用剑盾步行。全场共享同一个片段，原动作库保持可编辑。
static func stride(player: AnimationPlayer, moving: bool) -> void:
	if not moving:
		if player.current_animation == STEP:
			player.pause()
		return
	if player.current_animation == STEP and player.is_playing():
		return
	if not _steps:
		var held := Motion.SET.get_animation("dun_block_down").duplicate() as Animation
		var walk := Motion.SET.get_animation("dsj_walk_forward_weapon")
		for i in range(held.get_track_count()-1,-1,-1):
			if _lower(held.track_get_path(i)):
				held.remove_track(i)
				continue
			for j in range(held.track_get_key_count(i)-2,-1,-1):
				held.track_remove_key(i,j)
			if held.track_get_key_count(i) == 1:
				held.track_set_key_time(i,0,0.0)
		held.length = walk.length
		held.loop_mode = Animation.LOOP_LINEAR
		for i in walk.get_track_count():
			if _lower(walk.track_get_path(i)):
				walk.copy_track(i,held)
		_steps = AnimationLibrary.new()
		_steps.add_animation(&"advance", held)
	if not player.has_animation_library(&"cover"):
		player.add_animation_library(&"cover", _steps)
	player.play(STEP, 0.12)


static func _lower(path: NodePath) -> bool:
	var bone := String(path.get_concatenated_subnames())
	return bone == "Hips" or "Leg" in bone or "Foot" in bone or "Toe" in bone
