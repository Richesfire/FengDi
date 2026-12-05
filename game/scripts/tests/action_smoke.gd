extends Node3D
## 沙盒专用：`--shot=路径@延迟` 截图；`--smoke` 自动验证 IAS 的核心能力。

func _ready() -> void:
	_enlarge_mount_areas()
	var args := OS.get_cmdline_user_args()
	if args.has("--test-quickraise"):
		_test_quick_raise()
		return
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


func _mouse(btn: MouseButton, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = btn
	ev.pressed = down
	Input.parse_input_event(ev)


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _smoke() -> void:
	var player: Node3D = find_child("Player", true, false) as Node3D
	var enemy: Node3D = find_child("AttackThrust", true, false) as Node3D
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
	var horse: Node3D = find_child("Horse", true, false) as Node3D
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
		var horse_pos: Vector3 = horse.global_position if horse != null else Vector3.ZERO
		var dismount_gap: float = player.global_position.distance_to(horse_pos) if horse != null else 0.0
		var dismount_ok: bool = (not riding2) and dismount_gap < 8.0 and player.global_position.y > -50.0
		print("[冒烟] ⑤ 下马: ", ("PASS" if dismount_ok else "FAIL"),
			"  riding=", riding2, " 离马=", snappedf(dismount_gap, 0.1), " m  y=", snappedf(player.global_position.y, 0.1))
	else:
		print("[冒烟] ③ 上马: FAIL（场景没有 Horse）")

	# ⑦ 收剑期按左键 → 立刻举剑（中段）。原版玩家没这条机制 → SKIP
	if player.has_method("_quick_raise_from_recover"):
		_mouse(MOUSE_BUTTON_LEFT, true)
		await get_tree().create_timer(0.45).timeout
		_mouse(MOUSE_BUTTON_LEFT, false)
		var waited := 0.0
		while waited < 3.0 and not bool(player.get("is_recovering")):
			await get_tree().create_timer(0.05).timeout
			waited += 0.05
		var rec_ok: bool = bool(player.get("is_recovering"))
		await get_tree().create_timer(0.08).timeout
		_mouse(MOUSE_BUTTON_LEFT, true)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var charging: bool = bool(player.get("is_charging"))
		var still_rec: bool = bool(player.get("is_recovering"))
		_mouse(MOUSE_BUTTON_LEFT, false)
		await get_tree().create_timer(0.6).timeout
		var swung: bool = bool(player.get("is_attacking")) or not bool(player.get("is_charging"))
		print("[冒烟] ⑦ 收剑中按左键立刻举剑: ",
			("PASS" if (rec_ok and charging and not still_rec) else "FAIL"),
			"  收剑=", rec_ok, " 举剑=", charging, " 仍在收剑=", still_rec, " 松手后已挥=", swung)
	else:
		print("[冒烟] ⑦ 收剑打断: SKIP（原版触发机制：收剑期要按住到结束才接下一刀）")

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

## 专项验证：收剑期按左键 → 是否真的从"收剑当前帧"切到"举剑中段"
func _test_quick_raise() -> void:
	var player: Node3D = find_child("Player", true, false) as Node3D
	if player == null:
		print("[验证] 缺 Player"); get_tree().quit(); return
	var enemy: Node3D = find_child("AttackThrust", true, false) as Node3D
	if enemy != null:
		enemy.global_position = player.global_position + (-player.global_transform.basis.z) * 1.6
	await get_tree().physics_frame
	await get_tree().physics_frame
	var tree: AnimationTree = player.get("animation_tree")
	# 先打一刀进入收剑
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.45).timeout
	_mouse(MOUSE_BUTTON_LEFT, false)
	var waited := 0.0
	while waited < 3.0 and not bool(player.get("is_recovering")):
		await get_tree().create_timer(0.02).timeout
		waited += 0.02
	var dir := String(player.get("current_attack"))
	var rec := "attack_" + dir + "_recover"
	var rec_len: float = float(player.call("_get_anim_length", rec, 0.4))
	await get_tree().create_timer(rec_len * 0.35).timeout
	var rec_pos_before = tree.get("parameters/attack_state/%s/current_position" % rec)
	var p_frac: float = float(rec_pos_before) / rec_len if rec_pos_before != null else -1.0
	# 按下左键
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	var sm = player.get("attack_sm")
	var cur_state := String(sm.get_current_node()) if sm != null else "?"
	var clip_len: float = float(player.call("trimmed_length", sm.get_current_node())) if sm != null else -1.0
	var raise_len: float = float(player.call("_get_anim_length", "attack_" + dir + "_raise", 0.5))
	var is_trimmed: bool = cur_state.begins_with("wr_")
	var expect_len: float = raise_len * (1.0 - float(int(round(lerpf(50.0, 90.0, clampf(p_frac, 0.0, 1.0)) / 10.0)) * 10) / 100.0)
	print("[验证] 收剑进度 p=%.2f" % p_frac)
	print("[验证] 当前状态=%s（裁剪片段=%s），片段长 %.3f s，期望 %.3f s（原举剑 %.3f s）"
		% [cur_state, str(is_trimmed), clip_len, expect_len, raise_len])
	print("[验证] 举剑真的从中段起播: ", ("PASS" if is_trimmed and absf(clip_len - expect_len) < 0.08 else "FAIL"))
	_mouse(MOUSE_BUTTON_LEFT, false)
	get_tree().quit()
