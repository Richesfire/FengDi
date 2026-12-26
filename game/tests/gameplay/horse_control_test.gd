extends "res://tests/gameplay/loadout_test.gd"
## 在正式动作场景里逐物理帧输入。只使用独立试验角色，不读写主世界存档。
const Keys := preload("res://scripts/input/bindings.gd")
const Reins := preload("res://action/scripts/horse_reins.gd")
const FORWARD := &"move_forward"
const BACKWARD := &"move_back"
var _horse: CharacterBody3D
var _home: Transform3D
var _strikes: Array[Vector2i] = []
var _bad_hit := false


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	_horse = _scene.get_node("Horse")
	_horse.global_position = Vector3(0, 0.02, 30)
	_hero.global_position = _horse.global_position + Vector3.BACK * 1.2
	_hero.cam_yaw = 0.0
	_hero.cam_pitch = -0.15
	_hero.camera_pivot.rotation = Vector3(-0.15, 0, 0)
	await _frame(20)
	_hero.interact_mount()
	await _frame(142)
	_check(_hero.riding and not _hero.is_mounting, "上马")
	_home = _horse.global_transform
	_check_assets()
	_check_tick_rates()
	await _check_tack()
	await _check_footfalls()
	await _steps_and_cruise()
	await _spur_and_stop()
	await _steering()
	await _slopes()
	await _interruptions()
	await _remap()
	await _approach_wall()
	print("[控马] 核对 ", _checks, " 项，失败 ", _errors)
	print("[控马] ", "FAIL" if _errors else "PASS")
	quit(1 if _errors else 0)


func _reset_at(pace := 0.0) -> void:
	_horse.global_transform = _home
	_horse.velocity = Vector3.ZERO
	_horse.speed = pace
	await _frame(18)


func _tap(action: StringName, gap := 5) -> void:
	Input.action_press(action)
	await _frame(4)
	Input.action_release(action)
	await _frame(gap)


func _check_assets() -> void:
	var ap: AnimationPlayer = _horse._ap
	for pair in [[&"walk_start", &"walk"], [&"quick_start", &"canter"], [&"quick_stop", &"idle"], [&"rein_halt", &"idle"], [&"land", &"idle"], [&"land_run", &"gallop"]]:
		var clip := ap.get_animation(pair[0])
		var next := ap.get_animation(pair[1])
		_check(clip.loop_mode == Animation.LOOP_NONE, "单次 " + pair[0])
		var error := 0.0
		var legs := 0
		for i in clip.get_track_count():
			var path := clip.track_get_path(i)
			var kind := clip.track_get_type(i)
			var j := next.find_track(path,kind)
			if j < 0:
				continue
			if kind == Animation.TYPE_ROTATION_3D:
				var q := clip.rotation_track_interpolate(i,clip.length)
				error = maxf(error, q.angle_to(next.rotation_track_interpolate(j,0.0)))
				if path.get_concatenated_subnames() in ["forearm.L","forearm.R","lower_leg.L","lower_leg.R"] and clip.track_get_key_count(i) >= roundi(clip.length * 60.0):
					legs += 1
			elif kind == Animation.TYPE_POSITION_3D:
				var p := clip.position_track_interpolate(i,clip.length)
				error = maxf(error,p.distance_to(next.position_track_interpolate(j,0.0)))
		_check(legs == 4 and error < 0.002, "%s 四肢 60 Hz，交接误差 %.5f" % [pair[0],error])
	for gait in [&"canter",&"gallop"]:
		var right := ap.get_animation(String(gait) + "_right")
		_check(right.loop_mode == Animation.LOOP_LINEAR and is_equal_approx(right.length,ap.get_animation(gait).length), "同频右领步 " + gait)


