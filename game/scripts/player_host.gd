extends Node3D
## 玩家外壳（包装 IAS 的 player.gd，不改它一行）
##
## 为什么这样接：IAS 的 `enemy.gd` 期待玩家提供 take_damage / try_block_incoming /
## on_block_success / on_weapon_clash，而原 825 行的重写版没有这些接口。
## 所以把 IAS 的 `action/scenes/player.tscn`（自带 AnimationTree / CharacterRig / Weapon）整棵当主体，
## 相机、灵魂观察、调试开关这些"主工程独有能力"放在本外壳里，避免污染 IAS 文件。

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
var debug_ride := false

const SOUL_SPEED := 150.0


func setup(t: Node3D) -> void:
	terrain = t
	var ps: PackedScene = load("res://action/scenes/player.tscn")
	if ps == null:
		push_error("[外壳] 加载 action/scenes/player.tscn 失败")
		return
	rig = ps.instantiate()
	add_child(rig)
	rig.position = Vector3.ZERO
	if terrain != null:
		rig.global_position = Vector3(0, terrain.height_xyz(0, 0, 6.0) + 3.0, 0)

	# —— 相机装置（IAS 要 camera_pivot / camera_3d / 若干 Marker3D）——
	pivot = Node3D.new()
	pivot.name = "CameraPivot"
	pivot.position = Vector3(0, 1.6, 0)
	rig.add_child(pivot)
	cam = Camera3D.new()
	cam.name = "Camera3D"
	cam.far = 200000.0
	cam.current = true
	cam.position = Vector3(0, 0.2, 5.0)
	pivot.add_child(cam)

	var m_default := _marker("CamDefault", Vector3(0, 0.2, 5.0))
	var m_hold := _marker("CamHold", Vector3(0.8, 0.2, 3.0))
	var m_ride := _marker("RideCam", Vector3(-0.6, 1.2, 6.5))
	var m_ride_hold := _marker("RideCamHold", Vector3(-1.0, 1.3, 4.5))
	var m_ride_right := _marker("RideCamRight", Vector3(0.6, 1.2, 6.5))
	var m_ride_hold_right := _marker("RideCamHoldRight", Vector3(1.0, 1.3, 4.5))

	rig.set("camera_pivot", pivot)
	rig.set("camera_3d", cam)
	rig.set("cam_default_marker", m_default)
	rig.set("cam_hold_marker", m_hold)
	rig.set("cam_ride_marker", m_ride)
	rig.set("cam_ride_hold_marker", m_ride_hold)
	rig.set("cam_ride_marker_right", m_ride_right)
	rig.set("cam_ride_hold_marker_right", m_ride_hold_right)

	# 主工程其余模块（星空穹顶等）读的是 player.cam / soul 系列，外壳保持同名
	soul_pos = rig.global_position + Vector3(0, 30, 30)


func _marker(n: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = n
	m.position = pos
	rig.add_child(m)
	return m


func _physics_process(delta: float) -> void:
	if rig == null:
		return
	# 贴地兜底：地形碰撞只覆盖玩家附近一块，跑出范围时用采样把人按在地面上
	if terrain != null and not soul:
		var xz := rig.global_position
		var gh: float = terrain.height_xyz(xz.x, xz.z, 6.0)
		if xz.y < gh - 0.4:
			rig.global_position = Vector3(xz.x, gh, xz.z)
	# 同步朝向/速度给主工程
	yaw = rig.rotation.y
	velocity = rig.velocity
	if soul:
		_soul_move(delta)
		_update_soul_cam()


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


func _update_soul_cam() -> void:
	cam.global_position = soul_pos
	cam.rotation = Vector3(soul_pitch, soul_yaw, 0)


func enter_soul() -> void:
	if soul:
		return
	soul = true
	soul_pos = cam.global_position
	soul_yaw = yaw
	soul_pitch = pitch
	print("[外壳] 灵魂观察")


func exit_soul() -> void:
	soul = false
	if rig != null and rig.has_method("exit_soul"):
		rig.call("exit_soul")


func respawn() -> void:
	soul = false
	if rig != null and terrain != null:
		rig.global_position = Vector3(0, terrain.height_xyz(0, 0, 6.0) + 3.0, 0)
		rig.velocity = Vector3.ZERO
	if rig != null and rig.has_method("respawn_full"):
		rig.call("respawn_full")


## 兼容主工程的 set/get 查询（血量、调试开关等）
func get_hp() -> float:
	if rig == null:
		return 0.0
	return float(rig.get("health"))


func get_max_hp() -> float:
	if rig == null:
		return 100.0
	return float(rig.get("max_health"))


func spawn_enemy() -> void:
	if rig != null and rig.has_method("spawn_enemy"):
		rig.call("spawn_enemy")


func attack() -> void:
	if rig != null and rig.has_method("attack"):
		rig.call("attack")


func _input(e: InputEvent) -> void:
	if soul and e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := e as InputEventMouseMotion
		soul_yaw -= mm.relative.x * 0.003
		soul_pitch = clampf(soul_pitch - mm.relative.y * 0.003, -1.5, 1.5)
		return
	if rig != null and rig.has_method("_input"):
		# 让 IAS 自己处理输入（它读 InputMap 的 move_*/jump/interact，直读的键在 bridge 里改过）
		rig.call("_input", e)


## 调试：--walk 时给 IAS 注入一个"前进"输入（IAS 读 InputMap，所以临时改动作状态不可行；
## 这里退化为直接推动 rig 前进，仅用于朝向验收）
func _process(delta: float) -> void:
	if debug_walk and rig != null and not soul:
		var fwd := -rig.global_transform.basis.z
		rig.global_position += fwd * 3.0 * delta
