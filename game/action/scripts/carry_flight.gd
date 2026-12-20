extends MeshInstance3D
## 实体飞行物。玩家与军阵共用出膛速度、重力、沿途碰撞及盾防规则。
const Trace := preload("res://action/scripts/blade_trace.gd")
const GRAVITY := Vector3.DOWN * 9.8
const SPEED := {"bow":46.0, "crossbow":61.0, "throw":27.0}
const POWER := {"bow":1.0, "crossbow":1.32, "throw":1.2}
const ZERO_RANGE := 12.0

var _source: CharacterBody3D
var _origin: Vector3
var _forward: Vector3
var _velocity: Vector3
var _amount: float
var _kind: String
var _mounted: bool
var _life := 3.25
var _aimed := false
var _shoulder: Vector3
var _exclude: Array[RID] = []


static func velocity_for(from: Vector3, to: Vector3, kind: String, compensate_all := false) -> Vector3:
	var speed: float = SPEED[kind]
	var delta := to - from
	var span := maxf(0.001, delta.length())
	# 玩家瞄具只在近距离校正，远射需要举高；士兵根据距离估算抬高量。
	var time := (span if compensate_all else minf(span, ZERO_RANGE)) / speed
	var direction := delta / span * speed - 0.5 * GRAVITY * time
	return direction.normalized() * speed


static func step(from: Vector3, velocity: Vector3, dt: float) -> Vector3:
	return from + velocity * dt + GRAVITY * (0.5 * dt * dt)


static func resolve(hit: Dictionary, shooter: CharacterBody3D, amount: float, serial: int) -> bool:
	var body := hit.get("collider") as CharacterBody3D
	if not is_instance_valid(shooter) or not body or not Trace.foe(shooter, body):
		return false
	if body.has_method("is_dead") and body.is_dead():
		return false
	if body.has_method("take_projectile"):
		return body.take_projectile(amount, shooter, serial, hit.position)
	body.take_damage(amount, "projectile", shooter)
	return true


## 贴墙时弩槽或手可能已经穿到墙另一面。把离手前这一小段也纳入首次碰撞。
static func shoulder(actor: CharacterBody3D, start: Vector3) -> Vector3:
	var from := actor.global_position
	from.y = start.y
	return from


static func obstruction(actor: CharacterBody3D, from: Vector3, start: Vector3) -> Dictionary:
	if from.distance_squared_to(start) < 0.000001:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, start, Trace.BODY_MASK, Trace.exclusions(actor))
	q.hit_from_inside = true
	return actor.get_world_3d().direct_space_state.intersect_ray(q)


func launch(actor: CharacterBody3D, prop: Mesh, start: Vector3, kind: String, damage: float) -> void:
	_source = actor
	mesh = prop
	name = "Flight"
	actor.get_parent().add_child(self)
	global_position = start
	_shoulder = shoulder(actor, start)
	_mounted = actor.get("riding")
	_exclude = Trace.exclusions(actor)
	_kind = kind
	_amount = damage * POWER[kind]
	var camera: Camera3D = actor.get("camera_3d")
	var screen := camera.get_viewport().get_visible_rect().size * 0.5
	_origin = camera.project_ray_origin(screen)
	_forward = camera.project_ray_normal(screen).normalized()
	global_basis = Basis(Quaternion(Vector3.RIGHT, _forward))


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(a, b, Trace.BODY_MASK, _exclude)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _physics_process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0 or not is_instance_valid(_source):
		queue_free()
		return
	if not _aimed:
		_aimed = true
		var close := obstruction(_source, _shoulder, global_position)
		if not close.is_empty():
			_hit(close)
			return
		var far := _origin + _forward * 150.0
		var target: Vector3 = _ray(_origin, far).get("position", far)
		if (target - global_position).dot(_forward) < 0.02:
			target = far
		_velocity = velocity_for(global_position, target, _kind)
	var goal := step(global_position, _velocity, delta)
	_velocity += GRAVITY * delta
	global_basis = Basis(Quaternion(Vector3.RIGHT, _velocity.normalized()))
	var hit := _ray(global_position, goal)
	if hit.is_empty():
		global_position = goal
		return
	_hit(hit)


func _hit(hit: Dictionary) -> void:
	global_position = hit.position
	if resolve(hit, _source, _amount, -get_instance_id()):
		_source.emit_signal("world_practice", "强掷" if _kind == "throw" else ("强弓" if _kind == "bow" else "武器掌握"))
		if _mounted:
			_source.emit_signal("world_practice", "骑射")
	queue_free()
