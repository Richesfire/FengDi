extends Node3D
## 演武专用的 50 骨人物。按需装入实战片段，只在本实例上补回源动作的指骨。
const Costume := preload("res://scripts/world/world_outfit.gd")
const Clip := preload("res://action/scripts/character_motion.gd")
const Loadout := preload("res://action/scripts/loadout_motion.gd")
const Carry := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const BASE_PATH := "res://assets/actors/"
# 默认样品只决定打开某一栏时先展示哪件。所有握法、方向、盾和能力从武器表读取。
const SETS := [
	["人物底模", "", ""],
	["单手长杆", "w_spear_t1", "pole"],
	["双手长杆", "w_polearm_t1", "polearm"],
	["双手长枪", "w_lance_t1", "lance"],
	["单手剑", "w_sword_t1", "side"],
	["双手剑", "w_greatsword_t1", "back"],
	["弓箭", "w_bow_t1", "bow"],
	["投掷", "w_javelin_t1", "throw"],
	["空手", "", "empty"],
	["弩", "w_crossbow_t1", "crossbow"],
]
const Flight := preload("res://action/scripts/carry_flight.gd")
const Shot := preload("res://action/scripts/shot_cycle.gd")
const Melee := preload("res://action/scripts/melee_cycle.gd")
const DIRS := {"up":"上", "thrust":"下", "left":"左", "right":"右"}
const LIBS := [Loadout.SET, Loadout.POLE_SET, Loadout.POLEARM_SET, Loadout.LANCE_SET, Loadout.Ranged.LIB, Loadout.Ranged.Pose.LIB]
var body: Node3D
var skeleton: Skeleton3D
var carry := Carry.new()
var player: AnimationPlayer
var _clips := AnimationLibrary.new()
var _authored: AnimationLibrary
var _hands: AnimationLibrary
var index := -1
var variants: Array[String] = []
var style := ""
var item := ""
var prefix := ""
var shield := false
var shield_id := ""
var arrows_id := ""
var quiver := "rear"
var _fetch: Loadout.Reach
var clip := ""
var _clock := 0.0
var _projectile := MeshInstance3D.new()
var _launch_origin := Vector3.ZERO
var _launch_velocity := Vector3.ZERO
var _javelin: ArrayMesh
var plan: Array = []
var duration := 0.0
var bounds := PackedVector3Array()
var _samples := {}
var _launch_time := -1.0


func prepare(base_path := BASE_PATH) -> bool:
	var source := ResourceLoader.load(base_path + "ren_study.scn") as PackedScene
	_hands = ResourceLoader.load(base_path + "ren_hands.res") as AnimationLibrary
	if not source or not _hands:
		return false
	body = source.instantiate()
	add_child(body)
	skeleton = body.get_node("ren/Skeleton3D") as Skeleton3D
	player = AnimationPlayer.new()
	body.add_child(player)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var previous := Costume.BASE.instantiate()
	var ap: AnimationPlayer = previous.get_node("AnimationPlayer")
	Clip.install(ap)
	_authored = ap.get_animation_library(&"")
	previous.free()
	player.add_animation_library(&"", _clips)
	carry.setup(skeleton)
	add_child(_projectile)
	_projectile.hide()
	return skeleton.get_bone_count() == 50


func choose(which: int, use_shield := true, chosen := "") -> void:
	index = which
	var family: String = SETS[which][2]
	variants = Profile.using_style(family)
	item = chosen if chosen in variants else SETS[which][1]
	if not variants.is_empty() and item not in variants:
		item = variants[0]
	if family not in ["", "empty"] and variants.is_empty():
		item = ""
		family = "empty"
	shield_id = Profile.first("shield", shield_id)
	arrows_id = Profile.first("arrows", arrows_id)
	shield = use_shield and not shield_id.is_empty() and Profile.accepts_shield(item)
	var off := shield_id if shield else ""
	style = Profile.style(item, shield) if item != "" else family
	prefix = Profile.PREFIX.get(style, "")
	var kit := []
	if not item.is_empty():
		kit.append(item)
	if shield:
		kit.append(off)
	if style in ["bow", "crossbow"] and not arrows_id.is_empty():
		kit.append(arrows_id)
	carry.fetched.hide()
	_projectile.hide()
	_fetch = null
	carry.present(kit, item, off, quiver)
	clip = ""
	if style == "throw":
		_javelin = carry.mesh_for(item)
	skeleton.reset_bone_poses()
	sample(idle(), 0.0)


func summary() -> String:
	if index == 0:
		return "素色交领短衫　·　无甲胄"
	if style == "empty":
		return "徒手　·　四向攻击、统一格挡" if index == 8 else "当前配置没有这类兵器"
	var title := Profile.title(item)
	if shield:
		title += " · " + Profile.title(shield_id)
	elif style in ["bow", "crossbow"] and arrows_id != "":
		title += " · " + Profile.title(arrows_id)
	return title + "　·　" + Profile.description(item)


func idle() -> String:
	return "idle_empty" if index == 0 else prefix + "idle_weapon"


