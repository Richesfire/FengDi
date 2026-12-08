extends SkeletonModifier3D

# ============================================================
# 骑乘扭转（RideTwistModifier）
#
# 为什么有这个东西：
#   以前 player.gd::_apply_ride_twist() 在 _process 里每帧做
#     clear 覆盖 → skeleton.get_bone_global_pose() → 乘扭转 → set_bone_global_pose_override()
#   读到的 global pose 可能已经含上一帧的覆盖，于是扭转量逐帧累加；动画把姿势重算回来的那一帧
#   又被拍回去，看起来就是骑乘时**周期性地闪一下**。
#
#   改成 SkeletonModifier3D 之后，它在骨架更新链路里跑（动画算完 → 弹簧 → 本修改器），
#   每帧拿到的是「这一帧动画算出来的姿势」，只叠一次旋转，不读写覆盖，因此不会累积。
#
# 挂法：Skeleton3D 子节点，排在 spring_bones 之后（见 player.gd::_setup_ride_twist_modifier）。
# 数据：扭转量由 player 的只读属性 ride_twist 提供（-1..1，A=-1 / D=+1）。
# ============================================================

## 扭转数据源（player.gd），只需读 ride_twist
@export var player: Node

@export_group("扭转弯度")
@export var spine_bone: StringName = &"Spine"
@export var spine_deg: float = 3.5      # 腰
@export var chest_bone: StringName = &"Chest"
@export var chest_deg: float = 5.5      # 胸

var _spine := -1
var _chest := -1


func _ready() -> void:
	var sk := get_parent() as Skeleton3D
	if sk == null:
		push_warning("RideTwistModifier 必须挂在 Skeleton3D 下")
		return
	_spine = sk.find_bone(spine_bone)
	_chest = sk.find_bone(chest_bone)
	active = true


# 4.4+ 是 _process_modification()，更早的写法带 delta；两个都实现，引擎调到哪个都能用
func _process_modification() -> void:
	_apply()


func _process_modification_with_delta(_delta: float) -> void:
	_apply()


func _apply() -> void:
	var sk := get_parent() as Skeleton3D
	if sk == null or player == null:
		return
	var t: float = float(player.get("ride_twist"))
	if absf(t) < 0.001:
		return
	_twist(sk, _spine, spine_deg, t)
	_twist(sk, _chest, chest_deg, t)


## 在骨架空间里绕竖直轴转一根骨：
##   新全局朝向 = R(UP, angle) * 当前全局朝向
##   新局部姿势 = (B⁻¹ · R · B) · 当前局部姿势，B = 该骨「姿势为单位」时的全局基
## 只在当前动画姿势上左乘一次，不读、也不写任何 override，所以不会一帧一帧往上累。
func _twist(sk: Skeleton3D, idx: int, deg: float, t: float) -> void:
	if idx < 0:
		return
	var pose_q: Quaternion = sk.get_bone_pose_rotation(idx)
	var pose_b := Basis(pose_q)
	var cur_b: Basis = sk.get_bone_global_pose(idx).basis
	var b: Basis = cur_b * pose_b.inverse()          # 父骨全局 · 静止
	var rot := Basis(Vector3.UP, -deg_to_rad(deg) * t)
	var local_rot: Basis = b.inverse() * rot * b
	sk.set_bone_pose_rotation(idx, (local_rot * pose_b).get_rotation_quaternion())