func _check_tack() -> void:
	var tack = _horse._tack
	_check(tack.visible and tack._bridle.visible and tack._pad.visible, "上马后显示辔头、鞍垫与缰绳")
	for tier in range(1,7):
		var id := "ma_bard_t%d" % tier
		_horse.apply_barding(id)
		await _frame(3)
		_check(tack.visible and not tack._bridle.visible and not tack._pad.visible, "披甲复用自带笼头 " + id)
		_check(_horse._barding_id == id and tack._ribbon.get_surface_count() == 2, "保留左右两道缰绳 " + id)
		_check((tack._collar > 0.0) == (tier > 1), "缰绳给辟领留空 " + id)
	_horse.apply_barding("")
	_check(tack._bridle.visible and tack._pad.visible and is_zero_approx(tack._collar), "卸甲恢复马具")
	var left: int = _kit.rig._body.find_blend_shape_by_name("GripLeft")
	var right: int = _kit.rig._body.find_blend_shape_by_name("GripRight")
	for setup in [["","",Vector2.ONE],[SWORD,"",Vector2(1,0)],[SWORD,OFF,Vector2.ZERO],[BACK,"",Vector2.ZERO],["","",Vector2.ONE]]:
		_kit.equip(KIT,setup[0],setup[1],"","waist",false)
		await _frame(24)
		_check(_hero._seat_modifier.rein_weight().is_equal_approx(setup[2]),"只用空手持缰 " + str(setup))
		var grip := Vector2(_kit.rig._body.get_blend_shape_value(left),_kit.rig._body.get_blend_shape_value(right))
		_check(grip.is_equal_approx(Vector2.ONE - setup[2] * .09), "握缰不覆盖武器手型 " + str(setup))
	_kit.equip(KIT,SWORD,"","","waist",true)
	await _frame(5)
	_check(_kit.busy() and _hero._seat_modifier.rein_weight().is_zero_approx(),"拔剑时松缰")
	await _await_kit()
	await _frame(18)
	_check(_hero._seat_modifier.rein_weight().is_equal_approx(Vector2(1,0)), "拔剑完毕左手重新持缰")
	_kit.equip(KIT,"","","","waist",false)
	await _frame(24)
	_hero._dismount()
	await _frame(155)
	_check(not _hero.riding and not tack.visible and not tack._bridle.visible and not tack._pad.visible, "下马恢复无马具外观")
	_check(is_zero_approx(_kit.rig._body.get_blend_shape_value(left)) and is_zero_approx(_kit.rig._body.get_blend_shape_value(right)), "下马张开双掌")
	_hero.global_position = _horse.global_position + Vector3.RIGHT * 1.25
	_hero._mount(_horse)
	await _frame(142)
	_check(_hero.riding and _hero._seat_modifier.rein_weight().is_equal_approx(Vector2.ONE), "换侧上马恢复握缰")
	_kit.equip(KIT,BACK,"","","waist",false)
	await _reset_at()


func _check_tick_rates() -> void:
	# 独立积分，检测改变物理帧率是否会改变双击窗口、转弯半径与减速度。
	for hz in [30,60,120]:
		var reins := Reins.new(_horse)
		var dt := 1.0 / float(hz)
		var steady := [0,0,0,0,0]
		for i in 3 * hz:
			reins.advance(1,0,false,true,dt)
			var tier: int = reins.requested_tier()
			if tier in [1,2,3] and is_equal_approx(reins.speed,reins.pace(tier)):
				steady[tier] += 1
		for i in range(1,4):
			_check(steady[i] * dt >= 0.19, "%d Hz 长按能在第 %d 档巡航至少 0.19 秒" % [hz,i])
		_check(is_equal_approx(reins.speed,_horse.gallop_speed), "长按加至疾驰 %d Hz" % hz)
		for duration in [0.28,0.8,1.55,2.4]:
			var pick := Reins.new(_horse)
			for i in roundi(duration * hz):
				pick.advance(1,0,false,true,dt)
			var selected := 1 if duration < 0.5 else (2 if duration < 1.0 else (3 if duration < 2.0 else 4))
			for i in hz:
				pick.advance(0,0,false,true,dt)
			_check(is_equal_approx(pick.speed,pick.pace(selected)), "%d Hz 松键锁定 %d 档" % [hz,selected])
		var yaw := 0.0
		for i in hz:
			reins.advance(0,1,false,true,dt)
			yaw += reins.turn_rate * dt
		_check(absf(rad_to_deg(yaw) - 44.0) < 1.0, "高速满舵 %d Hz" % hz)
		reins.reset(_horse.gallop_speed)
		var metres := 0.0
		for i in hz:
			reins.advance(-1.0 if i == 0 or i == hz / 6 else 0.0,0,false,true,dt)
			metres += reins.speed * dt
		_check(is_zero_approx(reins.speed) and absf(metres - 5.2) < 0.19, "双击减速 %d Hz，合计 %.2f 米" % [hz,metres])


