extends MeshInstance3D
## 一件飞行中的游戏道具。按物理帧检查整段位移，碰到第一个实体即结束。
var _source: CharacterBody3D
var _origin: Vector3
var _forward: Vector3
var _speed: float
var _amount: float
var _skill: String
var _mounted: bool
var _life := 2.8
var _aimed := false
var _exclude: Array[RID] = []


func launch(actor: CharacterBody3D, prop: Mesh, start: Vector3, bow: bool, damage: float) -> void:
	_source = actor
	mesh = prop
	name = "Flight"
	actor.get_parent().add_child(self)
	global_position = start
	_mounted = actor.get("riding")
	_exclude.append(actor.get_rid())
	var horse := actor.get("mount_horse") as CollisionObject3D
	if _mounted and is_instance_valid(horse):
		_exclude.append(horse.get_rid())
	_skill = "强弓" if bow else "强掷"
	_speed = 46.0 if bow else 27.0
	_amount = damage * (1.0 if bow else 1.2)
	var camera: Camera3D = actor.get("camera_3d")
	var screen := camera.get_viewport().get_visible_rect().size * 0.5
	_origin = camera.project_ray_origin(screen)
	_forward = camera.project_ray_normal(screen).normalized()
	basis = Basis(Quaternion(Vector3.RIGHT, _forward))


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(a, b, 0xffffffff, _exclude)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _physics_process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0 or not is_instance_valid(_source):
		queue_free()
		return
	if not _aimed:
		_aimed = true
		# 镜头只提供屏幕中心选点，实际碰撞从角色处起算，近处墙体仍能挡住。
		var far := _origin + _forward * 150.0
		var target: Vector3 = _ray(_origin, far).get("position", far)
		if (target - global_position).dot(_forward) > 0.02:
			_forward = global_position.direction_to(target)
		global_basis = Basis(Quaternion(Vector3.RIGHT, _forward))
	var goal := global_position + _forward * _speed * delta
	var hit := _ray(global_position, goal)
	if hit.is_empty():
		global_position = goal
		return
	global_position = hit.position
	var other: Node = hit.collider
	if other and other.is_in_group("enemy") and other.has_method("take_damage"):
		# 独立的飞行物不能借用玩家当前近战的代次。
		other.call("take_damage", _amount, "", self)
		_source.emit_signal("world_practice", _skill)
		if _mounted:
			_source.emit_signal("world_practice", "骑射")
	queue_free()
