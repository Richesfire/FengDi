extends CharacterBody3D

@onready var _guard_recoil := preload("res://action/scripts/guard_recoil.gd").new()

const Sounds := preload("res://action/scripts/sound_events.gd")
const CharacterMotion = preload("res://action/scripts/character_motion.gd")

const HitBlood = preload("res://action/scripts/hit_blood.gd")

const Melee := preload("res://action/scripts/melee_cycle.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Loadout := preload("res://action/scripts/loadout_motion.gd")
const Technique := preload("res://action/scripts/combat_technique.gd")
const Cover := preload("res://action/scripts/shot_cover.gd")
var _cover := Cover.new()
var _cover_left := 0.0
var _cover_rng := RandomNumberGenerator.new()
var melee := Melee.new()
@onready var technique := Technique.new()
var _rig := Loadout.Rig.new()
var _fists := preload("res://action/scripts/blade_trace.gd").new()
var _style := "back"
var _off := ""
var _amount := 0.0
var _rest := 0.0
var _reaction := 0.0
var _pending_counter := ""
const BlockRules = preload("res://action/scripts/block_rules.gd")

# ============================================================
# 敌人：真实持武器战斗 + 保持距离 + 随机攻击/格挡
# 只使用 enemy 自己的场景和脚本，不改玩家控制
# ============================================================

@onready var model_ap: AnimationPlayer = get_node_or_null("Model/AnimationPlayer") as AnimationPlayer
@onready var weapon_area: Area3D = get_node_or_null("Model/ren/Skeleton3D/WeaponSocket/Weapon/WeaponArea") as Area3D
@onready var weapon_hitbox: CollisionShape3D = get_node_or_null("Model/ren/Skeleton3D/WeaponSocket/Weapon/WeaponArea/WeaponHitbox") as CollisionShape3D
@onready var health_bg: Sprite3D = get_node_or_null("HealthBar/Background") as Sprite3D
@onready var health_fill: Sprite3D = get_node_or_null("HealthBar/Fill") as Sprite3D

## 演练场近战陪练使用与行囊、野战完全相同的武器表编号。
@export_range(0, 300) var proficiency := 0
@export var weapon_id := "w_greatsword_t1"
@export var shield_id := ""
@export var move_speed: float = 2.6
@export var max_health: float = 100.0
@export var attack_damage: float = 25.0
@export var attack_cooldown: float = 1.4
@export var clash_stall_time: float = 0.25
@export var block_chance: float = 0.35
@export var block_duration: float = 0.9
@export var active: bool = true
@export var revive_time: float = 5.0
@export var reaction_time: float = 0.3
@export_group("交互测试")
@export var test_force_aggro: bool = false
@export var test_no_block: bool = false
@export var test_force_attack_dir: String = ""
@export var test_block_only: bool = false
@export var test_block_dir: String = "up"
@export var test_stationary: bool = false

var health: float
var target: CharacterBody3D = null
var can_attack: bool = true
var is_blocking: bool = false
var is_attacking: bool = false
var is_dying: bool = false
@export var opponent_title := "陪练"
var _dead: bool = false


func sight_name() -> String:
	return opponent_title

var _aggro: bool = false
var _attack_dir: String = "thrust"
var _block_dir: String = "left"
var _weapon_contact: bool = false
var _think_timer: float = 0.0
var _state: String = "idle"
var _attack_distance: float = 2.9
var _hand_reach: float = 0.0
var _attack_min: float = 0.0
var _attack_max: float = 0.0
var _anim_tree: AnimationTree = null
var _move_sm: AnimationNodeStateMachinePlayback = null
var _attack_sm: AnimationNodeStateMachinePlayback = null
var _fill_full_width: float = 84.0
var _hit_stun: float = 0.0
var _spawn_position: Vector3 = Vector3.ZERO
var _spawn_rotation: Vector3 = Vector3.ZERO
var _saved_layer: int = 1
var _saved_mask: int = 1
var _clash_active: bool = false
var _attack_serial: int = 0
var _blocked_attack_serial: int = -1
var _last_resolved_player_serial: int = -1

func _ready() -> void:
	_spawn_position = global_position
	_spawn_rotation = rotation
	_saved_layer = collision_layer
	_saved_mask = collision_mask
	health = max_health
	if active:
		target = get_tree().get_first_node_in_group("player") as CharacterBody3D
	_ensure_weapon()
	_guard_recoil.setup(self, $Model/ren/Skeleton3D)
	if model_ap:
		_bind_weapon(CharacterMotion.install(model_ap))
		_hand_reach = _sample_hand_reach()
		_setup_layered_anim()
	_attack_distance = _measure_attack_distance()
	if weapon_hitbox:
		weapon_hitbox.disabled = true
	if weapon_area:
		weapon_area.damage = 0.0
		weapon_area.my_group = "enemy"
		weapon_area.area_entered.connect(_on_weapon_area_entered)
		weapon_area.area_exited.connect(_on_weapon_area_exited)
		weapon_area.swept_weapon.connect(_on_weapon_swept)
	_build_health_bar()
	if not active:
		collision_layer = 0
		collision_mask = 0
	_update_health_bar()

func _ensure_weapon() -> void:
	if weapon_area:
		return
	var skel := get_node_or_null("Model/ren/Skeleton3D") as Skeleton3D
	if skel == null:
		return
	var socket := BoneAttachment3D.new()
	socket.name = "WeaponSocket"
	socket.bone_name = "RightHand"
	socket.bone_idx = skel.find_bone("RightHand")
	socket.transform = Transform3D(
		Vector3(-0.0014129803, 0.9115014, 0.4112956),
		Vector3(0.9999472, -0.0028875656, 0.009834841),
		Vector3(0.010152221, 0.41128805, -0.9114493),
		Vector3(-0.099141605, 1.3015901, 0.1886633))
	skel.add_child(socket)
	var weapon := preload("res://action/scenes/weapon.tscn").instantiate()
	socket.add_child(weapon)
	weapon_area = weapon.get_node_or_null("WeaponArea") as Area3D
	weapon_hitbox = weapon.get_node_or_null("WeaponArea/WeaponHitbox") as CollisionShape3D

func _bind_weapon(library: AnimationLibrary) -> void:
	var skel := $Model/ren/Skeleton3D as Skeleton3D
	weapon_id = Profile.melee_choice([weapon_id])
	_off = shield_id if Profile.accepts_shield(weapon_id) and Profile.kind(shield_id) == "shield" else ""
	_style = Profile.style(weapon_id, _off != "") if weapon_id != "" else "empty"
	_amount = attack_damage * Profile.power(weapon_id) if weapon_id != "" else 8.0
	var items := [weapon_id] if weapon_id != "" else []
	if _off != "":
		items.append(_off)
	_rig.setup(skel, self)
	_rig.present(items, weapon_id, _off, "waist")
	technique.setup(self, skel)
	weapon_area.get_parent().hide()
	weapon_hitbox.shape = weapon_hitbox.shape.duplicate()
	_rig.bind_blade(weapon_id, _off, weapon_area)
	var sources := []
	if _style == "side" or _off != "":
		sources.append(Loadout.SET)
	if _style in Loadout.POLE_LIBRARIES:
		sources.append(Loadout.POLE_LIBRARIES[_style])
	elif _style == "empty":
		sources.append(Loadout.Ranged.LIB)
	for lib: AnimationLibrary in sources:
		for name_in_lib in lib.get_animation_list():
			if not library.has_animation(name_in_lib):
				library.add_animation(name_in_lib, lib.get_animation(name_in_lib))


func _clip(state: String) -> String:
	if not state.begins_with("s_"):
		return state
	var clip := Profile.clip(weapon_id, _off != "", state.trim_prefix("s_"))
	return clip if model_ap.has_animation(clip) else state


func _setup_layered_anim() -> void:
	var move_names: Array[String] = [
		"s_idle_weapon", "s_run_forward_weapon", "s_walk_forward_weapon", "s_walk_back_weapon", "s_run_back_weapon"
	]
	var attack_names: Array[String] = [
		"s_attack_left_raise", "s_attack_left_swing", "s_attack_left_recover",
		"s_attack_right_raise", "s_attack_right_swing", "s_attack_right_recover",
		"s_attack_up_raise", "s_attack_up_swing", "s_attack_up_recover",
		"s_attack_thrust_raise", "s_attack_thrust_swing", "s_attack_thrust_recover",
		"s_block_left", "s_block_right", "s_block_up", "s_block_down",
		"hit_empty"
	]
	var move_sm := _make_anim_states(move_names, 0.15)
	var attack_sm := _make_anim_states(attack_names, 0.10)
	_disable_block_auto_transitions(attack_sm)
	var root := AnimationNodeBlendTree.new()
	root.add_node("move", move_sm, Vector2(0, 0))
	root.add_node("attack", attack_sm, Vector2(240, 0))
	var blend := AnimationNodeBlend2.new()
	blend.filter_enabled = true
	blend.filters = PackedStringArray([
		"ren/Skeleton3D:Chest", "ren/Skeleton3D:Head",
		"ren/Skeleton3D:LeftHand", "ren/Skeleton3D:LeftLowerArm",
		"ren/Skeleton3D:LeftShoulder", "ren/Skeleton3D:LeftUpperArm",
		"ren/Skeleton3D:Neck", "ren/Skeleton3D:RightHand", "ren/Skeleton3D/PoleGrip",
		"ren/Skeleton3D:RightLowerArm", "ren/Skeleton3D:RightShoulder",
		"ren/Skeleton3D:RightUpperArm", "ren/Skeleton3D:Spine",
		"ren/Skeleton3D:UpperChest"
	])
	root.add_node("blend", blend, Vector2(480, 0))
	root.connect_node("blend", 0, "move")
	root.add_node("rebound", AnimationNodeTimeScale.new(), Vector2(360, 120))
	root.connect_node("rebound", 0, "attack")
	root.connect_node("blend", 1, "rebound")
	root.connect_node("output", 0, "blend")

	var tree := AnimationTree.new()
	tree.name = "LayeredAnimation"
	add_child(tree)
	tree.anim_player = tree.get_path_to(model_ap)
	var model_root: Node3D = get_node_or_null("Model") as Node3D
	if model_root:
		tree.root_node = tree.get_path_to(model_root)
	tree.tree_root = root
	tree.active = true
	_anim_tree = tree
	_move_sm = tree.get("parameters/move/playback") as AnimationNodeStateMachinePlayback
	_attack_sm = tree.get("parameters/attack/playback") as AnimationNodeStateMachinePlayback
	if _move_sm:
		_move_sm.start(&"s_idle_weapon")
	tree.set("parameters/blend/blend_amount", 0.0)

func _make_anim_states(names: Array[String], fade: float) -> AnimationNodeStateMachine:
	var sm := AnimationNodeStateMachine.new()
	for n in names:
		var node := AnimationNodeAnimation.new()
		node.animation = StringName(_clip(n))
		sm.add_node(n, node, Vector2.ZERO)
	for a in names:
		for b in names:
			if a == b:
				continue
			var trans := AnimationNodeStateMachineTransition.new()
			trans.xfade_time = fade
			trans.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
			sm.add_transition(a, b, trans)
	return sm

func _disable_block_auto_transitions(sm: AnimationNodeStateMachine) -> void:
	for i in sm.get_transition_count():
		var from_name: String = String(sm.get_transition_from(i))
		if from_name.begins_with("s_block"):
			sm.get_transition(i).advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_DISABLED

func _watch_shot(delta: float) -> bool:
	if _off.is_empty() or test_no_block or not is_instance_valid(target) or is_attacking or _clash_active \
			or (is_blocking and not _cover.active) or melee.phase not in ["idle", "guard"]:
		return false
	var distance := global_position.distance_to(target.global_position)
	_cover_left -= delta
	if distance > _attack_max + 0.45:
		var grace := _cover.notice(self, target, distance, delta, reaction_time, block_chance, _cover_rng)
		if grace > 0.0:
			_cover_left = grace
			_cover.active = true
			_aggro = true
			_block_dir = "down"
			if melee.defend(_block_dir):
				_show_phase()
	if not _cover.active:
		return false
	if _cover_left <= 0.0:
		_cover.active = false
		if melee.defend(""):
			_show_phase()
		return true
	_face_target(delta)
	var advance := not test_stationary and distance > _attack_distance
	_state = "chase" if advance else "block"
	_travel_lower("s_walk_forward_weapon" if advance else "s_idle_weapon")
	_move_state(delta, BlockRules.guard_speed("guard", Vector2.UP))
	return true


func _physics_process(delta: float) -> void:
	if not active or _dead:
		return
	_rest = maxf(0.0, _rest - delta)
	var was_busy := technique.busy()
	if technique.stance() and (not is_instance_valid(target) or not Technique.charging(target, global_basis.z)
			or global_position.distance_to(target.global_position) > 15.0):
		technique.stop()
	technique.advance(delta, global_basis.z, false, false, false)
	if was_busy:
		velocity = Vector3.DOWN * (0.2 if is_on_floor() else 1.0)
		move_and_slide()
		if not technique.busy():
			_rest = 0.26
			_play_idle()
		return
	if _hit_stun <= 0.0 and not _clash_active:
		if melee.advance(delta):
			_show_phase()
		if _rest <= 0.0 and not is_attacking:
			can_attack = true
	if is_attacking and not is_blocking:
		if _style == "empty" and _strike_live():
			_fists.punch(self, _attack_serial, _attack_dir, _rig.hand(_attack_dir == "left"), _amount)
		else:
			BlockRules.sync_strike(weapon_hitbox, weapon_area, _strike_live(), _amount)
	if test_force_aggro:
		_aggro = true
	if test_stationary:
		if target == null:
			target = get_tree().get_first_node_in_group("player") as CharacterBody3D
		if target:
			_face_target(delta)
		velocity.x = 0.0
		velocity.z = 0.0
	if _hit_stun > 0.0:
		_hit_stun = BlockRules.tick_stun(_hit_stun, delta)
		if _hit_stun > 0.0:
			if target != null:
				_move_state(delta, BlockRules.STUN_SPEED)
			var horizontal := Vector2(velocity.x, velocity.z).limit_length(move_speed * BlockRules.STUN_SPEED)
			velocity.x = horizontal.x
			velocity.z = horizontal.y
			velocity += _shove
			_shove = _shove.move_toward(Vector3.ZERO, delta * 10.0)
			velocity.y = -0.2 if is_on_floor() else velocity.y - 9.8 * delta
			move_and_slide()
			return
		_anim_tree.set("parameters/rebound/scale", 1.0)
		can_attack = true
		_play_idle()
	if test_block_only:
		if target == null:
			target = get_tree().get_first_node_in_group("player") as CharacterBody3D
		if target:
			_face_target(delta)
		is_blocking = true
		_state = "block"
		_block_dir = test_block_dir if test_block_dir != "" else "up"
		if melee.defend(_block_dir):
			_show_phase()
		_travel_lower("s_idle_weapon")
		if weapon_hitbox:
			weapon_hitbox.disabled = false
		if weapon_area:
			weapon_area.damage = 0.0
		var block_anim: String = "s_block_" + _block_dir
		if _attack_sm and String(_attack_sm.get_current_node()) != block_anim:
			_play(block_anim)
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 4.0 * delta)
		velocity.y = -0.2 if is_on_floor() else velocity.y - 9.8 * delta
		move_and_slide()
		return
	if melee.phase == "lower" or _watch_shot(delta):
		if melee.phase == "lower":
			_anim_tree.set("parameters/blend/blend_amount", 1.0 - smoothstep(0.0, 1.0, melee.progress()))
			_move_state(delta)
		velocity.y = -0.2 if is_on_floor() else velocity.y - 9.8 * delta
		move_and_slide()
		return
	# 尚未接敌时先观察近身威胁。
	if not _aggro:
		if target != null:
			var threat: bool = bool(target.get("is_charging")) or bool(target.get("is_attacking"))
			if threat:
				var to_player: Vector3 = target.global_position - global_position
				to_player.y = 0.0
				if to_player.length() <= _attack_max and _player_attack_from_front():
					_aggro = true
		if not _aggro:
			_state = "idle"
			velocity.x = move_toward(velocity.x, 0.0, move_speed * 4.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, move_speed * 4.0 * delta)
			_play_idle()
			if not is_on_floor():
				velocity.y -= 9.8 * delta
			else:
				velocity.y = -0.2
			move_and_slide()
			return
	if target == null:
		target = get_tree().get_first_node_in_group("player") as CharacterBody3D
		if target == null:
			return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist: float = to_target.length()
	_face_target(delta)
	if is_attacking and not is_blocking:
		_set_optimal_move_state(dist, true)
		_move_state(delta)
	elif not is_blocking:
		_think_timer -= delta
		if _think_timer <= 0.0:
				_think_timer = reaction_time
				_decide(dist)
		_move_state(delta)
	else:
		var threatened: bool = target != null and (bool(target.get("is_charging")) or bool(target.get("is_attacking")))
		if threatened:
			var dir: String = _block_dir_for_player()
			if dir != "" and dir != _block_dir:
				if _pending_counter != dir:
					_pending_counter = dir
					_reaction = reaction_time * 0.6
				_reaction -= delta
				if _reaction <= 0.0:
					_block_dir = dir
					melee.defend(dir)
					_show_phase()
			else:
				_pending_counter = ""
		else:
			if melee.defend(""):
				_show_phase()
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 4.0 * delta)

	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = -0.2
	move_and_slide()

