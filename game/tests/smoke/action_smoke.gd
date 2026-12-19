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


func _mounted_attack_hits(player: Node3D, enemy: Node3D) -> bool:
	# Keep the real enemy and sword collision logic. Place the stationary target
	# in the blade's path once the swing opens its damage window.
	enemy.set_physics_process(false)
	enemy.global_position = player.global_position + Vector3(12.0, 0.0, 0.0)
	var before: float = float(enemy.get("health"))
	var blade: CollisionShape3D = player.get("weapon_hitbox")
	var body := enemy.get_node("BodyCollision") as CollisionShape3D
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.45).timeout
	_mouse(MOUSE_BUTTON_LEFT, false)
	var positioned := false
	for _frame in 90:
		await get_tree().physics_frame
		if not positioned and not blade.disabled:
			enemy.global_position += blade.global_position - body.global_position
			positioned = true
		if float(enemy.get("health")) < before:
			print("[冒烟] ⑧ 骑乘攻击命中: PASS  敌血 ", before, " → ", enemy.get("health"))
			return true
	print("[冒烟] ⑧ 骑乘攻击命中: FAIL  敌血 ", before, " → ", enemy.get("health"))
	return false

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
	var riding_checks_ok := false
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

		await get_tree().create_timer(1.2).timeout
		var hit := false
		if riding:
			hit = await _mounted_attack_hits(player, enemy)
		# ⑤ 下马
		player.set("cam_pitch", -0.75)
		_key(KEY_F, true)
		await get_tree().create_timer(0.12).timeout
		_key(KEY_F, false)
		await get_tree().create_timer(3.0).timeout
		var riding2: bool = bool(player.get("riding"))
		var horse_pos: Vector3 = horse.global_position if horse != null else Vector3.ZERO
		var dismount_gap: float = player.global_position.distance_to(horse_pos) if horse != null else 0.0
		var dismount_ok: bool = (not riding2) and dismount_gap < 8.0 and player.global_position.y > -50.0
		riding_checks_ok = riding and moved > 2.0 and hit and dismount_ok
		print("[冒烟] ⑤ 下马: ", ("PASS" if dismount_ok else "FAIL"),
			"  riding=", riding2, " 离马=", snappedf(dismount_gap, 0.1), " m  y=", snappedf(player.global_position.y, 0.1))
	else:
		print("[冒烟] ③ 上马: FAIL（场景没有 Horse）")

	# ⑦ 新版 IAS 在收势中接下一刀的中段，观察实际状态机和再一次有效挥击。
	var recovery_ok := false
	if player.has_method("_start_combo_mid_from_recover"):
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
		for i in 4:
			await get_tree().physics_frame
		var charging: bool = bool(player.get("is_charging"))
		var mid: String = str(player.get("_charge_clip"))
		var serial := int(player.get("attack_gen"))
		_mouse(MOUSE_BUTTON_LEFT, false)
		var swung := false
		for i in 100:
			await get_tree().physics_frame
			if player.get("is_attacking") and int(player.get("attack_gen")) > serial:
				swung = true
				break
		recovery_ok = rec_ok and charging and mid.ends_with("_mid") and swung
		print("[冒烟] ⑦ 收剑接中段: ", ("PASS" if recovery_ok else "FAIL"), " 片段=",mid," 再挥=",swung)
		await get_tree().create_timer(1.4).timeout
	else:
		print("[冒烟] ⑦ 收剑接中段: FAIL 缺少衔接动作")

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

	get_tree().quit(0 if hp1 < hp0 and blocking and riding_checks_ok and recovery_ok and after == "left" else 1)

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
