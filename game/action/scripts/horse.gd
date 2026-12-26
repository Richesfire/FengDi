extends CharacterBody3D
const HorseBarding := preload("res://action/scripts/horse_barding.gd")

# ============================================================
# 马匹物理、骑乘与步态衔接。动画只负责相对身体的姿态。
# 上马后读玩家输入；未骑乘时保持原地待机
# ============================================================

@export_group("速度")
@export var walk_speed: float = 1.8       # 慢步巡航速度
@export var trot_speed: float = 5.7       # 低于此值播 trot
@export var gallop_start_speed: float = 10.0
@export var gallop_speed: float = 12.0
@export var back_speed: float = 1.5       # 倒退最大速度
@export var accel: float = 5.2
@export var decel: float = 7.2
@export var quick_stop_decel: float = 17.0

@export_group("转向")
@export var turn_speed: float = 1.42      # 弧度/秒（原地与慢步）
@export var turn_speed_fast: float = 0.72 # 弧度/秒（疾驰）
@export_range(0.0, 0.5, 0.01) var turn_slowdown := 0.23

@export_group("跳跃")
@export var jump_velocity: float = 5.5
@export var gravity: float = 12.0

@export_group("动画")
@export var gait_hysteresis: float = 0.25
@export var gait_anim_scale_min: float = 0.06
@export var gait_anim_scale_max: float = 1.45
@export var gait_fade: float = 0.16       # 步态之间交叉淡化时长
@export_range(-60.0, 0.0) var hoof_volume_db := -10.0

@export var ride_bone_name: String = "spine.005"   # 骑手附着骨骼（随该骨骼动画一起动）
@export var ride_bone_offset: Vector3 = Vector3.ZERO  # 相对该骨骼的落点偏移（X左右 / Y高低 / Z前后，随骨骼旋转）
var _skel: Skeleton3D = null
var _ride_bone: int = -1
@onready var mount_area: Area3D = get_node_or_null("MountArea") as Area3D

var _reins := preload("res://action/scripts/horse_reins.gd").new(self)
# 牵行、战败与场景重置会直接写入速度，旧的催马与勒停指令不能带到下一次骑乘。
var speed: float:
	get:
		return _reins.speed
	set(value):
		_reins.reset(value)
var _barding_id := ""
var has_rider: bool = false
var horse_id := "home"
var led := false
var claimed := false
var rider: Node3D = null
var steer_locked: bool = false   # 下马动画期间收缰并锁定转向

var _ap: AnimationPlayer
var _last_gait: String = ""
var _rearing := false
var _blocked_front := Vector3.ZERO
const MOUNT_RADIUS := 1.65
const WALL_DOT := 0.64
const REAR_SPEED := 3.2
var _gait_tier: int = 0
var _motion := preload("res://action/scripts/horse_motion.gd").new()
const HorseLook := preload("res://action/scripts/horse_look.gd")
var _look: HorseLook
const HorseFooting := preload("res://action/scripts/horse_footing.gd")
var _footing: HorseFooting
const HorseTack := preload("res://action/scripts/horse_tack.gd")
var _tack: HorseTack
const Footfalls := preload("res://action/scripts/horse_footfalls.gd")
var _footfalls: Footfalls
var _jumping := false
var _landing := false
@export var turn_out_time: float = 0.22
@onready var _model := $Model as Node3D
@onready var _rest_basis := _model.basis
var _bank := 0.0
var _pitch := 0.0
var _ground_up := Vector3.UP
var _ground_probe: PhysicsRayQueryParameters3D
var _start_distance := 0.0
# 坐骑 11：两种起步末帧接对应循环的右后蹄，勒停第 37 帧停稳，之后原地调整四蹄。
const WALK_TRAVEL := 0.462
const START_TRAVEL := 3.55
const STOP_TRAVEL := 3.06
const STOP_PLANT := 36.0 / 60.0
const REIN_STOPS := [&"quick_stop", &"rein_halt"]

