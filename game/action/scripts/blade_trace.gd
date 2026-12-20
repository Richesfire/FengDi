extends RefCounted
## 刀身从上一个物理步扫到当前姿势。出手期间每帧只查询实际走过的体积。
## 角色胶囊负责截获，胸口到接触处的射线负责墙体遮挡。两种检测均排除自己和坐骑。
const Rules := preload("res://action/scripts/block_rules.gd")
const RIDER_LAYER := 1 << 18
const BODY_MASK := 1 | RIDER_LAYER
const MAX_STEP := 0.115
const RADIUS := 0.078
var _capsule := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _previous := false
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _serial := -1
var _spent := false
var _palm: SphereShape3D
var _punch_serial := -1


func _init() -> void:
	_capsule.radius = RADIUS
	_query.shape = _capsule
	_query.collision_mask = BODY_MASK


func reset() -> void:
	_previous = false
	_spent = false
	_serial = -1


static func motion(actor: CharacterBody3D) -> Vector3:
	return actor.combat_velocity() if actor.has_method("combat_velocity") else actor.velocity


static func exclusions(actor: CharacterBody3D) -> Array[RID]:
	var out: Array[RID] = [actor.get_rid()]
	if actor.is_in_group("player") and actor.get("riding"):
		var horse := actor.get("mount_horse") as CollisionObject3D
		if is_instance_valid(horse):
			out.append(horse.get_rid())
	return out


static func enemy_side(actor: Node) -> bool:
	# 野战阵亡者退出可选目标组，但离弦的箭仍属原来一方。
	return actor.combat_hostile() if actor.has_method("combat_hostile") else actor.is_in_group("enemy")


static func foe(actor: CharacterBody3D, body: Node) -> bool:
	if body == actor or not body is CharacterBody3D or not body.has_method("take_damage"):
		return false
	return enemy_side(actor) != enemy_side(body)


static func clear_path(actor: CharacterBody3D, body: CharacterBody3D, origin: Vector3, point: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(origin, point, BODY_MASK, exclusions(actor))
	var wall := actor.get_world_3d().direct_space_state.intersect_ray(ray)
	return wall.is_empty() or wall.collider == body


func _sample(actor: CharacterBody3D, root: Vector3, tip: Vector3, origin: Vector3) -> Dictionary:
	var axis := tip - root
	var length := axis.length()
	if length < 0.001:
		return {}
	_capsule.height = length + 2.0 * RADIUS
	_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis / length)), (tip + root) * 0.5)
	var best := INF
	var nearest := {}
	for hit in actor.get_world_3d().direct_space_state.intersect_shape(_query, 12):
		var body := hit.collider as CharacterBody3D
		if not body or not foe(actor, body) or (body.has_method("is_dead") and body.is_dead()):
			continue
		var chest := body.global_position + Vector3.UP * 1.02
		var factor := clampf((chest - root).dot(axis) / axis.length_squared(), 0.0, 1.0)
		var point := root + factor * axis
		if factor < best and clear_path(actor, body, origin, point):
			best = factor
			nearest = {"body":body, "point":point, "fraction":factor}
	return nearest


func sample(actor: CharacterBody3D, serial: int, start: Vector3, end: Vector3,
		origin: Vector3, live: bool) -> Dictionary:
	if serial != _serial:
		_serial = serial
		_previous = false
		_spent = false
	if _spent:
		return {}
	var hit := {}
	if live:
		_query.exclude = exclusions(actor)
		# 大幅传送或换挂点不能在穿过的整条路径上产生伤害。
		var distance := maxf(start.distance_to(_start), end.distance_to(_end))
		var steps := clampi(ceili(distance / MAX_STEP), 1, 10) if _previous and distance < 2.8 else 1
		for i in range(1, steps + 1):
			var at := float(i) / steps
			hit = _sample(actor, _start.lerp(start, at), _end.lerp(end, at), origin)
			if not hit.is_empty():
				_spent = true
				break
	_start = start
	_end = end
	_previous = true
	return hit


func punch(actor: CharacterBody3D, serial: int, direction: String, hand: Vector3, amount: float) -> bool:
	if serial == _punch_serial:
		return false
	if not _palm:
		_palm = SphereShape3D.new()
		_palm.radius = 0.158
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _palm
	query.collision_mask = BODY_MASK
	query.transform = Transform3D(Basis.IDENTITY, hand)
	query.exclude = exclusions(actor)
	var origin := actor.global_position + Vector3.UP * 1.26
	for hit in actor.get_world_3d().direct_space_state.intersect_shape(query, 8):
		var body := hit.collider as CharacterBody3D
		if foe(actor, body) and (not body.has_method("is_dead") or not body.is_dead()) and clear_path(actor, body, origin, hand):
			_punch_serial = serial
			body.take_damage(amount, direction, actor)
			return true
	return false


func strike(actor: CharacterBody3D, serial: int, direction: String, start: Vector3, end: Vector3,
		origin: Vector3, live: bool, amount: float) -> bool:
	var hit := sample(actor, serial, start, end, origin, live)
	if hit.is_empty():
		return false
	var body: CharacterBody3D = hit.body
	var damage := Rules.impact(amount, body.global_position - actor.global_position,
			motion(actor) - motion(body), hit.fraction)
	body.take_damage(damage, direction, actor)
	return true
