extends CharacterBody3D
const HorseBarding := preload("res://action/scripts/horse_barding.gd")

# ============================================================
# 马匹物理、骑乘与步态衔接。动画只负责相对身体的姿态。
# 上马后读玩家输入；未骑乘时保持原地待机
# ============================================================

@export_group("速度")
@export var walk_speed: float = 1.8       # 低于此值播 walk
@export var trot_speed: float = 5.7       # 低于此值播 trot
@export var gallop_start_speed: float = 16.0  # 高于此值播 gallop
@export var gallop_speed: float = 18.0     # 最大前进速度
@export var back_speed: float = 1.5       # 倒退最大速度
@export var accel: float = 6.0             # 加速
@export var decel: float = 5.0             # 减速
@export var idle_stop_speed: float = 1.0   # 低于此速度直接收住

@export_group("转向")
@export var turn_pivot_side_offset: float = 1.0
@export var turn_speed: float = 1.0       # 弧度/秒（低速）
@export var turn_speed_fast: float = 0.5  # 弧度/秒（高速时转向变钝）

@export_group("跳跃")
@export var jump_velocity: float = 5.5
@export var gravity: float = 12.0

@export_group("动画")
@export var gait_hysteresis: float = 0.25
@export var gait_anim_scale_min: float = 0.06
@export var gait_anim_scale_max: float = 1.45
@export var gait_fade: float = 0.16       # 步态之间交叉淡化时长

@export var ride_bone_name: String = "spine.005"   # 骑手附着骨骼（随该骨骼动画一起动）
@export var ride_bone_offset: Vector3 = Vector3.ZERO  # 相对该骨骼的落点偏移（X左右 / Y高低 / Z前后，随骨骼旋转）
var _skel: Skeleton3D = null
var _ride_bone: int = -1
@onready var mount_area: Area3D = get_node_or_null("MountArea") as Area3D

var speed: float = 0.0
var _walk_mode: bool = false
var _barding_id := ""
var has_rider: bool = false
var horse_id := "home"
var led := false
var claimed := false
var rider: Node3D = null
var steer_locked: bool = false   # 下马动画期间锁定 A/D 转向

var _ap: AnimationPlayer
var _last_gait: String = ""
var _rearing := false
var _blocked_front := Vector3.ZERO
const MOUNT_RADIUS := 1.65
const WALL_DOT := 0.64
const REAR_SPEED := 0.45
var _gait_tier: int = 0
var _motion := preload("res://action/scripts/horse_motion.gd").new()
const HorseLook := preload("res://action/scripts/horse_look.gd")
var _look: HorseLook
var _jumping := false
var _landing := false
@export var turn_out_time: float = 0.35   # 松开后回正所需时间（秒）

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
	speed = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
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
	_walk_mode = pace<walk_speed+.35
	speed = pace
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
	# 战败期间仍有骑手，保留鞍座绑定与马匹重力，忽略移动、转向和跳跃。
	return has_rider and not (rider != null and rider.has_method("is_defeated") \
			and (rider.is_defeated() or rider.get("world_ui_blocked") == true))

func _physics_process(delta: float) -> void:
	if led and not has_rider:
		return
	var fwd: float = 0.0
	var turn: float = 0.0
	if _can_control():
		fwd = Input.get_axis("move_back", "move_forward")
		turn = 0.0 if steer_locked else Input.get_axis("move_left", "move_right")
	if _look:
		_look.steer(0.0 if _rearing or _jumping else turn, delta, turn_out_time)
	if _rearing:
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
	_walk_mode = has_rider and rider != null and bool(rider.get("is_walking"))
	_update_speed(fwd, delta)
	_update_gravity(delta)
	var grounded := is_on_floor()
	if grounded:
		_update_turn(turn, delta)
	var before := global_position
	move_and_slide()
	if _jumping and is_on_floor() and velocity.y <= 0.0:
		_jumping = false
		if speed >= 5.4:
			_once(&"land_run", 0.058, _motion.STRIDE[&"gallop"] * 0.5 / speed)
		else:
			_once(&"land", 0.046)
	elif not _jumping:
		# 只用移动解算后的平面行程，排除转向支点、上台阶和被墙挡住的位移。
		var moved := global_position - before
		var pace := Vector2(moved.x, moved.z).length() / maxf(delta, 0.0001) * signf(speed)
		_update_gait(turn if grounded else 0.0, pace, delta)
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


func mount_guard(point: Vector3) -> float:
	var local := to_local(point)
	return HorseBarding.incoming(_barding_id, local.y, -local.z)


func _update_speed(fwd: float, delta: float) -> void:
	if fwd > 0.01:
		var target: float = walk_speed if _walk_mode else gallop_speed
		speed = move_toward(speed, target, accel * delta)
	elif fwd < -0.01:
		var target: float = back_speed * fwd
		speed = move_toward(speed, target, accel * delta)
	else:
		speed = move_toward(speed, 0.0, decel * delta)
		if absf(speed) < idle_stop_speed:
			speed = 0.0
	# 沿「马自身的前方」移动（跟随马的朝向），而不是世界 -Z
	var forward: Vector3 = -global_transform.basis.z
	velocity.x = forward.x * speed
	velocity.z = forward.z * speed

func _update_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif _can_control() and rider != null and not rider.is_hit_stunned() and Input.is_action_just_pressed("jump"):
		velocity.y = jump_velocity
		_jumping = true
		_once(&"jump", 0.093, 2.0 * jump_velocity / maxf(gravity, 0.01))

func _update_turn(turn: float, delta: float) -> void:
	if absf(turn) < 0.01:
		return
	var t: float = turn_speed if absf(speed) < gallop_start_speed else turn_speed_fast
	var side: float = 1.0 if turn > 0.0 else -1.0
	var pivot_local := Vector3(side * turn_pivot_side_offset, 0.0, 0.0)
	var pivot_before: Vector3 = global_transform * pivot_local
	rotate_y(-turn * t * delta)
	var pivot_after: Vector3 = global_transform * pivot_local
	global_position += pivot_before - pivot_after

func _once(key: StringName, blend: float, duration := 0.0) -> void:
	if not _ap:
		return
	_landing = key in [&"land", &"land_run", &"stop"]
	_last_gait = key
	_ap.speed_scale = _ap.get_animation(key).length / duration if duration > 0.0 else 1.0
	_ap.play(key, blend)


func _update_gait(turn := 0.0, pace := INF, delta := 0.0) -> void:
	if not _ap or _rearing:
		return
	if not is_finite(pace):
		pace = speed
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
	_last_gait = _motion.move(pace, turn * turn_speed, delta if not (has_rider or led) else 0.0)
	_gait_tier = _motion.tier
