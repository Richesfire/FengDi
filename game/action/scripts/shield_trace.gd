extends Area3D
## 只在举盾期间，给实物挂上一个飞行物专用的检测面。它不参与寻路、推挤、近战或互动。
const Rules := preload("res://action/scripts/block_rules.gd")
const LAYER := 1 << 20
# 角色移动胶囊比胸腔厚。只允许同一个人的盾面进入胶囊前沿这一小段，绝不越过墙或另一人。
const SHELL := 0.12
static var _shapes := {}
static var _raised := 0
# 所有射线都在主线程物理步内同步完成。复用查询对象，不在箭的每个飞行步分配新对象。
static var _faces := PhysicsRayQueryParameters3D.new()
var fighter: CharacterBody3D
var shield: MeshInstance3D


static func _static_init() -> void:
	_faces.collision_mask = LAYER
	_faces.collide_with_areas = true
	_faces.collide_with_bodies = false


func attach(actor: CharacterBody3D, prop: MeshInstance3D) -> void:
	fighter = actor
	shield = prop
	name = "RaisedShield"
	monitoring = false
	monitorable = false
	collision_layer = LAYER
	collision_mask = 0
	input_ray_pickable = false
	if not _shapes.has(prop.mesh):
		var face := prop.mesh.create_trimesh_shape()
		face.backface_collision = true
		_shapes[prop.mesh] = face
	var shape := CollisionShape3D.new()
	shape.shape = _shapes[prop.mesh]
	add_child(shape)
	prop.add_child(self)


func _enter_tree() -> void:
	_raised += 1


func _exit_tree() -> void:
	_raised -= 1


static func cast(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D) -> Dictionary:
	var first := space.intersect_ray(ray)
	if _raised <= 0:
		return first
	var front := first.get("collider") as CharacterBody3D
	var end: Vector3 = first.get("position", ray.to)
	var axis := ray.from.direction_to(end)
	if axis.is_zero_approx():
		return first
	_faces.from = ray.from
	_faces.to = end + axis * SHELL if front else end
	var ignored: Array[RID] = []
	var hit := space.intersect_ray(_faces)
	while not hit.is_empty():
		var area: Area3D = hit.collider
		var body: CharacterBody3D = area.fighter
		var prop: MeshInstance3D = area.shield
		if body != front and (hit.position - end).dot(axis) > 0.0:
			return first
		# 躲在友军盾后、刚开始换向或从盾背射出时，继续查同一段弹道上的下一面盾。
		if body.collision_layer & ray.collision_mask and body.get_rid() not in ray.exclude \
				and body.projectile_shield() == prop and prop.is_visible_in_tree():
			var facing: Vector3 = body.combat_facing() if body.has_method("combat_facing") else body.global_basis.z
			if Rules.covers("projectile", body.melee.guard, facing, -axis, true):
				hit.collider = body
				hit.shield = prop
				return hit
		ignored.append(area.get_rid())
		_faces.exclude = ignored
		hit = space.intersect_ray(_faces)
		_faces.exclude = []
	return first
