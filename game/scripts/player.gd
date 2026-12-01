extends CharacterBody3D
## 角色：真实人物模型（来自动作原型）+ 第三人称相机 + 灵魂观察模式 + 骑马。
## 战斗（攻击/格挡/受伤）暂未接；动作原型的完整战斗在 game/action/scripts/player.gd。

var cam: Camera3D
var terrain: Node3D
var map_open := false
var look_locked := false   # 选 TAB 轮盘时锁视角

var yaw := 0.0
var pitch := -0.2
var _cam_dist := 6.0
var soul := false
var soul_pos := Vector3.ZERO
var soul_yaw := 0.0
var soul_pitch := 0.0

## 人物/马（动作原型的资产）
var model: Node3D
var _anim: AnimationPlayer
var _anim_state := ""
var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _attack_t := 0.0
var _attack_i := 0
var _blocking := false
var _enemy: Node3D
var _enemies: Array = []
var _enemy_cd := {}
var _weapon_hitbox: CollisionShape3D
var _swing_len := 0.0
var _restore_tree := false
var _mount_side := "right"
var mouse_move_delta := Vector2.ZERO
var _last_mouse_relative := Vector2.ZERO
var debug_walk := false

## —— 动作原型敌人 AI 期待的角色接口 ——
var is_charging := false
var is_attacking := false
var is_walking := false
var hp := 100.0
var max_hp := 100.0
var block_window := 0.0
var block_dir := "up"
var attack_dir := "left"
var _hit_stun := 0.0
var _dead := false
var _dead_t := 0.0
const BLOCK_WINDOW := 0.23        # 14 帧 @60fps
const STUN_TIME := 0.35
var attack_gen := 0
var _riding := false
var _horse: Node3D
var _horse_anim: AnimationPlayer
var _model_yaw := 0.0

const SPEED := 9.0
const RIDE_SPEED := 22.0      # 保留：向后兼容旧调用
const RIDE_WALK := 4.0
const RIDE_TROT := 9.0
const RIDE_CANTER := 15.0
const RIDE_GALLOP := 22.0
const RIDE_TURN := 1.8
const SOUL_SPEED := 150.0
const GRAVITY := 25.0


func setup(t: Node3D) -> void:
	terrain = t
	if not is_in_group("player"):
		add_to_group("player")
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	col.shape = cap
	col.position.y = 0.9
	add_child(col)

	# 整棵动作原型的 player.tscn 当骨架（模型 + AnimationTree 在同一子场景，路径天然有效）
	var ms: PackedScene = load("res://action/scenes/player.tscn")
	if ms != null:
		model = ms.instantiate()
		model.set_script(null)
		_strip_physics(model)
		_strip_groups(model)
		add_child(model)
		_anim = _find_anim_with_clips(model)
		_tree = _find_tree(model)
		if _tree != null:
			_tree.active = true
			_playback = _tree.get("parameters/move_state/playback")
		_tint_model(model, Color(0.66, 0.56, 0.46), 0.86)
		_weapon_hitbox = model.find_child("WeaponHitbox", true, false) as CollisionShape3D
		if _weapon_hitbox != null:
			_weapon_hitbox.disabled = true

	else:
		# 兜底：没有动作资产时退回胶囊
		var body := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.4
		cm.height = 1.8
		body.mesh = cm
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.88, 0.88, 0.90)
		body.material_override = bm
		body.position.y = 0.9
		add_child(body)

	cam = Camera3D.new()
	cam.far = 200000.0
	add_child(cam)
	cam.current = true

	global_position = Vector3(0, terrain.height_xyz(0, 0) + 3.0, 0)
	soul_pos = global_position + Vector3(0, 30, 30)


