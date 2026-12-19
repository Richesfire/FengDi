extends CharacterBody3D
## 临时上阵的角色。普通兵没有永久身份；武器、甲胄和动作都来自正式角色库。
const Character := preload("res://action/assets/models/character.glb")
const Horse := preload("res://action/assets/models/horse.glb")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Motion := preload("res://action/scripts/loadout_motion.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const SkinTools := preload("res://action/scripts/actor_skin.gd")
const Blood := preload("res://action/scripts/hit_blood.gd")
const DIRECTIONS := ["left", "right", "up", "thrust"]
const CONTACT := 10.0
const BOW_MIN := 5.5
const BOW_RANGE := 46.0
signal downed(actor)
signal challenged(actor)
signal released(actor, victim)
var company := ""
var unit := ""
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
var _last_player := -1
var _animation: AnimationPlayer
var _model: Node3D
var _horse: Node3D
var _gait: AnimationPlayer
var _rig := Rig.new()
var _prefix := "dsj_"
var _weapon := "w_sword_t1"
var _shield := ""
var _rng := RandomNumberGenerator.new()
var _cool := 0.0
var _stun := 0.0
var _swing := 0.0
var _hit := false
var _shot := false
var _guard := 0.0
var _victim: CharacterBody3D
var _mark: Label3D
var _body: CollisionShape3D
var _order := ""
var _last_y := -INF
var _refresh := 0.0
var heading := Vector2.DOWN
var focus: CharacterBody3D
var think := 0.0
var line := -1
var stance := 0
var arrows := 30
var blunt := false
var knocked_out := false
static var _ridden := {}


func setup(team: String, id: String, serial: int, spec: Dictionary, enemy: bool, individual := false) -> void:
	company = team
	unit = id
	slot = serial
	key = "%s:%s:%d" % [team, id, serial]
	hero = individual
	rank = int(spec.get("tier", 3))
	division = int(spec.get("division",1))
	archer = division in [2,4]
	horseman = division in [3,4]
	_rng.seed = hash(key)
	_prefix = "fd_pole_" if not archer and ("矛" in str(spec.get("name")) or "戈" in str(spec.get("name")) or (not hero and slot % 3 == 1)) else "dsj_"
	if _prefix == "fd_pole_":
		_weapon = "w_spear_t1"
	_shield = "w_shield_t1" if rank > 1 and not archer else ""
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
	_animation.add_animation_library(&"extra", Motion.Ranged.LIB)
	_animation.add_animation_library(&"refined", Motion.CharacterMotion.REFINED)
	var gear := {"身":"qin_body_t%d" % clampi(rank,1,5), "腿":"qin_boot_t1"}
	if rank >= 3:
		gear["头"] = "qin_head_t2"
	Outfit.apply(_model, gear, false)
	_rig.setup(_model.get_node("ren/Skeleton3D"))
	_equip(archer)
	_mark = Label3D.new()
	add_child(_mark)
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.fixed_size = true
	_mark.pixel_size = 0.00088
	_mark.font_size = 29
	_mark.outline_size = 7
	_mark.hide()
	set_hostility(enemy)
	set_mounted(horseman)
	_play("idle_weapon")
	_animation.seek(_rng.randf_range(0.05,0.9),true)


func set_hostility(enemy: bool) -> void:
	hostile = enemy
	if enemy and not is_in_group("enemy"):
		add_to_group("enemy")
	elif not enemy and is_in_group("enemy"):
		remove_from_group("enemy")
	_mark.modulate = Color("ff916e") if enemy else Color("9cdcc3")


func _equip(use_bow: bool) -> void:
	var items := [_weapon]
	if not _shield.is_empty():
		items.append(_shield)
	if archer:
		items.append_array(["w_bow_t1", "w_arrow_t1"])
	_rig.present(items, "w_bow_t1" if use_bow else _weapon, _shield, "back")
	_order = "bow" if use_bow else "melee"


func set_mounted(value: bool) -> void:
	if not horseman:
		value = false
	if value and not _horse:
		_horse = Horse.instantiate()
		add_child(_horse)
		_gait = _horse.get_node("AnimationPlayer")
		SkinTools.configure_horse(_horse.get_node("ma/Skeleton3D"))
		var lib := AnimationLibrary.new()
		for clip: StringName in [&"idle",&"walk",&"trot",&"gallop"]:
			var anim := _gait.get_animation(clip).duplicate() as Animation
			anim.loop_mode = Animation.LOOP_LINEAR
			lib.add_animation(clip,anim)
		_gait.remove_animation_library(&"")
		_gait.add_animation_library(&"",lib)
		_gait.play(&"idle")
		_animation.add_animation_library(&"mounted", AnimationLibrary.new())
	mounted = value
	_mark.position.y = 2.55 if mounted else 2.0
	_body.shape.height = 2.24 if mounted else 1.74
	_body.position.y = _body.shape.height * 0.5
	speed = 6.8 if value else 3.65
	if _horse:
		_horse.visible = value
		_gait.active = value
	_model.position.x = 0.49 if value else 0.0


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


func _play(motion: String, fade := 0.13) -> void:
	var clip := ("pole/" if _prefix == "fd_pole_" else "sword/") + _prefix + motion
	if motion == "death":
		clip = "refined/death"
	elif motion.begins_with("bow_"):
		clip = "extra/fd_" + motion
	elif _order == "bow" and motion == "idle_weapon":
		clip = "extra/fd_bow_idle_weapon"
	if not _animation.has_animation(clip):
		return
	if mounted and motion != "death":
		clip = _on_horse(clip)
	if _animation.current_animation != clip:
		_animation.play(clip,fade)


func is_dead() -> bool:
	return health <= 0.0


func is_in_block_window() -> bool:
	return _swing > 0.1 and _swing <= 0.73 and not is_dead()


func on_weapon_clash(_direction := "") -> void:
	_swing = 0.0
	_stun = 0.38
	_cool = 0.8
	_play("idle_weapon")


func take_damage(amount: float, direction := "", source: Node = null) -> void:
	if is_dead() or amount <= 0.0:
		return
	if not in_battle and hostile:
		challenged.emit(self)
	if not in_battle:
		return
	var from_player := source != null and source.is_in_group("player")
	if not hostile and (from_player or source == null):
		return
	if from_player:
		var serial := int(source.get("attack_gen"))
		if serial == _last_player:
			return
		_last_player = serial
		if source.has_method("on_melee_hit"):
			source.on_melee_hit()
	var front := true
	if source is Node3D:
		var to_attacker: Vector3 = source.global_position - global_position
		front = Vector2(to_attacker.x,to_attacker.z).dot(heading) > 0
	if _guard > 0.0 and front and direction != "":
		if from_player:
			source.on_weapon_clash(direction,weapon_area)
		_guard = 0.0
		_cool = 0.35
		return
	health = maxf(0.0,health - amount * (1.0 - minf(0.32,(rank-1) * 0.05)))
	if from_player:
		Blood.burst(self,source,amount)
	_stun = minf(0.37, 0.14 + amount * 0.003)
	_swing = 0.0
	if is_dead():
		knocked_out = hostile and source is CharacterBody3D and source.get("blunt") == true
		_mark.hide()
		if is_in_group("enemy"):
			remove_from_group("enemy")
		collision_layer = 0
		_body.set_deferred("disabled", true)
		if mounted:
			set_mounted(false)
		_play("death",0.08)
		downed.emit(self)
	else:
		_play("idle_weapon",0.08)


func _sight(other: CharacterBody3D) -> bool:
	var start := global_position + Vector3.UP * (1.84 if mounted else 1.28)
	var finish := other.global_position + Vector3.UP * 1.05
	var q := PhysicsRayQueryParameters3D.create(start, finish, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider == other


func _attack(other: CharacterBody3D, shot: bool) -> void:
	_victim = other
	_shot = shot
	_attack_serial += 1
	_attack_dir = "up" if shot else DIRECTIONS[_rng.randi_range(2 if _prefix == "fd_pole_" else 0,3)]
	_swing = 1.38 if shot else 1.02
	_hit = false
	_cool = _swing + _rng.randf_range(0.28,0.92)
	if shot != (_order == "bow"):
		_equip(shot)
	_play("bow_ready" if shot else "attack_%s_raise" % _attack_dir,0.07)


func _strike(delta: float) -> void:
	var before := _swing
	_swing = maxf(0.0,_swing - delta)
	var contact := 0.52 if _shot else 0.51
	if before > 0.83 and _swing <= 0.83:
		_play("bow_hold" if _shot else "attack_%s_swing" % _attack_dir,0.045)
	if not _hit and _swing <= contact:
		_hit = true
		if _shot:
			_play("bow_release",0.04)
		if is_instance_valid(_victim) and _sight(_victim):
			var d := _victim.global_position - global_position
			if _shot:
				arrows -= 1
				released.emit(self,_victim)
			elif d.length() <= reach() + 0.45 and Vector2(d.x,d.z).normalized().dot(heading) > 0.2:
				var impact := (9.0 + rank * 3.0 + (3.0 if mounted else 0.0)) * (0.78 if blunt else 1.0)
				_victim.take_damage(impact,_attack_dir,self)
	if before > 0.26 and _swing <= 0.26:
		_play("bow_recover" if _shot else "attack_%s_recover" % _attack_dir,0.055)


func reach() -> float:
	return (2.42 if _prefix == "fd_pole_" else 1.82) + (0.32 if mounted else 0.0)


func point() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func face(dir: Vector2, dt: float) -> void:
	if dir.length_squared() > 0.0001:
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.y), minf(1.0, dt * 11.0))
		heading = Vector2(sin(rotation.y), cos(rotation.y))