func _set_optimal_move_state(dist: float, lower_only: bool = false) -> void:
	# 留 0.3 的死区，避免在最佳距离附近来回追/退
	if test_stationary:
		_state = "idle"
		if lower_only:
			_travel_lower("s_idle_weapon")
		else:
			_play_idle()
		return
	var anim: String = "s_idle_weapon"
	if dist > _attack_distance + 0.3:
		_state = "chase"
		anim = "s_run_forward_weapon"
	elif dist < _attack_distance - 0.3:
		_state = "retreat"
		anim = "s_run_back_weapon"
	else:
		_state = "idle"
	if lower_only:
		# 攻击时只切下半身，别把上身攻击层 blend 掉
		_travel_lower(anim)
	else:
		_play(anim)

func _decide(dist: float) -> void:
	if is_attacking or is_blocking:
		return
	if not test_stationary and can_attack and _try_technique(dist):
		return
	if test_stationary and (dist > _attack_max or dist < _attack_min):
		_state = "idle"
		_play_idle()
		return
	if dist > _attack_max:
		_state = "chase"
		_play("s_run_forward_weapon")
		return
	if dist < _attack_min:
		_state = "retreat"
		_play("s_run_back_weapon")
		return

	# 进入最大/最小攻击范围就出手，不等到最佳距离
	var player_attacking: bool = false
	if target and target.has_method("is_in_block_window"):
		player_attacking = bool(target.get("is_charging")) or bool(target.is_in_block_window())
	if player_attacking and not test_no_block and _player_attack_from_front() and randf() < block_chance:
		_start_block()
		return
	if can_attack:
		_state = "idle"
		_play_idle()
		_start_attack()
		return

	# 攻击冷却期间移动到最佳距离
	_set_optimal_move_state(dist)

