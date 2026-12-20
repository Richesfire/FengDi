extends RefCounted
## 战场内的战术、目标选择与弹道。行军与战斗都接收主键盘上的编组和 F 键命令。
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Ranks := preload("res://scripts/army/march_ranks.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Battle := preload("res://scripts/world/field_battle.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const PLAYER := Battle.PLAYER
var actors: Array[Fighter] = []
var orders := {}
var bolts: Array[Dictionary] = []
var _game: Campaign
var _root: Node3D
var _hero: CharacterBody3D
var _ground: Callable
var _ids := {}
var _countdown := 0.0
var _reserve_due := 0.0
var _retired := []
var _deployed := {}
var _revision := 0
var _ready := false
var retreat := false


func _init(root: Node3D, game: Campaign, hero: CharacterBody3D, ground: Callable) -> void:
	_root = root
	_game = game
	_hero = hero
	_ground = ground


func clear() -> void:
	for actor in actors:
		if is_instance_valid(actor):
			actor.hide()
			actor.collision_layer = 0
			actor.queue_free()
	for b in bolts:
		b.mesh.queue_free()
	bolts.clear()
	for entry: Array in _retired:
		if is_instance_valid(entry[0]):
			entry[0].queue_free()
	_retired.clear()
	_reserve_due = 0.0
	_countdown = 0.0
	actors.clear()
	_ids.clear()
	_deployed.clear()
	orders.clear()
	_ready = false
	retreat = false


func assign(actor: Fighter) -> void:
	if actor.in_battle:
		return
	actor.in_battle = true
	actor.downed.connect(_down)
	actor.released.connect(_shoot)
	actor.focus = null
	actor.think = 0
	actors.append(actor)
	_ids[actor.company] = true


func deploy(id: String, point: Vector2, dir: Vector2, enemy: bool, old: Array = []) -> void:
	if _ids.has(id):
		return
	var battle := _game.battle
	var c := battle.current
	var units: Dictionary = c.deployed if id == PLAYER else battle.stacks(id)
	var sequence := []
	if id == PLAYER:
		for name: String in c.heroes:
			if name not in c.fallen:
				sequence.append([name,true,0])
	var keys := units.keys()
	keys.sort()
	for name: String in keys:
		var already := int(c.lost[id].get(name,0))
		for n in range(already, units[name]):
			sequence.append([name,false,n])
	_spawn(id,point,dir,enemy,sequence,old)
	_ids[id] = true
	_revision += 1
	_ready = true


func _spawn(id: String, point: Vector2, dir: Vector2, enemy: bool, sequence: Array, old: Array) -> void:
	var c := _game.battle.current
	var right := Vector2(dir.y,-dir.x)
	for i in sequence.size():
		var unit: String = sequence[i][0]
		var hero: bool = sequence[i][1]
		var a: Fighter
		if i < old.size() and old[i].unit == unit and not old[i].is_dead():
			a = old[i]
			a.set_hostility(enemy)
		else:
			a = Fighter.new()
			_root.add_child(a)
			var spec := _game.armies.template(unit) if not hero else {"name":unit,"tier":3,"division":1}
			a.setup(id,unit,sequence[i][2],spec,enemy,hero)
			var offset := Ranks.offset(0,i,sequence.size())
			var p := point + right * offset.x + dir * offset.y
			a.global_position = Vector3(p.x,_ground.call(p.x,p.y),p.y)
			a.face(dir,1.0)
		if id == PLAYER:
			a.line = 1 if hero else _game.armies.division(unit)
			_apply(a,orders.get(a.line,{}))
			a.stance = _deployed.get(a.line,0)
			_deployed[a.line] = a.stance + 1
		if c.wounds.has(a.key):
			a.health = clampf(float(c.wounds[a.key]),0.01,a.maximum)
		assign(a)
	for a: Fighter in old:
		if not a.in_battle:
			a.hide()
			a.collision_layer = 0
			a.queue_free()


func _apply(a: Fighter, order: Dictionary) -> void:
	a.blunt = order.get("blunt",false)
	if a.horseman:
		a.set_mounted(not order.get("dismount",false))


func _reserves(dt: float) -> void:
	for i in range(_retired.size()-1,-1,-1):
		var entry: Array = _retired[i]
		entry[1] -= dt
		if entry[1] <= 0.0:
			entry[0].queue_free()
			_retired.remove_at(i)
	_reserve_due -= dt
	if _reserve_due > 0.0:
		return
	_reserve_due = 2.5
	var fresh := _game.battle.call_reserves()
	if fresh.is_empty():
		return
	_deployed.clear()
	for i in range(actors.size()-1,-1,-1):
		var a := actors[i]
		if a.is_dead():
			# 弹道继续引用射手直至飞行结束。
			_retired.append([a,3.0])
			actors.remove_at(i)
		elif a.company == PLAYER:
			a.stance = _deployed.get(a.line,0)
			_deployed[a.line] = a.stance + 1
	var here := Vector2(_hero.global_position.x,_hero.global_position.z)
	var dir := Vector2.UP
	var best := INF
	for a in actors:
		if not a.hostile or a.is_dead():
			continue
		var dist := here.distance_squared_to(a.point())
		if dist < best:
			best = dist
			dir = here.direction_to(a.point())
	_spawn(PLAYER,here-dir*8.0,dir,false,fresh,[])
	_revision += 1


func deployed(id: String) -> bool:
	return _ids.has(id)


func divisions() -> Dictionary:
	var counts := {}
	for actor in actors:
		if actor.company == PLAYER and not actor.is_dead():
			counts[actor.line] = int(counts.get(actor.line,0)) + 1
	counts.sort()
	return counts


func _center(group: int) -> Vector2:
	var n := 0
	var center := Vector2.ZERO
	for a in actors:
		if a.line == group and not a.is_dead():
			center += a.point()
			n += 1
	return center / maxi(1,n)


func issue(groups: Array, mode: String, value: Variant, face: Vector2) -> void:
	if mode == "retreat" and groups.size() >= divisions().size():
		retreat = true
		return
	for i in groups.size():
		var group: int = groups[i]
		var order: Dictionary = orders.get(group, {"mode":"charge","shape":0,"face":face,"hold_fire":false,"anchor":_center(group)})
		if mode == "shape":
			order.shape = int(value)
			if order.mode == "charge":
				order.mode = "follow"
		elif mode == "face":
			order.face = face
		elif mode in ["blunt","delegate","hold_fire","dismount"]:
			order[mode] = value
		else:
			order.mode = mode
			order.face = face
			order.anchor = _center(group)
			if value is Vector2:
				order.anchor = value + Vector2(face.y,-face.x) * (i - (groups.size() - 1) * 0.5) * 4.0
		orders[group] = order
		for actor in actors:
			if actor.line != group or actor.is_dead():
				continue
			if mode in ["dismount","blunt"]:
				_apply(actor,order)
			actor.think = 0.0


func _down(a: Fighter) -> void:
	_game.battle.fallen(a.company,a.unit,a.hero,a.knocked_out)
	_revision += 1


func record_wounds(with_positions := false) -> void:
	if _game.battle.current.is_empty() or not _ready:
		return
	var c := _game.battle.current
	var index := {}
	var here := Vector2(_hero.global_position.x, _hero.global_position.z)
	var layout := {}
	if with_positions:
		layout = {"actors":{}, "orders":{}}
		for number: int in orders:
			var command: Dictionary = orders[number].duplicate()
			var offset: Vector2 = command.anchor - here
			command.anchor = [roundi(offset.x * 100), roundi(offset.y * 100)]
			command.face = [roundi(command.face.x * 10000), roundi(command.face.y * 10000)]
			layout.orders[str(number)] = command
		c.layout = layout
	else:
		c.erase("layout")
	c.wounds.clear()
	for a in actors:
		if a.is_dead():
			continue
		var label := a.company + ":" + a.unit
		var next := int(index.get(label,c.lost[a.company].get(a.unit,0)))
		var tag := "%s:%d" % [label, next]
		if a.health < a.maximum:
			c.wounds[tag] = a.health
		if with_positions:
			# 仅在本次交战内沿用伤员序号。保存相对玩家的厘米坐标，跨地块重定位时不漂移。
			var offset := a.point() - here
			layout.actors[tag] = {"x":roundi(offset.x * 100), "z":roundi(offset.y * 100),
					"yaw":roundi(wrapf(a.rotation.y, -PI, PI) * 10000), "arrows":a.arrows,
					"loaded":a._shot.loaded, "ranged":a._order == "ranged",
					"rest":roundi(maxf(0.0, a._cool) * 1000), "stun":roundi(a._stun * 1000)}
		index[label] = next + 1


func resume_layout(layout: Dictionary) -> void:
	if layout.is_empty():
		return
	var here := Vector2(_hero.global_position.x, _hero.global_position.z)
	orders.clear()
	for group: String in layout.orders:
		var command: Dictionary = layout.orders[group].duplicate()
		var offset: Array = command.anchor
		var dir: Array = command.face
		command.anchor = here + Vector2(offset[0], offset[1]) / 100.0
		command.face = Vector2(dir[0], dir[1]).normalized()
		command.shape = int(command.shape)
		orders[int(group)] = command
	for a in actors:
		var row: Dictionary = layout.actors.get(a.key, {})
		if row.is_empty():
			continue
		if a.company == PLAYER:
			_apply(a, orders.get(a.line, {}))
		var point := here + Vector2(row.x, row.z) / 100.0
		var height: float = _ground.call(point.x, point.y)
		if is_finite(height):
			a.global_position = Vector3(point.x, height, point.y)
		a.rotation.y = row.yaw / 10000.0
		a.heading = Vector2(sin(a.rotation.y), cos(a.rotation.y))
		a._cool = row.rest / 1000.0
		a._stun = row.stun / 1000.0
		a.arrows = mini(a.arrows, int(row.arrows))
		if a.archer:
			a._shot.loaded = a.ranged_id if row.loaded == a.ranged_id and a.arrows > 0 and a.ranged_kind == "crossbow" else ""
			a._equip(row.ranged)
			a._play("idle_weapon", 0.0)


func _shoot(a: Fighter, victim: CharacterBody3D) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = Rig.mesh_for(a.ranged_id) if a.ranged_kind == "throw" else Rig.ARROW
	_root.add_child(mesh)
	var start := a.projectile_start()
	var goal := victim.global_position + Vector3.UP * (1.5 if victim is Fighter and victim.mounted else 1.06)
	var travel: float = start.distance_to(goal) / Flight.SPEED[a.ranged_kind]
	goal += Fighter.Trace.motion(victim).limit_length(7.5) * minf(0.6, travel * 0.8)
	var v := Flight.velocity_for(start, goal, a.ranged_kind, true)
	var amount: float = (11.0 + a.rank * 3.5) * Fighter.Profile.power(a.ranged_id) * Flight.POWER[a.ranged_kind]
	mesh.global_position = start
	mesh.global_basis = Basis(Quaternion(Vector3.RIGHT, v.normalized()))
	bolts.append({"mesh":mesh, "v":v, "owner":a, "life":2.8, "serial":a._attack_serial, "damage":amount})


func _flight(dt: float) -> void:
	for i in range(bolts.size() - 1, -1, -1):
		var b: Dictionary = bolts[i]
		var mesh: MeshInstance3D = b.mesh
		if not is_instance_valid(b.owner):
			bolts.remove_at(i)
			mesh.queue_free()
			continue
		var a: Fighter = b.owner
		var next := Flight.step(mesh.global_position, b.v, dt)
		b.v += Flight.GRAVITY * dt
		b.life -= dt
		var q := PhysicsRayQueryParameters3D.create(mesh.global_position, next, Fighter.Trace.BODY_MASK, [a.get_rid()])
		q.hit_from_inside = true
		var hit := _root.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() or b.life < 0.0:
			bolts.remove_at(i)
			mesh.queue_free()
			var body: Variant = hit.get("collider")
			if (body == _hero and a.hostile) or (body is Fighter and body.in_battle and body.hostile != a.hostile):
				Flight.resolve(hit, a, b.damage, b.serial)
				if _game.battle.current.is_empty():
					return
			continue
		mesh.global_position = next
		mesh.global_basis = Basis(Quaternion(Vector3.RIGHT,b.v.normalized()))


func _nearest(a: Fighter) -> CharacterBody3D:
	var best: CharacterBody3D = _hero if a.hostile else null
	var d := a.global_position.distance_squared_to(_hero.global_position) if a.hostile else INF
	for b in actors:
		if b.hostile == a.hostile or b.is_dead():
			continue
		var sq := a.global_position.distance_squared_to(b.global_position)
		if sq < d:
			d = sq
			best = b
	return best


func _step_actor(a: Fighter, dt: float) -> void:
	a.think -= dt
	if a.think <= 0.0 or not is_instance_valid(a.focus) or (a.focus is Fighter and a.focus.is_dead()):
		a.focus = _nearest(a)
		a.think = 0.22 + 0.025 * (a.slot % 5)
	if not is_instance_valid(a.focus):
		return
	var pos := a.point()
	var aim := Vector2(a.focus.global_position.x,a.focus.global_position.z)
	var target := aim
	var engage := true
	var fire := true
	if a.company == PLAYER and orders.has(a.line):
		var order: Dictionary = orders[a.line]
		var mode: String = "charge" if order.get("delegate",false) else order.mode
		var dir: Vector2 = order.face
		fire = not order.hold_fire and not a.blunt
		if mode != "charge":
			var spot := Ranks.offset(order.shape,a.stance,_deployed[a.line])
			var anchor: Vector2 = order.anchor
			var leader := Vector2(_hero.global_position.x,_hero.global_position.z)
			if mode == "follow":
				anchor = leader - dir * 3.8
			if mode == "advance":
				anchor = leader.move_toward(target, maxf(0.0,leader.distance_to(target)-1.5))
			if mode == "retreat":
				anchor = leader - dir * 45.0
			aim = anchor + Vector2(dir.y,-dir.x) * spot.x + dir * spot.y
			engage = mode != "retreat" and (pos.distance_to(aim) <= 3.8 or pos.distance_to(target) < a.reach())
			if pos.distance_to(aim) <= 0.18:
				aim = pos
				if pos.distance_to(target) > a.reach() and (not a.archer or not fire):
					a.face(dir,dt)
					# 守阵不追敌。正面骑兵杀来时仍把目标交给长枪兵，允许他在原位架矛。
					var brace: bool = engage and not a.mounted and a._shield == "" and pos.distance_to(target) <= 14.0 \
							and Fighter.Profile.spec(a._weapon).get("brace", false) == true \
							and Fighter.Technique.charging(a.focus, a.global_basis.z) \
							and (target - pos).normalized().dot(a.heading) > 0.95
					a.step(dt,aim,a.focus if brace else null,false,brace,_ground)
					return
	a.step(dt,aim,a.focus,fire,engage,_ground)


func step(dt: float, show_marks: bool) -> String:
	if not _ready or _game.battle.current.is_empty():
		return ""
	if retreat:
		return "retreat"
	_flight(dt)
	if _game.battle.current.is_empty():
		return ""
	_reserves(dt)
	for a in actors:
		if _game.battle.current.is_empty():
			return ""
		if not a.is_dead():
			_step_actor(a,dt)
	if _game.battle.current.is_empty():
		return ""
	_countdown -= dt
	if _countdown <= 0.0:
		_countdown = 0.15
		record_wounds()
		for a in actors:
			if a.is_dead():
				continue
			var near := a.global_position.distance_squared_to(_hero.global_position) < 45.0 * 45.0
			var fraction := clampi(ceili(a.health * 5.0 / a.maximum),1,5)
			a.badge("◆" if not a.hostile else "━".repeat(fraction),show_marks and near,Color("9ed9b7") if not a.hostile else Color("ed836b"))
	var b := _game.battle
	var target: Dictionary = _game.parties.groups[b.current.target]
	if b.side_count(true) == 0 or b.routed(true,target.morale):
		return "victory"
	if b.routed(false,_game.morale):
		return "rout"
	if _hero.is_defeated():
		return "defeat"
	return ""