func _walk(move: Vector2, dt: float, ground: Callable, passive: bool) -> void:
	var n := move.length()
	if n > 0.06:
		var step := move.limit_length(speed * dt)
		if passive:
			global_position += Vector3(step.x,0,step.y)
		else:
			var contact := move_and_collide(Vector3(step.x,0,step.y), false, 0.002)
			if contact and contact.get_remainder().length_squared() > 0.0001:
				move_and_collide(contact.get_remainder().slide(contact.get_normal()),false,0.002)
	_refresh -= dt
	if _refresh <= 0.0 or not is_finite(_last_y) or n > 0.06:
		_last_y = ground.call(global_position.x,global_position.z)
		_refresh = 0.4
	if is_finite(_last_y):
		global_position.y = _last_y
	if _horse and mounted:
		var gait := "trot" if n > 0.06 else "idle"
		if _gait.current_animation != gait:
			_gait.play(gait,0.2)
	if _swing <= 0.0 and _guard <= 0.0:
		_play("run_forward_weapon" if n > 0.06 else "idle_weapon")


func march_to(destination: Vector2, dir: Vector2, dt: float, ground: Callable) -> void:
	face(dir, dt)
	_walk(destination - point(),dt,ground,true)


func _can_shoot(distance: float) -> bool:
	return archer and arrows > 0 and distance > BOW_MIN and distance < BOW_RANGE


