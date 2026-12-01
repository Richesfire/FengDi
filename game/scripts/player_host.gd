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

var soul := false:
	set(v):
		if v == soul:
			return
		soul = v
		if v:
			_enter_soul_now()
		else:
			_leave_soul_now()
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
	_spawn_horse_in_front()
	if terrain != null:
		# 直接站在地面上（IAS 不会自己落地，出生时不能给 +3 m）
		var gh: float = terrain.height_xyz(0, 0, 6.0)
		rig.global_position = Vector3(0, gh + 0.05, 0)
		rig.velocity = Vector3.ZERO
	else:
		rig.global_position = Vector3(0, 0.05, 0)

	soul_pos = rig.global_position + Vector3(0, 30, 30)
	_hide_ias_health_bar()


## IAS 自带血条（右下角 100%）与主工程 HUD 重复 → 隐藏
func _hide_ias_health_bar() -> void:
	for c in rig.find_children("*", "Control", true, false):
		var n := String((c as Node).name)
		if "Health" in n or "health" in n:
			(c as Node).visible = false


## 开局把马放在角色前方 5 m（IAS 的 horse.tscn，保留 horse.gd，且进 group "horse" 供玩家识别）
var horse: Node3D

func _spawn_horse_in_front() -> void:
	var ps: PackedScene = load("res://action/scenes/horse.tscn")
	if ps == null:
		return
	horse = ps.instantiate()
	horse.name = "Horse"
	add_child(horse)
	horse.top_level = true
	horse.add_to_group("horse")
	# IAS 的 MountArea 资产里只有 4.01×2.5×5 且带 0.36 缩放 → 实际 1.44×0.9×1.8 m，
	# 玩家站在 4 m 外永远进不去，can_mount 恒为 false（按 F 无反应的真因之一）。
	# 运行时换成覆盖 ±6 m 的大盒，不改 IAS 资产文件。
	var ma := horse.get_node_or_null("MountArea") as Area3D
	if ma != null:
		var cs := ma.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if cs != null:
			var box := BoxShape3D.new()
			box.size = Vector3(12.0, 4.0, 12.0)
			cs.shape = box
			cs.transform = Transform3D(Basis(), Vector3(0.0, 1.2, 0.0))   # 去掉 0.36 缩放，中心抬到胸口
	var fwd := -rig.global_transform.basis.z
	var side := rig.global_transform.basis.x
	# IAS 的 _find_mount_target 有两道门：① can_mount（MountArea 重叠）② **镜头必须朝着马**（dot≥0.5，约 ±60°）。
	# 所以马不能放正侧面——90° 时 dot≈0，按 F 永远没反应。放前方 18°：在锥内，也避开 45° 的卫士。
	horse.global_position = rig.global_position + fwd * 4.5 + side * 1.5
	if terrain != null:
		horse.global_position.y = terrain.height_xyz(horse.global_position.x, horse.global_position.z, 6.0)


## 骑马旅行时，把马一起带过去（步行旅行不带走）
func sync_horse_after_travel() -> void:
	if horse == null:
		return
	var riding: bool = bool(rig.get("is_riding")) if rig.get("is_riding") != null else false
	if riding:
		horse.global_position = rig.global_position
	else:
		# 步行旅行：马留在原地，若离得太远就放到新位置旁边（否则会永远丢在旧地点）
		if horse.global_position.distance_to(rig.global_position) > 8000.0:
			var fwd := -rig.global_transform.basis.z
			horse.global_position = rig.global_position + fwd * 5.0


