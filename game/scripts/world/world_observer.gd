extends RefCounted
## 临时接管相机。身体物理、骑乘、瓦片观察点与世界时钟继续运行。
var _soul_cam_xform := Transform3D.IDENTITY
const SOUL_SPEED := 150.0
const _SOUL_MOVE_ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "sprint", "jump"]
const _SOUL_KEYS := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A,
		"move_right": KEY_D, "sprint": KEY_SHIFT, "jump": KEY_SPACE}

var world: Node3D


func _init(scene: Node3D) -> void:
	world = scene


## 灵魂观察（世界侧功能，不属于 IAS 玩家）
func enter() -> void:
	if world._soul or world.player == null or world.map_open:
		return
	world._short_interact = false
	world._soul = true
	if world.ground_items != null:
		world.ground_items.clear_prompt()
	if world.field_column != null:
		world.field_column.clear_prompt()
	world.player.release_world_controls()
	if world._cam != null:
		_soul_cam_xform = world._cam.transform            # 先存"挂回身体后"要恢复的局部变换
		world._cam.top_level = true
		world._cam.current = true
		if world._stream_tiles != null:
			world._stream_tiles.observer = world._cam.global_position
		world._soul_pos = world._cam.global_position
		world._soul_pitch = 0.0
		world._soul_yaw = world._cam.global_rotation.y
	# 只停玩家的 _process（镜头跟随/表现）和输入；physics 保留 → 骑乘跟随、马、世界继续跑
	world.player.set_process_input(false)
	world.player.set_process(false)
	print("[世界] 灵魂观察")


func leave() -> void:
	if not world._soul:
		return
	world._soul = false
	if world._stream_tiles != null:
		world._stream_tiles.observer = null
	if world._cam != null:
		world._cam.top_level = false
		world._cam.transform = _soul_cam_xform        # 视角归位（位置 + 朝向都恢复）
	world.player.set_process(true)
	world.player.set_process_input(true)
	_restore_moves()
	world._soul_pitch = 0.0
	world._update_hud()                     # 退出灵魂立刻把左下角坐标切回人物（用户 2026-12-12 要求）
	world.hud.update_heading(world.map_open, false, true)
	print("[世界] 回到身体")


func fly(delta: float) -> void:
	if not world._soul or world._cam == null:
		return
	# 直接读键：灵魂期间移动动作会被释放，身体不会跟着走
	var left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var fwd := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var back := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var dir := Vector3(
			(1.0 if right else 0.0) - (1.0 if left else 0.0), 0.0,
			(1.0 if back else 0.0) - (1.0 if fwd else 0.0))
	if Input.is_key_pressed(KEY_SPACE):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_Z):
		dir.y -= 1.0
	var fast := Input.is_key_pressed(KEY_SHIFT)
	var sp := SOUL_SPEED * (4.0 if fast else 1.0)
	# Shift 只加速：把 FOV 钉回默认，避免 IAS 冲刺变焦（player 的 _physics_process 还在跑）
	if world._cam != null:
		var base_fov: float = 75.0
		if world.player != null and world.player.get("default_fov") != null:
			base_fov = float(world.player.get("default_fov"))
		world._cam.fov = base_fov
	var yaw_s: float = world._soul_yaw
	var b := Basis.from_euler(Vector3(world._soul_pitch, yaw_s, 0.0), EULER_ORDER_YXZ)
	world._soul_pos += b * dir.normalized() * sp * delta
	if world._stream_tiles != null:
		world._stream_tiles.observer = world._soul_pos
	world._cam.global_transform = Transform3D(
		Basis.from_euler(Vector3(world._soul_pitch, yaw_s, 0.0), EULER_ORDER_YXZ), world._soul_pos)


## 灵魂期间：把移动类动作放掉（身体 physics 轮询到的就是"没按"）
func release_moves() -> void:
	for a in _SOUL_MOVE_ACTIONS:
		if Input.is_action_pressed(a):
			Input.action_release(a)


## 退出灵魂：仍按着的键把动作重新按下
func _restore_moves() -> void:
	for a in _SOUL_MOVE_ACTIONS:
		if Input.is_key_pressed(_SOUL_KEYS[a]):
			Input.action_press(a)
