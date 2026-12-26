extends Skeleton3D
## 服装专用铰链，只有主角模拟惯性。八片共一张网格，绝不写入 ren 的动作骨架。
const COUNT := 8
const MAX_ANGLE := 1.29
var _actor: Skeleton3D
var _hips := -1
var _shoulders := PackedInt32Array()
var _elbows := PackedInt32Array()
var _pegs := PackedVector3Array()
var _chest := -1
var _chest_inverse: Transform3D
var _guards := false
var _pauldrons := MeshInstance3D.new()
var _thigh := PackedInt32Array()
var _knee := PackedInt32Array()
var _neutral := PackedVector3Array()
var _pivots := PackedVector3Array()
var _belt_center := Vector3.ZERO
var _normals := PackedVector3Array()
var _angles := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _limits := PackedFloat32Array()
var _hips_inverse: Transform3D
var _panel := MeshInstance3D.new()
var _last := Vector3.ZERO
var _velocity := Vector3.ZERO
var _started := false
var _stiffness := 112.0


func setup(actor: Skeleton3D) -> void:
	name = "ArmorHem"
	_actor = actor
	_hips = actor.find_bone("Hips")
	_hips_inverse = actor.get_bone_global_rest(_hips).affine_inverse()
	for side in ["Left", "Right"]:
		var hip := actor.find_bone(side + "UpperLeg")
		var knee := actor.find_bone(side + "LowerLeg")
		_thigh.append(hip)
		_knee.append(knee)
		_neutral.append(actor.get_bone_global_rest(hip).origin.direction_to(actor.get_bone_global_rest(knee).origin))
		var shoulder := actor.find_bone(side + "Shoulder")
		var elbow := actor.find_bone(side + "UpperArm")
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_pegs.append(actor.get_bone_global_rest(shoulder).origin)
	_chest = actor.find_bone("UpperChest")
	_chest_inverse = actor.get_bone_global_rest(_chest).affine_inverse()
	var binding := Skin.new()
	for i in COUNT:
		var label := "Flap%d" % i
		add_bone(label)
		binding.add_named_bind(label, Transform3D.IDENTITY)
		var angle := TAU * (i + .5) / COUNT
		_normals.append(Vector3(sin(angle), 0, cos(angle)))
	add_bone("Harness")
	binding.add_named_bind("Harness", Transform3D.IDENTITY)
	for row in range(3, 6):
		for side in ["Left", "Right"]:
			var label := "Guard%s%d" % [side, row]
			add_bone(label)
			binding.add_named_bind(label, Transform3D.IDENTITY)
	_angles.resize(COUNT)
	_speeds.resize(COUNT)
	_limits.resize(COUNT)
	_panel.name = "Tassets"
	_panel.skin = binding
	_panel.skeleton = ^".."
	_panel.custom_aabb = AABB(Vector3(-.73, .28, -.73), Vector3(1.46, 1.94, 1.46))
	add_child(_panel)
	_pauldrons.name = "Shoulders"
	_pauldrons.skin = binding
	_pauldrons.skeleton = ^".."
	_pauldrons.custom_aabb = _panel.custom_aabb
	add_child(_pauldrons)
	actor.add_child(self)
	# 在人物动画更新后读最终骨姿，渲染帧之间继续一次阻尼积分。
	actor.skeleton_updated.connect(refresh_pose)
	process_priority = 80


func wear(mesh: Mesh, shoulder: Mesh, live: bool) -> void:
	set_process(live and mesh != null)
	visible = mesh != null or shoulder != null
	_guards = shoulder != null
	_pauldrons.mesh = shoulder
	if mesh != _panel.mesh:
		_panel.mesh = mesh
		_started = false
		if mesh:
			_pivots = mesh.get_meta("hinges")
			# 同一套动画会换穿布衣和不同腰高的札甲。换装时取悬点中心，逐帧沿用。
			_belt_center = Vector3.ZERO
			for pin: Vector3 in _pivots:
				_belt_center += pin
			_belt_center /= COUNT
			var fallback := 68.0 if mesh.resource_name == "qin_body_t1_skirt" else 112.0
			_stiffness = clampf(float(mesh.get_meta("stiffness", fallback)), 40.0, 180.0)
			_speeds.fill(0.0)
			_angles.fill(0.0)
	refresh_pose()


