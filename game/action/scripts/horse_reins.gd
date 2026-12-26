extends RefCounted
## 骑手给出步速和方向，马在落蹄后才改变速度与朝向。正转向为右，单位为弧度/秒。
const TAP_WINDOW := 0.27
const HOLD_TIME := 0.31
const STEP_REST := 0.20
const SPUR_TIME := 0.72
const STEER_IN := 0.15
const STEER_OUT := 0.10

var speed := 0.0
var target := 0.0
var steer := 0.0
var turn_rate := 0.0
var effort := 0.0
var spurred := false
var braking := false
var _horse: CharacterBody3D
var _held := 0
var _held_time := 0.0
var _at_pace := 0.0
var _last_tap := 0
var _tap_left := 0.0
var _spur_left := 0.0
var _backing := false
var _slow_entry := false
var _ignore_forward := false


func _init(horse: CharacterBody3D) -> void:
	_horse = horse


func reset(pace := 0.0) -> void:
	speed = pace
	target = pace
	steer = 0.0
	turn_rate = 0.0
	effort = 0.0
	_held = 0
	_held_time = 0.0
	_at_pace = 0.0
	_last_tap = 0
	_tap_left = 0.0
	_spur_left = 0.0
	spurred = false
	braking = false
	_backing = false
	_slow_entry = false
	_ignore_forward = false


func travel_input() -> float:
	# 高速时可以按住前进直接收缰。松开后退键不算再次按下前进。
	var forward := Input.is_action_pressed("move_forward")
	if not forward:
		_ignore_forward = false
	if Input.is_action_pressed("move_back"):
		_ignore_forward = forward
		return -1.0
	return 1.0 if forward and not _ignore_forward else 0.0


func pace(tier: int) -> float:
	# 各档巡航点位于动画回差区之外。速度上限仍由每匹马的参数决定。
	match tier:
		1: return _horse.walk_speed
		2: return (_horse.walk_speed + 0.5 + _horse.trot_speed) * 0.5
		3: return (_horse.trot_speed + _horse.gallop_start_speed) * 0.5
		4: return _horse.gallop_speed
	return 0.0


func requested_tier() -> int:
	if target < 0.075:
		return 0
	for i in range(1, 4):
		if target <= (pace(i) + pace(i + 1)) * 0.5:
			return i
	return 4


func _step(direction: int) -> float:
	# 连续点按可预选下一档。中途反向收缰要立即减速，不能继续往更高的目标加速。
	if direction > 0:
		var from := maxf(speed, target)
		for i in range(1, 4):
			if from < pace(i) - 0.1:
				return pace(i)
		return pace(4)
	var from := minf(speed, target)
	for i in range(3, 0, -1):
		if from > pace(i) + 0.1:
			return pace(i)
	return 0.0


func _command(direction: int, walk_only: bool, dt: float) -> void:
	_tap_left = maxf(0.0, _tap_left - dt)
	if direction != _held:
		if _backing:
			target = 0.0
		elif _held < 0 and _held_time >= HOLD_TIME and not braking:
			# 长按收缰仍允许细调步速。低于慢步后直接停稳，不留下爬行残速。
			target = speed if speed >= _horse.walk_speed else 0.0
		_held = direction
		_held_time = 0.0
		_at_pace = 0.0
		_backing = false
		if direction != 0:
			var twice := _tap_left > 0.0 and _last_tap == direction
			_last_tap = direction
			_tap_left = 0.0 if twice else TAP_WINDOW
			braking = twice and direction < 0 and speed > 0.0
			_backing = direction < 0 and not twice and speed <= 0.0 and target <= 0.0
			# 以第一次按下时的速度判定起步。慢步下第二次按下时可能已进入快步。
			var boost := twice and direction > 0 and not walk_only and speed >= 0.0
			spurred = boost and _slow_entry
			_slow_entry = speed >= 0.0 and speed <= _horse.walk_speed + 0.5
			if boost:
				_spur_left = SPUR_TIME
			elif direction < 0:
				_spur_left = 0.0
			if braking:
				target = 0.0
			elif _backing:
				target = -_horse.back_speed
			elif _spur_left > 0.0:
				target = _horse.gallop_speed
			else:
				target = _step(direction)
	if direction != 0 and not _backing:
		_held_time += dt
		if direction < 0 and _held_time >= HOLD_TIME:
			target = 0.0
		elif direction > 0 and not walk_only and target < _horse.gallop_speed:
			# 让每档先跑稳再升档。玩家松键后仍去往选中的步速，弯道限速不会改档。
			_at_pace = _at_pace + dt if is_equal_approx(speed, target) else 0.0
			if _held_time >= HOLD_TIME and _at_pace >= STEP_REST - 0.00001:
				target = _step(1)
				_at_pace = 0.0
	if walk_only:
		_spur_left = 0.0
		_at_pace = 0.0
		target = minf(target, _horse.walk_speed)


func _curve_limit() -> float:
	return _horse.gallop_speed * (1.0 - _horse.turn_slowdown * steer * steer)


func advance(axis: float, turn: float, walk_only: bool, grounded: bool, dt: float) -> void:
	spurred = false
	_command(int(signf(axis)), walk_only, dt)
	if not grounded:
		steer = 0.0
		turn_rate = 0.0
		effort = lerpf(effort, 0.0, 1.0 - exp(-9.0 * dt))
		return
	var unwind := turn * steer < 0.0 or absf(turn) < absf(steer)
	steer = move_toward(steer, turn, dt / (STEER_OUT if unwind else STEER_IN))
	# 打满缰时收短步幅，松缰自动恢复原定步速。轻微修正方向几乎不损速。
	var top: float = _horse.gallop_speed
	var wanted := minf(target, _curve_limit())
	var previous := speed
	var rate: float = _horse.decel
	if braking:
		rate = _horse.quick_stop_decel
	elif wanted > speed and speed >= 0.0:
		rate = _horse.accel * lerpf(1.15, 0.67, smoothstep(0.0, top, speed))
		if _held > 0 and _held_time >= HOLD_TIME and _spur_left <= 0.0:
			rate *= 1.13
		rate *= 1.0 + smoothstep(0.0, SPUR_TIME, _spur_left)
	elif wanted < 0.0:
		rate = _horse.accel
	_spur_left = maxf(0.0, _spur_left - dt)
	speed = move_toward(speed, wanted, rate * dt)
	if is_zero_approx(wanted) and absf(speed) < 0.075:
		speed = 0.0
		braking = false
	var push := clampf((speed - previous) / maxf(0.001, dt * 10.0), -1.0, 1.0)
	effort = lerpf(effort, push, 1.0 - exp(-10.0 * dt))
	var fast := smoothstep(_horse.walk_speed, top, absf(speed))
	turn_rate = steer * lerpf(_horse.turn_speed, _horse.turn_speed_fast, fast)
