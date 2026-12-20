extends SkeletonModifier3D
## 在当前步态上做取箭、搭弦与瞄准。绝不能把上一帧的胸、腰坐标写回新姿势。
const Motion := preload("res://action/scripts/loadout_motion.gd")
var turn := Vector2.ZERO
var _sk: Skeleton3D
var _chain: Array[int] = []
var _hand: int
var _left: int
var _direction := Vector3.ZERO
var _weight := 0.0
var _bow := false
var _fetch: Motion.Reach
var _rig: Motion.Rig
var _bow_id := ""
var _pull := 0.0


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


## 在当前步态求值后取箭。左右手与马背下身姿势独立。
func fetch_ammo(draw: Motion.Reach, rig: Motion.Rig) -> void:
	_fetch = draw
	_rig = rig


func nock_arrow(rig: Motion.Rig, id: String, pull: float) -> void:
	_rig = rig
	_bow_id = id
	_pull = pull


func reset() -> void:
	_weight = 0.0
	_bow_id = ""
	_fetch = null
	_rig = null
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
	if _fetch:
		if _fetch.kind=="throw":
			Motion.apply_spear(_sk, _rig, _fetch)
		else:
			Motion.apply_arrow(_sk, _rig, _fetch)
	elif _bow_id != "" and _rig.fetched.visible:
		_rig.draw_string(_bow_id, _pull)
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