func _try_technique(distance: float) -> bool:
	if not target or technique.cooldown > 0.0 or _hit_stun > 0.0 or _clash_active:
		return false
	var move := Technique.response(self, target, weapon_id, _off != "", global_basis.z, distance)
	if move == "plant":
		_state = "idle"
		_think_timer = 0.0
		_play_idle()
		return true
	if move == "" or not technique.begin(move, global_basis.z, weapon_id, _rig, _off != "", _amount):
		return false
	_attack_serial += 1
	can_attack = false
	_play_idle()
	return true


func _player_attack_from_front() -> bool:
	if target == null:
		return false
	var to_enemy: Vector3 = global_position - target.global_position
	to_enemy.y = 0.0
	var player_forward: Vector3 = target.combat_facing() if target.has_method("combat_facing") else target.global_transform.basis.z
	player_forward.y = 0.0
	if to_enemy.length_squared() < 0.0001 or player_forward.length_squared() < 0.0001:
		return false
	return player_forward.normalized().dot(to_enemy.normalized()) > 0.2

func _move_state(delta: float, speed_factor := 1.0) -> void:
	if test_stationary:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	if to_target.length_squared() < 0.0001:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var dir: Vector3 = to_target.normalized()
	match _state:
		"chase":
			velocity.x = dir.x * move_speed * speed_factor
			velocity.z = dir.z * move_speed * speed_factor
		"retreat":
			velocity.x = -dir.x * move_speed * speed_factor
			velocity.z = -dir.z * move_speed * speed_factor
		_:
			velocity.x = move_toward(velocity.x, 0.0, move_speed * 4.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, move_speed * 4.0 * delta)

