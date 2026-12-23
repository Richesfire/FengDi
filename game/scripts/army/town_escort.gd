extends Node3D
## 进城同行的伙伴按人物编号从城外方阵调走。由第一位伙伴牵原有的一辆车，其他车留在城外。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const Wagon := preload("res://scripts/army/march_wagon.gd")
const Names := preload("res://scripts/settlements/town_people.gd")
const Dialogue := preload("res://scripts/ui/town/town_dialogue.gd")
const Keys := preload("res://scripts/input/bindings.gd")
var members := {}
var car_number := 0
var _game: Campaign
var _street: Street
var _hero: CharacterBody3D
var _floor: Callable
var _town := ""
var _revised := -1
var _trail := PackedVector2Array()
var _axle := Vector2.INF
var _heading := Vector2.UP
var _enter := false
var _last_steer := Vector2.INF
var _recheck := 0.
var _car_target := Vector2.INF
var _leash: MeshInstance3D
var _line: ImmediateMesh
var _cord: StandardMaterial3D


func setup(game: Campaign, street: Street, hero: CharacterBody3D, surface: Callable) -> void:
	_game = game
	_street = street
	_hero = hero
	_floor = surface


func reset() -> void:
	for row: Dictionary in members.values():
		row.actor.hide()
		row.actor.queue_free()
	members.clear()
	car_number = 0
	_town = ""
	_axle = Vector2.INF
	_trail.clear()
	_revised = -1
	_last_steer = Vector2.INF
	if _leash:
		_leash.hide()


func update_party(inside: bool) -> void:
	if not inside or _game.active_battle or not _game.armies.has_companions():
		if _town!="":
			reset()
		return
	if _town!=_street.place.id:
		reset()
		_town = _street.place.id
	if _revised!=_game.armies.revision:
		_revised = _game.armies.revision
		var wanted := {}
		var away: Array = _game.armies.pending_battle("player").get("members",[])
		for p: Dictionary in _game.armies.roster().members:
			if p.role!="hero" or not p.alive or p.id in away:
				continue
			wanted[p.id] = true
			if members.has(p.id):
				continue
			var actor := Actor.new()
			add_child(actor)
			var appearance := Names.seed_value(p.id)
			actor.setup(1,appearance)
			Dialogue.dress(actor,{"seed":appearance})
			var plate := Label3D.new()
			plate.text = p.name
			plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			plate.position.y = 2.1
			plate.font_size = 30
			plate.outline_size = 7
			plate.fixed_size = true
			plate.pixel_size = .001
			plate.modulate = Color("f4e0b7")
			plate.hide()
			actor.add_child(plate)
			members[p.id] = {"actor":actor,"label":plate,"at":Vector2.INF}
		for id: String in members.keys():
			if not wanted.has(id):
				members[id].actor.hide()
				members[id].actor.queue_free()
				members.erase(id)
	var next := 1 if not members.is_empty() and _game.carts>0 else 0
	if car_number!=next:
		car_number = next
		_axle = Vector2.INF
		_trail.clear()
		if _leash:
			_leash.hide()


func _waypoint(behind: float) -> Vector2:
	var head := _trail[0]
	for i in range(1,_trail.size()):
		var gap := head.distance_to(_trail[i])
		if gap>=behind:
			return head.move_toward(_trail[i],behind)
		behind -= gap
		head = _trail[i]
	return head


func _clear(p: Vector2, dir: Vector2, car: Wagon) -> bool:
	var space := get_world_3d().direct_space_state
	var except: Array[RID] = [_hero.get_rid(),car.get_rid(),car._animal.get_rid()]
	var side := dir.orthogonal()
	# 检查车轴、车身左右及牵引马的余宽。窄院子里车停在最后的可行处。
	for lane: float in [-.89,0.,.89]:
		var a := p+side*lane-dir*1.1
		var b := p+side*lane+dir*3.65
		var ray := PhysicsRayQueryParameters3D.create(_ground(a)+Vector3.UP*.85,_ground(b)+Vector3.UP*.85,1,except)
		if not space.intersect_ray(ray).is_empty():
			return false
	return true


func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x,_floor.call(at.x,at.y),at.y)


