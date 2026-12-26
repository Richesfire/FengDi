extends SkeletonModifier3D
## 动作取马匹实际播放相位，不单开计时器。只修改渲染骨架，不动玩家碰撞体、镜头或鞍座。
# 试装按鞍垫的宽度放开双膝。离鞍时随原权重回到动作姿态。
const SEAT_HEIGHT := .143
const HEEL_WIDTH := .391
var _legs: Array[PackedInt32Array] = []
var _arms: Array[PackedInt32Array] = []
var _hips := -1
var _neck := -1
var _head := -1
var _head_rest := Basis.IDENTITY
var _look := 0.0
var _thigh := 0.0
var _shin := 0.0
var _weight := 0.0
var _basis := Basis.IDENTITY
var _rise := Vector3.ZERO
var _reach := Vector3.ZERO
var _hands := Vector2.ZERO
var _turn := 0.0
var _pace := 0.0
var pitch := 0.0


func rein_weight() -> Vector2:
	return _hands * _weight


func bind(rig: Skeleton3D) -> void:
	_hips = rig.find_bone("Hips")
	_neck = rig.find_bone("Neck")
	_head = rig.find_bone("Head")
	if _head >= 0:
		_head_rest = rig.get_bone_global_rest(_head).basis.inverse()
	for side in ["Left", "Right"]:
		var chain := PackedInt32Array()
		for part in ["UpperLeg", "LowerLeg", "Foot"]:
			chain.append(rig.find_bone(side + part))
		if not chain.has(-1):
			_legs.append(chain)
		# 这套人物骨骼的肩关节、肘关节和腕关节分别在这三个节点。
		var arm := PackedInt32Array()
		for part in ["Shoulder", "UpperArm", "Hand"]:
			arm.append(rig.find_bone(side + part))
		if not arm.has(-1):
			_arms.append(arm)
	active = false
	rig.add_child(self)


func follow(horse: Node3D, seated: bool, delta: float) -> void:
	_weight = move_toward(_weight, 1.0 if seated else 0.0, delta * 6.0)
	active = _hips >= 0 and _weight > 0.0
	if not active:
		_rise = Vector3.ZERO
		_reach = Vector3.ZERO
		_hands = Vector2.ZERO
		_look = 0.0
		pitch = 0.0
		if is_instance_valid(horse.rider) and horse.rider.loadout:
			horse.rider.loadout.rig.hold_reins(Vector2.ZERO)
		return
	_pace = smoothstep(horse.walk_speed, horse.gallop_speed, absf(horse.speed))
	var effort: float = horse.rider_pitch()
	_basis = (get_skeleton().global_basis.inverse() * horse.global_basis).orthonormalized()
	_turn = horse.rein_direction()
	var player = horse.rider
	var available := Vector2.ONE
	var busy: bool = not is_instance_valid(player) or not seated or player.is_hit_stunned() or player.health <= 0.0 \
			or player.is_charging or player.is_attacking or player.is_blocking or player.is_recovering \
			or player.technique.busy() or player._ranged_aiming() or (player.loadout and player.loadout.busy())
	_look = 0.0 if busy else move_toward(_look, 1.0, delta * 5.0)
	if busy:
		available = Vector2.ZERO
	elif player.loadout:
		available = player.loadout.rig.free_hands
	elif player.has_weapon:
		available.y = 0.0
	_hands = _hands.move_toward(available, delta * (23.0 if available.is_zero_approx() else 6.0))
	if is_instance_valid(player) and player.loadout:
		player.loadout.rig.hold_reins(rein_weight())
	_thigh = deg_to_rad(14.0 + _pace * 4.0) * _weight
	_shin = (deg_to_rad(7.0 + _pace * 6.0) - effort * 0.88) * _weight
	var ap: AnimationPlayer = horse._ap
	var phase := ap.current_animation_position / ap.current_animation_length if ap and ap.is_playing() and ap.current_animation_length > 0.0 else 0.0
	_stride(horse._last_gait, phase, delta, effort)


func _stride(clip: String, u: float, dt: float, effort: float) -> void:
	var p := TAU * u
	var lift := Vector3.ZERO
	var bend := 0.0
	var hands := Vector3(0.0, 0.205, -0.39)
	match clip:
		"walk", "walk_back":
			lift = Vector3(.010 * sin(p), .006 - .006 * cos(2.0 * p), -.012 * sin(2.0 * p))
			bend = 1.8 * sin(2.0 * p - .60)
			hands.z -= .018 * sin(2.0 * p - .34)
		"trot":
			# 一次对角步轻起，另一次坐回。膝部同时吸收两次垂直反弹。
			var post := .5 + .5 * cos(p - .88)
			var absorb := .5 + .5 * cos(2.0 * p - 1.82)
			lift = Vector3(.007 * sin(p), .035 * post + .042 * absorb, -.032 * post)
			bend = 2.5 - 4.6 * post + 1.7 * sin(2.0 * p - 1.06)
			hands.z -= .024 + .012 * sin(2.0 * p)
		"canter", "canter_right", "gallop", "gallop_right":
			var fast := clip.begins_with("gallop")
			var lead := -1.0 if clip.ends_with("_right") else 1.0
			var absorb := .5 - .5 * cos(p + .43)
			lift.x = lead * .009 * sin(p)
			lift.y = .024 + .058 * absorb if fast else .007 + .035 * absorb
			lift.z = -.043 + .027 * sin(p - .15) if fast else -.012 + .023 * sin(p - .15)
			bend = (4.4 if fast else 3.1) * cos(p - 2.45) + (2.0 if fast else 1.0)
			hands.z -= (.15 if fast else .088) + .031 * cos(p - 2.67)
			hands.y += .018 * sin(p - .80)
		"quick_start":
			var drive := sin(PI * clampf(u * 1.28, 0.0, 1.0))
			lift = Vector3(0, .053, -.071) * drive
			bend = -8.0 * drive
			hands.z -= .105 * drive
		"quick_stop", "rein_halt":
			var brace := sin(PI * clampf(u * 1.46, 0.0, 1.0))
			lift.z = .033 * brace
			bend = 5.0 * brace - 4.2 * sin(PI * smoothstep(.52, .93, u))
			hands += Vector3(0,.117,.097) * brace
		"jump":
			var over := sin(PI * clampf(u, 0.0, 1.0))
			lift = Vector3(0, .109, -.115) * over
			bend = -14.0 * over
			hands += Vector3(0,.041,-.219) * over
		"land", "land_run":
			var settle := sin(PI * u)
			lift = Vector3(0, .026, -.036) * settle
			bend = -8.0 * settle
			hands.z -= .10 * settle
		"rear":
			var rock := sin(PI * u)
			lift = Vector3(0,.028,-.065) * rock
			bend = -12.0 * rock
			hands.z -= .123 * rock
	lift.x += .028 * _pace * _turn
	hands.z += .26 * effort
	hands.y += .10 * effort
	var blend := 1.0 - exp(-27.0 * dt)
	_rise = _rise.lerp(lift * _weight, blend)
	_reach = _reach.lerp(hands, blend)
	pitch = lerpf(pitch, deg_to_rad(bend) * _weight, blend)