## glb 里没有材质（全白），给一个中性色，避免像石膏像
func _tint_model(n: Node, col: Color, rough: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	_apply_mat(n, mat)


func _apply_mat(n: Node, mat: Material) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				mi.set_surface_override_material(s, mat)
	for c in n.get_children():
		_apply_mat(c, mat)


## 清掉子树里的 group（"player" 会让敌人 AI 认错目标）
func _strip_groups(n: Node) -> void:
	for g in n.get_groups():
		n.remove_from_group(g)
	for c in n.get_children():
		_strip_groups(c)


## 去掉子节点上的碰撞体（马的 CollisionShape 会把玩家顶起来）；
## 但**武器子树要放行** —— WeaponArea/WeaponHitbox 是挥击判定用的
func _strip_physics(n: Node) -> void:
	var path := str(n.get_path()) if n.is_inside_tree() else str(n.name)
	if "Weapon" in path or String(n.name).begins_with("Weapon"):
		return
	if n is CollisionShape3D or n is CollisionPolygon3D or n is Area3D:
		n.queue_free()
		return
	if n is CharacterBody3D or n is RigidBody3D or n is StaticBody3D:
		n.collision_layer = 0
		n.collision_mask = 0
	for c in n.get_children():
		_strip_physics(c)


## 找到真正带动画的 AnimationPlayer（动作骨架里有空的同名节点）
func _find_anim_with_clips(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		var ap := n as AnimationPlayer
		if ap.get_animation_list().size() > 0:
			return ap
	for c in n.get_children():
		var r := _find_anim_with_clips(c)
		if r != null:
			return r
	return null


func _find_tree(n: Node) -> AnimationTree:
	if n is AnimationTree:
		return n as AnimationTree
	for c in n.get_children():
		var r := _find_tree(c)
		if r != null:
			return r
	return null


## 走状态机（移动）
func _travel(state: String) -> void:
	if _playback != null and _anim_state != state:
		_anim_state = state
		_playback.travel(state)


## 直接播一格动作（攻击/格挡），靠 body_blend 混上下半身
func _play_once(clip: String, upper: bool) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	# AnimationTree 每帧覆写骨骼 → 播单次动作时必须先让它停手，否则动作根本不显示
	if _tree != null:
		_tree.active = false
	_anim.stop()
	_anim.play(clip, 0.08)
	_restore_tree = true


## 敌人 AI 会查"现在能不能被格挡"
func is_in_block_window() -> bool:
	return _blocking and block_window > 0.0


func take_hit(dmg: float, dir: String = "") -> void:
	if _dead:
		return
	var blocked := _blocking and block_window > 0.0 and (dir == "" or dir == block_dir)
	if blocked:
		dmg *= 0.15
		_play_once("s_block_%s" % block_dir, true)
		print("[战斗] 格挡成功(", block_dir, ") 伤害 ", dmg)
	else:
		_hit_stun = STUN_TIME
		_play_once("hit_empty", true)
	hp = maxf(hp - dmg, 0.0)
	print("[战斗] 玩家受击 ", dmg, " 剩余=", hp)
	if hp <= 0.0:
		_die()


func _die() -> void:
	_dead = true
	_dead_t = 3.0
	is_attacking = false
	_play_once("death", false)
	print("[战斗] 玩家死亡，3 秒后重生")


func respawn_full() -> void:
	_dead = false
	hp = max_hp
	_hit_stun = 0.0
	if terrain != null:
		global_position = Vector3(global_position.x,
			terrain.height_xyz(global_position.x, global_position.z, 6.0), global_position.z)
	if _tree != null:
		_tree.active = true
		_restore_tree = false
	_anim_state = ""
	_travel("idle_empty")
	print("[战斗] 重生")


## 鼠标位移 → 四方向（|x|>|y| 取左右，否则下刺/上劈）
func _judge_mouse_dir(motion: Vector2) -> String:
	var ax := absf(motion.x)
	var ay := absf(motion.y)
	if ax > ay:
		return "right" if motion.x > 0.0 else "left"
	return "thrust" if motion.y > 0.0 else "up"


func attack() -> void:
	if _dead or _hit_stun > 0.0 or _attack_t > 0.0:
		return
	if _riding:
		# 骑乘攻击：马保持步态，人物上半身挥砍（整体播攻击，位置由骑乘逻辑管）
		attack_dir = String(_attack_dirs[_attack_i % _attack_dirs.size()])
		var rclip := "s_attack_%s_swing" % attack_dir
		_attack_i += 1
		attack_gen += 1
		_hit_done = false
		_hit_ids.clear()
		is_attacking = true
		_play_once(rclip, true)
		print("[战斗] 骑乘攻击 ", attack_dir)
		return
	# 方向：鼠标动过（>2 px）才改，否则保持上一次
	if mouse_move_delta.length() > 2.0:
		attack_dir = _judge_mouse_dir(mouse_move_delta)
	mouse_move_delta = Vector2.ZERO
	var raise_clip := "s_attack_%s_raise" % attack_dir
	var swing_clip := "s_attack_%s_swing" % attack_dir
	_attack_i += 1
	attack_gen += 1
	_hit_done = false
	_hit_ids.clear()
	is_attacking = true
	# 原版节奏：先举剑，再挥砍
	_play_once(raise_clip, true)
	var raise_len: float = 0.25
	if _anim != null and _anim.has_animation(raise_clip):
		raise_len = _anim.get_animation(raise_clip).length
	await get_tree().create_timer(raise_len * 0.9).timeout
	if not is_inside_tree():
		return
	_play_once(swing_clip, true)
	var clip := swing_clip
	if _anim != null:
		_swing_len = _anim.get_animation(clip).length
		_attack_t = _swing_len
	print("[战斗] ", clip)


## 挥击窗口内主动查命中（比依赖 body_entered 可靠：Area 从 disabled→enabled 时不保证重发信号）
var _hit_queries := 0
var _prev_hitbox_xf := Transform3D()
var _has_prev_hitbox := false
var _hit_ids := {}
const _attack_dirs := ["left", "right", "thrust", "up"]
var _hit_done := false

## 记录上一帧的武器 transform（disabled 期间也要更新，否则开窗口第一帧会插出一条超长扫掠）
## 敌人贴地（动作原型的 AI 假设平地；这里用采样兜住，避免掉进地形/悬空）
func _ground_enemies() -> void:
	if terrain == null:
		return
	for e in _enemies:
		if e == null or not is_instance_valid(e):
			continue
		var node := e as Node3D
		if node == null:
			continue
		var gh: float = terrain.height_xyz(node.global_position.x, node.global_position.z, 6.0)
		if node.global_position.y < gh - 0.05:
			node.global_position.y = gh
		# 近身就出手（1.6 s 一次）
		var eid := node.get_instance_id()
		var cd: float = _enemy_cd.get(eid, 0.0)
		cd = maxf(cd - 1.0 / 60.0, 0.0)
		_enemy_cd[eid] = cd
		if cd <= 0.0 and global_position.distance_to(node.global_position) < 2.4 and not _dead:
			_enemy_cd[eid] = 1.6
			var dirs := ["left", "right", "thrust", "up"]
			take_hit(10.0, dirs[randi() % dirs.size()])


func _tick_combat(delta: float) -> void:
	if block_window > 0.0:
		block_window = maxf(block_window - delta, 0.0)
	if _hit_stun > 0.0:
		_hit_stun = maxf(_hit_stun - delta, 0.0)
	if _dead:
		_dead_t -= delta
		if _dead_t <= 0.0:
			respawn_full()


func _update_hitbox_prev() -> void:
	if _weapon_hitbox == null:
		return
	var cur := _weapon_hitbox.global_transform
	if not _has_prev_hitbox:
		_prev_hitbox_xf = cur
		_has_prev_hitbox = true
		return
	if _weapon_hitbox.disabled:
		_prev_hitbox_xf = cur
		return
	_sweep_hitbox(_prev_hitbox_xf, cur)
	_prev_hitbox_xf = cur


## 武器扫掠：打人（bodies）与架刀（weapon area）是两条独立查询
func _sweep_hitbox(from_xf: Transform3D, to_xf: Transform3D) -> void:
	if _weapon_hitbox == null or _weapon_hitbox.shape == null:
		return
	var space := get_world_3d().direct_space_state
	# 步数按刀尖位移自适应（上限 24 步，防止快挥漏检）
	var moved := from_xf.origin.distance_to(to_xf.origin)
	var steps := clampi(int(ceil(moved / 0.12)), 1, 24)
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var xf := from_xf.interpolate_with(to_xf, t)
		# —— 打人 ——
		var pb := PhysicsShapeQueryParameters3D.new()
		pb.shape = _weapon_hitbox.shape
		pb.transform = xf
		pb.collide_with_areas = false
		pb.collide_with_bodies = true
		pb.collision_mask = 1
		pb.exclude = [get_rid()]
		for hit in space.intersect_shape(pb, 8):
			var b: Node = hit.get("collider") as Node
			if b == null or b == self or b.is_in_group("player"):
				continue
			if not b.has_method("take_damage"):
				continue
			var eid := b.get_instance_id()
			if _hit_ids.has(eid):
				continue
			_hit_ids[eid] = true
			b.call("take_damage", 22.0, _attack_dirs[_attack_i % _attack_dirs.size()])
			print("[战斗] 命中 ", b.name, " 剩余=", b.get("health"))
		# —— 架刀：只认 is_weapon() 的 Area3D ——
		var pa := PhysicsShapeQueryParameters3D.new()
		pa.shape = _weapon_hitbox.shape
		pa.transform = xf
		pa.collide_with_areas = true
		pa.collide_with_bodies = false
		pa.collision_mask = 1
		pa.exclude = [get_rid()]
		for hit2 in space.intersect_shape(pa, 8):
			var a: Node = hit2.get("collider") as Node
			if a == null or a == _weapon_hitbox:
				continue
			if a != null and (a == self or self.is_ancestor_of(a)):
				continue
			if a.has_method("is_weapon") and bool(a.call("is_weapon")):
				print("[战斗] 架刀碰撞 ", a.name)
				break


## 兜底：骨骼异常时用"沿正前方胶囊"（原 a928388/b3d5535 的做法）
func _try_hit() -> void:
	if _enemy == null:
		return
	_hit_queries += 1
	var fwd := Basis(Vector3.UP, yaw) * Vector3(0, 0, -1)
	var center := global_position + Vector3(0, 1.05, 0) + fwd * 0.85
	var params := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.7
	params.shape = cap
	var basis := Basis(Vector3.UP, yaw).rotated(Vector3.RIGHT, PI * 0.5)
	params.transform = Transform3D(basis, center)
	params.collide_with_areas = false
	params.collide_with_bodies = true
	params.collision_mask = 1
	params.exclude = [get_rid()]
	var space := get_world_3d().direct_space_state
	for hit in space.intersect_shape(params, 8):
		var b: Node = hit.get("collider") as Node
		if b == null or b == self or b.is_in_group("player"):
			continue
		if b.has_method("take_damage"):
			var eid := b.get_instance_id()
			if _hit_ids.has(eid):
				continue
			_hit_ids[eid] = true
			_hit_done = true
			b.call("take_damage", 22.0, _attack_dirs[_attack_i % _attack_dirs.size()])
			print("[战斗] 命中 ", b.name, " 剩余=", b.get("health"))


func set_block(on: bool, dir: String = "up") -> void:
	if on == _blocking:
		return
	_blocking = on
	block_dir = dir
	block_window = BLOCK_WINDOW if on else 0.0
	if on:
		_play_once("s_block_%s" % dir, true)
	else:
		if _restore_tree and _tree != null:
			_tree.active = true
			_restore_tree = false
		_anim_state = ""
		_travel("idle_empty")


## 测试用：身边召一个敌人（动作原型的 enemy.tscn，自带 AI）
func spawn_enemy() -> void:
	if _enemies.size() >= 6:
		return
	var ps: PackedScene = load("res://action/scenes/enemy.tscn")
	if ps == null:
		print("[战斗] 敌人场景加载失败")
		return
	_enemy = ps.instantiate()
	get_parent().add_child(_enemy)
	if not _enemies.has(_enemy):
		_enemies.append(_enemy)
	# 正前方 1.2 m（前 = -Z；刀刃有效触及约 1.4 m，敌人胶囊表面约 0.95 m）
	var ang := float(_enemies.size() - 1) * 0.25 - 0.125
	var off := Basis(Vector3.UP, yaw) * Vector3(sin(ang) * 1.2, 0, -cos(ang) * 1.2)
	_enemy.global_position = global_position + off
	print("[战斗] 召唤敌人，血量=", _enemy.get("health"))


func _find_anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var r := _find_anim(c)
		if r != null:
			return r
	return null


func _play_anim(name: String, speed: float = 1.0) -> void:
	if _anim == null or _anim_state == name:
		return
	if not _anim.has_animation(name):
		return
	_anim_state = name
	_anim.play(name, 0.18, speed)


## 骑乘一帧：四档步态 + 贴地采样 + 原地转向
func _ride_step(dir: Vector3, b: Basis, delta: float) -> void:
	var forward := -dir.z          # W 为 +1
	var turn := -dir.x             # A 左 / D 右
	# 原地转向（没给前后输入时）
	if absf(forward) < 0.01 and absf(turn) > 0.01:
		yaw += turn * RIDE_TURN * delta
		if _horse != null:
			_horse.rotation.y = yaw
		_ride_anim("turn_left" if turn > 0.0 else "turn_right")
		_ride_place()
		return
	var spd := 0.0
	if forward > 0.01:
		spd = RIDE_GALLOP if Input.is_action_pressed("sprint") else RIDE_TROT
	elif forward < -0.01:
		spd = RIDE_WALK * -1.0
	var v := b * Vector3(0.0, 0.0, -1.0) * spd
	var next := global_position + v * delta
	# 贴地：用 terrain.height_xyz 采样（spacing 传 6 m，近场精度）
	var gh := next.y
	if terrain != null:
		gh = terrain.height_xyz(next.x, next.z, 6.0)
	global_position = Vector3(next.x, gh, next.z)
	velocity = Vector3.ZERO
	if _horse != null:
		_horse.position = Vector3.ZERO
		_horse.rotation.y = yaw
	if absf(spd) < 0.01:
		_ride_anim("idle")
	elif spd > RIDE_TROT + 0.1:
		_ride_anim("gallop")
	elif spd > 0.0:
		_ride_anim("trot")
	else:
		_ride_anim("walk")
	_model_yaw = yaw


func _ride_anim(name: String) -> void:
	if _horse_anim != null and _horse_anim.current_animation != name:
		_horse_anim.play(name, 0.25)
	if _anim != null:
		var clip := "ride_" + ("gallop" if name == "gallop" else ("trot" if name == "trot" else "walk"))
		if name == "idle":
			clip = "ride_trot"
		if _anim.has_animation(clip) and _anim.current_animation != clip:
			if _tree != null:
				_tree.active = false
			_restore_tree = true
			_anim.play(clip, 0.2)


## 骑乘时把马摆到脚下、玩家贴地
func _ride_place() -> void:
	if terrain != null:
		global_position.y = terrain.height_xyz(global_position.x, global_position.z, 6.0)


## 召唤马（H）：在身边生成一匹
func summon_horse() -> void:
	if _horse != null:
		return
	var ps: PackedScene = load("res://action/scenes/horse.tscn")
	if ps == null:
		return
	_horse = ps.instantiate()
	# 去掉马自己的脚本（它期待动作原型的 player 接口），这里只当模型用
	_horse.set_script(null)
	_strip_physics(_horse)
	add_child(_horse)
	_horse.position = Vector3(2.2, 0, 0)
	_tint_model(_horse, Color(0.34, 0.24, 0.16), 0.9)
	_horse_anim = _find_anim(_horse)
	if _horse_anim != null:
		_horse_anim.play("idle")
	print("[角色] 召唤马")


## 上/下马（F）
func toggle_mount() -> void:
	if _horse == null:
		summon_horse()
		return
	_riding = not _riding
	_mount_side = "right"
	if _horse != null:
		var to_horse := _horse.global_position - global_position
		var right := Basis(Vector3.UP, yaw).x
		_mount_side = "right" if to_horse.dot(right) >= 0.0 else "left"
	if model != null:
		model.visible = _riding != true
		model.position = Vector3(0, 1.0, 0) if _riding else Vector3.ZERO
	if _tree != null:
		_tree.active = not _riding
		_restore_tree = _riding
	if _horse != null:
		if _riding:
			_horse.position = Vector3(0, 0, 0)     # 骑上：马在脚下
		else:
			_horse.position = Vector3(2.2, 0, 0)   # 下马：马在身侧
			_horse.rotation = Vector3.ZERO
	if _horse_anim != null:
		_horse_anim.play("idle", 0.2)
	if _anim != null:
		var mclip := "mount_" + _mount_side
		if _anim.has_animation(mclip):
			if _tree != null:
				_tree.active = false
			_restore_tree = true
			_anim.play(mclip, 0.1)
	print("[角色] " + ("上马(" + _mount_side + ")") if _riding else "下马")


func _physics_process(delta: float) -> void:
	if cam == null:
		return

	if soul:
		_soul(delta)
	else:
		_walk(delta)
	_update_cam(delta)


func _walk(delta: float) -> void:
	# 死亡或硬直期间不能走
	if _dead or _hit_stun > 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y -= GRAVITY * delta
		move_and_slide()
		return
	# 看地图时人物不该盲走
	if map_open:
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y -= GRAVITY * delta
		move_and_slide()
		return
	# 输入统一：全部走 InputMap（move_* 在 project.godot 里定义一次）
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if debug_walk:
		iv = Vector2(0.0, -1.0)
	var dir := Vector3(iv.x, 0.0, iv.y)
	if Input.is_action_pressed("sprint"):
		dir *= 1.6
	var b := Basis(Vector3.UP, yaw)
	if _riding:
		_ride_step(dir, b, delta)
		return
	var spd := SPEED
	var v := b * dir.normalized() * spd
	velocity.x = v.x
	velocity.z = v.z
	velocity.y -= GRAVITY * delta
	move_and_slide()

	# 模型朝移动方向
	if dir.length() > 0.01 and model != null:
		var want := atan2(v.x, v.z) + PI   # 骨架前向 -Z
		_model_yaw = lerp_angle(_model_yaw, want, clampf(delta * 10.0, 0.0, 1.0))
		model.rotation.y = _model_yaw

	# 动画状态：骑马走旧的直接播放，步行走 AnimationTree 状态机
	var moving := dir.length() > 0.01
	_ground_enemies()
	_tick_combat(delta)
	_update_hitbox_prev()
	if _attack_t > 0.0:
		_attack_t = maxf(_attack_t - delta, 0.0)
		if _weapon_hitbox != null and _swing_len > 0.01:
			var elapsed := _swing_len - _attack_t
			# 命中窗口：起手 12% 之后、收招前 45% 之间
			var want_on := elapsed > _swing_len * 0.12 and elapsed < _swing_len * 0.55
			var was_off := _weapon_hitbox.disabled
			_weapon_hitbox.disabled = not want_on
			if want_on:
				_try_hit()
		if _attack_t == 0.0:
			is_attacking = false
			if _restore_tree and _tree != null:
				_tree.active = true
				_restore_tree = false
				_anim_state = ""
				_travel("idle_empty")
			if _weapon_hitbox != null:
				_weapon_hitbox.disabled = true
			if _tree != null:
				_tree.set("parameters/body_blend/blend_amount", 0.0)
				_anim_state = ""
	if _riding:
		_play_anim("ride_gallop" if moving else "ride_trot")
		if _horse_anim != null:
			_horse_anim.play("gallop" if moving else "idle", 0.2)
		if _horse != null:
			_horse.rotation.y = _model_yaw
	elif _playback != null:
		if _blocking:
			pass
		elif moving:
			_travel("run_forward_empty")
		else:
			_travel("idle_empty")


## 从当前摄像机位置与朝向脱离身体（策划案 7.5：进入瞬间画面连续）
func enter_soul() -> void:
	if soul:
		return
	soul = true
	soul_pos = cam.global_position
	soul_yaw = yaw
	soul_pitch = pitch
	print("[角色] 灵魂模式（TAB 上）")


func exit_soul() -> void:
	soul = false


func _soul(delta: float) -> void:
	if map_open:
		return
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := Vector3(iv.x, 0.0, iv.y)
	if Input.is_action_pressed("soul_up"):
		dir.y += 1
	if Input.is_action_pressed("soul_down"):
		dir.y -= 1
	var b := Basis.from_euler(Vector3(soul_pitch, soul_yaw, 0))
	soul_pos += b * dir.normalized() * SOUL_SPEED * delta


func _update_cam(delta: float) -> void:
	if soul:
		cam.global_position = soul_pos
		cam.rotation = Vector3(soul_pitch, soul_yaw, 0)
	else:
		var eye := 1.9 if _riding else 1.7
		var target := global_position + Vector3(0, eye, 0)
		var b := Basis.from_euler(Vector3(pitch, yaw, 0.0))
		var dist := 7.0 if _riding else 6.0
		var want := target + b * Vector3(0.0, 0.0, dist)
		var free := dist
		# 弹簧臂：被地形挡住时只把相机拉近，不限制俯仰（否则上坡看平原抬不起头）
		if terrain != null:
			var space := get_world_3d().direct_space_state
			# 一条射线容易从三角缝里漏过去（上坡时尤其明显），改成 5 条：中心 + 四向偏移
			var right := b.x
			var up := b.y
			var offs := [Vector3.ZERO, right * 0.35, right * -0.35, up * 0.35, up * -0.35]
			for off in offs:
				var q := PhysicsRayQueryParameters3D.create(target + off, want + off, 1, [get_rid()])
				q.collide_with_areas = false
				var hit := space.intersect_ray(q)
				if not hit.is_empty():
					free = minf(free, clampf(target.distance_to(hit.position) - 0.45, 1.2, dist))
		# 距离做平滑：撞墙立刻拉近（防穿模），离开时缓慢推回，避免沿山壁走时上下抖
		if free < _cam_dist:
			_cam_dist = free
		else:
			_cam_dist = lerpf(_cam_dist, free, clampf(delta * 5.0, 0.0, 1.0))
		var pos := target + b * Vector3(0.0, 0.0, _cam_dist)
		# 地形高度钳制**始终**生效：否则被遮挡时（free<dist）相机会钻到地下，出现"仰视山体"的画面
		if terrain != null:
			var gh: float = terrain.height_xyz(pos.x, pos.z) + 0.35
			if pos.y < gh:
				pos = Vector3(pos.x, gh, pos.z)
		cam.global_position = pos
		cam.look_at(target, Vector3.UP)


func respawn() -> void:
	soul = false
	global_position = Vector3(0, terrain.height_xyz(0, 0) + 3.0, 0)
	velocity = Vector3.ZERO


func _input(e: InputEvent) -> void:
	if map_open:
		return
	if e.is_action_pressed("ride") and not e.is_echo():
		summon_horse()
		return
	if e.is_action_pressed("interact") and not e.is_echo():
		toggle_mount()
		return
	if e.is_action_pressed("attack"):
		attack()
		return
	if e.is_action_pressed("block"):
		var bdir := "up"
		if _last_mouse_relative.length() > 2.0:
			bdir = _judge_mouse_dir(_last_mouse_relative)
		elif Input.is_action_pressed("move_left"):
			bdir = "left"
		elif Input.is_action_pressed("move_right"):
			bdir = "right"
		elif Input.is_action_pressed("move_down"):
			bdir = "down"
		set_block(true, bdir)
		return
	if e.is_action_released("block"):
		set_block(false)
		return
	if e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).keycode == KEY_G:
		spawn_enemy()
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if soul:
				soul = false
				return
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if look_locked:
			return
		var mm := e as InputEventMouseMotion
		mouse_move_delta = mouse_move_delta.lerp(mm.relative, 0.8)
		_last_mouse_relative = mm.relative
		if soul:
			soul_yaw -= mm.relative.x * 0.003
			soul_pitch = clampf(soul_pitch - mm.relative.y * 0.003, -1.5, 1.5)
		else:
			yaw -= mm.relative.x * 0.003
			pitch = clampf(pitch - mm.relative.y * 0.003, -1.2, 0.6)