func _face_target(delta: float) -> void:
	var dir: Vector3 = target.global_position - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	var target_yaw: float = atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 8.0 * delta)

func _start_attack() -> void:
	if _dead or _clash_active or _hit_stun > 0.0 or is_attacking or is_blocking or not can_attack or target == null:
		return
	_attack_serial += 1
	var directions := ["up", "thrust"] if Profile.thrust_only(weapon_id, _off != "") else Melee.DIRECTIONS
	_attack_dir = test_force_attack_dir if test_force_attack_dir in directions else directions.pick_random()
	melee.mastery.base = proficiency
	melee.rate = Profile.rate(weapon_id)
	melee.begin(_attack_dir, _style)
	melee.release()
	_show_phase()


func _show_phase() -> void:
	if melee.phase == "swing":
		Sounds.swing(self, melee.style, melee.direction)
	is_attacking = melee.phase in ["raise", "swing", "recover"]
	is_blocking = melee.phase == "guard"
	can_attack = false
	if melee.phase == "lower":
		_state = "lower"
		_travel_lower("s_idle_weapon")
		BlockRules.sync_strike(weapon_hitbox, weapon_area, false, 0.0)
		return
	if melee.phase == "idle":
		_rest = 0.0 if _state == "lower" else attack_cooldown
		_anim_tree.set("parameters/rebound/scale", 1.0)
		_play_idle()
		return
	_state = "attack" if is_attacking else "block"
	var clip := "s_" + melee.clip
	_anim_tree.set("parameters/rebound/scale", _anim_len(clip) / melee.duration)
	if weapon_area:
		weapon_area.attack_dir = _attack_dir
	BlockRules.sync_strike(weapon_hitbox, weapon_area, is_blocking, 0.0)
	_play(clip)


