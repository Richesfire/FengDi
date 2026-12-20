extends SkeletonModifier3D
## 玩家、操练对手和野战士卒共用的近身技与长兵架势。
## 触点跟随脚、左前臂或枪尖，移动、转身、受击及收兵器均可打断架势。
const Pose := preload("res://action/scripts/combat_pose.gd")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
# 仅架矛查询马胸，不给一般攻击或寻路放大骑手的碰撞体。
const MOUNT_CHEST := 1 << 19
const BRACE_SPEED := 4.25
const COUCH_SPEED := 9.5
const DURATION := {"kick":20.0 / 24.0, "bash":14.0 / 24.0}
const ACTIVE := {"kick":Vector2(7.0, 13.0) / 24.0, "bash":Vector2(5.0, 9.0) / 24.0}
const RAISE := {"brace":9.0 / 24.0, "couch":10.0 / 24.0}

var kind := ""
var elapsed := 0.0
var cooldown := 0.0
var crouch := 0.0
var _crouch_time := 0.0
var _pose := Pose.new()
var _actor: CharacterBody3D
var _sk: Skeleton3D
var _gear
var _face := Vector3.ZERO
var _amount := 0.0
var _mask := Pose.ALL
var _timer := 0.0
var _sample := 0.0
var _label := ""
var _item := ""
var _hit := false
var _foot: int
var _arm: int
var _volume := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
# Godot 在渲染后还原修饰器之前的骨姿。保存混合后的局部触点供下一物理步读取。
var _contact_pose := Transform3D.IDENTITY
var _contact_sampled := false
var _previous := Vector3.ZERO
var _tracing := false


func setup(actor: CharacterBody3D, skeleton: Skeleton3D) -> void:
	_actor = actor
	_sk = skeleton
	_pose.setup(_sk)
	_foot = _sk.find_bone("RightFoot")
	_arm = _sk.find_bone("LeftUpperArm")
	_query.shape = _volume
	_query.collision_mask = Trace.BODY_MASK
	name = "CombatTechnique"
	_sk.add_child(self)


func busy() -> bool:
	return kind != ""


func stance() -> bool:
	return kind in ["brace", "couch"]


static func available(item: String, shield: bool, riding: bool, speed: float) -> String:
	var row := Profile.spec(item)
	if riding:
		if row.get("couch", false) and Profile.mounted(item) and speed >= COUCH_SPEED:
			return "couch"
	elif row.get("brace", false) and not shield and speed < 0.4:
		return "brace"
	return ""


static func rider(actor: CharacterBody3D) -> bool:
	return actor.has_method("combat_mounted") and actor.combat_mounted()


static func charging(actor: CharacterBody3D, facing: Vector3) -> bool:
	return rider(actor) and Trace.motion(actor).dot(-facing) >= BRACE_SPEED


## 陪练和野战近战用同一选择规则。架矛需对面确实在骑乘冲阵，贴身技只破正面的守势。
static func response(actor: CharacterBody3D, other: CharacterBody3D, item: String, shield: bool,
		facing: Vector3, distance: float) -> String:
	if distance > 14.0 or rider(actor):
		return ""
	var axis := other.global_position - actor.global_position
	axis.y = 0.0
	if axis.normalized().dot(facing) < 0.84:
		return ""
	if distance >= 2.5 and charging(other, facing) and available(item, shield, false, 0.0) == "brace":
		# 先停步站稳，再重新判断对手有没有改向。行军时直接查架矛速度会使矛兵永远迎着马跑。
		var velocity := Trace.motion(actor)
		return "plant" if Vector2(velocity.x, velocity.z).length() >= 0.4 else "brace"
	if distance <= (0.95 if shield else 1.04) and not rider(other):
		var guard = other.get("melee")
		if guard != null and guard.guarding():
			return "bash" if shield else "kick"
	return ""


func begin(move: String, facing: Vector3, item: String, gear, shield: bool, damage: float) -> bool:
	if busy() or cooldown > 0.0 or move not in ["kick", "bash", "brace", "couch"]:
		return false
	if move == "bash" and not shield:
		return false
	_gear = gear
	_item = item
	_face = facing.normalized()
	_hit = false
	_contact_sampled = false
	_tracing = false
	_amount = damage
	_mask = Pose.ALL
	if move == "couch":
		_mask = Pose.UPPER
		if shield:
			_mask &= ~Pose.LEFT
	elif move == "kick":
		if shield or item != "":
			_mask &= ~Pose.LEFT
		if item != "":
			_mask &= ~Pose.RIGHT
	elif move == "bash" and item != "":
		_mask &= ~Pose.RIGHT
	kind = move
	_label = "fd_" + kind
	elapsed = 0.0
	_sample = 0.0
	_timer = 0.0
	return true


func stop(hard := false) -> void:
	if busy():
		cooldown = 0.68 if stance() else 0.24
	kind = ""
	_gear = null
	_tracing = false
	if hard:
		_timer = 0.0
		crouch = 0.0


