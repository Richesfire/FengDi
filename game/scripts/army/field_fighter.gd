extends CharacterBody3D
## 临时上阵的角色。普通兵没有永久身份；武器、甲胄和动作都来自正式角色库。
const Sounds := preload("res://action/scripts/sound_events.gd")
const Character := preload("res://action/assets/models/character.glb")
const Horse := preload("res://action/assets/models/horse.glb")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Motion := preload("res://action/scripts/loadout_motion.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const SkinTools := preload("res://action/scripts/actor_skin.gd")
const HorseBarding := preload("res://action/scripts/horse_barding.gd")
const Blood := preload("res://action/scripts/hit_blood.gd")
const Kit := preload("res://scripts/army/unit_kit.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Melee := preload("res://action/scripts/melee_cycle.gd")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Rules := preload("res://action/scripts/block_rules.gd")
const Cover := preload("res://action/scripts/shot_cover.gd")
const Recoil := preload("res://action/scripts/guard_recoil.gd")
var _recoil: Recoil
var _blocked_from := -1.0
var cover := Cover.new()
var melee := Melee.new()
var _blade := Trace.new()
const Technique := preload("res://action/scripts/combat_technique.gd")
var technique: Technique
var _rush := 0.0
var _chained := false
var _close_in := 0.0
var _sidestep := 0.0
var _response := 0.0
var _watch := 0
var _watch_attack := -1
var _parry := ""
var _guard_left := 0.0
var _last_swings := {}
const Shot := preload("res://action/scripts/shot_cycle.gd")
const Aim := preload("res://action/scripts/combat_aim.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
var _aim: Aim
var _draw: Motion.Reach
var _quiver_id := ""
var shot_speed := 1.0
var arrow_power := 1.0
var _armor_mult := 1.0
var _shot := Shot.new()
var _aim_delay := 0.0
var _attacking_bow: bool:
	get: return _shot.phase != ""
var ranged_id := ""
var ranged_kind := ""
var _kit := {}
const CONTACT := 10.0
const BOW_MIN := 5.5
const BOW_RANGE := 46.0
signal guard_contact
signal downed(actor)
signal challenged(actor)
signal released(actor, victim)
var company := ""
var unit := ""
var _sight_title := ""
var key := ""
var hero := false
var slot := 0
var division := 1
var hostile := false
var in_battle := false
var archer := false
var horseman := false
var mounted := false
var rank := 1
var speed := 3.7
var health := 60.0
var maximum := 60.0
var _attack_dir := "thrust"
var _attack_serial := 0
var weapon_area: Area3D
var _animation: AnimationPlayer
var _model: Node3D
var _horse: Node3D
var _barding_id := ""
var _breast: Area3D
var _gait: AnimationPlayer
const HorseMotion := preload("res://action/scripts/horse_motion.gd")
var _mount_motion: HorseMotion
var _saddle_index := -1
var _saddle_rest := Vector3.ZERO
var _rig := Rig.new()
var _style := "side"
var _weapon := "w_sword_t1"
var _shield := ""
var _rng := RandomNumberGenerator.new()
var _stride_left := 0.0
var _cool := 0.0
var _stun := 0.0
var _hit := false
var _victim: CharacterBody3D
var _body: CollisionShape3D
var _order := ""
var _last_y := -INF
var _refresh := 0.0
var heading := Vector2.DOWN
var focus: CharacterBody3D
var think := 0.0
var line := -1
var stance := 0
var arrows := 0
var blunt := false
var knocked_out := false
var dropped_kit := []
static var _ridden := {}


func setup(team: String, id: String, serial: int, spec: Dictionary, enemy: bool, individual := false) -> void:
	company = team
	unit = id
	_sight_title = str(spec.get("name","")).strip_edges()
	slot = serial
	key = "%s:%s:%d" % [team, id, serial]
	hero = individual
	rank = int(spec.get("tier", 3))
	melee.mastery.base = clampi(int(spec.get("proficiency", Melee.Mastery.tier(rank))), 0, Melee.Mastery.LIMIT)
	if hero and spec.has("mastery"):
		melee.mastery.points = spec.mastery
	division = int(spec.get("division",1))
	archer = division in [2,4]
	horseman = division in [3,4]
	_rng.seed = hash(key)
	_stride_left = float(hash(key) % 100) * .012
	_load_arms(spec)
	maximum = (95.0 if hero else 40.0) + rank * 12.0
	health = maximum
	_cool = _rng.randf_range(0.25,0.9)
	think = _rng.randf_range(0.0,0.2)
	_body = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.34
	shape.height = 1.74
	_body.shape = shape
	_body.position.y = 0.89
	add_child(_body)
	collision_layer = 1
	collision_mask = 1
	_model = Character.instantiate()
	add_child(_model)
	_model.scale = Vector3.ONE * _rng.randf_range(0.955,1.018)
	_animation = _model.get_node("AnimationPlayer")
	_animation.add_animation_library(&"sword", Motion.SET)
	_animation.add_animation_library(&"pole", Motion.POLE_SET)
	_animation.add_animation_library(&"lance", Motion.LANCE_SET)
	_animation.add_animation_library(&"polearm", Motion.POLEARM_SET)
	_animation.add_animation_library(&"extra", Motion.Ranged.LIB)
	_animation.add_animation_library(&"combat", Motion.Ranged.Pose.LIB)
	_animation.add_animation_library(&"refined", Motion.CharacterMotion.REFINED)
	Outfit.apply(_model, _kit.wear, false)
	var skeleton := _model.get_node("ren/Skeleton3D") as Skeleton3D
	_rig.setup(skeleton, self)
	if archer:
		_aim = Aim.new()
		_aim.setup(skeleton, skeleton.find_bone("Spine"), skeleton.find_bone("Chest"))
	_equip(archer)
	set_hostility(enemy)
	set_mounted(horseman)
	_play("idle_weapon")
	_animation.seek(_rng.randf_range(0.05,0.9),true)


func _load_arms(spec: Dictionary) -> void:
	_kit = Kit.issue(spec,hero,slot)
	var issued: String = _kit.get("barding", "ma_bard_t4" if rank >= 5 else "ma_bard_t2")
	_barding_id = str(spec.get("barding", issued)) if horseman else ""
	ranged_id = _kit.ranged
	ranged_kind = Profile.kind(ranged_id)
	archer = ranged_kind in Shot.TYPES
	_quiver_id = _kit.quiver
	shot_speed = Profile.shot_speed(ranged_id, _quiver_id)
	arrow_power = Profile.ammo_power(ranged_id, _quiver_id)
	# 具名军装按实际穿戴计算，沿用主角的头、身、腿权重。未配表的兵种沿用阶位减伤。
	_armor_mult = 100.0 / (100.0 + float(_kit.protection)) if _kit.has("protection") else 1.0 - minf(0.32, (rank-1) * 0.05)
	arrows = _kit.ammo
	_choose_weapon(horseman)


static func inspect_arms(spec: Dictionary, individual: bool) -> Array:
	return Kit.arms(Kit.issue(spec,individual,0),int(spec.get("division",1)) in [3,4])


func set_hostility(enemy: bool) -> void:
	hostile = enemy
	if enemy and not is_in_group("enemy"):
		add_to_group("enemy")
	elif not enemy and is_in_group("enemy"):
		remove_from_group("enemy")


func _choose_weapon(on_horse: bool) -> void:
	var arms := Kit.arms(_kit,on_horse)
	_weapon = arms[0]
	_shield = arms[1]
	_style = Profile.style(_weapon, _shield != "") if _weapon != "" else "empty"


func _equip(use_ranged: bool, reaching := false) -> void:
	var items := [_weapon] if _weapon != "" else []
	if not _shield.is_empty():
		items.append(_shield)
	if archer and arrows > 0:
		items.append(ranged_id)
		if ranged_kind != "throw":
			_quiver_id = Profile.first("arrows", _quiver_id)
			if not _quiver_id.is_empty():
				items.append(_quiver_id)
	use_ranged = use_ranged and archer and arrows > 0 and (not mounted or Profile.mounted(ranged_id))
	_rig.bags = [{"id":ranged_id, "left":arrows}] if ranged_kind=="throw" and arrows>0 else []
	var main := ("" if reaching else ranged_id) if use_ranged else _weapon
	_rig.present(items, main, "" if use_ranged else _shield, "rear")
	_order = "ranged" if use_ranged else "melee"
	if use_ranged and ranged_kind == "crossbow":
		_rig.crossbow(ranged_id, _shot.loaded == ranged_id)


func set_mounted(value: bool) -> void:
	if not horseman:
		value = false
	if value and not _horse:
		_horse = Horse.instantiate()
		add_child(_horse)
		# 马胸在鞍位前方。使用独立受击区域，不改变骑兵的寻路、编队和步兵的剑击距离。
		_breast = Area3D.new()
		_breast.name = "MountChest"
		_breast.collision_mask = 0
		_breast.monitoring = false
		var contact := CollisionShape3D.new()
		var shape := CapsuleShape3D.new()
		shape.radius = 0.30
		shape.height = 1.18
		contact.shape = shape
		contact.rotation.x = 1.24
		contact.position = Vector3(0,1.06,0.40)
		_breast.add_child(contact)
		add_child(_breast)
		_gait = _horse.get_node("AnimationPlayer")
		SkinTools.configure_horse(_horse.get_node("ma/Skeleton3D"))
		HorseBarding.attach(_horse.get_node("ma/Skeleton3D"), _barding_id)
		_mount_motion = HorseMotion.new()
		_mount_motion.bind(_gait)
		var rig := _horse.get_node("ma/Skeleton3D") as Skeleton3D
		_saddle_index = rig.find_bone("spine.005")
		_saddle_rest = rig.get_bone_global_rest(_saddle_index).origin
		rig.skeleton_updated.connect(_seat_rider.bind(rig))
		_animation.add_animation_library(&"mounted", AnimationLibrary.new())
	if value != mounted:
		_interrupt(0.0)
		mounted = value
		_choose_weapon(mounted)
		_equip(archer)
	_body.shape.height = 2.24 if mounted else 1.74
	_body.position.y = _body.shape.height * 0.5
	speed = 6.8 if value else 3.65
	if _horse:
		_horse.visible = value
		_breast.collision_layer = Technique.MOUNT_CHEST if value else 0
		_gait.active = value
	_model.position = Vector3(0.49, 0.0, 0.0) if value else Vector3.ZERO


func _seat_rider(rig: Skeleton3D) -> void:
	if mounted and _saddle_index >= 0:
		# 只跟随鞍部起伏，不挪动战斗实体、寻路锚点或马胸碰撞。
		var shift := rig.get_bone_global_pose(_saddle_index).origin - _saddle_rest
		_model.position = Vector3(0.49, 0.0, 0.0) + shift


## 骑乘只复用骑姿的骨盆与双腿，手臂仍按独立兵器库出招。按动作缓存，不逐兵复制。
func _on_horse(clip: String) -> String:
	var key_name := clip.replace("/", "_")
	var local := _animation.get_animation_library(&"mounted")
	if local.has_animation(key_name):
		return "mounted/" + key_name
	if not _ridden.has(key_name):
		var source := _animation.get_animation(clip).duplicate() as Animation
		var lower := Motion.CharacterMotion.REFINED.get_animation("ride_trot")
		for i in range(source.get_track_count()-1, -1, -1):
			if _lower(source.track_get_path(i)):
				source.remove_track(i)
		for i in lower.get_track_count():
			if _lower(lower.track_get_path(i)):
				lower.copy_track(i,source)
		_ridden[key_name] = source
	local.add_animation(key_name,_ridden[key_name])
	return "mounted/" + key_name


static func _lower(path: NodePath) -> bool:
	var bone := String(path.get_concatenated_subnames())
	return bone == "Hips" or "Leg" in bone or "Foot" in bone or "Toe" in bone


func _play(motion: String, fade := 0.13, duration := 0.0) -> void:
	var lib: String = {"side":"sword", "back":"refined", "pole":"pole", "empty":"extra",
			"polearm":"polearm", "lance":"lance"}[_style]
	var clip := lib + "/" + Profile.clip(_weapon, _shield != "", motion)
	if motion in ["death", "hit_empty"]:
		clip = "refined/" + motion
	elif motion.begins_with("shot_"):
		var library := "combat" if ranged_kind == "crossbow" else "extra"
		clip = library + "/fd_" + ranged_kind + "_" + motion.trim_prefix("shot_")
	elif motion.begins_with("block_") and _shield != "":
		clip = "sword/dun_" + motion
	elif _order == "ranged" and motion == "idle_weapon":
		clip = ("combat" if ranged_kind == "crossbow" else "extra") + "/fd_" + ranged_kind + "_idle_weapon"
	if motion == "run_forward_weapon" and not _animation.has_animation(clip):
		clip = "refined/s_run_forward_weapon"
	if not _animation.has_animation(clip):
		return
	if mounted and motion != "death":
		clip = _on_horse(clip)
	var rate := _animation.get_animation(clip).length / duration if duration > 0.0 else 1.0
	if _animation.current_animation != clip or duration > 0.0:
		_animation.play(clip, fade, rate)


func prepared_shot() -> Shot:
	return _shot if _order == "ranged" else null


func sight_name() -> String:
	if not _sight_title.is_empty():
		return _sight_title
	return ["步卒","弓手","骑兵","骑射手"][clampi(division,1,4)-1]


func combat_hostile() -> bool:
	return hostile


func combat_mounted() -> bool:
	return mounted


func is_dead() -> bool:
	return health <= 0.0


func is_in_block_window() -> bool:
	return melee.live() and not is_dead() and _stun <= 0.0


func _interrupt(seconds: float) -> void:
	_blocked_from = -1.0
	cover.interrupt()
	if _recoil:
		_recoil.cancel()
	if technique:
		technique.stop(true)
	_rush = 0.0
	melee.reset()
	_blade.reset()
	_shot.clear()
	if _aim:
		_aim.reset()
	_draw = null
	_hit = false
	_guard_left = 0.0
	_parry = ""
	_watch = 0
	_watch_attack = -1
	_stun = seconds
	_rig.fetched.visible = false
	if _order == "ranged":
		_rig.draw_string(ranged_id, 0.0)
		if ranged_kind == "throw":
			_equip(false)
		if ranged_kind == "crossbow":
			_rig.crossbow(ranged_id, _shot.loaded == ranged_id)


func on_weapon_clash(_direction := "") -> void:
	if not is_in_block_window():
		return
	var moment := _animation.current_animation_position
	_interrupt(Rules.rebound_duration())
	_cool = 0.48
	_blocked_from = moment
	_animation.pause()


func _rebound_step() -> void:
	var duration := Rules.rebound_duration()
	var elapsed := duration - _stun
	_animation.seek(Rules.rebound_position(_blocked_from, elapsed, duration), true)
	if elapsed >= duration * 0.5:
		_blocked_from = -1.0
		_play("idle_weapon", duration * 0.5)


func _covered(direction: String, source: Node3D) -> bool:
	if direction == "projectile" or not melee.guarding() or source == null:
		return false
	var incoming := source.global_position - global_position
	return Rules.covers(direction, melee.guard, global_basis.z, incoming, _shield != "" and _order == "melee", _style == "empty")


var _shove := Vector3.ZERO


func stagger(direction: Vector3, kick: bool) -> void:
	if health <= 0.0 or mounted:
		return
	_stun = maxf(_stun, 0.59 if kick else 0.49)
	_shove = direction * (3.2 if kick else 2.4)


func projectile_shield() -> MeshInstance3D:
	if _order != "melee" or _shield == "" or not melee.guarding() or _stun > 0.0 or is_dead():
		return null
	return _rig.parts.get(_shield)


func on_projectile_block(shield_mesh: MeshInstance3D, point: Vector3) -> void:
	_guard_feedback(shield_mesh, point)


func _guard_feedback(prop: Node3D, point := Vector3.INF) -> void:
	Sounds.at(self, "shield" if _shield != "" else "parry", 0.0, point)
	if not _recoil:
		_recoil = Recoil.new()
		_recoil.setup(self, _model.get_node("ren/Skeleton3D"))
	_recoil.impact(melee.guard, null, prop, point)
	guard_contact.emit()


## 编队骑兵共用一个胶囊。鞍以上的接触仍走骑手的衣甲和防守。
func mount_guard(point: Vector3) -> float:
	if not mounted:
		return -1.0
	var local := to_local(point)
	if local.y > 1.46 and local.z <= 0.58:
		return -1.0
	return HorseBarding.incoming(_barding_id, local.y, local.z)


func take_damage(amount: float, direction := "", source: Node = null, mount_mult := -1.0) -> void:
	if is_dead() or amount <= 0.0:
		return
	if not in_battle and hostile:
		challenged.emit(self)
	if not in_battle:
		return
	var from_player := source != null and source.is_in_group("player")
	if not hostile and (from_player or source == null):
		return
	if source != null and direction not in ["", "projectile"]:
		var attacker := source.get_instance_id()
		var serial := int(source.get("attack_gen") if from_player else source.get("_attack_serial"))
		if _last_swings.get(attacker, -1) == serial:
			return
		_last_swings[attacker] = serial
		if mount_mult < 0.0 and _covered(direction, source) and source.has_method("on_weapon_clash"):
			var prop := _rig.parts.get(_shield if _shield != "" else _weapon) as Node3D
			_guard_feedback(prop, Vector3.INF if prop else _rig.hand())
			source.on_weapon_clash(melee.guard)
			_guard_left = 0.225
			_cool = 0.19
			return
		if source.has_method("on_melee_hit"):
			source.on_melee_hit()
	var incoming := mount_mult if mount_mult >= 0.0 else _armor_mult
	var before := health
	health = maxf(0.0, health - amount * incoming)
	Sounds.hit(self, source, direction, rank > 1 or mount_mult >= 0.0)
	if from_player:
		if source.has_method("report_strike"):
			source.report_strike(sight_name(),before-health,is_dead(),source.get("blunt")==true,mount_mult>=0.0)
		Blood.burst(self,source,amount)
	_interrupt(Rules.HIT_STUN)
	# 近身被侧面袭击后，先转身应对实际动手的人。片刻内不因另一个人只近几厘米就来回换目标。
	if not is_dead() and direction != "projectile" and source is CharacterBody3D and Trace.foe(self, source) \
			and (not source.has_method("is_dead") or not source.is_dead()) and global_position.distance_squared_to(source.global_position) <= 3.6 * 3.6:
		focus = source
		think = Rules.HIT_STUN + 1.05
	if is_dead():
		knocked_out = source is CharacterBody3D and source.get("blunt") == true
		dropped_kit = [slot,arrows,mounted]
		if is_in_group("enemy"):
			remove_from_group("enemy")
		collision_layer = 0
		_body.set_deferred("disabled", true)
		if mounted:
			set_mounted(false)
		_play("death",0.08)
		downed.emit(self)
	else:
		_play("hit_empty", 0.045, _stun)


func on_melee_hit() -> void:
	if hero and is_in_block_window():
		melee.mastery.earn(melee.style)


func on_ranged_hit(kind: String) -> void:
	if hero:
		melee.mastery.earn(kind)


func _sight(other: CharacterBody3D) -> bool:
	return Cover.sight(self, other)


func _attack(other: CharacterBody3D, shot: bool) -> void:
	_victim = other
	_chained = false
	_attack_serial += 1
	_hit = false
	if shot != (_order == "ranged"):
		_equip(shot)
	if shot and _order == "ranged":
		_shot.begin(ranged_kind, ranged_id, melee.mastery)
		_aim_delay = 0.16
		if _shot.phase == "fetch":
			_draw = Motion.arrow_reach("rear", _quiver_id)
		_show_shot()
		return
	var thrust := Profile.thrust_only(_weapon, _shield != "")
	_attack_dir = Melee.DIRECTIONS[_rng.randi_range(2 if thrust else 0, 3)]
	melee.rate = Profile.rate(_weapon)
	melee.begin(_attack_dir, _style)
	melee.release()
	_show_phase()


func _show_phase() -> void:
	if melee.phase == "swing":
		Sounds.swing(self, melee.style, melee.direction)
	if melee.phase == "idle":
		_cool = _rng.randf_range(0.25, 0.60)
		_play("idle_weapon")
	elif melee.phase == "lower":
		_play("idle_weapon", melee.duration)
	else:
		_attack_dir = melee.direction
		_play(melee.clip, 0.085, melee.duration)


func _show_shot() -> void:
	if not _attacking_bow:
		_play("idle_weapon")
		return
	if _shot.phase in ["fetch","supply"]:
		_play("idle_weapon")
		return
	var duration := _shot._anim(_shot._name(ranged_kind)).length / _shot.tempo(ranged_id)
	_play("shot_" + _shot.phase, 0.062, duration)


func _free_shot() -> bool:
	var start := projectile_start()
	return arrows > 0 and _sight(_victim) and Flight.obstruction(self, Flight.shoulder(self, start), start).is_empty() \
			and Flight.clear_arc(self, _victim, start, ranged_kind, shot_speed)


func _shoot_step(delta: float, can_fire: bool) -> void:
	if not _shot.committed and (not can_fire or not is_instance_valid(_victim) or _victim.is_dead() \
			or global_position.distance_to(_victim.global_position) < BOW_MIN * 0.68):
		_interrupt(0.0)
		_cool = 0.2
		_equip(false)
		return
	var prior := _shot.phase
	if prior == "supply":
		_draw.time = minf(_draw.duration, _draw.time + delta)
		if not _draw.attached and _draw.time >= _draw.contact:
			_draw.attached = true
			_equip(true)
		_aim.fetch_ammo(_draw, _rig)
		if _draw.time >= _draw.duration:
			_aim.reset()
			_draw = null
			_shot.clear()
			_equip(true)
			_show_shot()
		return
	if prior == "fetch":
		_draw.time = minf(_draw.duration, _draw.time + delta)
		_aim.fetch_ammo(_draw, _rig)
		_rig.fetched.visible = _draw.time >= _draw.contact
		if _draw.time >= _draw.duration:
			_aim.reset()
			_draw = null
			_shot._enter("ready")
			_show_shot()
		return
	if prior == "hold":
		_aim_delay -= delta
		if _aim_delay <= 0.0:
			_shot.let_go()
	# 决定松手时与真正离弦前各确认一次，避免友军在前一刻横穿时空放或丢掉已装的箭。
	if ((prior == "hold" and _shot.pending) or _shot.releasing(ranged_kind, ranged_id, delta)) and not _free_shot():
		_shot.withdraw()
		_sidestep = 0.23
	var event := _shot.tick(ranged_kind, ranged_id, delta)
	match event:
		Shot.LOADED:
			_shot.begin(ranged_kind, ranged_id, melee.mastery)
		Shot.RELEASED:
			_rig.fetched.visible = false
			arrows -= 1
			_shot.loaded = ""
			if ranged_kind == "throw":
				_rig.parts[ranged_id].hide()
			released.emit(self, _victim)
		Shot.FINISHED:
			_rig.fetched.visible = false
			_cool = _rng.randf_range(0.32, 0.74)
			if ranged_kind == "throw" and _shot.committed and arrows > 0:
				_equip(true, true)
				_draw = Motion.spear_reach(_rig,ranged_id)
				_shot._enter("supply")
			else:
				_shot.clear()
				if arrows == 0:
					_equip(false)
	if ranged_kind == "crossbow":
		_rig.crossbow(ranged_id, _shot.loaded == ranged_id, _shot.progress())
	var aim_weight := _shot.sight_weight(ranged_kind)
	if aim_weight > 0.0 and is_instance_valid(_victim):
		var origin := projectile_start()
		var target := Flight.field_goal(_victim, origin, ranged_kind, shot_speed)
		_aim.sight(ranged_kind, aim_weight, Flight.velocity_for(origin, target, ranged_kind, true, shot_speed))
	else:
		_aim.reset()
	if ranged_kind == "bow":
		if _rig.fetched.visible:
			_aim.nock_arrow(_rig, ranged_id, _shot.pull())
		elif event in [Shot.RELEASED, Shot.FINISHED]:
			_rig.draw_string(ranged_id, 0.0)
	if prior != _shot.phase:
		_show_shot()


func projectile_start() -> Vector3:
	if ranged_kind == "crossbow" and _rig.parts.has(ranged_id):
		return (_rig.parts[ranged_id] as Node3D).to_global(Flight.bolt_offset(Rig.missile_for(_quiver_id)))
	return _rig.hand()


func _strike(delta: float) -> void:
	var cutting := melee.phase == "swing"
	# 一次近身交锋最多顺势接一刀。挥空、被弹刀、目标脱离或低阶兵都先收势。
	if cutting and _hit and rank >= 3 and not _chained and melee.progress() >= 0.60 \
			and is_instance_valid(_victim) and not _victim.is_dead() and global_position.distance_to(_victim.global_position) <= reach() + 0.14:
		var reverse: String = {"up":"thrust", "thrust":"up", "left":"right", "right":"left"}[_attack_dir]
		if melee.queue(reverse):
			melee.release()
			_chained = true
	if melee.advance(delta):
		if cutting and melee.phase == "raise":
			_attack_serial += 1
		if cutting:
			_close_in = 0.0 if _hit else minf(0.48, _close_in + 0.16)
			_hit = false
		_show_phase()
	if melee.phase != "swing":
		return
	if _style == "empty":
		if melee.live() and _blade.punch(self, _attack_serial, _attack_dir, _rig.hand(_attack_dir == "left"), 8.0):
			_hit = true
		return
	var prop := _rig.parts[_weapon] as Node3D
	var grip := prop.to_global(Vector3.RIGHT * 0.06)
	var tip := prop.to_global(Vector3.RIGHT * _rig.reach(_weapon))
	var chest := global_position + Vector3.UP * (1.95 if mounted else 1.23)
	var amount := (9.0 + rank * 3.0) * (0.78 if blunt else 1.0) * Profile.power(_weapon)
	if _blade.strike(self, _attack_serial, _attack_dir, grip, tip, chest, melee.live(), amount):
		_hit = melee.phase == "swing"


func reach() -> float:
	return clampf(_rig.reach(_weapon) + 0.43 - _close_in, 0.88, 3.6) * _model.scale.x


func watch_shot(other: CharacterBody3D, distance: float, delta: float) -> void:
	if _shield == "" or _order != "melee" or _attacking_bow or _stun > 0.0 or (technique and technique.busy()) \
			or melee.phase not in ["idle","guard"] or distance > BOW_RANGE or distance < reach() + 0.45:
		return
	var grace := cover.notice(self, other, distance, delta, maxf(0.13, 0.32 - rank * 0.026),
			minf(0.92, 0.42 + rank * 0.09), _rng)
	if grace > 0.0:
		if melee.defend("down"):
			_show_phase()
		cover.active = true
		_guard_left = grace


func _react(other: CharacterBody3D, distance: float, delta: float) -> void:
	if _attacking_bow or _stun > 0.0 or distance > 3.3 or melee.phase not in ["idle", "guard", "raise"]:
		return
	var incoming: Melee = other.get("melee")
	if incoming == null or incoming.remaining_threat() <= 0.0:
		return
	var attacker := other.get_instance_id()
	var fresh := _watch != attacker or _watch_attack != incoming.attempt
	# 每次可见的举刀只判断一次。方向不变的连招仍是新一刀，不能每帧重掷防御概率。
	if (not fresh and _parry == "") or not _sight(other):
		return
	if fresh:
		_watch = attacker
		_watch_attack = incoming.attempt
		_response = maxf(0.10, 0.28 - rank * 0.024) + _rng.randf_range(0.0, 0.07)
		var chance := minf(0.82, 0.16 + rank * 0.075 + (0.14 if _shield != "" else 0.0))
		_parry = Rules.counter(incoming.direction) if _rng.randf() < chance else ""
	_response -= delta
	if _response <= 0.0 and _parry != "":
		if _order == "ranged":
			_equip(false)
		cover.active = false
		if melee.defend(_parry):
			_show_phase()
		if melee.phase == "guard" and melee.guard == _parry:
			# 慢武器也要等刃口过去。同向续防延长当前姿势，不反复放下再举起。
			_guard_left = maxf(0.54, incoming.remaining_threat() + 0.06)
		_parry = ""


func point() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func face(dir: Vector2, dt: float) -> void:
	if dir.length_squared() > 0.0001:
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.y), minf(1.0, dt * 11.0))
		heading = Vector2(sin(rotation.y), cos(rotation.y))


func _walk(move: Vector2, dt: float, ground: Callable, passive: bool) -> void:
	var before := global_position
	if not _shove.is_zero_approx():
		move_and_collide(_shove * dt, false, 0.002)
		_shove = _shove.move_toward(Vector3.ZERO, dt * 10.0)
	var n := move.length()
	if n > 0.06 or (cover.active and n > 0.0001):
		var step := move.limit_length((speed + _rush) * dt)
		if passive:
			global_position += Vector3(step.x,0,step.y)
		else:
			var contact := move_and_collide(Vector3(step.x,0,step.y), false, 0.002)
			if contact and contact.get_remainder().length_squared() > 0.0001:
				var slide := contact.get_remainder().slide(contact.get_normal())
				if slide.length_squared() < step.length_squared() * 0.1 and contact.get_collider() is CharacterBody3D:
					_sidestep = 0.25
				move_and_collide(slide, false, 0.002)
	_refresh -= dt
	if _refresh <= 0.0 or not is_finite(_last_y) or n > 0.06 or (cover.active and n > 0.0001):
		_last_y = ground.call(global_position.x,global_position.z)
		_refresh = 0.4
	if is_finite(_last_y):
		global_position.y = _last_y
	velocity = (global_position - before) / maxf(dt, 0.001)
	velocity.y = 0.0
	# 按移动解算后的平面距离估算行军节奏，不消耗战斗随机数。
	var pace := velocity.length()
	if pace > 0.35 and _stun <= 0.0:
		_stride_left -= pace * dt
		if _stride_left <= 0.0:
			_stride_left = clampf(0.65 + pace * 0.15, 0.75, 1.65)
			var audio := Sounds.listener(self)
			if audio:
				audio.march(self, mounted)
	if _horse and mounted:
		_mount_motion.move(pace)
	if melee.phase == "idle" and not _attacking_bow and _stun <= 0.0:
		_play("run_forward_weapon" if n > 0.06 else "idle_weapon")


func march_to(destination: Vector2, dir: Vector2, dt: float, ground: Callable) -> void:
	face(dir, dt)
	_walk(destination - point(),dt,ground,true)


func _can_shoot(distance: float) -> bool:
	return archer and arrows > 0 and (not mounted or Profile.mounted(ranged_id)) and distance > BOW_MIN \
			and distance < (24.0 if ranged_kind == "throw" else BOW_RANGE)


## 以实际士兵的位置和视线接敌。追击中的弓手可以先射，避战者被追上也要还击。
func can_engage(other: CharacterBody3D, pursuing: bool) -> bool:
	if not hostile or in_battle or is_dead():
		return false
	var distance := global_position.distance_to(other.global_position)
	return (distance <= CONTACT or (pursuing and _can_shoot(distance))) and _sight(other)


func _special(dt: float, other: CharacterBody3D, engage: bool, ground: Callable) -> bool:
	var busy := technique != null and technique.busy()
	var enemy: bool = engage and is_instance_valid(other) and not other.is_dead()
	var facing := global_basis.z
	var delta := other.global_position - global_position if enemy else Vector3.ZERO
	delta.y = 0.0
	var distance := delta.length()
	var ready: bool = enemy and melee.phase == "idle" and not _attacking_bow and _stun <= 0.0 and _order == "melee"
	var aligned: bool = ready and delta.normalized().dot(facing) > 0.95
	# 冲锋只能从有助跑距离的正面开始。停射、改阵、丢失目标和急转时不能继续穿阵。
	var gallop: bool = aligned and mounted and not blunt and Profile.spec(_weapon).get("couch", false) == true \
			and (distance >= 6.0 or (busy and technique.kind == "couch"))
	_rush = move_toward(_rush, 5.2 if gallop else 0.0, dt * (6.0 if gallop else 14.0)) if mounted else 0.0
	if not busy and ready and _cool <= 0.0 and (not technique or technique.cooldown <= 0):
		var move := ""
		if gallop and distance < 15.0:
			move = Technique.available(_weapon, _shield != "", true, velocity.dot(facing))
		elif not mounted and (distance <= 1.05 or Profile.spec(_weapon).get("brace", false)):
			move = Technique.response(self, other, _weapon, _shield != "", facing, distance)
		if move != "" and _sight(other):
			if move == "plant":
				face(Vector2(delta.x, delta.z), dt)
				_walk(Vector2.ZERO, dt, ground, false)
				return true
			if not technique:
				technique = Technique.new()
				technique.setup(self, _model.get_node("ren/Skeleton3D"))
			var amount := (9.0 + rank * 3.0) * Profile.power(_weapon)
			if technique.begin(move, facing, _weapon, _rig, _shield != "", amount):
				_attack_serial += 1
				_victim = other
				busy = true
	if not technique:
		return false
	if busy and technique.stance() and (not enemy or other != _victim or not aligned or distance > 16.0 \
			or (technique.kind == "brace" and not Technique.charging(other, facing)) or (technique.kind == "couch" and not gallop)):
		technique.stop()
	technique.advance(dt, facing, mounted, false, false)
	if not busy:
		return false
	if not technique.busy():
		_cool = 0.36
		_rush = 0.0
	_walk(Vector2(delta.x, delta.z) if technique.kind == "couch" else Vector2.ZERO, dt, ground, false)
	return true


func step(dt: float, aim: Vector2, other: CharacterBody3D, can_fire: bool, engage: bool, ground: Callable) -> void:
	if is_dead():
		return
	_cool -= dt
	_stun = Rules.tick_stun(_stun, dt)
	if _blocked_from >= 0.0:
		_rebound_step()
	_guard_left -= dt
	if _special(dt, other, engage, ground):
		return
	if melee.phase == "guard" and _guard_left <= 0.0:
		cover.active = false
		melee.defend("")
		_show_phase()
	var move := aim - point()
	var direction := move
	if is_instance_valid(other):
		var away := other.global_position - global_position
		direction = Vector2(away.x, away.z)
		var dist := direction.length()
		var release := can_fire and _can_shoot(dist)
		if engage:
			watch_shot(other, dist, dt)
			_react(other, dist, dt)
		if engage and (dist <= reach() or release):
			move = Vector2.ZERO
			if _cool <= 0.0 and _stun <= 0.0 and melee.phase == "idle" and not _attacking_bow:
				if _sight(other):
					_attack(other, release)
				else:
					# 友军挡住枪尖或射线，横移找空隙，不能隔着前排挥击。
					_sidestep = 0.23
		if _sidestep > 0.0 and engage:
			_sidestep -= dt
			var across := Vector2(direction.y, -direction.x).normalized()
			move = across * (0.32 if slot % 2 == 0 else -0.32) + direction.normalized() * 0.045
		elif dist > 8.0 and move.length_squared() > 0.25:
			direction = move
	if _attacking_bow:
		_shoot_step(dt, can_fire and engage)
	elif melee.phase != "idle":
		_strike(dt)
	if cover.active and melee.phase == "guard" and _stun <= 0.0:
		move = move.limit_length(speed * Rules.guard_speed("guard", Vector2.UP) * dt)
		if not mounted and melee.guarding():
			Cover.stride(_animation, move.length_squared() > 0.000001)
	elif _stun > 0.0 or _attacking_bow or melee.phase != "idle":
		move = Vector2.ZERO
	if melee.phase != "swing" or melee.progress() < Melee.COMMIT:
		face(direction, dt)
	_walk(move, dt, ground, false)