## 以实际士兵的位置和视线接敌。追击中的弓手可以先射，避战者被追上也要还击。
func can_engage(other: CharacterBody3D, pursuing: bool) -> bool:
	if not hostile or in_battle or is_dead():
		return false
	var distance := global_position.distance_to(other.global_position)
	return (distance <= CONTACT or (pursuing and _can_shoot(distance))) and _sight(other)


func step(dt: float, aim: Vector2, other: CharacterBody3D, can_fire: bool, engage: bool, ground: Callable) -> void:
	if is_dead():
		return
	_cool -= dt
	_stun -= dt
	_guard -= dt
	var move := aim - point()
	var direction := move
	if is_instance_valid(other):
		var away := other.global_position - global_position
		direction = Vector2(away.x, away.z)
		var dist := direction.length()
		var release := can_fire and _can_shoot(dist)
		if engage and (dist <= reach() or release):
			move = Vector2.ZERO
			if _cool <= 0.0 and _stun <= 0.0 and _swing <= 0.0 and _guard <= 0.0 and _sight(other):
				if not release and _shield != "" and _rng.randf() < 0.18:
					_guard = 0.52
					_cool = 0.62
					_play("block_up", 0.08)
				else:
					_attack(other, release)
		elif dist > 8.0 and move.length_squared() > 0.25:
			direction = move
	if _swing > 0.0:
		_strike(dt)
	if _swing > 0.0 or _stun > 0.0 or _guard > 0.0:
		move = Vector2.ZERO
	if _swing < 0.01 or not _hit:
		face(direction,dt)
	_walk(move,dt,ground,false)


func badge(text: String, show_it: bool, color: Color) -> void:
	_mark.visible = show_it and not is_dead()
	if _mark.visible:
		_mark.text = text
		_mark.modulate = color