func _strike_live() -> bool:
	return is_attacking and not is_blocking and _blocked_attack_serial != _attack_serial and melee.live()

func is_in_block_window() -> bool:
	return (_style == "empty" or (weapon_hitbox != null and not weapon_hitbox.disabled)) and _strike_live()

var _rebound: Tween

func on_weapon_clash(_block_dir: String = "") -> void:
	if _clash_active or _blocked_attack_serial == _attack_serial or not is_in_block_window():
		return
	_blocked_attack_serial = _attack_serial
	_clash_active = true
	melee.reset()
	weapon_hitbox.set_deferred("disabled", true)
	_rebound = BlockRules.rebound(self, _anim_tree, _attack_sm, ^"parameters/blend/blend_amount", clash_stall_time, _finish_rebound)

func _finish_rebound() -> void:
	_anim_tree.set("parameters/rebound/scale", 1.0)
	_clash_active = false
	is_attacking = false
	can_attack = true
	_rebound = null

func _start_block() -> void:
	if _dead or _hit_stun > 0.0 or is_attacking or is_blocking:
		return
	is_blocking = true
	_state = "block"
	_travel_lower("s_idle_weapon")
	if weapon_hitbox:
		weapon_hitbox.disabled = false
	if weapon_area:
		weapon_area.damage = 0.0
	var dir: String = _block_dir_for_player()
	_block_dir = dir if dir != "" else "up"
	melee.defend(_block_dir)
	_show_phase()

