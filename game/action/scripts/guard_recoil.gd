extends SkeletonModifier3D

# Both shoulders share a pivot so the hands stay on the same grip.
var actor: Node
var guard := ""
var pulse := 0.0
var bounce: Tween
var left: int
var right: int
var chest: int
var axis := Vector3.ZERO
var push := Vector3.ZERO

func setup(owner_actor: Node, sk: Skeleton3D) -> void:
	actor = owner_actor
	left = sk.find_bone("LeftShoulder")
	right = sk.find_bone("RightShoulder")
	chest = sk.find_bone("UpperChest")
	sk.add_child(self)

func impact(side: String, area: Area3D, guard_prop: Node3D = null, point := Vector3.INF) -> void:
	if left < 0 or right < 0 or chest < 0:
		return
	var sk := get_skeleton()
	var frame := sk.get_bone_global_pose(chest).basis.orthonormalized() * sk.get_bone_global_rest(chest).basis.orthonormalized().inverse()
	var pivot := (sk.get_bone_global_pose(left).origin + sk.get_bone_global_pose(right).origin) * 0.5
	var hit := point
	if not hit.is_finite():
		if guard_prop is MeshInstance3D:
			hit = guard_prop.to_global(guard_prop.get_aabb().get_center())
		elif area and area.has_node("Blade"):
			hit = (area.get_node("Blade") as Node3D).global_position
		else:
			return
	var arm := sk.to_local(hit) - pivot
	match side:
		"left": push = Vector3(-0.85, -0.12, -0.55)
		"right": push = Vector3(0.85, -0.12, -0.55)
		"up": push = Vector3(0.0, -1.0, -0.35)
		_: push = Vector3(0.0, 0.38, -1.0)
	push = (frame * push).normalized()
	axis = arm.cross(push).normalized()
	if axis.is_zero_approx():
		axis = frame.x
	guard = side
	if bounce:
		bounce.kill()
	bounce = create_tween()
	bounce.tween_property(self, "pulse", 1.0, 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bounce.tween_property(self, "pulse", -0.14, 0.095).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	bounce.tween_property(self, "pulse", 0.0, 0.075).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func cancel() -> void:
	if bounce:
		bounce.kill()
		bounce = null
	pulse = 0.0

func _process_modification() -> void:
	if is_zero_approx(pulse):
		return
	if not actor.melee.guarding() or actor.melee.guard != guard:
		cancel()
		return
	var sk := get_skeleton()
	var pivot := (sk.get_bone_global_pose(left).origin + sk.get_bone_global_pose(right).origin) * 0.5
	var turn := Basis(axis, deg_to_rad(9.0) * pulse)
	for bone in [left, right]:
		var pose := sk.get_bone_global_pose(bone)
		pose.origin = pivot + turn * (pose.origin - pivot) + push * (0.018 * pulse)
		pose.basis = turn * pose.basis
		sk.set_bone_global_pose(bone, pose)
