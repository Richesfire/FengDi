extends Node3D
## 沙盒专用：`--shot=路径@延迟` 截图；`--smoke` 自动验证 IAS 的核心能力。

func _ready() -> void:
	_enlarge_mount_areas()
	var args := OS.get_cmdline_user_args()
	if args.has("--smoke"):
		_smoke()
		return
	for a in args:
		if a.begins_with("--shot="):
			var spec := a.substr(7)
			var parts := spec.split("@")
			var path := parts[0]
			var delay := float(parts[1]) if parts.size() > 1 else 2.0
			await get_tree().create_timer(delay).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(path)
			print("[沙盒截图] ", path)
			get_tree().quit()


## 马的 MountArea 带 0.36 缩放（shape 4.01×2.5×5 实际只有 1.44×0.9×1.8）→ 换大盒子
func _enlarge_mount_areas() -> void:
	for h in get_tree().get_nodes_in_group("horse"):
		for c in (h as Node).find_children("*", "CollisionShape3D", true, false):
			var cs := c as CollisionShape3D
			if cs.get_parent() is Area3D:
				var box := BoxShape3D.new()
				box.size = Vector3(12.0, 4.0, 12.0)
				cs.shape = box
				cs.transform = Transform3D(Basis(), Vector3.ZERO)


func _mouse(btn: int, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = down
	Input.parse_input_event(ev)


func _key(code: int, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _smoke() -> void:
	var player: Node3D = get_node_or_null("Player")
	var enemy: Node3D = get_node_or_null("AttackThrust")
	if player == null or enemy == null:
		print("[冒烟] 缺 Player 或 AttackThrust")
		get_tree().quit()
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	enemy.global_position = player.global_position + (-player.global_transform.basis.z) * 1.6
	await get_tree().physics_frame
	var hp0: float = float(enemy.get("health"))
	print("[冒烟] 敌初始血=", hp0)

	# ① 攻击（按住举剑 → 松开挥砍）
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.45).timeout
	_mouse(MOUSE_BUTTON_LEFT, false)
	await get_tree().create_timer(1.2).timeout
	var hp1: float = float(enemy.get("health"))
	print("[冒烟] ① 攻击命中: ", ("PASS" if hp1 < hp0 else "FAIL"), "  敌血 ", hp0, " → ", hp1)

	# ② 格挡
	_mouse(MOUSE_BUTTON_RIGHT, true)
	await get_tree().create_timer(0.25).timeout
	var blocking: bool = bool(player.get("is_blocking"))
	_mouse(MOUSE_BUTTON_RIGHT, false)
	await get_tree().create_timer(0.25).timeout
	print("[冒烟] ② 格挡: ", ("PASS" if blocking else "FAIL"), "  is_blocking=", blocking)

	# ③ 上马
	var horse: Node3D = get_node_or_null("Horse")
	if horse != null:
		player.global_position = horse.global_position + Vector3(0.0, 0.0, 1.2)
		for _i in 8:
			await get_tree().physics_frame
		_key(KEY_F, true)
		await get_tree().create_timer(0.12).timeout
		_key(KEY_F, false)
		await get_tree().create_timer(1.8).timeout
		var riding: bool = bool(player.get("riding"))
		print("[冒烟] ③ 上马: ", ("PASS" if riding else "FAIL"), "  riding=", riding)

		# ④ 骑乘移动
		var p0: Vector3 = player.global_position
		Input.action_press("move_forward")
		await get_tree().create_timer(1.0).timeout
		Input.action_release("move_forward")
		var moved: float = Vector2(player.global_position.x - p0.x, player.global_position.z - p0.z).length()
		print("[冒烟] ④ 骑乘移动: ", ("PASS" if moved > 2.0 else "FAIL"), "  1 秒位移 ", "%.2f" % moved, " m")

		# ⑤ 下马
		_key(KEY_F, true)
		await get_tree().create_timer(0.12).timeout
		_key(KEY_F, false)
		await get_tree().create_timer(3.0).timeout
		var riding2: bool = bool(player.get("riding"))
		print("[冒烟] ⑤ 下马: ", ("PASS" if not riding2 else "FAIL"), "  riding=", riding2)
	else:
		print("[冒烟] ③ 上马: FAIL（场景没有 Horse）")

	# ⑦ 收剑期按左键 → 立刻举剑（中段），松手能挥出
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.45).timeout
	_mouse(MOUSE_BUTTON_LEFT, false)
	# 等挥砍结束、进入收剑
	var waited := 0.0
	while waited < 3.0 and not bool(player.get("is_recovering")):
		await get_tree().create_timer(0.05).timeout
		waited += 0.05
	var rec_ok: bool = bool(player.get("is_recovering"))
	await get_tree().create_timer(0.08).timeout
	_mouse(MOUSE_BUTTON_LEFT, true)     # 收剑中途按下
	await get_tree().physics_frame
	await get_tree().physics_frame
	var charging: bool = bool(player.get("is_charging"))
	var still_rec: bool = bool(player.get("is_recovering"))
	_mouse(MOUSE_BUTTON_LEFT, false)    # 松手 → 应挥出
	await get_tree().create_timer(0.6).timeout
	var swung: bool = bool(player.get("is_attacking")) or not bool(player.get("is_charging"))
	print("[冒烟] ⑦ 收剑中按左键立刻举剑: ",
		("PASS" if (rec_ok and charging and not still_rec) else "FAIL"),
		"  收剑=", rec_ok, " 举剑=", charging, " 仍在收剑=", still_rec, " 松手后已挥=", swung)

	# ⑥ 四向攻击跟鼠标
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await get_tree().physics_frame
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(-60, 0)
	Input.parse_input_event(mm)
	await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.45).timeout
	_mouse(MOUSE_BUTTON_LEFT, false)
	await get_tree().create_timer(1.0).timeout
	var after: String = String(player.get("current_attack"))
	print("[冒烟] ⑥ 四向攻击: ", ("PASS" if after == "left" else "FAIL"), "  → ", after)

	get_tree().quit()