func _block_dir_for_player() -> String:
	return BlockRules.counter(String(target.get("current_attack"))) if target else ""


func _find_group_ancestor(node: Node, group_name: StringName) -> Node:
	var n: Node = node
	while n:
		if n.is_in_group(group_name):
			return n
		n = n.get_parent()
	return null

func _on_weapon_swept(area: Area3D, _hit_point: Vector3, _impact_speed: float, _hit_normal: Vector3) -> void:
	if not is_attacking and not is_blocking:
		return
	var player: Node = _find_group_ancestor(area, &"player")
	if player == null:
		return
	if is_attacking:
		if _strike_live() and player.has_method("try_block_incoming"):
			var dir: String = String(player.try_block_incoming(_attack_dir, _attack_serial, self))
			if dir != "":
				on_weapon_clash(dir)
				if player.has_method("on_block_success"):
					player.on_block_success(_attack_dir, _impact_speed, _hit_normal, weapon_area)
	elif is_blocking and player.has_method("is_in_block_window") and bool(player.is_in_block_window()):
		var incoming: String = String(player.get("current_attack"))
		var serial: int = int(player.get("attack_gen"))
		var dir: String = try_block_incoming(incoming, serial)
		if dir != "":
			if player.has_method("on_weapon_clash"):
				player.on_weapon_clash(dir, weapon_area, _hit_normal, _impact_speed)

func try_block_incoming(attack_dir: String, serial: int) -> String:
	if attack_dir == "projectile" or _hit_stun > 0.0 or not is_blocking:
		return ""
	if serial == _last_resolved_player_serial:
		return ""
	if not melee.guarding() or not is_instance_valid(target) or not BlockRules.covers(attack_dir, _block_dir,
			global_basis.z, target.global_position - global_position, _off != "", _style == "empty"):
		return ""
	_last_resolved_player_serial = serial
	_guard_recoil.impact(_block_dir, weapon_area, _rig.parts.get(_off))
	return _block_dir

func _on_weapon_area_entered(area: Area3D) -> void:
	if _is_player_weapon(area):
		_weapon_contact = true
		if is_blocking and _player_in_block_window() and try_block_incoming(target.current_attack, target.attack_gen) != "":
			target.on_weapon_clash(_block_dir, weapon_area)

func _on_weapon_area_exited(area: Area3D) -> void:
	if _is_player_weapon(area):
		_weapon_contact = false

func _is_player_weapon(area: Area3D) -> bool:
	var node: Node = area
	while node:
		if node.is_in_group("player"):
			return true
		node = node.get_parent()
	return false

