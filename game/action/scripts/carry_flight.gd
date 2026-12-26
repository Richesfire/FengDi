extends MeshInstance3D
## 实体飞行物。玩家与军阵共用出膛速度、重力、沿途碰撞及盾防规则。
const Sounds := preload("res://action/scripts/sound_events.gd")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Shield := preload("res://action/scripts/shield_trace.gd")
const GRAVITY := Vector3.DOWN * 9.8
const SPEED := {"bow":46.0, "crossbow":61.0, "throw":27.0}
const POWER := {"bow":1.0, "crossbow":1.32, "throw":1.2}
const ZERO_RANGE := 12.0
const MAX_ARROWS := 4
const BOLT_LENGTH := 0.515

var _source: CharacterBody3D
var _origin: Vector3
var _forward: Vector3
var _velocity: Vector3
var _amount: float
var _speed_scale := 1.0
var _kind: String
var _passed := false
var _mounted: bool
var _life := 3.25
var _manual := false
var _first := true
var _shoulder: Vector3
var _reach := 0.0
var _stretch := 1.0
var _query: PhysicsRayQueryParameters3D


static func length_scale(prop: Mesh, kind: String) -> float:
	return BOLT_LENGTH / prop.get_aabb().size.x if kind == "crossbow" else 1.0


## 槽内箭尾扣在弦上。装填、离弦、演武逐帧预览取同一个模型原点。
static func bolt_offset(prop: Mesh) -> Vector3:
	return Vector3(0.008 - prop.get_aabb().position.x * length_scale(prop, "crossbow"), 0, 0.10)


static func frame_for(axis: Vector3, stretch: float) -> Basis:
	var frame := Basis(Quaternion(Vector3.RIGHT, axis))
	frame.x *= stretch
	return frame


static func at_tip(tip: Vector3, axis: Vector3, stretch: float, reach: float) -> Transform3D:
	return Transform3D(frame_for(axis, stretch), tip - axis * reach)


static func velocity_for(from: Vector3, to: Vector3, kind: String, compensate_all := false, speed_scale := 1.0) -> Vector3:
	var speed: float = SPEED[kind] * speed_scale
	var delta := to - from
	if delta.length_squared() < 0.000001:
		return Vector3.FORWARD * speed
	# 玩家只校准近距离。给定出射速度解低弹道的飞行时间；有高低差时也不改变初速。
	if not compensate_all:
		delta = delta.limit_length(ZERO_RANGE)
	var k := speed * speed + GRAVITY.dot(delta)
	var disc := k * k - GRAVITY.length_squared() * delta.length_squared()
	if k <= 0.0 or disc < 0.0:
		return (delta.normalized() + Vector3.UP * 0.5).normalized() * speed
	var t := sqrt(2.0 * delta.length_squared() / (k + sqrt(disc)))
	return delta / t - 0.5 * GRAVITY * t


static func step(from: Vector3, velocity: Vector3, dt: float) -> Vector3:
	return from + velocity * dt + GRAVITY * (0.5 * dt * dt)


## 士卒瞄准、离手前的净空检查、实际发射共用同一落点。玩家骑乘时原点在鞍上，野战骑兵原点仍在地面。
static func field_goal(target: CharacterBody3D, start: Vector3, kind: String, speed_scale := 1.0) -> Vector3:
	var goal := aim_center(target)
	var travel: float = start.distance_to(goal) / (SPEED[kind] * speed_scale)
	return goal + Trace.motion(target).limit_length(7.5) * minf(0.6, travel * 0.8)


static func aim_center(target: CharacterBody3D) -> Vector3:
	# 用实际下蹲进度，不因刚按下 Ctrl 或头顶有遮挡而突然改变瞄点。
	var height := 1.28
	if target.has_method("combat_aim_height"):
		height = target.combat_aim_height()
	elif target.has_method("combat_mounted") and target.combat_mounted():
		height = 1.94
	return target.global_position + Vector3.UP * height


static func clear_arc(actor: CharacterBody3D, target: CharacterBody3D, start: Vector3, kind: String, speed_scale := 1.0) -> bool:
	var goal := field_goal(target, start, kind, speed_scale)
	var v := velocity_for(start, goal, kind, true, speed_scale)
	var span := Vector2(start.x, start.z).distance_to(Vector2(goal.x, goal.z))
	var duration := span / maxf(0.01, Vector2(v.x, v.z).length())
	# 仅在准备松手和离弦时检查。每小段的弦高误差不超过两厘米。
	var steps := clampi(ceili(duration / 0.125), 1, 12)
	var q := PhysicsRayQueryParameters3D.create(start, start, Trace.BODY_MASK, Trace.exclusions(actor))
	q.hit_from_inside = true
	var space := actor.get_world_3d().direct_space_state
	for i in range(1, steps + 1):
		q.to = step(start, v, duration * float(i) / steps)
		var hit := Shield.cast(space, q)
		if not hit.is_empty():
			return hit.collider == target or Trace.foe(actor, Trace.recipient(hit.collider))
		q.from = q.to
	return true


static func resolve(hit: Dictionary, shooter: CharacterBody3D, amount: float,
		velocity := Vector3.ZERO, prop: Mesh = null, kind := "") -> bool:
	var contact := hit.get("collider") as CharacterBody3D
	var body := Trace.recipient(contact)
	if not is_instance_valid(shooter) or not body or not Trace.foe(shooter, body):
		return false
	if body.has_method("is_dead") and body.is_dead():
		return false
	if hit.has("shield"):
		lodge(hit, prop, velocity, kind)
		body.on_projectile_block(hit.shield, hit.position)
		return false
	var before := float(body.health)
	Trace.damage(body, contact, hit.position, amount, "projectile", shooter)
	return body.health < before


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
	return Shield.cast(actor.get_world_3d().direct_space_state, q)