## 肩系、肩峰和上两排固定在身甲上。上臂只挤压悬垂的下几排，前后摆臂不带动整副披膊。
func _fit_guards() -> void:
	var chest := _actor.get_bone_global_pose(_chest) * _chest_inverse
	set_bone_pose(COUNT, chest)
	var inverse := chest.basis.inverse()
	for side in 2:
		var peg := _pegs[side]
		var sign_x := 1.0 if side == 0 else -1.0
		var shoulder := _actor.get_bone_global_pose(_shoulders[side]).origin
		var elbow := _actor.get_bone_global_pose(_elbows[side]).origin
		var arm := inverse * shoulder.direction_to(elbow)
		var outside := sign_x * arm.x
		var lateral := smoothstep(.49, .91, outside) * smoothstep(-.64, -.05, arm.y)
		var raised := smoothstep(-.01, .69, arm.y) * (1.0 - lateral)
		var opening := smoothstep(.34, .94, outside)
		var sweep := atan2(arm.z, maxf(.30, -arm.y))
		var lift := smoothstep(-.76, .10, arm.y)
		# 只看肩肘连线，忽略手臂自转。前抬时前缘让位，侧举时托起，过顶向后叠收。
		# 三个支点是 12 号披膊各活动排的外缘中点（相对肩关节，米）。
		for i in 3:
			var t := float(i) * .5
			var pin := peg + Vector3(sign_x * (.057 + .041 * t + .027 * t * t), .028 - .139 * t - .029 * t * t, .004)
			var pitch := -sweep * (.61 + .24 * t) * (1.0 - .75 * lift) - .05 * raised
			var flare := clampf((outside - .33) * (.21 + .32 * t), -.15, .45)
			var yaw := (.42 + .12 * t) * lift * arm.z + .27 * raised
			var roll := lerpf(flare + opening * (.13 + .24 * t), .92 + .33 * t + .73 * arm.y, lateral)
			var turn := Basis(Vector3.UP, sign_x * yaw) * Basis(Vector3.BACK, sign_x * roll) * Basis(Vector3.RIGHT, pitch)
			var along := (.017 + .145 * t) * (1.0 - .87 * lift)
			var x := .062 + .011 * t + clampf(outside, -.16, .86) * along + (.018 - .006 * t) * lift
			var y := .037 - .020 * t + arm.y * along + .008 * lift + .067 * opening * t - .036 * lift * t
			var z := .004 + arm.z * along - .024 * lift * arm.z
			var point := peg + Vector3(sign_x * x, y, z)
			var reach := .054 + .102 * t
			var extended := peg + Vector3(sign_x * (outside * reach - .074 * arm.y), .079 + arm.y * reach, .006 + arm.z * reach)
			point = point.lerp(extended, lateral)
			# 上臂过顶时下排向肩背叠收。外缘随排次向内收，避免两角从袖子两侧翻出。
			var tucked := peg + Vector3(sign_x * (.027 - .012 * t), .077 - .04 * t, -.054 + .001 * t)
			point = point.lerp(tucked, raised)
			set_bone_pose(9 + i * 2 + side, chest * Transform3D(turn, point - turn * pin))


func _leg_limit(i: int, leg: Vector3) -> float:
	# 大腿在对应甲片外法线方向的投影决定最小让位角。前屈只抬前片，外展只推同侧片。
	var forward := maxf(0.0, (leg - _neutral[i / 4]).dot(_normals[i]) - .045)
	return clampf(atan2(forward, maxf(.25, -leg.y)) * .81, 0.0, MAX_ANGLE)


func refresh_pose() -> void:
	if not visible:
		return
	if _guards:
		_fit_guards()
	if not _panel.mesh:
		return
	var belt := _actor.get_bone_global_pose(_hips) * _hips_inverse
	var inverse := belt.basis.inverse()
	for side in 2:
		var upper := _actor.get_bone_global_pose(_thigh[side]).origin
		var lower := _actor.get_bone_global_pose(_knee[side]).origin
		var leg := (inverse * (lower - upper)).normalized()
		for i in range(side * 4, side * 4 + 4):
			_limits[i] = _leg_limit(i, leg)
			if not is_processing() or _angles[i] < _limits[i]:
				_angles[i] = _limits[i]
				_speeds[i] = maxf(0, _speeds[i])
	_apply_belt(belt)


func _apply_belt(belt: Transform3D) -> void:
	for i in COUNT:
		var rot := Basis(Vector3.DOWN.cross(_normals[i]), _angles[i])
		var pose := belt * Transform3D(rot, _pivots[i] - rot * _pivots[i])
		set_bone_pose(i, pose)


func _process(delta: float) -> void:
	if delta < .0001 or not is_visible_in_tree():
		_started = false
		return
	var belt := _actor.get_bone_global_pose(_hips) * _hips_inverse
	var frame := global_basis * belt.basis
	var center := global_transform * (belt * _belt_center)
	var displacement := center - _last
	_last = center
	if not _started or displacement.length() > 1.5 or delta > .12:
		_velocity = Vector3.ZERO
		_started = true
		_speeds.fill(0.0)
		_angles = _limits.duplicate()
		_apply_belt(belt)
		return
	# 过滤插值帧与物理帧的速度差。角色急停时摆片会越过静止位置，再逐渐回落。
	var velocity := _velocity.lerp(displacement / delta, 1.0 - exp(-14.0 * delta))
	var accel := ((velocity - _velocity) / delta).limit_length(17.0)
	_velocity = velocity
	var local_force := frame.inverse() * (Vector3.DOWN * 9.81 - accel)
	var steps := maxi(1, ceili(delta * 120))
	var dt := delta / steps
	for i in COUNT:
		var torque := local_force.dot(_normals[i]) * 2.15
		var a := _angles[i]
		var v := _speeds[i]
		for step in steps:
			v += (torque - _stiffness * a - 11.5 * v) * dt
			a += v * dt
			if a < _limits[i]:
				a = _limits[i]
				v = maxf(0.0, v)
			elif a > MAX_ANGLE:
				a = MAX_ANGLE
				v = minf(0.0, v)
		_angles[i] = a
		_speeds[i] = v
	_apply_belt(belt)