func _travel_lower(anim: String) -> void:
	var target := StringName(anim)
	if _move_sm and _move_sm.get_current_node() != target:
		_move_sm.travel(target)

func _play(anim: String, blend: float = 0.12) -> void:
	if _anim_tree and _move_sm and _attack_sm:
		if anim.begins_with("s_attack_") or anim.begins_with("s_block_") or anim.begins_with("s_blocked_") or anim == "hit_empty":
			if anim.begins_with("s_blocked_") or anim.ends_with("_recover"):
				_attack_sm.start(StringName(anim))
			else:
				_attack_sm.travel(StringName(anim))
			_anim_tree.set("parameters/blend/blend_amount", 1.0)
		else:
			_travel_lower(anim)
			_anim_tree.set("parameters/blend/blend_amount", 0.0)
		return
	if model_ap and model_ap.has_animation(anim):
		model_ap.play(anim, blend)

func _play_idle() -> void:
	_state = "idle"
	_play("s_idle_weapon")

func _sample_hand_reach() -> float:
	if model_ap == null or weapon_area == null:
		return 0.0
	var max_reach: float = 0.0
	var directions := ["up", "thrust"] if Profile.thrust_only(weapon_id, _off != "") else Melee.DIRECTIONS
	for dir: String in directions:
		var anim_name := _clip("s_attack_" + dir + "_swing")
		if not model_ap.has_animation(anim_name):
			continue
		var anim: Animation = model_ap.get_animation(anim_name)
		var t: float = 0.0
		while t <= anim.length:
			model_ap.play(anim_name, 0.0)
			model_ap.seek(t, true)
			var hp: Vector3 = weapon_area.global_position
			var reach: float = Vector2(hp.x - global_position.x, hp.z - global_position.z).length()
			max_reach = maxf(max_reach, reach)
			t += 0.05
	model_ap.stop()
	return max_reach

func _target_collision_radius() -> float:
	if target == null:
		return 0.3
	var r: float = 0.0
	for owner in target.get_shape_owners():
		var count: int = target.shape_owner_get_shape_count(owner)
		for i in count:
			var shape: Shape3D = target.shape_owner_get_shape(owner, i)
			if shape is CapsuleShape3D:
				r = maxf(r, (shape as CapsuleShape3D).radius)
			elif shape is SphereShape3D:
				r = maxf(r, (shape as SphereShape3D).radius)
			elif shape is CylinderShape3D:
				r = maxf(r, (shape as CylinderShape3D).radius)
			elif shape is BoxShape3D:
				var box: BoxShape3D = shape as BoxShape3D
				r = maxf(r, Vector2(box.size.x, box.size.z).length() * 0.5)
	if r <= 0.0:
		return 0.3
	return r

func _measure_attack_distance() -> float:
	# 剑刃碰撞体近端/远端到手的距离，再加上目标碰撞半径
	var near: float = 0.0
	var far: float = 2.9
	if weapon_hitbox and weapon_hitbox.shape is BoxShape3D:
		var box: BoxShape3D = weapon_hitbox.shape as BoxShape3D
		near = maxf(weapon_hitbox.position.z - box.size.z * 0.5, 0.0)
		far = weapon_hitbox.position.z + box.size.z * 0.5
	elif weapon_hitbox and weapon_hitbox.shape is CapsuleShape3D:
		var cap: CapsuleShape3D = weapon_hitbox.shape as CapsuleShape3D
		near = maxf(weapon_hitbox.position.z - cap.height * 0.5, 0.0)
		far = weapon_hitbox.position.z + cap.height * 0.5
	var target_radius: float = _target_collision_radius()
	_attack_min = _hand_reach + near + target_radius
	_attack_max = _hand_reach + far + target_radius
	# 剑刃中段在“手离身体最远”的挥击帧接触目标
	var blade_mid: float = (near + far) * 0.5
	return clampf(_hand_reach + blade_mid + target_radius, _attack_min, _attack_max)

func _anim_len(anim: String) -> float:
	anim = _clip(anim)
	if model_ap and model_ap.has_animation(anim):
		return maxf(model_ap.get_animation(anim).length, 0.05)
	return 0.45

func _build_health_bar() -> void:
	var img: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	if health_bg:
		health_bg.texture = tex
	if health_fill:
		health_fill.texture = tex
		_fill_full_width = health_fill.scale.x