func _on_landed(leg: int, sound: int, pitch: float, gain: float) -> void:
	_strikes.append(Vector2i(Engine.get_physics_frames(),leg))
	_bad_hit = _bad_hit or not _horse.is_on_floor() or _horse._jumping or sound not in range(8) or pitch <= 0.0 or gain > 0.0


func _check_footfalls() -> void:
	_horse._footfalls.landed.connect(_on_landed)
	await _frame(40)
	_check(_strikes.is_empty(), "待机不重复落蹄")
	for tier in range(1,5):
		await _reset_at(_horse._reins.pace(tier))
		_strikes.clear()
		var period: float = _horse._motion.STRIDE[_horse._last_gait] / _horse.speed
		await _frame(roundi(3.0 * 60.0 * period))
		_check(_strikes.size() in [11,12,13], "三周期落蹄数 %d档 %d" % [tier,_strikes.size()])
		var pairs := 0
		for i in range(1,_strikes.size()):
			if _strikes[i].x - _strikes[i-1].x <= 1 and _strikes[i].y + _strikes[i-1].y == 3:
				pairs += 1
		_check(pairs >= 5 if tier == 2 else (pairs in [2,3,4] if tier == 3 else pairs == 0), "前后蹄对角节奏 %d档 %d" % [tier,pairs])
	await _reset_at()
	_strikes.clear()
	await _tap("jump",92)
	_check(not _bad_hit and _strikes.size() >= 4, "空中无虚响，落地重新触发")
	_horse._footfalls.landed.disconnect(_on_landed)
	await _reset_at()


func _steps_and_cruise() -> void:
	await _tap(FORWARD)
	_check(_horse._last_gait == "walk_start", "第一次点按先迈步")
	await _frame(30)
	_check(_horse._last_gait == "walk" and is_equal_approx(_horse.speed,_horse.walk_speed), "松键慢步")
	_check(_hero.last_anim_state == "ride_walk" and _horse.gait_label() == "1档 · 慢步","慢步骑姿和档位")
	for gait in ["trot","canter","gallop"]:
		await _tap(FORWARD,82)
		_check(_horse._last_gait == gait, "点按升速 " + gait)
		var tier: int = _horse._gait_tier
		_check(_hero.last_anim_state == "ride_" + gait, "骑手同步换姿 " + gait)
		_check(_horse.gait_label() == "%d档 · %s" % [tier,_horse.GAIT_NAMES[tier]], "档位提示 " + gait)
	_hero.cam_pitch = -1.2
	_hero.camera_pivot.rotation.x = -1.2
	_check(not _hero._can_dismount(), "快速骑乘不能下马")
	_hero.cam_pitch = -0.15
	_hero.camera_pivot.rotation.x = -0.15
	await _reset_at(_horse.gallop_speed)
	for gait in ["canter","trot","walk","idle"]:
		await _tap(BACKWARD,51)
		_check(_horse._last_gait == gait, "点按减速 " + gait)
	Input.action_press(BACKWARD)
	await _frame(27)
	_check(_horse.speed < -1.2 and _horse._last_gait == "walk_back", "停稳再按才倒退")
	Input.action_release(BACKWARD)
	await _frame(25)
	_check(is_zero_approx(_horse.speed), "后退松键收步")
	Input.action_press(FORWARD)
	await _frame(55)
	Input.action_release(FORWARD)
	var held: float = _horse.speed
	await _frame(50)
	_check(is_equal_approx(held,4.0) and is_equal_approx(_horse.speed,held) and _horse._last_gait == "trot", "长按约一秒松开，保留稳定快步")
	Input.action_press(BACKWARD)
	await _frame(80)
	_check(is_zero_approx(_horse.speed), "一直收缰不会自动倒退")
	Input.action_release(BACKWARD)
	await _frame(20)