func actions() -> Dictionary:
	if index == 0:
		return {"idle":"站立", "walk":"走路", "run":"奔跑", "jump":"跳跃"}
	if style == "crossbow":
		return {"demo":"装填与射击", "reload":"装填", "hold":"瞄准", "cancel":"取消", "idle":"待机"}
	if style in ["bow","throw"]:
		return {"demo":"射出" if style == "bow" else "投出", "hold":"瞄准", "cancel":"取消", "idle":"待机"}
	var list := {}
	for key: String in DIRS:
		if key in ["left", "right"] and Profile.thrust_only(item, shield):
			continue
		var kind := "拳" if style == "empty" else "刺" if key == "thrust" or Profile.thrust_only(item, shield) else "劈"
		list[key] = DIRS[key] + kind
	list["block"] = "格挡"
	if style == "empty":
		list["kick"] = "踢击"
		list["crouch"] = "下蹲"
	else:
		if shield:
			list["bash"] = "盾击"
		if not shield and Profile.spec(item).get("brace", false):
			list["brace"] = "架矛"
		if Profile.spec(item).get("couch", false):
			list["couch"] = "骑枪冲刺"
		list["walk"] = "走路"
	list["idle"] = "待机"
	return list


func sequence(id: String) -> Array:
	if id == "idle":
		return [[idle(), 0.0]]
	if id in ["walk", "run"]:
		return [[id + "_forward_empty" if index == 0 else prefix + id + "_forward_weapon", 0.0]]
	if id in ["kick", "bash", "brace", "couch", "crouch"]:
		return [["fd_" + id, 0.0]]
	if id == "reload":
		return [["fd_crossbow_reload", 0.0]]
	if id == "jump":
		return [["jump", 0.0]]
	if id in ["demo", "hold", "cancel"]:
		var shots := [[prefix+"ready", 0.0], [prefix+"hold", 1.16 if id == "hold" else .53]]
		if style == "bow":
			# 取箭只覆盖待机片的右臂，保留这套人物自己的指骨、持弓手与站姿。
			shots.push_front([idle(), 0.0])
		if id == "demo":
			if style == "crossbow":
				shots.push_front([prefix+"reload", 0.0])
			shots.append_array([[prefix+"release", 0.0], [prefix+"recover", 0.0]])
		else:
			shots.append([prefix+"cancel", 0.0])
		return shots
	if id == "block":
		if shield:
			return [["dun_block_up", .82], ["dun_block_up", 0.0, true]]
		var guard := prefix + ("block" if style == "empty" else "block_up")
		return [[guard, .82], [guard+"_recover", 0.0]]
	var start := prefix + "attack_" + id
	return [[start+"_raise", .18], [start+"_swing", 0.0], [start+"_recover", 0.0]]


func resolve(id: String) -> Animation:
	if _clips.has_animation(id):
		return _clips.get_animation(id)
	var src: Animation = _authored.get_animation(id) if _authored.has_animation(id) else null
	for lib: AnimationLibrary in LIBS:
		if lib.has_animation(id):
			src = lib.get_animation(id)
			break
	if not src:
		push_error("缺少演武动作 " + id)
		return null
	var motion := src.duplicate() as Animation
	var hand_clip := id
	if not _hands.has_animation(hand_clip):
		# 临时新增动作尚未配套分指时才退回握持姿势。
		hand_clip = "fd_lance_idle_weapon" if id.begins_with("fd_crossbow_") or id == "fd_brace" else idle()
	if _hands.has_animation(hand_clip):
		var digits := _hands.get_animation(hand_clip)
		for i in digits.get_track_count():
			digits.copy_track(i, motion)
	motion.loop_mode = Animation.LOOP_NONE
	_clips.add_animation(id, motion)
	return motion


func sample(id: String, seconds: float) -> void:
	if id != clip:
		if not resolve(id):
			return
		clip = id
		player.play(id)
	_clock = clampf(seconds, 0.0, player.current_animation_length)
	player.seek(_clock, true)
	if style == "pole":
		carry.sync_pole()
	if style == "crossbow":
		var loaded := (id.ends_with("_ready") or id.ends_with("_hold") or id.ends_with("_cancel")
				or (id.ends_with("_release") and _clock < Shot.release_time(style)))
		carry.crossbow(item, loaded, _clock / player.current_animation_length if id.ends_with("_reload") else 0.0)
	elif style == "bow":
		if _fetch and id == idle():
			_fetch.time = clampf(seconds, 0.0, _fetch.duration)
			carry.fetched.visible = _fetch.time >= _fetch.contact and carry.parts.has(arrows_id)
			carry.draw_string(item, 0.0)
			Loadout.apply_arrow(skeleton, carry, _fetch)
			return
		var stage := id.trim_prefix(prefix)
		var amount := Shot.draw_amount(stage, _clock, _clock >= Shot.release_time(style))
		carry.fetched.visible = stage == "ready" or amount > 0.0
		carry.draw_string(item, amount)
	elif style == "throw":
		carry.parts[item].visible = not (id.ends_with("_recover") or (id.ends_with("_release") and _clock >= Shot.release_time(style)))