func _ready() -> void:
	process_physics_priority = -3
	add_to_group("horse")
	_skel = find_child("Skeleton3D", true, false)
	var _rb := get_node_or_null("RideBone")
	if _skel and _rb:
		# 必须同时打开 use_external_skeleton，否则 external_skeleton 不起作用（没绑上骨）
		_rb.use_external_skeleton = true
		_rb.external_skeleton = _rb.get_path_to(_skel)
		_rb.bone_name = ride_bone_name
		_ride_bone = _skel.find_bone(ride_bone_name)
	_ap = find_child("AnimationPlayer", true, false)
	if _ap:
		_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
		_ap.process_physics_priority = -2
		_ap.animation_finished.connect(_animation_finished)
		_motion.walk_limit = walk_speed + 0.50
		_motion.trot_limit = trot_speed
		_motion.run_limit = gallop_start_speed
		_motion.margin = gait_hysteresis
		_motion.fade = gait_fade
		_motion.slowest = gait_anim_scale_min
		_motion.fastest = gait_anim_scale_max
		_motion.bind(_ap)
		_last_gait = "idle"
		if _skel:
			_look = HorseLook.new()
			_look.bind(_skel, _ap)


func can_mount(body: Node3D) -> bool:
	if not visible or has_rider or _rearing or (led and absf(speed) >= .12) or not mount_area or not mount_area.overlaps_body(body):
		return false
	var p := to_local(body.global_position)
	return absf(p.y) <= 1.0 and Vector2(p.x,p.z).length_squared() <= MOUNT_RADIUS * MOUNT_RADIUS + 0.0001


func is_rearing() -> bool:
	return _rearing


func _animation_finished(clip: StringName) -> void:
	if clip == &"rear" and _rearing:
		_rearing = false
		_last_gait = ""
	elif clip in [&"land", &"land_run", &"stop"]:
		_landing = false


func brace_rider() -> bool:
	# 后立翻起前折髋，前蹄触地前放松。不要把整段落地恢复也当成冲刺。
	return _rearing and _ap.current_animation_position < _ap.current_animation_length * 0.74


func _front_wall() -> Vector3:
	var forward := -global_basis.z
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var normal := hit.get_normal()
		if absf(normal.y) > 0.35 or -forward.dot(normal) < WALL_DOT:
			continue
		# 排除骑手、行人和其他马匹，允许静态墙、城门及地形碰撞。
		if hit.get_collider() is StaticBody3D or hit.get_collider() is CSGShape3D or hit.get_collider() == null:
			return normal
	return Vector3.ZERO


func _stop_at_wall(normal: Vector3) -> void:
	var impact := speed
	halt()
	_gait_tier = 0
	# 贴墙连续按前进只触发一次。缓慢顶墙直接收步。
	_blocked_front = normal
	if impact < REAR_SPEED or not _ap or not _ap.has_animation("rear"):
		_update_gait()
		return
	_rearing = true
	_landing = false
	_jumping = false
	_motion.tier = 0
	_ap.speed_scale = 1.0
	_ap.play(&"rear", 0.10)
	_last_gait = "rear"


func lead_to(point: Vector3, direction: Vector2, pace: float, dt: float) -> void:
	if has_rider:
		return
	led = true
	if _look:
		_look.steer(0.0, dt, turn_out_time)
	global_position = point
	if direction.length_squared()>.001:
		var yaw := atan2(-direction.x,-direction.y)
		rotation.y = lerp_angle(rotation.y,yaw,1.0 if dt<=0.0 else minf(1.0,dt*7.0))
	velocity = Vector3.ZERO
	speed = pace
	_update_balance(dt)
	_update_gait()


func release_lead() -> void:
	led = false
	speed = 0.0
	velocity = Vector3.ZERO
	_update_gait()

func rider_anchor(side: int = 1) -> Transform3D:
	# 左右各一个鞍座锚点：左侧 Seat / 右侧 SeatRight
	var seat := get_node_or_null("RideBone/SeatRight" if side < 0 else "RideBone/Seat") as Node3D
	if seat:
		return seat.global_transform      # BoneAttachment3D 子节点：随骨骼动画一起动
	return global_transform

func _can_control() -> bool:
	# 灵魂观察会停用骑手的表现回调，但仍要保留鞍座绑定与马匹重力。
	return has_rider and not steer_locked and is_instance_valid(rider) and rider.is_processing() and not (
			rider.is_defeated() or rider.world_ui_blocked or rider.health <= 0.0)


func halt() -> void:
	speed = 0.0
	velocity.x = 0.0
	velocity.z = 0.0


func rein_direction() -> float:
	return _reins.steer


const GAIT_NAMES := ["驻足", "慢步", "快步", "跑步", "疾驰"]