func _start(actor: CharacterBody3D, prop: Mesh, start: Vector3, kind: String, damage: float) -> void:
	_source = actor
	mesh = prop
	name = "Flight"
	actor.get_parent().add_child(self)
	global_position = start
	_shoulder = shoulder(actor, start)
	_query = PhysicsRayQueryParameters3D.create(start, start, Trace.BODY_MASK, Trace.exclusions(actor))
	_query.hit_from_inside = true
	_kind = kind
	Sounds.at(actor, "thrust" if kind == "throw" else "bow", 0.0, start)
	_amount = damage * POWER[kind]
	_stretch = length_scale(prop, kind)
	_reach = prop.get_aabb().end.x * _stretch


func launch(actor: CharacterBody3D, prop: Mesh, start: Vector3, kind: String, damage: float, speed_scale := 1.0) -> void:
	_speed_scale = speed_scale
	_start(actor, prop, start, kind, damage)
	_mounted = actor.get("riding")
	var camera: Camera3D = actor.get("camera_3d")
	var screen := camera.get_viewport().get_visible_rect().size * 0.5
	_origin = camera.project_ray_origin(screen)
	_forward = camera.project_ray_normal(screen).normalized()
	global_basis = frame_for(_forward, _stretch)


## 军阵由战场统一推进，暂停或切换校场时不会多走一帧。瞄准位置在离弦时确定。
func launch_at(actor: CharacterBody3D, prop: Mesh, start: Vector3, kind: String, damage: float, goal: Vector3, speed_scale := 1.0) -> void:
	_speed_scale = speed_scale
	_start(actor, prop, start, kind, damage)
	set_physics_process(false)
	_manual = true
	_life = 2.8
	_velocity = velocity_for(start, goal, kind, true, _speed_scale)
	global_basis = frame_for(_velocity.normalized(), _stretch)


func _ray(a: Vector3, b: Vector3, flight_step := 0.0) -> Dictionary:
	_query.from = a
	_query.to = b
	return Shield.cast(get_world_3d().direct_space_state, _query, flight_step)


func _physics_process(delta: float) -> void:
	var hit := sweep(delta)
	if not hit.is_empty():
		finish(hit)


## 每步追踪箭尖。首步从握点扫过已伸出的一段，后续只扫过本步路程。
func sweep(delta: float) -> Dictionary:
	_life -= delta
	if _life <= 0.0 or not is_instance_valid(_source):
		return {"expired":true}
	var start := global_position
	var flight_step := 0.0 if _first else delta
	if _first:
		_first = false
		if not _manual:
			var close := obstruction(_source, _shoulder, start)
			if not close.is_empty():
				_velocity = _forward * float(SPEED[_kind]) * _speed_scale
				return close
			var far := _origin + _forward * 150.0
			var target: Vector3 = _ray(_origin, far).get("position", far)
			if (target - start).dot(_forward) < 0.02:
				target = far
			_velocity = velocity_for(start, target, _kind, false, _speed_scale)
		delta += _reach / _velocity.length()
	else:
		start += global_basis.x.normalized() * _reach
	var goal := step(start, _velocity, delta)
	var hit := _ray(start, goal, flight_step)
	if not _passed and _kind != "throw":
		_passed = Sounds.pass_by(self, _source, start, hit.get("position", goal))
	if not hit.is_empty():
		_velocity += GRAVITY * delta * clampf(start.distance_to(hit.position) / maxf(0.00001, start.distance_to(goal)), 0.0, 1.0)
		return hit
	_velocity += GRAVITY * delta
	var axis := _velocity.normalized()
	global_transform = at_tip(goal, axis, _stretch, _reach)
	return {}


func finish(hit: Dictionary) -> void:
	queue_free()
	if hit.has("expired"):
		return
	if not hit.has("shield") and not (hit.get("collider") is CharacterBody3D):
		Sounds.at(self, "wood", 0.0, hit.get("position", global_position))
	if not resolve(hit, _source, _amount, _velocity, mesh, _kind):
		return
	if _source.has_method("on_ranged_hit"):
		_source.on_ranged_hit(_kind)
	if not _manual:
		_source.emit_signal("world_practice", "强掷" if _kind == "throw" else ("强弓" if _kind == "bow" else "武器掌握"))
		if _mounted:
			_source.emit_signal("world_practice", "骑射")


## 只留下轻量的显示网格，不能再飞行、结算或生成物品。插入点在箭头，不在箭尾。
static func lodge(hit: Dictionary, prop: Mesh, velocity: Vector3, kind: String) -> void:
	if not prop or kind not in ["bow","crossbow"] or velocity.is_zero_approx():
		return
	var shield: MeshInstance3D = hit.shield
	var rack := shield.get_node_or_null("LodgedArrows") as Node3D
	if not rack:
		rack = Node3D.new()
		rack.name = "LodgedArrows"
		shield.add_child(rack)
	if rack.get_child_count() >= MAX_ARROWS:
		rack.get_child(0).free()
	var arrow := MeshInstance3D.new()
	arrow.mesh = prop
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rack.add_child(arrow)
	var axis := velocity.normalized()
	var stretch := length_scale(prop, kind)
	arrow.global_transform = at_tip(hit.position + axis * 0.035, axis, stretch, prop.get_aabb().end.x * stretch)
	var fade := arrow.create_tween()
	fade.tween_interval(12.0)
	fade.tween_property(arrow,"transparency",1.0,0.4)
	fade.tween_callback(arrow.queue_free)
