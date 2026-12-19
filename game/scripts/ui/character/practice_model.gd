extends Node3D
## 演武专用的 50 骨人物。按需装入实战片段，只在本实例上补回源动作的指骨。
const Costume := preload("res://scripts/world/world_outfit.gd")
const Clip := preload("res://action/scripts/character_motion.gd")
const Loadout := preload("res://action/scripts/loadout_motion.gd")
const Carry := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const BASE_PATH := "res://assets/actors/"
const SETS := [
	["人物底模", "", "", "", "素色交领短衫　·　无甲胄"],
	["单手长杆", "w_spear_t1", "fd_pole_", "w_shield_t1", "木矛　·　可配盾　·　仅上刺、下刺"],
	["双手长杆", "w_polearm_t1", "fd_polearm_", "", "双手戟　·　上劈、下刺、左劈、右劈"],
	["双手长枪", "w_lance_t1", "fd_lance_", "", "双手长枪　·　仅上刺、下刺"],
	["单手剑盾", "w_sword_t1", "dsj_", "w_shield_t1", "青铜短剑与木盾　·　四向攻击"],
	["双手剑", "w_greatsword_t1", "s_", "", "双手长剑　·　四向攻击"],
	["弓箭", "w_bow_t1", "fd_bow_", "", "步弓　·　搭箭、开弓、放箭"],
	["投掷", "w_javelin_t1", "fd_throw_", "", "掷矛　·　引臂、瞄准、投出"],
	["空手", "", "fd_fist_", "", "徒手　·　四向攻击、统一格挡"],
]
const DIRS := {"up":"上", "thrust":"下", "left":"左", "right":"右"}
const LIBS := [Loadout.SET, Loadout.POLE_SET, Loadout.POLEARM_SET, Loadout.LANCE_SET, Loadout.Ranged.LIB]
var body: Node3D
var skeleton: Skeleton3D
var carry := Carry.new()
var player: AnimationPlayer
var _clips := AnimationLibrary.new()
var _authored: AnimationLibrary
var _hands: AnimationLibrary
var index := -1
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


func choose(which: int, use_shield := true) -> void:
	index = which
	item = SETS[which][1]
	prefix = SETS[which][2]
	var off: String = SETS[which][3] if use_shield else ""
	shield = off != ""
	var kit := []
	if not item.is_empty():
		kit.append(item)
	if shield:
		kit.append(off)
	if index == 6:
		kit.append("w_arrow_t1")
	carry.fetched.hide()
	_projectile.hide()
	carry.present(kit, item, off, "back")
	clip = ""
	if index == 7:
		_javelin = carry.mesh_for(item)
	skeleton.reset_bone_poses()
	sample(idle(), 0.0)


func idle() -> String:
	return "idle_empty" if index == 0 else prefix + "idle_weapon"


func actions() -> Dictionary:
	if index == 0:
		return {"idle":"站立", "walk":"走路", "run":"奔跑", "jump":"跳跃"}
	if index in [6,7]:
		return {"demo": "射出" if index == 6 else "投出", "hold":"瞄准", "cancel":"取消", "idle":"待机"}
	var list := {}
	for key: String in DIRS:
		if key in ["left", "right"] and Profile.thrust_only(item):
			continue
		var kind := "拳" if index == 8 else "刺" if key == "thrust" or Profile.thrust_only(item) else "劈"
		list[key] = DIRS[key] + kind
	list["block"] = "格挡"
	if index != 8:
		list["walk"] = "走路"
	list["idle"] = "待机"
	return list


func sequence(id: String) -> Array:
	if id == "idle":
		return [[idle(), 0.0]]
	if id in ["walk", "run"]:
		return [[id + "_forward_empty" if index == 0 else prefix + id + "_forward_weapon", 0.0]]
	if id == "jump":
		return [["jump", 0.0]]
	if id in ["demo", "hold", "cancel"]:
		var shots := [[prefix+"ready", 0.0], [prefix+"hold", 1.16 if id == "hold" else .53]]
		if id == "demo":
			shots.append_array([[prefix+"release", 0.0], [prefix+"recover", 0.0]])
		else:
			shots.append([prefix+"cancel", 0.0])
		return shots
	if id == "block":
		if shield:
			return [["dun_block_up", .82], ["dun_block_up", 0.0, true]]
		var guard := prefix + ("block" if index == 8 else "block_up")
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
	if _hands.has_animation(id):
		var digits := _hands.get_animation(id)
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
	if index == 6:
		_bow_draw = 1.0 if id.ends_with("_hold") else 0.0
		if id.ends_with("_ready"):
			_bow_draw = smoothstep(.09,.55,_clock)
		elif id.ends_with("_cancel"):
			_bow_draw = 1.0 - smoothstep(0.0,.39,_clock)
		elif id.ends_with("_release"):
			_bow_draw = 1.0 if _clock < 2.0/24.0 else 0.0
		carry.fetched.visible = _bow_draw > .001
		carry.draw_string(item, _bow_draw)
	elif index == 7:
		carry.parts[item].visible = not (id.ends_with("_recover") or (id.ends_with("_release") and _clock >= 6.0/24.0))


func sync_string() -> void:
	# 骨骼附件在动画求值后才收到新姿势。静止、单帧预览也同步更新弦。
	if index == 6 and _bow_draw > .001:
		carry.draw_string(item, _bow_draw)


func _joint(key: String) -> Transform3D:
	return skeleton.get_bone_global_pose(skeleton.find_bone(key))


func plan_action(key: String) -> void:
	plan.clear()
	duration = 0.0
	_launch_time = -1.0
	_projectile.hide()
	var cache_key := "%s.%s.%s" % [index, key, shield]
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
		var span := source.length
		var linger: float = part[1]
		if i == rows.size()-1 and key not in ["walk","run","idle"]:
			linger += .38
		if index in [6,7] and name_.ends_with("_release"):
			_prepare_flight(name_)
		plan.append([name_, duration, span, linger, reverse])
		duration += span + linger
		if record:
			var n := clampi(ceili(span*24.0), 2, 26)
			for j in range(n+1):
				sample(name_, span*float(j)/n)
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
	var tr := _joint("LeftHand" if index == 6 else "RightHand") * part.transform
	for i in 8:
		bounds.append(tr * box.get_endpoint(i))


func _prepare_flight(id: String) -> void:
	var bow := index == 6
	var after := (2.0 if bow else 6.0) / 24.0
	sample(id, after)
	_launch_time = duration + after
	var start := _joint("RightHand").origin
	var aim := start.direction_to(_joint("LeftHand").origin) if bow else _joint("RightHand").basis.x.normalized()
	_release_dir = aim
	_release_basis = Transform3D(Basis(Quaternion(Vector3.RIGHT, aim)),start)
	_projectile.mesh = Carry.ARROW if bow else _javelin


func seek_seconds(t: float) -> void:
	if plan.is_empty():
		return
	t = clampf(t, 0.0, duration)
	for j in range(plan.size()-1,-1,-1):
		var row: Array = plan[j]
		if t < row[1]:
			continue
		var moment := clampf(t-row[1],0.0,row[2])
		sample(row[0],row[2]-moment if row[4] else moment)
		break
	if _launch_time >= 0.0:
		var dt := t - _launch_time
		_projectile.visible = dt >= 0.0 and dt <= .21
		if _projectile.visible:
			var speed := 46.0 if index == 6 else 27.0
			var displacement := _release_dir * (speed*dt) + Vector3.DOWN * (4.9*dt*dt)
			_projectile.transform = _release_basis.translated(displacement)