func advance(dt: float, facing: Vector3, riding: bool, low: bool, move: bool) -> void:
	cooldown = maxf(0, cooldown - dt)
	crouch = move_toward(crouch, 1.0 if low and not riding and not busy() else 0.0, dt * 4.7)
	_crouch_time = fmod(_crouch_time + dt, 1.0) if crouch > 0 else 0.0
	if not busy():
		_timer = maxf(0, _timer - dt * 7.0)
		return
	elapsed += dt
	_timer = minf(1.0, _timer + dt * 9.0)
	if stance():
		var speed := Trace.motion(_actor).dot(facing)
		if (kind == "brace" and (move or riding or _face.dot(facing) < 0.85)) \
				or (kind == "couch" and (not riding or speed < COUCH_SPEED * 0.82 or _face.dot(facing) < 0.57)):
			stop()
			return
		var hold: float = RAISE[kind]
		var cycle := Pose.LIB.get_animation(_label).length - hold
		_sample = elapsed if elapsed < hold else hold + fmod(elapsed - hold, cycle)
		if elapsed >= hold and _contact(facing):
			stop()
	else:
		var end: float = DURATION[kind]
		var window: Vector2 = ACTIVE[kind]
		_sample = minf(end, elapsed)
		_timer = minf(_timer, clampf((end - elapsed) / 0.135, 0, 1))
		if not _hit and elapsed >= window.x and elapsed <= window.y:
			_hit = _contact(facing)
		if elapsed >= end or riding:
			stop()


func _contact(facing: Vector3) -> bool:
	var point: Vector3
	var origin := _actor.global_position + Vector3.UP * 1.16
	var radius := 0.165
	if stance():
		if not _gear or not _gear.parts.has(_item):
			return false
		var pole := _gear.parts[_item] as Node3D
		point = pole.to_global(Vector3.RIGHT * (_gear.reach(_item) - 0.045))
		origin = pole.global_position
		radius = 0.145
	elif not _contact_sampled:
		return false
	elif kind == "kick":
		var ankle := _sk.global_transform * _contact_pose
		point = ankle.origin + ankle.basis.y * 0.06
		radius = 0.177
	else:
		var arm := _sk.global_transform * _contact_pose
		point = arm.origin + arm.basis.y * 0.14 + facing * 0.105
		radius = 0.265
	var travel := point.distance_to(_previous)
	var steps := clampi(ceili(travel / 0.095), 1, 10) if _tracing and travel < 1.5 else 1
	var start := _previous
	_previous = point
	_tracing = true
	_volume.radius = radius
	_query.exclude = Trace.exclusions(_actor)
	_query.collide_with_areas = kind == "brace"
	_query.collision_mask = Trace.BODY_MASK | (MOUNT_CHEST if kind == "brace" else 0)
	for i in range(1, steps + 1):
		var sample := start.lerp(point, float(i) / steps)
		_query.transform = Transform3D(Basis.IDENTITY, sample)
		var best: CharacterBody3D
		var nearest := INF
		for hit in _actor.get_world_3d().direct_space_state.intersect_shape(_query, 12):
			var contact := hit.collider as CollisionObject3D
			if contact is Area3D:
				if (contact.collision_layer & MOUNT_CHEST) == 0:
					continue
				contact = contact.get_parent() as CharacterBody3D
			var other := contact as CharacterBody3D
			if kind == "brace" and other and other.is_in_group("horse"):
				# 玩家坐骑有独立实体。只把实际撞在枪尖上的在乘战马归给骑手。
				other = other.get("rider") as CharacterBody3D
			if not other or not Trace.foe(_actor, other) or (other.has_method("is_dead") and other.is_dead()):
				continue
			var delta := other.global_position - _actor.global_position
			delta.y = 0
			if delta.normalized().dot(facing) < 0.32 or not Trace.clear_path(_actor, contact, origin, sample):
				continue
			if kind == "brace" and not charging(other, facing):
				continue
			if delta.length_squared() < nearest:
				best = other
				nearest = delta.length_squared()
		if best:
			var value := 5.0 if kind == "kick" else 6.5
			if stance():
				var closing := (Trace.motion(_actor) - Trace.motion(best)).dot(facing)
				value = _amount * clampf(1.0 + closing * 0.105, 1.1, 3.0)
			best.take_damage(value, kind, _actor)
			if not stance() and best.has_method("stagger"):
				best.stagger(facing, kind == "kick")
			return true
	return false


func _process_modification() -> void:
	if crouch > 0.0:
		var lower_gain := 0.72 if _actor.get("is_moving") else 1.0
		_pose.apply(&"fd_crouch", 0.25 + _crouch_time, crouch * lower_gain, Pose.LOWER)
		if not _actor.get("is_attacking") and not _actor.get("is_charging"):
			_pose.apply(&"fd_crouch", 0.25 + _crouch_time, crouch * 0.45, Pose.TORSO)
	if _timer > 0.0:
		_pose.apply(_label, _sample, smoothstep(0, 1, _timer), _mask)
		if kind == "kick" or kind == "bash":
			_contact_pose = _sk.get_bone_global_pose(_foot if kind == "kick" else _arm)
			_contact_sampled = true
