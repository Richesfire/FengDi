extends Node3D
## 玩家外壳：**IAS 的 player.gd 原样当主体**，本文件只做三件事：
##   ① 按 IAS 的 `main.tscn` 结构把相机装置（CameraPivot + Camera3D + 6 个 Marker）建在 Player 的**同级**
##   ② 把主工程独有能力（灵魂观察 / 重生 / 贴地兜底 / 调试开关）包在外面
##   ③ 暴露 main.gd 用到的那几个属性（cam / soul / yaw / pitch / velocity …）
##
## IAS 的 player.gd 一行不改：它自己处理输入、自己驱动动画树、自己做攻击/格挡/架刀。

var rig: CharacterBody3D
var cam: Camera3D
var pivot: Node3D
var terrain: Node3D

var soul := false
var soul_pos := Vector3.ZERO
var soul_yaw := 0.0
var soul_pitch := 0.0
var yaw := 0.0
var pitch := -0.2
var look_locked := false
var map_open := false
var velocity := Vector3.ZERO

var debug_walk := false

const SOUL_SPEED := 150.0


func setup(t: Node3D) -> void:
	terrain = t
	var ps: PackedScene = load("res://action/scenes/player.tscn")
	if ps == null:
		push_error("[外壳] 加载 action/scenes/player.tscn 失败")
		return
	rig = ps.instantiate()
	rig.name = "Player"
	# 注意：先不要 add_child —— 否则 _ready 立刻跑，而它需要下面这些引用

	# —— 相机装置：与 IAS main.tscn 一致，建在 Player 的同级 ——
	pivot = Node3D.new()
	pivot.name = "CameraPivot"
	pivot.transform = Transform3D(Basis(), Vector3(0, 1.6, 0))
	add_child(pivot)

	cam = Camera3D.new()
	cam.name = "Camera3D"
	cam.far = 200000.0
	cam.transform = Transform3D(Basis(), Vector3(0, -0.25, 2.255))
	cam.current = true
	pivot.add_child(cam)

	var m_def := _marker(pivot, "CamDefault", Vector3(0, 0.55, 5.0))
	var m_hold := _marker(pivot, "CamHold", Vector3(0, -0.2, 3.6))
	var m_ride := _marker(pivot, "RideCam", Vector3(0.505, 1.4, 7.0))
	var m_ride_hold := _marker(pivot, "RideCamHold", Vector3(0.505, 0.6, 5.0))
	var m_ride_r := _marker(pivot, "RideCamRight", Vector3(-0.505, 1.4, 7.0))
	var m_ride_hold_r := _marker(pivot, "RideCamHoldRight", Vector3(-0.505, 0.6, 5.0))

	# 上马提示（IAS 里是 UI/MountPrompt）
	var ui := Node.new()
	ui.name = "UI"
	add_child(ui)
	var prompt := Label.new()
	prompt.name = "MountPrompt"
	prompt.text = "F 上马"
	prompt.visible = false
	ui.add_child(prompt)

	rig.set("camera_pivot", pivot)
	rig.set("camera_3d", cam)
	rig.set("cam_default_marker", m_def)
	rig.set("cam_hold_marker", m_hold)
	rig.set("cam_ride_marker", m_ride)
	rig.set("cam_ride_hold_marker", m_ride_hold)
	rig.set("cam_ride_marker_right", m_ride_r)
	rig.set("cam_ride_hold_marker_right", m_ride_hold_r)
	rig.set("mount_prompt", prompt)

	# 引用注入完，这时才进树（IAS 的 _ready 才拿得到 marker）
	add_child(rig)
	rig.top_level = true   # 父级不参与变换：外壳只做"镜像"，不再双重位移

	if not rig.is_in_group("player"):
		rig.add_to_group("player")
	if terrain != null:
		rig.global_position = Vector3(0, terrain.height_xyz(0, 0, 6.0) + 3.0, 0)
	else:
		rig.global_position = Vector3(0, 3, 0)

	soul_pos = rig.global_position + Vector3(0, 30, 30)


func _marker(parent: Node3D, n: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = n
	m.position = pos
	parent.add_child(m)
	return m


func _physics_process(delta: float) -> void:
	if rig == null:
		return
	# 外部（旅行/传送）改了外壳位置，而 rig 是 top_level → 需要把 rig 一起搬过去
	if global_position.distance_to(rig.global_position) > 2.0:
		rig.global_position = global_position
	# 其余时间：外壳镜像 rig（主工程所有 player.global_position 读到的都是真实角色位置）
	else:
		global_position = rig.global_position
	if soul:
		_soul_move(delta)
		cam.global_position = soul_pos
		cam.rotation = Vector3(soul_pitch, soul_yaw, 0)
		return
	# 贴地兜底：地形碰撞只覆盖玩家附近一块
	if terrain != null and rig.velocity.y <= 0.0:
		var p := rig.global_position
		var gh: float = terrain.height_xyz(p.x, p.z, 6.0)
		# 低于地面 → 托上来；悬空不多（≤4 m）→ 直接落地（出生/传送后的落点）
		if p.y < gh - 0.5:
			rig.global_position = Vector3(p.x, gh, p.z)
			rig.velocity.y = 0.0
		elif p.y > gh + 0.05 and p.y < gh + 4.0 and not rig.is_on_floor():
			rig.global_position = Vector3(p.x, gh, p.z)
			rig.velocity.y = 0.0
	yaw = rig.rotation.y
	velocity = rig.velocity
	# 主工程/HUD/回归测试读的是 player.pitch / player.yaw（相机角度），从 IAS 同步过来
	var cy = rig.get("cam_yaw")
	var cp = rig.get("cam_pitch")
	if cy != null:
		yaw = float(cy)
	if cp != null:
		pitch = float(cp)
	# 调试：自动前进（验收朝向用）
	if debug_walk:
		var fwd := -rig.global_transform.basis.z
		rig.global_position += fwd * 3.0 * delta


func _soul_move(delta: float) -> void:
	if map_open:
		return
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := Vector3(iv.x, 0.0, iv.y)
	if Input.is_action_pressed("soul_up"):
		dir.y += 1.0
	if Input.is_action_pressed("soul_down"):
		dir.y -= 1.0
	var b := Basis.from_euler(Vector3(soul_pitch, soul_yaw, 0))
	soul_pos += b * dir.normalized() * SOUL_SPEED * delta


func enter_soul() -> void:
	if soul:
		return
	soul = true
	soul_pos = cam.global_position
	soul_yaw = yaw
	soul_pitch = pitch
	rig.set_physics_process(false)
	print("[外壳] 灵魂观察")


func exit_soul() -> void:
	soul = false
	rig.set_physics_process(true)


func respawn() -> void:
	soul = false
	rig.set_physics_process(true)
	if rig != null and terrain != null:
		rig.global_position = Vector3(0, terrain.height_xyz(0, 0, 6.0) + 3.0, 0)
		rig.velocity = Vector3.ZERO


func get_hp() -> float:
	if rig == null:
		return 0.0
	var h = rig.get("health")
	return 0.0 if h == null else float(h)


func get_max_hp() -> float:
	if rig == null:
		return 100.0
	var m = rig.get("max_health")
	return 100.0 if m == null else float(m)


func spawn_enemy() -> void:
	if rig != null and rig.has_method("spawn_enemy"):
		rig.call("spawn_enemy")