# 保持骨长和掌、脚的朝向。用姿态本身的膝盖方向做极点，控缰时给肘部留后收空间。
func _reach_joint(rig: Skeleton3D, chain: PackedInt32Array, goal: Vector3, pole: Vector3) -> void:
	var root := rig.get_bone_global_pose(chain[0])
	var mid := rig.get_bone_global_pose(chain[1])
	var tip := rig.get_bone_global_pose(chain[2])
	var first := mid.origin - root.origin
	var last := tip.origin - mid.origin
	var span := goal - root.origin
	var axis := span.normalized()
	var bend := pole.slide(axis).normalized()
	if axis.is_zero_approx() or bend.is_zero_approx():
		return
	var d := clampf(span.length(), absf(first.length() - last.length()) + .003, first.length() + last.length() - .004)
	var along := (first.length_squared() - last.length_squared() + d*d) / (2.0*d)
	var part := axis * along + bend * sqrt(maxf(0.0, first.length_squared() - along*along))
	root.basis = Basis(Quaternion(first.normalized(),part.normalized())) * root.basis
	mid.basis = Basis(Quaternion(last.normalized(),(axis*d-part).normalized())) * mid.basis
	mid.origin = root.origin + part
	tip.origin = root.origin + axis*d
	rig.set_bone_global_pose(chain[0], root)
	rig.set_bone_global_pose(chain[1], mid)
	rig.set_bone_global_pose(chain[2], tip)


func _process_modification() -> void:
	var rig := get_skeleton()
	var hip := rig.get_bone_global_pose(_hips)
	var shift := _basis * _rise
	hip.origin += shift + _basis.y * (SEAT_HEIGHT * _weight)
	rig.set_bone_global_pose(_hips, hip)
	# 勒停后仰与腾跃折髋时仍然看向前方。攻防、换装期间完全交还上身动画。
	if _look > 0.0 and _neck >= 0 and _head >= 0:
		var gaze := _basis.inverse() * rig.get_bone_global_pose(_head).basis * _head_rest * Vector3.BACK
		var trim := clampf(-.72 * asin(clampf(gaze.y, -1.0, 1.0)) - .04, -.32, .32)
		var neck := rig.get_bone_global_pose(_neck)
		neck.basis = Basis(_basis.x, trim * _weight * _look) * neck.basis
		rig.set_bone_global_pose(_neck, neck)
	for chain in _legs:
		for i in chain.size():
			var bone := chain[i]
			var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone))
			var axis := (parent.basis.inverse() * _basis.x).normalized()
			# 三段旋转总量为零，让脚掌保留原动作的朝向。
			var angle := _thigh if i == 0 else (_shin if i == 2 else -_thigh - _shin)
			rig.set_bone_pose_rotation(bone, Quaternion(axis, angle) * rig.get_bone_pose_rotation(bone))
		# 两腿分别贴在垫外，步相仍决定膝关节前后摆幅。髋部起坐时脚跟尽量保持高度。
		var thigh := rig.get_bone_global_pose(chain[0]).origin
		var knee := rig.get_bone_global_pose(chain[1]).origin - thigh
		var ankle := rig.get_bone_global_pose(chain[2]).origin
		var outside := _basis.x * signf((thigh - hip.origin).dot(_basis.x))
		var seat := hip.origin - shift
		var foot := ankle - shift * .82
		var spread := HEEL_WIDTH - (foot - seat).dot(outside)
		foot += (outside * spread + _basis.y * .107 - _basis.z * .041) * _weight
		var guide := knee + (outside * .213 - _basis.z * .163) * _weight
		_reach_joint(rig, chain, foot, guide)
	for i in _arms.size():
		var w := _weight * _hands[i]
		if w < .001:
			continue
		var chain := _arms[i]
		var side := -1.0 if i == 0 else 1.0
		var wrist := rig.get_bone_global_pose(chain[2]).origin
		var target := hip.origin - shift * .62 + _basis * (_reach + Vector3(side*.155,0,side*_turn*.055))
		var upper := rig.get_bone_global_pose(chain[1]).origin - rig.get_bone_global_pose(chain[0]).origin
		var guide := upper.lerp(_basis * Vector3(side*.094,-.26,.19), w)
		_reach_joint(rig, chain, wrist.lerp(target,w), guide)
