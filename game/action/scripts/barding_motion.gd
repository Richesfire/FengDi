extends MeshInstance3D
## 直接读取本马鞍座与四肢的姿态。固定的甲鞯继续走原蒙皮，只让第二组 UV 指定的自由端摆动。
const DRAPE := preload("res://shaders/horse_barding.gdshader")
const NEAR := 19.0
const FAR := 27.0
static var _shared: ShaderMaterial
var _rig: Skeleton3D
var _gait: AnimationPlayer
var _anchor := -1
var _inverse_rest: Transform3D
var _legs := PackedInt32Array()
var _rest := PackedVector3Array()
var _last := Vector3.ZERO
var _velocity := Vector3.ZERO
var _swing := Vector4.ZERO
var _rate := Vector4.ZERO
var _clearance := Vector4.ZERO
var _started := false
var _sampled := false
var _mass := 1.0
var _skip := 0


func fit(rig: Skeleton3D, base: StandardMaterial3D, id: String) -> void:
	_rig = rig
	_gait = rig.get_node_or_null("../../AnimationPlayer") as AnimationPlayer
	# 试装仅在旋转或换装时绘制，掉落物、试装和图标统一使用原静态材质。
	if not _gait or not (_gait.get_parent().get_parent() is CharacterBody3D):
		set_physics_process(false)
		material_override = base
		return
	if not _shared:
		_shared = ShaderMaterial.new()
		_shared.shader = DRAPE
		_shared.set_shader_parameter(&"lacquer", base.albedo_texture)
		_shared.set_shader_parameter(&"grain", base.normal_texture)
		_shared.set_shader_parameter(&"orm", base.roughness_texture)
		_shared.set_shader_parameter(&"grain_scale", base.normal_scale)
	material_override = _shared
	set_physics_process(true)
	if _anchor < 0:
		_anchor = rig.find_bone("spine.005")
		_inverse_rest = rig.get_bone_global_rest(_anchor).affine_inverse()
		for key in ["forearm.L", "forearm.R", "lower_leg.L", "lower_leg.R"]:
			var bone := rig.find_bone(key)
			_legs.append(bone)
			_rest.append(rig.get_bone_global_rest(bone).origin)
	_mass = 1.0 if id in ["ma_bard_t1", "ma_bard_t2"] else (1.22 if id in ["ma_bard_t3", "ma_bard_t4"] else 1.5)
	process_physics_priority = 3
	_skip = 0
	_reset()


func _reset() -> void:
	_started = false
	_sampled = false
	_velocity = Vector3.ZERO
	_swing = Vector4.ZERO
	_rate = Vector4.ZERO
	_clearance = Vector4.ZERO
	set_instance_shader_parameter(&"drape", _swing)
	set_instance_shader_parameter(&"clearance", _clearance)


func _physics_process(delta: float) -> void:
	if _skip > 0:
		_skip -= 1
		return
	if not is_visible_in_tree() or not _gait.active or not _gait.is_playing():
		if _started:
			_reset()
		return
	var camera := get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(global_position) if camera else 0.0
	if distance >= FAR:
		if _started:
			_reset()
		# 马群远处只走公共原骨骼和网格分档，错峰复核视距。
		_skip = 5 + (get_instance_id() & 3)
		return
	var pose := _rig.get_bone_global_pose(_anchor) * _inverse_rest
	var world := global_transform * pose
	var center := world * Vector3(0.0, 1.36, 0.0)
	var travel := center - _last
	_last = center
	if not _started or travel.length_squared() > 1.44 or delta < .0001 or delta > .12:
		_reset()
		_started = true
		return
	if not _sampled:
		# 换装、瞬移、回到近景时从首个有效速度起算，避免把匀速运动误作突然起步。
		_velocity = travel / delta
		_sampled = true
	var filtered := _velocity.lerp(travel / delta, 1.0 - exp(-17.0 * delta))
	var acceleration := ((filtered - _velocity) / delta).limit_length(23.0)
	_velocity = filtered
	var axes := world.basis.orthonormalized()
	var force := (Vector3.DOWN * 9.81 - acceleration) * axes
	_integrate(force, filtered.dot(axes.z), delta)
	_allow_stride(pose.affine_inverse(), delta)
	var weight := 1.0 - smoothstep(NEAR, FAR, distance)
	set_instance_shader_parameter(&"drape", _swing * weight)
	set_instance_shader_parameter(&"clearance", _clearance * weight)
	set_instance_shader_parameter(&"saddle_up", pose.basis.y.normalized())
	set_instance_shader_parameter(&"saddle_front", pose.basis.z.normalized())


func _integrate(force: Vector3, pace: float, delta: float) -> void:
	# 从鞍的实际加速度、重力分量和行进风阻取力。停下有回摆，瞬移与换装则立即清空惯性。
	var drag := clampf(pace * absf(pace) * .00072, -.13, .13)
	var along := clampf(.011 * force.z - drag, -.235, .185) / _mass
	var side := clampf(force.x * .009, -.105, .105) / _mass
	var lift := clampf(absf(force.y + 9.81) * .005 + absf(drag) * .36, 0.0, .115) / _mass
	var target := Vector4(along * .76, along, side, lift)
	var stiffness := Vector4(224, 141, 168, 196) / _mass
	var steps := maxi(1, ceili(delta * 120.0))
	var dt := delta / steps
	for step in steps:
		_rate += ((target - _swing) * stiffness - _rate * 12.5) * dt
		_swing += _rate * dt


func _allow_stride(inverse: Transform3D, delta: float) -> void:
	for i in 4:
		var shift := inverse * _rig.get_bone_global_pose(_legs[i]).origin - _rest[i]
		var spread := shift.x if i % 2 == 0 else -shift.x
		var lift := maxf(0.0, shift.y - .018)
		var open := maxf(0.0, spread - .007) * (2.25 if i < 2 else 2.0)
		if i < 2:
			open += maxf(0.0, shift.z - .085) * .37 + lift * .18
		else:
			open += maxf(0.0, absf(shift.z) - .07) * .26 + lift * .14
		# 腿部只把甲帘往外托。离开后缓落，不牵动上缘、鞍垫或另一侧。
		_clearance[i] = clampf(maxf(open, _clearance[i] * exp(-10.0 * delta)), 0.0, .245)
