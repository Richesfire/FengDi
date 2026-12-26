extends SkeletonModifier3D
## 收缰可以打断任意一条腿的支撑相。两段原本贴地的姿势交叉淡化时，
## 离开原落点的蹄子要经过一道抬蹄弧线。转弯时把直行蹄迹映射到各自的内外圆弧。
class Leg:
	var root: int
	var joint: int
	var shoulder: int
	var hoof: int
	var height: float
	var front: bool
	var contact: Vector3

	func _init(sk: Skeleton3D, fore: bool, side: String) -> void:
		front = fore
		root = sk.find_bone(("forearm" if fore else "thigh") + side)
		joint = sk.find_bone(("forefoot" if fore else "hind_foot") + side)
		shoulder = sk.find_bone("upper_arm" + side) if fore else -1
		hoof = sk.find_bone(("f_hoof" if fore else "r_hoof") + side)
		height = sk.get_bone_global_rest(hoof).origin.y

	func place(sk: Skeleton3D, ground: Basis, arc: float, curvature: float) -> void:
		var end := sk.get_bone_global_pose(hoof)
		var point := ground * end.origin
		var adjustment := Vector3.ZERO
		if absf(curvature) > .001:
			# 绕弯心旋转一段与前后摆幅等长的弧。最大横移受两前腿间距约束。
			var middle_z := -.735 if front else .814
			var distance := point.z - middle_z
			var angle := distance * curvature
			var radius := 1.0 / curvature - point.x
			adjustment.x = radius * (1.0 - cos(angle)) + middle_z * sin(angle)
			adjustment.z = radius * sin(angle) + middle_z * (cos(angle) - 1.0) - distance
			adjustment *= 1.0 - smoothstep(.04,.29,end.origin.y - height)
			# 慢步小半径掉头时，限制交叉腿幅，软化蹄迹两端的最大横移。
			if adjustment.length_squared() > .0144:
				adjustment = adjustment.normalized() * (.12 + .037 * tanh((adjustment.length() - .12) / .037))
			# 身体压弯时内侧蹄抬高、外侧蹄落下，保留腾空和收腿的高度。
			adjustment.y = (maxf(height, end.origin.y) - point.y) * (1.0 - smoothstep(.01,.12,end.origin.y - height))
		if arc > 0.0:
			var travel := (ground * (end.origin - sk.to_local(contact))).slide(Vector3.UP).length()
			adjustment.y = maxf(adjustment.y, height + arc * smoothstep(.016,.135,travel) - point.y)
		if adjustment.length_squared() < (.000009 if is_zero_approx(curvature) else .00000025):
			return
		# 承重时从肩部修正前腿，避免完全伸直的腕关节被横向拽动。
		var arm := front and absf(curvature) > .001 and arc <= 0.0
		var start := shoulder if arm else root
		var pivot := root if arm else joint
		var upper := sk.get_bone_global_pose(start)
		var middle := sk.get_bone_global_pose(pivot)
		var target := end.origin + ground.transposed() * adjustment
		var first := middle.origin - upper.origin
		var second := end.origin - middle.origin
		var span := target - upper.origin
		# 外侧腿已伸直时收短半步，优先保证着地，不拉伸骨骼。
		var length := first.length() + second.length()
		if arc <= 0.0 and span.length_squared() > length * length:
			var local := ground * span
			var reach_xz := sqrt(maxf(0.0, length * length - local.y * local.y))
			var across := local.slide(Vector3.UP)
			var trim := (across.limit_length(reach_xz) - across).limit_length(.061)
			span = ground.transposed() * (local + trim * .76)
		var distance := span.length()
		if distance < 0.001:
			return
		var axis := span / distance
		var reach := (first.length_squared() - second.length_squared() + distance * distance) / (2.0 * distance)
		var offset := sqrt(maxf(0.0, first.length_squared() - reach * reach))
		var pole := ground.transposed() * (Vector3.FORWARD if front and not arm else Vector3.BACK)
		if arc <= 0.0:
			var bend := first.slide((end.origin - upper.origin).normalized())
			if bend.dot(pole) < -.001:
				pole = -pole
			if bend.length_squared() > .0001:
				pole = bend.normalized()
		var bent := axis * reach + pole.slide(axis).normalized() * offset
		upper.basis = Basis(Quaternion(first.normalized(), bent.normalized())) * upper.basis
		middle.basis = Basis(Quaternion(second.normalized(), (span - bent).normalized())) * middle.basis
		# 只回写旋转，沿用当帧关节的局部位置，避免改变腿长。
		sk.set_bone_pose_rotation(start, _local_rotation(sk, start, upper.basis))
		sk.set_bone_pose_rotation(pivot, _local_rotation(sk, pivot, middle.basis))
		sk.set_bone_pose_rotation(hoof, _local_rotation(sk, hoof, end.basis))

	func _local_rotation(sk: Skeleton3D, bone: int, basis: Basis) -> Quaternion:
		var parent := sk.get_bone_global_pose(sk.get_bone_parent(bone))
		return (parent.basis.inverse() * basis).get_rotation_quaternion()


var _legs: Array[Leg] = []
var _body: CharacterBody3D
var _elapsed := 0.0
var _duration := 0.0
var _curvature := 0.0


func bind(sk: Skeleton3D, horse: CharacterBody3D) -> void:
	_body = horse
	for side in [".L", ".R"]:
		_legs.append(Leg.new(sk, true, side))
		_legs.append(Leg.new(sk, false, side))
	active = false
	sk.add_child(self)


func begin(blend: float) -> void:
	var sk := get_skeleton()
	for leg in _legs:
		leg.contact = sk.global_transform * sk.get_bone_global_pose(leg.hoof).origin - _body.get_position_delta()
	_elapsed = 0.0
	_duration = blend
	active = true


func advance(delta: float) -> void:
	_elapsed = minf(_duration, _elapsed + delta)
	if not _body.has_rider or not _body.is_on_floor():
		_curvature = 0.0
		_elapsed = _duration
		active = false
		return
	var speed: float = _body.speed
	var curve := 0.0
	if absf(speed) > .15:
		curve = _body._reins.turn_rate / maxf(2.6, absf(speed)) * signf(speed) * smoothstep(.15,1.45,absf(speed))
	_curvature = lerpf(_curvature, curve, 1.0 - exp(-delta * 23.0))
	active = _elapsed < _duration or absf(_curvature) > .001


func _process_modification() -> void:
	var arc := 0.0
	if _elapsed < _duration:
		var phase := minf(1.0, (_elapsed + get_physics_process_delta_time() * 0.5) / _duration)
		arc = 0.095 * pow(maxf(0.0,sin(PI * phase)), 1.4)
	var sk := get_skeleton()
	var frame := Basis(Quaternion(Vector3.UP, _body._ground_up)) * _body.global_basis
	var ground := frame.transposed() * sk.global_basis
	for leg in _legs:
		leg.place(sk, ground, arc, _curvature)
