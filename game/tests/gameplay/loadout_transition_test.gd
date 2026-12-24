extends "res://tests/gameplay/loadout_test.gd"
## 独立演练场，以固定的武器时钟检查挂点、跨帧余量和中途反向。无需读写玩家存档。
const PIKE := "w_spear_t1"
const GLAIVE := "w_polearm_t1"
const LANCE := "w_lance_t1"
const BOW := "w_bow_t1"
const DART := "w_javelin_t1"
const DT := 1.0 / 60.0
var _seen := {}
var _max_gap := 0.0
var _max_turn := 0.0
var _count := 0


func _observe() -> void:
	var sk := _hero.skeleton as Skeleton3D
	var actor := sk.get_bone_global_pose(sk.find_bone("UpperChest")).affine_inverse()
	for id: String in _kit.rig.parts:
		var bone := _kit.rig.socket_for(id)
		var part := _kit.rig.parts[id] as Node3D
		var xf := actor * sk.get_bone_global_pose(sk.find_bone(bone)) * part.transform
		if _seen.has(id) and _seen[id].bone != bone:
			var previous: Transform3D = _seen[id].xf
			_count += 1
			_max_gap = maxf(_max_gap, previous.origin.distance_to(xf.origin))
			_max_turn = maxf(_max_turn, previous.basis.get_rotation_quaternion().angle_to(xf.basis.get_rotation_quaternion()))
		_seen[id] = {"bone":bone, "xf":xf}


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process(false)
	_hero.set_process_input(false)
	var sk := _hero.skeleton as Skeleton3D
	for spec in [[BACK, SWORD, "", OFF], [SWORD, BACK, OFF, ""], [PIKE, GLAIVE, OFF, ""],
			[GLAIVE, LANCE, "", ""], [BOW, DART, "", ""], [DART, BOW, "", ""]]:
		var rack := []
		for id in spec:
			if id != "" and id not in rack:
				rack.append(id)
		_kit.equip(rack, spec[0], spec[2], "", "waist", false)
		for i in 18:
			_kit.advance(DT)
			await process_frame
		_seen.clear()
		sk.skeleton_updated.connect(_observe)
		await process_frame
		_kit.equip(rack, spec[1], spec[3], "", "waist", true)
		var steps := 0
		while _kit.busy() and steps < 110:
			_kit.advance(DT)
			await process_frame
			steps += 1
		sk.skeleton_updated.disconnect(_observe)
		_check(steps <= 94 and _kit.current_id == spec[1] and _kit.current_off == spec[3], "切换耗时和终点 " + str(spec))
		_check(_kit.rig.parts.size() == rack.size() and _hero.weapon_hitbox.disabled, "挂件唯一、没有残留判定")
		var actual: Transform3D = _kit.rig.parts[spec[1]].transform
		if spec[1] == BACK:
			var grip := Motion.Rig.in_hand(BACK)
			_check(grip.origin.distance_to(Vector3(.00517894, -.00297127, .0321129)) < .0001, "双手剑保留 IAS 掌内偏移")
			_check(actual.origin.is_equal_approx(grip.origin) and actual.basis.x.angle_to(grip.basis.x) < .15, "双手剑切换后对准握点")
			var blade: Transform3D = _hero.weapon_area.get_parent().transform * _hero.weapon_area.transform
			_check(blade.origin.distance_to(actual.origin) < .0001 and blade.basis.z.angle_to(actual.basis.x) < .0001, "双手剑刃口与判定对齐")
		else:
			_check(actual.is_equal_approx(Transform3D.IDENTITY), "其他武器切换终点保持原挂点")
			_check(_hero.weapon_area.get_parent().position.is_zero_approx(), "卸下双手剑后清除判定偏移")
	_check(_count == 15 and _max_gap < .045 and _max_turn < deg_to_rad(8.0), "接触手掌时才换挂点")
	print("[切换] 交接 %d 次，最大帧移 %.1f 毫米，最大角移 %.2f 度" % [_count, _max_gap * 1000.0, rad_to_deg(_max_turn)])
	await _mixed_shield(sk)
	_retarget()
	print("[切换] 核对 ", _checks, " 项，失败 ", _errors)
	print("[切换] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _mixed_shield(sk: Skeleton3D) -> void:
	for weapon: String in [BACK,GLAIVE,LANCE]:
		var rack := [weapon,OFF,PIKE]
		_kit.equip(rack,weapon,"","","waist",false)
		for i in 12:
			_kit.advance(DT)
			await process_frame
		_events.clear()
		_seen.clear()
		_max_gap = 0.0
		_max_turn = 0.0
		_count = 0
		sk.skeleton_updated.connect(_observe)
		await process_frame
		_kit.equip(rack,"",OFF,"","waist",true)
		var overlap := 0
		var steps := 0
		var handoff := -1
		while _kit.busy() and steps < 90:
			_kit.advance(DT)
			await process_frame
			steps += 1
			if _kit._main and _kit._off and _kit._main.weight()>.1 and _kit._off.weight()>.1:
				overlap += 1
			var on_back := _kit.rig.socket_for(weapon) == "UpperChest"
			var on_arm := _kit.rig.socket_for(OFF) == "LeftUpperArm"
			_check(on_back == on_arm and _hero.weapon_hitbox.disabled, "剑归背与盾离背应在同一帧 "+weapon)
			if on_arm and handoff < 0:
				handoff = steps
			if weapon == BACK and steps in [12,28,44,59]:
				await _shot("MixedShield%d" % steps,Vector3(-1.85,1.58,3.2),1.20)
		sk.skeleton_updated.disconnect(_observe)
		_check(overlap>=22 and handoff==28 and steps<=60, "双臂同步探背，无串行动作 "+weapon)
		_check(_events==["empty"] and _kit.current_id=="" and _kit.shield and _kit.permits_guard() and not _kit.permits_melee(), "右手空、仅左手持盾 "+weapon)
		_check(_count==2 and _max_gap<.045 and _max_turn<deg_to_rad(8.0), "交接无跳变 "+weapon)
		print("[混合取盾] ",weapon," 两臂重叠 ",overlap," 交接帧 ",handoff," 总帧 ",steps," 最大帧移 %.1f mm 角移 %.2f°" % [_max_gap*1000.0,rad_to_deg(_max_turn)])
		_kit.equip(rack,weapon,"","","waist",false)
		_kit.equip(rack,"",OFF,"","waist",true)
		_kit.advance(.21)
		_kit.equip(rack,weapon,"","","waist",true)
		_kit.advance(.8)
		_check(not _kit.busy() and _kit.current_id==weapon and not _kit.shield and _kit.rig.socket_for(OFF)=="UpperChest","探背中途改意回原握姿")
		_kit.equip(rack,"",OFF,"","waist",true)
		_kit.advance(1.1)
		_check(not _kit.busy() and _kit.shield and _kit.current_id=="","长帧跨过双手交接")
	_kit.equip([BOW,OFF],BOW,"","","waist",false)
	_kit.equip([BOW,OFF],"",OFF,"","waist",true)
	_kit.advance(.22)
	_check(_kit._off==null and _kit.current_id==BOW, "左手背弓与取盾不能同时进行")
	_kit.cancel()


func _retarget() -> void:
	var rack := [BACK, OFF, PIKE, SWORD]
	_kit.equip(rack, BACK, "", "", "waist", false)
	_events.clear()
	_kit.equip(rack, "", OFF, "", "waist", true)
	_kit.advance(.12)
	_check(not _hero.kit_ready() and _hero.kit_ready(true), "换装中只放行新的切换意图")
	_kit.equip(rack, PIKE, OFF, "", "waist", true)
	_kit.advance(1.6)
	_check(not _kit.busy() and _kit.current_id == PIKE and _kit.shield and _events == ["empty","pole"], "先换盾再上滚和跨段余量")
	_kit.equip(rack, PIKE, "", "", "waist", true)
	_kit.advance(.29)
	_kit.equip(rack, PIKE, OFF, "", "waist", true)
	_kit.advance(.30)
	_check(not _kit.busy() and _kit.rig.socket_for(OFF) == "LeftUpperArm", "收盾中途沿原轨迹折返")
	_kit.equip(rack, SWORD, OFF, "", "waist", true)
	_kit.advance(.56)
	_kit.equip(rack, BACK, "", "", "waist", true)
	_kit.advance(2.0)
	_check(not _kit.busy() and _kit.current_id == BACK and not _kit.shield and "side" not in _events, "松手后改选，跳过尚未拿到的剑")
	_kit.equip(rack, PIKE, OFF, "", "waist", true)
	_kit.advance(.27)
	_kit.cancel()
	_kit.advance(1.7)
	_check(not _kit.busy() and _kit.current_id == PIKE and _kit.shield and _kit.rig.socket_for(BACK) == "UpperChest", "中断清掉双手残留")
	_kit.equip([SWORD], SWORD, "", "", "waist", true)
	_kit.advance(2.0)
	_check(not _kit.busy() and _kit.rig.parts.keys() == [SWORD], "移除装备后释放旧挂件")
	_kit.equip([BOW, "w_arrow_t1"], BOW, "", "w_arrow_t1", "rear", false)
	_check(_kit.retrieve_arrow("rear") and not _hero.kit_ready(true), "取箭不能被滚轮抢走")
	_kit.cancel()