func _spur_and_stop() -> void:
	await _reset_at()
	_horse.apply_barding("ma_bard_t4")
	await _tap(FORWARD)
	await _tap(FORWARD)
	_check(_horse._last_gait == "quick_start" and _horse.rider_pitch() < 0.0, "双击催马，骑手跟随前倾")
	await _frame(42)
	_check(_horse.speed > 6.7 and _horse._last_gait == "canter", "蹬地接跑步")
	await _frame(112)
	_check(is_equal_approx(_horse.speed,_horse.gallop_speed), "松键继续疾驰")
	var before: Vector3 = _horse.global_position
	await _tap(BACKWARD)
	var second: Vector3 = _horse.global_position
	Input.action_press(BACKWARD)
	await _frame(12)
	_check(_horse._last_gait == "rein_halt" and _hero.last_anim_state == "ride_walk" and _horse.rider_pitch() > 0.0, "高速勒停，骑手坐回")
	Input.action_release(BACKWARD)
	await _frame(30)
	var distance := second.distance_to(_horse.global_position)
	_check(is_zero_approx(_horse.speed) and distance > 3.0 and distance < 3.8, "第二次按键后制动 %.2f 米" % distance)
	var planted: Vector3 = _horse.global_position
	await _frame(39)
	_check(_horse._last_gait == "idle" and planted.distance_to(_horse.global_position) < 0.005, "回收动作不产生漂移")
	_check(_horse._barding_id == "ma_bard_t4" and _hero.riding, "勒停不丢马甲或骑手")
	print("[控马] 满速双击，首次按键至停稳 %.2f 米，第二次按键后 %.2f 米" % [before.distance_to(planted),distance])
	_horse.apply_barding("")
	await _reset_at(_horse.gallop_speed)
	before = _horse.global_position
	Input.action_press(BACKWARD)
	await _frame(108)
	Input.action_release(BACKWARD)
	_check(is_zero_approx(_horse.speed) and absf(before.distance_to(_horse.global_position) - 9.9) < 0.16, "正常收缰保留更长的刹停距离")


func _steering() -> void:
	await _reset_at()
	Input.action_press("move_right")
	await _frame(1)
	_check(_horse.rotation.y < 0 and absf(_horse.rotation.y) < 0.01, "转向立即响应，逐渐加力")
	await _frame(59)
	var at_rest := absf(_horse.rotation.y)
	_check(at_rest > 1.2 and _home.origin.distance_to(_horse.global_position) < 0.01, "原地踏转不横移")
	Input.action_release("move_right")
	await _frame(20)
	_check(absf(_horse.rotation.y) - at_rest < 0.08 and not _horse._look.active, "松缰回正，不持续打转")
	await _reset_at(_horse.gallop_speed)
	var yaw: float = _hero.cam_yaw
	Input.action_press("move_left")
	await _frame(60)
	_check(_horse.rotation.y > 0.65 and _horse.rotation.y < at_rest and _horse._bank < -0.04, "疾驰大弧转向，向弯心倾身")
	_check(_horse.speed > 8.8 and _horse.speed < 10.0, "急弯收步")
	_check(is_equal_approx(_hero.cam_yaw,yaw), "转马不拽镜头")
	Input.action_release("move_left")
	Input.action_press("move_right")
	await _frame(2)
	_check(_horse.rein_direction() < 0.0, "反打先卸力")
	await _frame(16)
	_check(_horse.rein_direction() > 0.9 and _horse._bank > 0.0, "换向压弯")
	await _frame(30)
	_check(_horse._last_gait == "canter_right", "右弯腾空换右领步")
	Input.action_release("move_right")
	await _frame(62)
	_check(absf(_horse._bank) < .001 and is_equal_approx(_horse.speed,_horse.gallop_speed), "出弯回正并恢复巡航")
	_check(_horse._last_gait == "gallop_right", "出弯延续右领疾驰")
	Input.action_press("move_left")
	await _frame(40)
	Input.action_release("move_left")
	_check(_horse._last_gait == "canter", "反向入弯换回左领步")


func _slopes() -> void:
	var ramp := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(36,1,56)
	ramp.add_child(col)
	_scene.add_child(ramp)
	var center := Vector3(0,12,0)
	for angle in [Vector2(.18,0),Vector2(-.18,0),Vector2(0,.17)]:
		var plane := Basis(Vector3.RIGHT,angle.x) * Basis(Vector3.BACK,angle.y)
		ramp.global_transform = Transform3D(plane,center - plane.y*.5)
		_horse.halt()
		_horse.global_transform = Transform3D(Basis.IDENTITY,center + plane * Vector3(0,.45,12))
		_horse.velocity = Vector3.ZERO
		await _frame(55)
		_check(_horse.is_on_floor() and _horse._model.global_basis.y.dot(plane.y) > .9999,"马体贴坡 " + str(angle))
		_check(_horse.global_basis.y == Vector3.UP and absf((_horse._model.global_position-center).dot(plane.y)) < .005,"坡上视觉校高不旋转碰撞体")
		_horse.speed = _horse.gallop_speed
		var error := 0.0
		var supported := true
		for i in 105:
			await physics_frame
			error = maxf(error,absf((_horse._model.global_position-center).dot(plane.y)))
			supported = supported and _horse.is_on_floor()
		_check(supported and error < .012, "疾驰不脱坡，中心最大偏差 %.4f 米" % error)
	ramp.queue_free()
	await _reset_at()
	await _frame(20)
	_check(_horse._model.position.is_zero_approx() and _horse._model.basis.is_equal_approx(_horse._rest_basis), "回到平地恢复水平")