func _marker(parent: Node3D, n: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = n
	m.position = pos
	parent.add_child(m)
	return m


func _physics_process(delta: float) -> void:
	if rig == null:
		return
	if soul:
		_soul_move(delta)
		cam.global_transform = Transform3D(
			Basis.from_euler(Vector3(soul_pitch, soul_yaw, 0.0), EULER_ORDER_YXZ), soul_pos)
		return
	# 外部（旅行/传送）改了外壳位置，而 rig 是 top_level → 需要把 rig 一起搬过去
	if global_position.distance_to(rig.global_position) > 2.0:
		rig.global_position = global_position
	# 其余时间：外壳镜像 rig（主工程所有 player.global_position 读到的都是真实角色位置）
	else:
		global_position = rig.global_position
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
	# 调试：真正按住"前进"（这样 IAS 的移动动画才会播，能验循环）
	if debug_walk:
		Input.action_press("move_forward")
	elif Input.is_action_pressed("move_forward") == false and Input.is_action_pressed("move_back") == false:
		pass


func _soul_move(delta: float) -> void:
	if map_open:
		return
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := Vector3(iv.x, 0.0, iv.y)
	if Input.is_action_pressed("soul_up"):
		dir.y += 1.0
	if Input.is_action_pressed("soul_down"):
		dir.y -= 1.0
	var sp := SOUL_SPEED * (4.0 if Input.is_action_pressed("sprint") else 1.0)
	var b := Basis.from_euler(Vector3(soul_pitch, soul_yaw, 0.0), EULER_ORDER_YXZ)
	soul_pos += b * dir.normalized() * sp * delta


func enter_soul() -> void:
	soul = true


func _enter_soul_now() -> void:
	cam.top_level = true
	soul_pos = cam.global_position
	soul_yaw = yaw
	soul_pitch = pitch
	if rig != null:
		# IAS 自己也在算相机 → 必须连 _process 一起停，否则两套相机叠加
		rig.set_physics_process(false)
		rig.set_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("[外壳] 灵魂观察（左键/退格 退出）")


func exit_soul() -> void:
	soul = false


func _leave_soul_now() -> void:
	cam.top_level = false
	if rig != null:
		rig.set_physics_process(true)
		rig.set_process(true)
	print("[外壳] 回到身体")


func respawn() -> void:
	soul = false
	cam.top_level = false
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


## 在角色周围摆一圈敌人（N/E/S/W），像动作原型测试场景
func spawn_guard_ring(count: int, radius: float) -> void:
	if rig == null:
		return
	var ps: PackedScene = load("res://action/scenes/enemy.tscn")
	if ps == null:
		return
	for i in count:
		var e = ps.instantiate()
		add_child(e)
		e.top_level = true
		# 从斜角起排，避免正好站在玩家正前/正后挡住视线
		var ang := TAU * float(i) / float(count) + PI * 0.25
		var pos := rig.global_position + Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
		if terrain != null:
			pos.y = terrain.height_xyz(pos.x, pos.z, 6.0)
		e.global_position = pos


## 调试：走到马旁边并触发 IAS 的上马（--ride 用）
## 注意：`can_mount()` 走的是 `mount_area.overlaps_body()`，**传送后必须等物理帧**，
## 否则同帧内 overlap 还是旧值，_try_mount 必然失败（之前 --ride 一直没反应就是这个）。
func debug_mount() -> void:
	if horse == null or rig == null:
		return
	# 必须移「外壳」而不是移 rig：rig 是 top_level，外壳的 _physics_process 会把它拉回来。
	# 落点要在马的**后方 2 m**（沿镜头朝前方向），这样 to_horse 与 view_forward 同向、dot≈1，
	# 才过得去 IAS 的「镜头必须朝向马」那关；直接站到马身上 dot=-1 反而会被拒。
	var vf := -cam.global_transform.basis.z
	vf.y = 0.0
	vf = vf.normalized() if vf.length_squared() > 0.0001 else Vector3(0, 0, -1)
	global_position = horse.global_position - vf * 2.0
	rig.velocity = Vector3.ZERO
	# 等物理帧：① 外壳在这一帧把 rig 拉过来 ② 物理服务器要再跑一两步才把新的 AABB 重叠登记进 Area
	for i in 6:
		await get_tree().physics_frame
	# —— 诊断：把上马链路逐段打出来 ——
	var ma = horse.get("mount_area")
	print("[上马诊断] 马=", horse.global_position, " 玩家=", rig.global_position,
		" 组内马数=", get_tree().get_nodes_in_group("horse").size())
	print("[上马诊断] mount_area=", ma, " can_mount=",
		horse.call("can_mount", rig) if horse.has_method("can_mount") else "无此方法")
	if ma != null:
		print("[上马诊断] area: monitoring=", ma.monitoring, " layer=", ma.collision_layer,
			" mask=", ma.collision_mask, " 重叠body=", ma.get_overlapping_bodies().size(),
			" 名字=", ma.get_overlapping_bodies().map(func(b): return b.name))
		var csx = ma.get_node_or_null("CollisionShape3D")
		print("[上马诊断] area 形状=", csx.shape if csx else "无", " 禁用=", csx.disabled if csx else "-")
	print("[上马诊断] rig: 类型=", rig.get_class(), " layer=", rig.collision_layer,
		" mask=", rig.collision_mask)
	if rig.has_method("_find_mount_target"):
		var t = rig.call("_find_mount_target")
		print("[上马诊断] _find_mount_target=", t)
	if rig.has_method("_try_mount"):
		rig.call("_try_mount")
	elif rig.has_method("try_mount"):
		rig.call("try_mount")
	await get_tree().physics_frame
	print("[外壳] 上马后 riding=", rig.get("riding"), " is_mounting=", rig.get("is_mounting"),
		" 马=", rig.get("mount_horse"))


func spawn_enemy() -> void:
	if rig != null and rig.has_method("spawn_enemy"):
		rig.call("spawn_enemy")
