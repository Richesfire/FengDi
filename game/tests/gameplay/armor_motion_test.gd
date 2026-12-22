extends SceneTree
## 对真实游戏蒙皮和动作逐帧验收，独立于存档。覆盖跑动、举剑、挥击、骑乘与卸装。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Hem := preload("res://scripts/items/armor_hem.gd")
const Motion := preload("res://action/scripts/character_motion.gd")
const Aim := preload("res://action/scripts/combat_aim.gd")
var errors := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors < 10:
			print("[甲片] FAIL ", why)


## 铰点贴身时，整排札片的前后两角仍可能向外翻。按实际蒙皮顶点验左右两侧。
func _raised_edges(hem: Hem, tier: int) -> void:
	var data := hem._pauldrons.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var inverse := hem.get_bone_pose(Hem.COUNT).affine_inverse()
	var span := [Vector2.ZERO, Vector2.ZERO]
	for i in verts.size():
		var p := Vector3.ZERO
		var moving := false
		for j in 4:
			var k := 4 * i + j
			if weights[k] <= .0001:
				continue
			moving = moving or joints[k] > Hem.COUNT
			p += weights[k] * (hem.get_bone_pose(joints[k]) * verts[i])
		if not moving:
			continue
		var side := 0 if verts[i].x > 0 else 1
		var offset := inverse * p - hem._pegs[side]
		var out := offset.x if side == 0 else -offset.x
		span[side] = Vector2(maxf(span[side].x, out), maxf(span[side].y, -offset.z))
	for side in 2:
		var edge: Vector2 = span[side]
		_check(edge.x > .020 and edge.x < .067, "%d 阶过顶时披膊不向侧面外翻 %s" % [tier, edge])
		_check(edge.y > .060 and edge.y < .125, "%d 阶过顶时披膊贴近肩背 %s" % [tier, edge])