func gait_label() -> String:
	match _last_gait:
		"quick_start": return "催马"
		"quick_stop", "rein_halt": return "勒停"
		"walk_back": return "倒退"
		"jump": return "腾跃"
		"land", "land_run": return "落地"
		"rear": return "后立"
		"turn_in_place_left", "turn_in_place_right": return "踏转"
	if is_instance_valid(rider) and rider.is_walking:
		return "限慢步"
	if _reins.braking:
		return "勒停"
	var selected := _reins.requested_tier()
	if selected == 0:
		return "收步" if _gait_tier > 0 else "驻足"
	if _gait_tier != selected and absf(_reins.steer) > 0.7 and speed < _reins.target:
		return "%d档 · 转弯" % selected
	return "%d档 · %s" % [selected, GAIT_NAMES[selected]]


func rider_gait() -> int:
	if _reins.braking or _last_gait in REIN_STOPS:
		return 1
	if brace_rider():
		return 4
	return maxi(2, _gait_tier) if _last_gait == "quick_start" else _gait_tier


func rider_pitch() -> float:
	# 催马时骑手随蹬伸折髋，勒停时挺身，移交瞄准由骑手处理。
	return -_reins.effort * deg_to_rad(14.0 if _reins.effort < 0.0 else 9.0)


func _follow_ground(dt: float) -> void:
	# 碰撞胶囊的最低点偏离四蹄中心，直接拿角色原点作地面，上坡埋蹄、下坡悬空。
	# 只在斜坡上取一条中心探线。平地和未骑乘的马群不查询物理空间。
	var up := Vector3.UP
	var offset := 0.0
	if has_rider and is_on_floor():
		var normal := get_floor_normal()
		if normal.y > .70 and normal.y < .99999:
			if not _ground_probe:
				_ground_probe = PhysicsRayQueryParameters3D.new()
			_ground_probe.from = global_position + Vector3.UP * .48
			_ground_probe.to = global_position - Vector3.UP * .48
			_ground_probe.collision_mask = collision_mask
			_ground_probe.exclude = [get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(_ground_probe)
			if not hit.is_empty() and hit.normal.dot(normal) > .94 and not hit.collider is CharacterBody3D:
				up = Vector3(hit.normal.x, 0, hit.normal.z).limit_length(.38)
				up.y = sqrt(1.0 - up.length_squared())
				offset = clampf(hit.position.y - global_position.y, -.27, .27)
	if up == Vector3.UP and _ground_up == Vector3.UP and _model.position.y == 0.0:
		return
	var weight := 1.0 - exp(-dt * (20.0 if is_on_floor() else 10.0))
	_ground_up = _ground_up.lerp(up, weight).normalized()
	if _ground_up.distance_squared_to(up) < .00000001:
		_ground_up = up
	# 缓和坡折处的抬头和低头，同一坡面则直接消除碰撞体贴地时的厘米级抖动。
	if _ground_up == up and absf(offset - _model.position.y) < .045:
		_model.position.y = offset
	else:
		_model.position.y = lerpf(_model.position.y, offset, weight)


func _update_balance(dt: float) -> void:
	# 只让马体和鞍座随转弯、起步与收缰移重心，碰撞体与镜头保持竖直。
	_follow_ground(dt)
	var weight := 1.0 - exp(-10.0 * dt)
	var lateral := _reins.turn_rate * maxf(speed, 0.0)
	_bank = lerpf(_bank, clampf(lateral * 0.010, -0.095, 0.095), weight)
	var braced := _reins.spurred or _reins.braking or _last_gait in REIN_STOPS or _last_gait in ["walk_start", "quick_start"]
	_pitch = lerpf(_pitch, 0.0 if braced else _reins.effort * 0.018, weight)
	if _ground_up == Vector3.UP and absf(_bank) + absf(_pitch) < 0.0001:
		_bank = 0.0
		_pitch = 0.0
		if _model.basis != _rest_basis:
			_model.basis = _rest_basis
		return
	var slope := Basis(Quaternion(Vector3.UP, (global_basis.inverse() * _ground_up).normalized()))
	_model.basis = slope * Basis(Vector3.FORWARD, _bank) * Basis(Vector3.RIGHT, _pitch) * _rest_basis


func _physics_process(delta: float) -> void:
	if has_rider and is_instance_valid(rider) and _skel and "_seat_modifier" in rider:
		if not _tack:
			_tack = HorseTack.new()
			_tack.bind(self, _skel)
		if not _footing:
			_footing = HorseFooting.new()
			_footing.bind(_skel, self)
		if not _footfalls:
			_footfalls = Footfalls.new()
			_footfalls.bind(self, _skel)
		_tack.seat(rider.skeleton)
	elif _tack and _tack.visible:
		_tack.seat(null)
	if _footfalls:
		_footfalls.advance(delta)
	if _footing:
		_footing.advance(delta)
	if led and not has_rider:
		return
	var fwd: float = 0.0
	var turn: float = 0.0
	var controlled := _can_control()
	if controlled:
		fwd = _reins.travel_input()
		turn = Input.get_axis("move_left", "move_right")
	elif has_rider or not is_zero_approx(speed):
		halt()
	if _rearing:
		if _look:
			_look.steer(0.0, delta, turn_out_time)
		_update_balance(delta)
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y = -0.2 if is_on_floor() else velocity.y - gravity * delta
		move_and_slide()
		return
	if _blocked_front != Vector3.ZERO:
		if fwd <= 0.01 or global_basis.z.dot(_blocked_front) < WALL_DOT or not test_move(global_transform, -global_basis.z * 0.07):
			_blocked_front = Vector3.ZERO
		else:
			fwd = 0.0
	var grounded := is_on_floor()
	if controlled:
		_reins.advance(fwd, turn, rider.is_walking, grounded, delta)
	if _look:
		_look.steer(_reins.turn_rate / maxf(turn_speed, 0.01), delta, turn_out_time)
	if grounded:
		if not is_zero_approx(_reins.turn_rate):
			rotate_y(-_reins.turn_rate * delta)
		var forward := -global_basis.z
		velocity.x = forward.x * speed
		velocity.z = forward.z * speed
		if has_rider and get_floor_normal().y < .99999:
			var down := -Vector3(velocity.x,0,velocity.z).dot(get_floor_normal()) / maxf(.7,get_floor_normal().y)
			velocity.y = minf(0.0, down)
	_update_gravity(delta)
	var before := global_position
	move_and_slide()
	_update_balance(delta)
	if _jumping and is_on_floor() and velocity.y <= 0.0:
		_jumping = false
		if speed >= 5.4:
			_once(&"land_run", 0.058, _motion.STRIDE[&"gallop"] * 0.5 / speed)
		else:
			# 前掌接地、沉肩、分两步收回，原地缓冲保持在约三分之一秒内。
			_once(&"land", 0.046, 0.35)
	elif not _jumping:
		# 用实际走过的坡面距离，腾空、穿过台阶和原地踏转不把垂直位移算成迈步。
		var moved := global_position - before
		var stride := Vector2(moved.x, moved.z).length()
		if grounded and is_on_floor() and _ground_up != Vector3.UP:
			stride = minf(moved.length(), stride * 1.10)
		var pace := stride / maxf(delta, 0.0001) * signf(speed)
		_update_gait(_reins.turn_rate, pace, delta)
	if has_rider and not steer_locked and speed > 0.0 and is_on_floor() and is_on_wall():
		var normal := _front_wall()
		if normal != Vector3.ZERO:
			_stop_at_wall(normal)

func apply_barding(item_id: String) -> void:
	## 马甲是独立穿戴层，动作和裸马骨骼继续共用。
	if _skel == null:
		_skel = find_child("Skeleton3D", true, false)
	if _skel:
		_barding_id = item_id if HorseBarding.attach(_skel, item_id) else ""
		if _tack:
			_tack.barding_changed()


func mount_guard(point: Vector3) -> float:
	var local := to_local(point)
	return HorseBarding.incoming(_barding_id, local.y, -local.z)


func _update_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif _can_control() and rider != null and not rider.is_hit_stunned() and Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity
		_jumping = true
		_once(&"jump", 0.093, 2.0 * jump_velocity / maxf(gravity, 0.01))

func _change_support(blend: float) -> void:
	if not has_rider or not _skel or blend <= 0.0 or not is_on_floor():
		return
	if not _footing:
		_footing = HorseFooting.new()
		_footing.bind(_skel, self)
	_footing.begin(blend)


func _once(key: StringName, blend: float, duration := 0.0) -> void:
	if not _ap:
		return
	if key in REIN_STOPS or key in [&"stop", &"quick_start"]:
		_change_support(blend)
	elif _footing:
		_footing.active = false
	_landing = key in [&"land", &"land_run", &"stop"]
	_last_gait = key
	_ap.speed_scale = _ap.get_animation(key).length / duration if duration > 0.0 else 1.0
	_ap.play(key, blend)


func _start_step(pace: float, turn: float, dt: float) -> bool:
	var quick := _last_gait == "quick_start"
	var travel := START_TRAVEL if quick else WALK_TRAVEL
	_start_distance += pace * dt
	var next := _motion.select_gait(pace, turn)
	_gait_tier = _motion.tier
	if _start_distance >= travel:
		# 起步末帧与循环首帧同姿态，消耗越过接点的行程，避免重复定脚。
		if next != (&"canter" if quick else &"walk"):
			return false
		_last_gait = next
		_ap.play(next, 0.0)
		var seconds_per_metre: float = _ap.current_animation_length / _motion.STRIDE[next]
		_ap.speed_scale = pace * seconds_per_metre
		_ap.seek((_start_distance - travel) * seconds_per_metre, true)
		return true
	# 源片行程，慢步 s/D = t²，催马 s/D = 0.2t + 0.8t²。按真实位移反求片内时间。
	var fraction := _start_distance / travel
	var phase := (sqrt(0.04 + 3.2 * fraction) - 0.2) / 1.6 if quick else sqrt(fraction)
	var to := phase * _ap.current_animation_length
	_ap.speed_scale = maxf(0.0, to - _ap.current_animation_position) / dt
	return true


func _transition_gait(pace: float, turn: float, dt: float) -> bool:
	if _reins.spurred and is_on_floor():
		_start_distance = 0.0
		_once(&"quick_start", 0.085)
	elif _last_gait == "idle" and pace > 0.075 and pace < walk_speed and _reins.target >= walk_speed:
		_start_distance = 0.0
		_once(&"walk_start", 0.045)
	if _reins.braking and speed > 2.5 and _last_gait not in REIN_STOPS:
		# 先跑完多余的制动距离，慢速则从相应的支撑步切入，避免原地滑完整段。
		var remaining := speed * speed / (2.0 * quick_stop_decel)
		if remaining <= STOP_TRAVEL:
			# 高速收缰时后蹄已经踏入身下，前胸能短暂抬起。中低速不用这段大幅度动作。
			var clip := &"rein_halt" if speed >= gallop_start_speed * 0.9 else &"quick_stop"
			_once(clip, lerpf(0.15, 0.11, smoothstep(4.0, 10.0, speed)))
			var time := STOP_PLANT * (1.0 - sqrt(remaining / STOP_TRAVEL))
			_ap.seek(maxf(0.0, time - dt * 0.5), false)
	if not _ap.is_playing():
		return false
	if _last_gait in ["walk_start", "quick_start"]:
		if pace <= 0.0 or _reins.target < walk_speed or (_last_gait == "quick_start" and _reins.target <= walk_speed):
			return false
		return _start_step(pace, turn, dt)
	elif _last_gait in REIN_STOPS and _reins.braking:
		_ap.speed_scale = STOP_PLANT * sqrt(quick_stop_decel / (2.0 * STOP_TRAVEL))
	elif _last_gait in REIN_STOPS and is_zero_approx(_reins.target) and absf(turn) < 0.01 and _ap.current_animation_position >= STOP_PLANT - 2.0 * dt:
		_ap.speed_scale = 1.0
	else:
		return false
	_motion.select_gait(pace, turn)
	_gait_tier = _motion.tier
	return true


func _update_gait(turn := 0.0, pace := INF, delta := 0.0) -> void:
	if not _ap or _rearing:
		return
	if not is_finite(pace):
		pace = speed
	if has_rider and delta > 0.0 and _transition_gait(pace, turn, delta):
		return
	if _landing:
		# 飞驰落地的半个步周期由实际行程推进，末帧正好接上右后蹄触地。
		if _last_gait == "land_run" and _ap.is_playing() and pace >= 4.0:
			_ap.speed_scale = pace * _ap.current_animation_length * 2.0 / _motion.STRIDE[&"gallop"]
			return
		if _ap.is_playing() and ((absf(pace) < 0.12 and absf(turn) < 0.01) or _ap.current_animation_position < 0.085):
			return
		_landing = false
	if has_rider and is_zero_approx(speed) and absf(turn) < 0.01 and _motion.tier >= 1 and _last_gait == "walk":
		_motion.tier = 0
		_gait_tier = 0
		_once(&"stop", 0.13)
		return
	var next := _motion.move(pace, turn, delta if not (has_rider or led) else 0.0)
	if next != _last_gait and (_motion.STRIDE.has(next) or _motion.STRIDE.has(_last_gait)):
		_change_support(_motion.blend_time())
	_last_gait = next
	_gait_tier = _motion.tier
