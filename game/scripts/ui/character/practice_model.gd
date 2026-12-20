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
var clip := ""
var _clock := 0.0
var _bow_draw := 0.0
var _projectile := MeshInstance3D.new()
var _release_basis := Transform3D.IDENTITY
var _release_dir := Vector3.FORWARD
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
	shield = use_shield and Profile.accepts_shield(item)
	var off := "w_shield_t1" if shield else ""
	style = Profile.style(item, shield) if item != "" else family
	prefix = Profile.PREFIX.get(style, "")
	var kit := []
	if not item.is_empty():
		kit.append(item)
	if shield:
		kit.append(off)
	if style in ["bow", "crossbow"]:
		kit.append("w_arrow_t1")
	carry.fetched.hide()
	_projectile.hide()
	carry.present(kit, item, off, "back")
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
	return Profile.title(item) + "　·　" + Profile.description(item)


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
			list["couch"] = "收枪冲刺"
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
		# 新片的主要骨已在独立源中打键。演武模型额外的指骨沿用已有握持。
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
	if style == "crossbow":
		var loaded := (id.ends_with("_ready") or id.ends_with("_hold") or id.ends_with("_cancel")
				or (id.ends_with("_release") and _clock < Shot.release_time(style)))
		carry.crossbow(item, loaded, _clock / player.current_animation_length if id.ends_with("_reload") else 0.0)
	elif style == "bow":
		_bow_draw = 1.0 if id.ends_with("_hold") else 0.0
		if id.ends_with("_ready"):
			_bow_draw = smoothstep(.09,.55,_clock)
		elif id.ends_with("_cancel"):
			_bow_draw = 1.0 - smoothstep(0.0,.39,_clock)
		elif id.ends_with("_release"):
			_bow_draw = 1.0 if _clock < 2.0/24.0 else 0.0
		carry.fetched.visible = _bow_draw > .001
		carry.draw_string(item, _bow_draw)
	elif style == "throw":
		carry.parts[item].visible = not (id.ends_with("_recover") or (id.ends_with("_release") and _clock >= 6.0/24.0))


func sync_string() -> void:
	# 骨骼附件在动画求值后才收到新姿势。静止、单帧预览也同步更新弦。
	if style == "bow" and _bow_draw > .001:
		carry.draw_string(item, _bow_draw)


func _joint(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(skeleton.find_bone(key))


func plan_action(key: String) -> void:
	plan.clear()
	duration = 0.0
	_launch_time = -1.0
	_projectile.hide()
	var cache_key := "%s.%s.%s.%s" % [index, item, key, shield]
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
		if key in DIRS and style in Melee.TEMPO:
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
				sample(name_, source.length*float(j)/n)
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
		start = _joint("RightHand") * Vector3(0.045,0,0.10)
	_release_dir = aim
	_release_basis = Transform3D(Basis(Quaternion(Vector3.RIGHT, aim)),start)
	_projectile.mesh = _javelin if style == "throw" else Carry.ARROW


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
			var speed: float = Flight.SPEED[style]
			var displacement := _release_dir * (speed*dt) + Vector3.DOWN * (4.9*dt*dt)
			_projectile.transform = _release_basis.translated(displacement)