func _cycles_and_rider(ap: AnimationPlayer, sk: Skeleton3D, hem: Hem) -> void:
	var library := Motion.install(ap)
	for label in ["idle_empty", "walk_forward_empty", "walk_back_empty", "run_forward_empty",
			"run_back_empty", "s_idle_weapon", "s_run_forward_weapon", "s_run_back_weapon",
			"s_walk_forward_weapon", "s_walk_back_weapon", "ride_walk", "ride_trot", "ride_gallop"]:
		var clip := library.get_animation(label)
		_check(clip.loop_mode == Animation.LOOP_LINEAR, label + " 连续播放")
		ap.play(label)
		ap.advance(clip.length * 2.25)
		_check(ap.is_playing() and absf(ap.current_animation_position - clip.length * .25) < .0001,
				label + " 第三轮能继续推进")
	for label in ["jump", "mount_left", "mount_right", "s_attack_right_swing", "death", "hit_empty"]:
		_check(library.get_animation(label).loop_mode == Animation.LOOP_NONE, label + " 不重复触发")
	var aim := Aim.new()
	var spine := sk.find_bone("Spine")
	var hip := sk.find_bone("Hips")
	aim.setup(sk, spine, sk.find_bone("Chest"))
	aim.active = false
	var max_waist := 0.0
	var riding_pose := {}
	ap.play("ride_gallop")
	ap.seek(0, true)
	for bone in ["Hips", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot"]:
		var idx := sk.find_bone(bone)
		riding_pose[idx] = sk.get_bone_pose(idx)
	for label in ["s_attack_left_swing", "s_attack_right_swing", "s_attack_thrust_swing"]:
		ap.play(label)
		var length := ap.current_animation_length
		for side in [-1, 1]:
			for f in 25:
				ap.seek(length * f / 24.0, true)
				for idx in riding_pose:
					sk.set_bone_pose(idx, riding_pose[idx])
				var before := sk.get_bone_global_pose(hip)
				aim.turn = Vector2(deg_to_rad(100.0 * side), -.5)
				aim._bend()
				hem.refresh_pose()
				_check(sk.get_bone_global_pose(hip).is_equal_approx(before), "横砍不拧马鞍上的骨盆")
				var q := (sk.get_bone_global_pose(spine).basis * sk.get_bone_global_rest(spine).basis.inverse()
						* (before.basis * sk.get_bone_global_rest(hip).basis.inverse()).inverse()).get_rotation_quaternion()
				var waist := absf(rad_to_deg(wrapf(2.0 * atan2(q.y, q.w), -PI, PI)))
				max_waist = maxf(waist, max_waist)
				_check(waist < 26.0, "%s 腰部扭转 %.1f°" % [label, waist])
				_check((hem.get_bone_pose(0) * hem._pivots[0]).distance_to(
						before * hem._hips_inverse * hem._pivots[0]) < .0001, "裙甲悬点保持在腰封")
	print("[甲片] 骑乘双侧挥刺腰部最大扭转 %.2f°" % max_waist)
	aim.free()


func _run() -> void:
	var model := Outfit.BASE.instantiate() as Node3D
	root.add_child(model)
	var sk := model.get_node("ren/Skeleton3D") as Skeleton3D
	var ap := model.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for tier in [1, 2, 3, 4, 5, 6, 2, 6]:
		Outfit.apply(model, {"身": "qin_body_t%d" % tier})
		_check(not sk.get_node("ArmorHem")._guards, "身甲不附赠披膊")
		if tier >= 4:
			Outfit.apply(model, {"身": "qin_body_t%d" % tier, "肩": "qin_shoulder_t%d" % tier})
		var body := sk.get_node("Body") as MeshInstance3D
		var vest := body.find_blend_shape_by_name("UnderVest")
		_check(vest >= 0 and body.get_blend_shape_value(vest) == float(tier >= 2), "胸背衣褶与身甲同穿脱 %d" % tier)
		var lining := body.find_blend_shape_by_name("UnderGuard")
		_check(lining >= 0 and body.get_blend_shape_value(lining) == float(tier >= 4), "肩下内搭随穿脱恢复")
		var garment := sk.get_node("ArmorHem") as Hem
		_check(garment._guards == (tier >= 4), "按阶配披膊")
		_check(garment._panel.mesh.get_surface_count() == 1 and garment._pivots.size() == 8, "八片共一个绘制面")
		var center := Vector3.ZERO
		for pin: Vector3 in garment._pivots:
			center += pin
		_check(garment._belt_center.distance_to(center / 8.0) < .0001, "换装后在本件裙甲的悬点中心采样")
		_check(sk.get_bone_count() == 20 and garment._panel.get_node(garment._panel.skeleton) == garment, "独立服装骨架")
	var hem := sk.get_node("ArmorHem") as Hem
	var max_step := 0.0
	var folded := 0
	var dropped := 0
	var widest := 0.0
	var asymmetry := 0.0
	var trailing := 0.0
	var frame_count := 0
	for clip in ["run_forward_empty", "s_attack_up_raise", "s_attack_up_swing", "s_attack_left_swing", "s_attack_right_swing", "s_attack_thrust_swing", "ride_gallop", "mount_right"]:
		ap.play(clip)
		var count := ceili(ap.current_animation_length * 60)
		var previous := [Basis.IDENTITY, Basis.IDENTITY]
		for f in range(count + 1):
			ap.seek(ap.current_animation_length * f / count, true)
			sk.force_update_all_bone_transforms()
			hem.refresh_pose()
			hem._process(1.0 / 60.0)
			frame_count += 1
			var belt := sk.get_bone_global_pose(hem._hips) * hem._hips_inverse
			for i in 8:
				var pin := hem._pivots[i]
				var pose := hem.get_bone_pose(i)
				_check((pose * pin).distance_to(belt * pin) < .0001, "腰带铰点漂移 " + clip)
				_check(hem._angles[i] >= hem._limits[i] - .00001 and hem._angles[i] <= Hem.MAX_ANGLE + .0001, "摆片越界")
				if clip == "run_forward_empty":
					widest = maxf(widest, hem._angles[i])
					trailing = maxf(trailing, hem._angles[i] - hem._limits[i])
					asymmetry = maxf(asymmetry, absf(hem._limits[0] - hem._limits[7]))
			for side in 2:
				var guard := hem.get_bone_pose(13 + side)
				var chest := sk.get_bone_global_pose(hem._chest) * hem._chest_inverse
				_check(hem.get_bone_pose(8).is_equal_approx(chest), "肩系和上两排相对胸甲有旋转或偏移")
				var sign_x := 1.0 if side == 0 else -1.0
				var bottom := chest.affine_inverse() * (guard * (hem._pegs[side] + Vector3(.125 * sign_x, -.140, .004)))
				var local := bottom - hem._pegs[side]
				var shoulder := sk.get_bone_global_pose(hem._shoulders[side]).origin
				var elbow := sk.get_bone_global_pose(hem._elbows[side]).origin
				var arm := chest.basis.inverse() * shoulder.direction_to(elbow)
				# 允许末排随着摆臂前后错动；垂臂时仍须贴近肩肘线。
				var along := clampf(local.dot(arm), 0., .21)
				if arm.y < -.87:
					_check(local.distance_to(arm * along) < .093, "垂臂末排浮离袖面 " + clip)
				_check(local.length() < .235 and absf(local.z) < .125, "下片脱肩 " + clip)
				if clip == "s_attack_up_raise" and f == count:
					_check(local.y > .03 and absf(local.x) < .16, "举臂下缘叠压，肩峰保持原位")
					folded += 1
				if clip == "s_attack_up_swing" and f == count:
					# 收招时右肘仍前伸，沿上臂量展开长度，不能把垂直落差当作长度。
					_check(along > .115 and local.y < -.08 and local.distance_to(arm * along) < .093, "收招后末排沿上臂重新展开")
					dropped += 1
				if f:
					var delta := guard.basis.get_rotation_quaternion().angle_to(previous[side].get_rotation_quaternion())
					max_step = maxf(max_step, delta)
					_check(delta < .70, "%s 帧 %d 侧 %d 披膊翻转 %.1f 度" % [clip, f, side, rad_to_deg(delta)])
				previous[side] = guard.basis
	_check(folded == 2 and dropped == 2, "左右均有叠压与复位")
	_check(widest > .2 and asymmetry > .1 and trailing > .05, "左右活动与余摆")
	# 同骨架不同几何。三副披膊都要检验过顶压叠，之后再检查垂臂复位。
	for tier in [4, 5, 6]:
		Outfit.apply(model, Outfit.uniform(tier))
		ap.play("s_attack_up_raise")
		ap.seek(ap.current_animation_length * .98, true)
		sk.force_update_all_bone_transforms()
		hem.refresh_pose()
		_raised_edges(hem, tier)
	ap.stop()
	sk.reset_bone_poses()
	sk.force_update_all_bone_transforms()
	hem.refresh_pose()
	var rest_chest := sk.get_bone_global_pose(hem._chest) * hem._chest_inverse
	for side in 2:
		var tip := hem._pegs[side] + Vector3(.125 if side == 0 else -.125, -.14, .004)
		var reset := rest_chest.affine_inverse() * (hem.get_bone_pose(13 + side) * tip)
		_check(reset.distance_to(tip) < .012 and reset.y - hem._pegs[side].y < -.11, "恢复垂臂后末排回到袖面")
	for step in 150:
		hem._process(1.0 / 60.0)
	_check(Array(hem._angles).max() < .002, "静止后回落")
	var torso := sk.get_node("Body") as MeshInstance3D
	var vest_idx := torso.find_blend_shape_by_name("UnderVest")
	var pad_idx := torso.find_blend_shape_by_name("UnderGuard")
	var left_idx := torso.find_blend_shape_by_name("GripLeft")
	var right_idx := torso.find_blend_shape_by_name("GripRight")
	torso.set_blend_shape_value(left_idx, 0.75)
	torso.set_blend_shape_value(right_idx, 0.25)
	Outfit.apply(model, {"肩":"qin_shoulder_t5"})
	_check(torso.get_blend_shape_value(vest_idx) == 0.0 and torso.get_blend_shape_value(pad_idx) == 1.0, "单穿肩甲不挤压胸背")
	_check(hem.visible and not hem.is_processing() and hem._panel.mesh == null and hem._pauldrons.mesh.resource_name == "qin_shoulder_t5", "单穿肩甲无需裙片")
	Outfit.apply(model, {"身":"qin_body_t2", "肩":"qin_shoulder_t6"})
	_check(torso.get_blend_shape_value(vest_idx) == 1.0 and torso.get_blend_shape_value(pad_idx) == 1.0, "混搭衬衣形态独立")
	_check(hem._panel.mesh.resource_name == "qin_body_t2_skirt" and hem._pauldrons.mesh.resource_name == "qin_shoulder_t6", "跨阶混搭")
	_cycles_and_rider(ap, sk, hem)
	Outfit.apply(model, {})
	_check(torso.get_blend_shape_value(vest_idx) == 0.0 and torso.get_blend_shape_value(pad_idx) == 0.0, "脱甲解除两层压褶")
	_check(torso.get_blend_shape_value(left_idx) == 0.75 and torso.get_blend_shape_value(right_idx) == 0.25, "手势不被穿脱重置")
	_check(not hem.is_processing() and not hem.visible and hem._panel.mesh == null, "脱甲停止模拟")
	print("[甲片] ", frame_count, " 帧 / ", checks, " 项，最大单帧角 %.1f°，迈步 %.1f°，余摆 %.1f°，失败 %d" % [rad_to_deg(max_step), rad_to_deg(widest), rad_to_deg(trailing), errors])
	print("[甲片] ", "PASS" if not errors else "FAIL")
	quit(1 if errors else 0)