func _seed(pos: Vector2, view: Vector2, car: Wagon) -> void:
	# 从存档进城、快旅行或在城里新招伙伴时，在附近可通车的路口排队。
	var center := Vector2(_street.place.center.x,_street.place.center.z)
	var dir := view.normalized() if view.length_squared()>.001 else Vector2.UP
	if car:
		var found := false
		for angle: float in [0.,PI*.5,-PI*.5,PI,PI*.25,-PI*.25,PI*.75,-PI*.75]:
			var trial := dir.rotated(angle)
			var at := pos-trial*6.55
			if _clear(at,trial,car):
				dir = trial
				found = true
				break
		if not found:
			var to_road := Vector2(center.x,pos.y)
			dir = Vector2.DOWN if pos.y<center.y else Vector2.UP
			pos = to_road
	_heading = dir
	_axle = pos-dir*6.55
	_car_target = _axle
	_trail.clear()
	for i in 32:
		_trail.append(pos-dir*i*.4)
	for row: Dictionary in members.values():
		row.at = Vector2.INF
	_enter = true


func _position_wagon(dt: float, car: Wagon, player: Vector2, reading: bool) -> void:
	var old := _axle
	_recheck -= dt
	if not reading and player.distance_to(old)>6.3:
		var next := _waypoint(6.3)
		if _recheck<=0.0 or not _last_steer.is_finite() or next.distance_to(_last_steer)>1.4:
			_recheck = .18
			_last_steer = next
			var heading := _waypoint(3.45)-next
			if heading.length()>.1:
				heading = heading.normalized()
				if _clear(next,heading,car):
					_car_target = next
		var meters := old.distance_to(_car_target)
		if meters>.01:
			var proposed := old.move_toward(_car_target,minf(10.,1.45+meters*2.8)*dt)
			var branch := _waypoint(3.45)-proposed
			if branch.length_squared()>.02:
				var turned := _heading.rotated(clampf(_heading.angle_to(branch),-dt*2.8,dt*2.8))
				if _clear(proposed,turned,car):
					_axle = proposed
					_heading = turned
	var distance := old.distance_to(_axle)
	if not car.visible:
		car.activate(true)
	if distance>.0001 or _enter or car.global_position.distance_to(_ground(_axle))>1.0:
		car.place(_axle,_heading,_floor,distance,distance/maxf(dt,.0001))
	elif car._clip.current_animation!=&"idle":
		car.place(_axle,_heading,_floor,0.,0.)


func _rope(car: Wagon, leader: Actor) -> void:
	if not _leash:
		_leash = MeshInstance3D.new()
		_line = ImmediateMesh.new()
		_leash.mesh = _line
		_leash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cord = StandardMaterial3D.new()
		_cord.albedo_color = Color("ad854f")
		add_child(_leash)
	var start := car.to_global(Vector3(.25,1.37,Wagon.DRAW+.8))
	var end := leader.to_global(Vector3(-.34,.97,.09))
	_leash.visible = start.distance_squared_to(end)<5.5
	if not _leash.visible:
		return
	_line.clear_surfaces()
	_line.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,_cord)
	for j in 10:
		var f := j/9.
		var pt := start.lerp(end,f)-Vector3.UP*(.22*sin(f*PI))
		for sign_: float in [-1.,1.]:
			_line.surface_add_vertex(to_local(pt)+Vector3.UP*.011*sign_)
	_line.surface_end()


func tick(dt: float, player: Vector2, view: Vector2, cars: Dictionary, reading: bool) -> void:
	if members.is_empty():
		return
	var car: Wagon = cars.get(car_number)
	if _trail.is_empty() or _trail[0].distance_squared_to(player)>36.*36.:
		_seed(player,view,car)
	if _trail[0].distance_squared_to(player)>.09:
		_trail.insert(0,player)
		if _trail.size()>80:
			_trail.resize(80)
	if car:
		_position_wagon(dt,car,player,reading)
	var n := 0
	for row: Dictionary in members.values():
		var leading := n==0 and car!=null
		var actor: Actor = row.actor
		var goal := _waypoint(2.65+floori(n/2.)*1.48)
		if leading:
			goal = _axle+_heading*3.86+_heading.orthogonal()*.94
		else:
			var line := _waypoint(1.3+floori(n/2.)*1.48)-goal
			goal += line.normalized().orthogonal()*(-.88 if n%2==1 else .88)
		var old: Vector2 = row.at if row.at.is_finite() else goal
		var distance := goal.distance_to(old)
		row.at = goal if leading or distance>20. else old.move_toward(goal,minf(9.,1.4+distance*2.1)*dt)
		var change: Vector2 = row.at-old
		var pace := change.length()/maxf(.0001,dt)
		actor.global_position = _ground(row.at)
		actor.face_toward(Vector3(change.x,0,change.y) if pace>.08 else Vector3(_heading.x,0,_heading.y) if leading else _hero.global_position-actor.global_position)
		actor.stride(pace)
		row.label.visible = _street._labels_enabled and Keys.held("names") and not reading and player.distance_squared_to(row.at)<400.
		if leading:
			_rope(car,actor)
		n += 1
	_enter = false