func _update_health_bar() -> void:
	if health_fill == null or health_bg == null:
		return
	var ratio: float = clampf(health / max_health, 0.0, 1.0)
	health_fill.scale.x = _fill_full_width * ratio
	health_fill.position.x = -0.42 + 0.42 * ratio
	var show: bool = active and not _dead
	health_bg.visible = show
	health_fill.visible = show

func _player_in_block_window() -> bool:
	if target and target.has_method("is_in_block_window"):
		return bool(target.is_in_block_window())
	return false

var _shove := Vector3.ZERO


func stagger(direction: Vector3, kick: bool) -> void:
	if health <= 0.0:
		return
	_hit_stun = maxf(_hit_stun, 0.59 if kick else 0.49)
	_shove = direction * (3.2 if kick else 2.4)


func projectile_shield() -> MeshInstance3D:
	if _off == "" or not is_blocking or not melee.guarding() or _hit_stun > 0.0 or _dead:
		return null
	return _rig.parts.get(_off)


func on_projectile_block(shield_mesh: MeshInstance3D, point: Vector3) -> void:
	Sounds.at(self, "shield", 0.0, point)
	_guard_recoil.impact(melee.guard, weapon_area, shield_mesh, point)


func take_damage(amount: float, _attack_dir_from_attacker: String = "", source: Node = null) -> void:
	if _dead or amount <= 0.0:
		return
	_aggro = true
	if target == null:
		target = get_tree().get_first_node_in_group("player") as CharacterBody3D
	if source and source.is_in_group("player") and _attack_dir_from_attacker != "projectile":
		var serial := int(source.get("attack_gen"))
		if serial == _last_resolved_player_serial:
			return
		if source.is_in_block_window() and try_block_incoming(_attack_dir_from_attacker, serial) != "":
			source.on_weapon_clash(_block_dir, weapon_area)
			return
		if amount > 0.0:
			_last_resolved_player_serial = serial
			if source.has_method("on_melee_hit"):
				source.on_melee_hit()
	if _clash_active:
		_rebound.kill()
		_finish_rebound()
	_guard_recoil.cancel()
	_cover.interrupt()
	_cover_left = 0.0
	technique.stop(true)
	melee.reset()
	_rest = 0.0
	var before := health
	health = maxf(health - amount, 0.0)
	Sounds.hit(self, source, _attack_dir_from_attacker, false)
	if source and source.is_in_group("player") and source.has_method("report_strike"):
		source.report_strike(sight_name(),before-health,health<=0.0,source.get("blunt")==true)
	HitBlood.burst(self, source, amount)
	_update_health_bar()
	if health <= 0.0:
		_die()
		return
	is_attacking = false
	is_blocking = false
	can_attack = false
	if weapon_hitbox:
		weapon_hitbox.set_deferred("disabled", true)
	if weapon_area:
		weapon_area.damage = 0.0
	_hit_stun = BlockRules.HIT_STUN
	CharacterMotion.capture(model_ap, $Model/ren/Skeleton3D, &"hit_empty")
	_anim_tree.set("parameters/rebound/scale", _anim_len("hit_empty") / BlockRules.HIT_STUN)
	_attack_sm.start(&"hit_empty")
	_anim_tree.set("parameters/blend/blend_amount", 1.0)

func _die() -> void:
	if _dead:
		return
	_dead = true
	is_dying = true
	is_attacking = false
	is_blocking = false
	can_attack = false
	if weapon_hitbox:
		weapon_hitbox.set_deferred("disabled", true)
	if weapon_area:
		weapon_area.set_deferred("monitoring", false)
	_update_health_bar()
	if _anim_tree:
		_anim_tree.set("parameters/rebound/scale", 1.0)
		_anim_tree.active = false
	if model_ap:
		model_ap.play("death")
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	await get_tree().create_timer(revive_time).timeout
	_revive()

func _revive() -> void:
	if not active:
		return
	_dead = false
	_aggro = false
	is_dying = false
	health = max_health
	global_position = _spawn_position
	rotation = _spawn_rotation
	collision_layer = _saved_layer
	collision_mask = _saved_mask
	can_attack = true
	is_attacking = false
	is_blocking = false
	_hit_stun = 0.0
	_weapon_contact = false
	if weapon_hitbox:
		weapon_hitbox.disabled = true
	if weapon_area:
		weapon_area.monitoring = true
	set_physics_process(true)
	if _anim_tree:
		_anim_tree.active = true
	if _move_sm:
		_move_sm.start(&"s_idle_weapon")
	_update_health_bar()
	_play_idle()
	target = get_tree().get_first_node_in_group("player") as CharacterBody3D

func is_dead() -> bool:
	return _dead