func _interruptions() -> void:
	await _reset_at()
	_hero.is_walking = true
	await _tap(FORWARD)
	await _tap(FORWARD,36)
	_check(is_equal_approx(_horse.speed,_horse.walk_speed) and _horse._last_gait == "walk", "步行锁定时双击不冲刺")
	_hero.is_walking = false
	await _tap(FORWARD)
	await _tap(FORWARD)
	_check(_horse._last_gait == "quick_start", "慢步中按第一次的步速判定催马")
	await _reset_at(_horse.gallop_speed)
	Input.action_press(FORWARD)
	await _frame(18)
	await _tap(BACKWARD)
	await _tap(BACKWARD,48)
	_check(is_zero_approx(_horse.speed), "未松前进也能双击收缰，停稳不窜出")
	Input.action_release(FORWARD)
	await _reset_at()
	await _tap(FORWARD)
	await _tap(FORWARD)
	Input.action_press(BACKWARD)
	await _frame(36)
	Input.action_release(BACKWARD)
	_check(is_zero_approx(_horse.speed) and _horse._last_gait != "quick_start", "松开前进后可以直接收缰打断催马")
	await _reset_at(8.0)
	await _tap(BACKWARD)
	await _tap(BACKWARD)
	_check(_horse._last_gait == "quick_stop", "跑步也可直接勒停")
	Input.action_press(FORWARD)
	await _frame(24)
	Input.action_release(FORWARD)
	_check(_horse.speed > 4.5 and _horse._last_gait != "quick_stop", "再次催动可中止勒停")
	_hero.world_ui_blocked = true
	Input.action_press(FORWARD)
	await _frame(25)
	_check(is_zero_approx(_horse.speed), "打开菜单清掉巡航")
	Input.action_release(FORWARD)
	_hero.world_ui_blocked = false
	await _frame(28)
	_check(is_zero_approx(_horse.speed), "恢复不会自行起跑")
	_hero.set_process(false)
	await _tap(FORWARD)
	await _tap(FORWARD)
	_check(is_zero_approx(_horse.speed), "灵魂观察的前进键不会催马")
	_hero.set_process(true)
	await _reset_at(7.0)
	Input.action_press("jump")
	await _frame(3)
	Input.action_release("jump")
	var takeoff := _horse.velocity
	Input.action_press("move_right")
	Input.action_press(BACKWARD)
	await _frame(14)
	_check(not _horse.is_on_floor() and is_zero_approx(_horse.rotation.y) and is_equal_approx(takeoff.z,_horse.velocity.z), "腾空不能横拐或空中刹车")
	Input.action_release("move_right")
	Input.action_release(BACKWARD)
	await _frame(70)


func _remap() -> void:
	await _reset_at()
	_check(Keys.bind("move_forward",KEY_U), "改键")
	for i in 2:
		for down in [true,false]:
			var event := InputEventKey.new()
			event.keycode = KEY_U
			event.pressed = down
			Input.parse_input_event(event)
			await _frame(4)
	_check(_horse._last_gait == "quick_start", "改键后双击仍能催马")
	Keys.reset()


func _approach_wall() -> void:
	await _reset_at()
	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(12,5,0.5)
	wall.add_child(col)
	_scene.add_child(wall)
	wall.global_position = _horse.global_position + Vector3(0,2,-3.0)
	_hero.is_walking = true
	Input.action_press(FORWARD)
	var rear := false
	for i in 120:
		await physics_frame
		rear = rear or _horse.is_rearing()
	_check(not rear and is_zero_approx(_horse.speed), "慢步顶墙不后立，按住也不反复前冲")
	Input.action_release(FORWARD)
	_hero.is_walking = false
	wall.queue_free()
	await _reset_at(6.0)
	_hero.health = 0.0
	Input.action_press(FORWARD)
	await _frame(30)
	_check(is_zero_approx(_horse.speed) and _hero.riding, "战败时停马且骑手仍在鞍上")
	Input.action_release(FORWARD)
