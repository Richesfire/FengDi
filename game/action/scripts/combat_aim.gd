extends SkeletonModifier3D
## 放到装备及步战动作之后，只修改朝向。绝不能把上一帧的胸、腰坐标写回新姿势。
var turn := Vector2.ZERO
var _sk: Skeleton3D
var _chain: Array[int] = []
var _hand: int
var _left: int
var _direction := Vector3.ZERO
var _weight := 0.0
var _bow := false
var _fetch: Animation
var _arm: Array[Vector2i] = []
var _reach := 0.0
var _sample := 0.0


func setup(sk: Skeleton3D, spine: int, chest: int) -> void:
	name = "CombatAim"
	_sk = sk
	_hand = sk.find_bone("RightHand")
	_left = sk.find_bone("LeftHand")
	for bone in [spine, chest]:
		if bone >= 0 and bone not in _chain:
			_chain.append(bone)
	sk.add_child(self)


func sight(kind: String, amount: float, direction: Vector3) -> void:
	_direction = direction.normalized()
	_weight = amount
	_bow = kind == "bow"


## 野战弓手复用玩家的背取箭片段，只混合右臂，不覆盖左手的弓和下身骑姿。
func fetch_arrow(pose: Animation, time: float, weight: float) -> void:
	_reach = weight
	if pose != _fetch:
		_fetch = pose
		_arm.clear()
		for key: String in ["RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]:
			var track := pose.find_track(NodePath("ren/Skeleton3D:" + key), Animation.TYPE_ROTATION_3D)
			if track >= 0:
				_arm.append(Vector2i(_sk.find_bone(key), track))
	_sample = time


func reset() -> void:
	_weight = 0.0
	_reach = 0.0
	turn = Vector2.ZERO


func _rotate(total: Quaternion) -> void:
	var step := Basis(Quaternion.IDENTITY.slerp(total, 1.0 / _chain.size()))
	for bone in _chain:
		var pose := _sk.get_bone_global_pose(bone)
		pose.basis = step * pose.basis
		_sk.set_bone_global_pose(bone, pose)


func _process_modification() -> void:
	if _chain.is_empty():
		return
	if _reach > 0.0:
		for link: Vector2i in _arm:
			var q := _fetch.rotation_track_interpolate(link.y, _sample)
			_sk.set_bone_pose_rotation(link.x, _sk.get_bone_pose_rotation(link.x).slerp(q, _reach))
	if not turn.is_zero_approx():
		_rotate(Quaternion(Vector3.UP, turn.x) * Quaternion(Vector3.RIGHT, -turn.y))
	if _weight <= 0.0 or _direction.is_zero_approx():
		return
	# 在当前实际姿势上校准。整条腰胸链共同转动，不掰手腕，也不改箭矢的物理弹道。
	var grip := _sk.get_bone_global_pose(_hand)
	var axis := _sk.get_bone_global_pose(_left).origin - grip.origin if _bow else grip.basis.x
	var desired := (_sk.global_basis.inverse() * _direction).normalized()
	if axis.length_squared() < 0.0001:
		return
	axis = axis.normalized()
	var error := axis.angle_to(desired)
	if error < 0.0001 or error > 1.20:
		return
	var correction := Quaternion(axis, desired)
	_rotate(Quaternion.IDENTITY.slerp(correction, _weight * minf(1.0, 0.30 / error)))