func _joint(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(skeleton.find_bone(key))


func plan_action(key: String) -> void:
	plan.clear()
	duration = 0.0
	_launch_time = -1.0
	_projectile.hide()
	_fetch = Loadout.arrow_reach(quiver, arrows_id) if style == "bow" and key in ["demo", "hold", "cancel"] else null
	var cache_key := "%s.%s.%s.%s.%s" % [index, item, key, shield, quiver + arrows_id if _fetch else ""]
	var record := not _samples.has(cache_key)
	bounds = PackedVector3Array([Vector3(-.43,-.105,0),Vector3(.43,2.02,0)]) if record else _samples[cache_key]
	var rows := sequence(key)
	for i in rows.size():
		var part: Array = rows[i]
		var name_ := str(part[0])
		var source := resolve(name_)
		if not source:
			return
		var reverse := part.size() > 2
		var speed := Profile.rate(item) if style in Shot.TYPES and key != "idle" else 1.0
		var span := source.length / speed
		if i == 0 and _fetch:
			span = _fetch.duration
			speed = 1.0
		elif key == "block":
			span = Melee.GUARD_RAISE if i == 0 else Melee.GUARD_RETURN
			speed = source.length / span
		elif key in DIRS and style in Melee.TEMPO:
			var pace: Vector4 = Melee.TEMPO[style]
			span = [pace.x, pace.y, pace.z][i] / Profile.rate(item)
			speed = source.length / span
		var linger: float = part[1]
		if i == rows.size()-1 and key not in ["walk","run","idle"]:
			linger += .38
		if style in Shot.TYPES and name_.ends_with("_release"):
			_prepare_flight(name_)
		plan.append([name_, duration, span, linger, reverse, speed])
		duration += span + linger
		if record:
			var n := clampi(ceili(span*24.0), 2, 26)
			for j in range(n+1):
				sample(name_, span*speed*float(j)/n)
				_measure()
	if record:
		_samples[cache_key] = bounds
	seek_seconds(0.0)


func _measure() -> void:
	# 在动作切换时采样全段手、脚和武器。镜头一次取景，出招时不追着武器抖动。
	for key in ["LeftHand","RightHand","Head","LeftFoot","RightFoot"]:
		var p := _joint(key).origin
		if key == "Head":
			bounds.append(p + Vector3.UP * .34)
		elif key.ends_with("Foot"):
			bounds.append(p + Vector3.DOWN * .11)
		else:
			bounds.append(p)
	if carry.fetched.visible and _fetch and clip == idle():
		var shaft := _joint("RightHand") * carry.fetched.transform
		bounds.append(shaft.origin)
		bounds.append(shaft * (Vector3.RIGHT * Carry.missile_for(arrows_id).get_aabb().end.x))
	var part := carry.parts.get(item) as MeshInstance3D
	if not part or not part.visible:
		return
	var box := part.mesh.get_aabb()
	var tr := _joint("LeftHand" if style == "bow" else "RightHand") * part.transform
	for i in 8:
		bounds.append(tr * box.get_endpoint(i))


func _prepare_flight(id: String) -> void:
	var bow := style == "bow"
	var after := Shot.release_time(style)
	sample(id, after)
	_launch_time = duration + after / Profile.rate(item)
	var start := _joint("RightHand").origin
	var aim := start.direction_to(_joint("LeftHand").origin) if bow else _joint("RightHand").basis.x.normalized()
	if style == "crossbow":
		start = _joint("RightHand") * Flight.bolt_offset(Carry.missile_for(arrows_id))
	_launch_origin = start
	_launch_velocity = aim * float(Flight.SPEED[style]) * Profile.shot_speed(item, arrows_id)
	_projectile.mesh = _javelin if style == "throw" else Carry.missile_for(arrows_id)


func seek_seconds(t: float) -> void:
	if plan.is_empty():
		return
	t = clampf(t, 0.0, duration)
	for j in range(plan.size()-1,-1,-1):
		var row: Array = plan[j]
		if t < row[1]:
			continue
		var moment := clampf(t-row[1],0.0,row[2])
		sample(row[0],(row[2]-moment if row[4] else moment) * row[5])
		break
	if _launch_time >= 0.0:
		var dt := t - _launch_time
		_projectile.visible = dt >= 0.0 and dt <= .21
		if _projectile.visible:
			# 时间轴可任意拖回。按实战的箭尖轨迹直接求这一帧，不累积上次采样的位移。
			var stretch := Flight.length_scale(_projectile.mesh, style)
			var reach := _projectile.get_aabb().end.x * stretch
			var travel := dt + reach / _launch_velocity.length()
			var tip := Flight.step(_launch_origin, _launch_velocity, travel)
			var axis := (_launch_velocity + Flight.GRAVITY * travel).normalized()
			_projectile.transform = Flight.at_tip(tip, axis, stretch, reach)
