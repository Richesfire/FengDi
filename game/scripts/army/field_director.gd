extends Node3D
const Keys := preload("res://scripts/input/bindings.gd")
## 野外调度。稀疏地图格及城外道路提供驻点，只有玩家周围的小队运行追逃和战斗。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Cities := preload("res://scripts/settlements/city.gd")
const Parties := preload("res://scripts/world/field_parties.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Battle := preload("res://scripts/world/field_battle.gd")
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Line := preload("res://scripts/army/battle_line.gd")
const Ranks := preload("res://scripts/army/march_ranks.gd")
const INFO_RADIUS := 1800.0
const DETAIL := 119.0
const SIGHT := 72.0
const LOSE_SIGHT := 102.0
const PATROL_RANGE := 260.0
const ROAM_RANGE := 440.0
const TALK_DISTANCE := 10.0
const COLORS := {"友军":Color("8edebc"),"敌对":Color("f29a7c"),"中立":Color("e5ce99")}
const DIRS := ["东","东南","南","西南","西","西北","北","东北"]
var line: Line
var nearby := {}
var bodies := {}
var modes := {}
var crests := preload("res://scripts/ui/hud/friendly_crests.gd").new()
var prompt: Label
var brief := preload("res://scripts/ui/hud/battle_brief.gd").new()
var _world: Node
var _game: Campaign
var _field: Parties
var _hero: CharacterBody3D
var _terrain: Node3D
var _surface: Callable
var _last := Vector2.INF
var _next_scan := 0.0
var _think := 0.0
var _next_help := 0.0
var _site := ""
var _country := ""
var _selected := ""
var _ended := false
var _tick := 0.0
var _threat_post := ""
var _threat_until := -1.0
var _directions := {}
var _last_revision := -1
var _politics := -1
var _last_morale := -1
var _last_departing := -1
var _danger := 0.0
var _here := Vector2.ZERO
var _spawn_checked := {}


func setup(world: Node) -> void:
	_world = world
	_game = world.campaign
	_field = _game.parties
	_hero = world.player
	_terrain = world.terrain
	_surface = world._column_ground
	line = Line.new(self,_game,_hero,_surface)
	prompt = Label.new()
	prompt.name = "FieldOrders"
	world.ui_layer.add_child(crests)
	crests.setup(world,self)
	world.ui_layer.add_child(brief)
	world.ui_layer.add_child(prompt)
	prompt.set_anchors_preset(Control.PRESET_CENTER_TOP)
	prompt.offset_left = -350
	prompt.offset_right = 350
	prompt.offset_top = 71
	prompt.offset_bottom = 111
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size",17)
	prompt.add_theme_font_override("font",preload("res://scripts/ui/common/palace_ui.gd").font())
	prompt.add_theme_color_override("font_color",Color("f3dbaf"))
	prompt.add_theme_color_override("font_outline_color",Color("16150ff0"))
	prompt.add_theme_constant_override("outline_size",6)
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.hide()


func reset() -> void:
	_threat_post = ""
	_threat_until = -1.0
	brief.clear()
	for id: String in bodies.keys():
		_unload(id)
	line.clear()
	nearby.clear()
	modes.clear()
	_spawn_checked.clear()
	_directions.clear()
	prompt.hide()
	_selected = ""
	_last = Vector2.INF
	_next_scan = 0.0
	_think = 0.0
	_site = ""
	_ended = false


func _point() -> Vector2:
	return Vector2(_hero.global_position.x,_hero.global_position.z)


func _ll(p: Vector2) -> Vector2:
	return _terrain.lonlat_of(p.x - _terrain.global_position.x, p.y - _terrain.global_position.z)


func _base(group: Dictionary) -> Vector2:
	return _terrain.world_xz(group.lon,group.lat)


func point(group: Dictionary) -> Vector2:
	return _base(group) + Vector2(group.dx, group.dz)


func _outside(p: Vector2, pad: float) -> bool:
	for place: Dictionary in Cities.platforms:
		if maxf(absf(p.x - place.center.x),absf(p.y - place.center.z)) < place.half + pad:
			return false
	var street: Dictionary = _world.recruit_street.place
	if not street.is_empty() and maxf(absf(p.x-street.center.x),absf(p.y-street.center.z)) < street.half + pad:
		return false
	return true


func _dry(p: Vector2) -> bool:
	var ll := _ll(p)
	if not ll.is_finite() or absf(ll.y) > 85.0 or TG.is_water(ll.x,ll.y):
		return false
	var h: float = _terrain.height_xyz(p.x,p.y)
	if not is_finite(h) or h <= 0.35:
		return false
	var river := TG.RiverSurface.profile(ll.x,ll.y)
	return river.y <= 0.0 or river.z <= -900.0 or river.x > TG.RiverSurface.bank_radius(ll.x,ll.y,river.y) or h >= river.z - 0.3


func _valid_anchor(id: String, p: Vector2) -> bool:
	if _spawn_checked.has(id):
		return _spawn_checked[id]
	var ok := _outside(p,40.0) and _dry(p)
	if ok:
		var h: float = _terrain.height_xyz(p.x,p.y)
		for d in [Vector2(5,0),Vector2(0,5),Vector2(-5,0),Vector2(0,-5)]:
			if absf(h-_terrain.height_xyz(p.x+d.x,p.y+d.y)) > 3.0:
				ok = false
				break
	if _spawn_checked.size() >= 180:
		_spawn_checked.clear()
	_spawn_checked[id] = ok
	return ok


func _seed(id: String, kind: String, home: String, nation: String, p: Vector2, post := "") -> void:
	# 都城中心距城外粮道可超过常规情报半径。只登记本城攻守目标，近景实例仍按原距离加载。
	var siege: Dictionary = _game.war.council.camps.get(post,{})
	var objective := not siege.is_empty() and kind in ["vanguard","patrol"] and _game.war.allegiance in [siege.a,siege.b]
	if not objective and p.distance_squared_to(_here) > INFO_RADIUS * INFO_RADIUS:
		return
	if not _field.groups.has(id) and (p.distance_to(_here) < 32.0 or not _valid_anchor(id,p)):
		return
	var group := _field.ensure(id,kind,home,nation,_ll(p),post)
	if not group.is_empty() and not group.units.is_empty():
		nearby[id] = group
		_field.pinned[id] = true


func _roads(place: Dictionary) -> void:
	var center := Vector2(place.center.x,place.center.z)
	var half: float = place.half
	var local: String = _game.region.place(place.id).get("country","")
	var directions := [Vector2.DOWN,Vector2.UP,Vector2.LEFT,Vector2.RIGHT] if half >= 1200 or place.kind == "县治" else [Vector2.DOWN,Vector2.UP]
	for side: Vector2 in directions:
		var mark := "%s.%d.%d" % [place.id,int(side.x),int(side.y)]
		var tangent := Vector2(side.y,-side.x)
		var along := 35.0 if half < 1200 and half > 100 and side == Vector2.DOWN else 0.0
		var offset := center + side * half + tangent * along
		var kind := "outlaw" if side == Vector2.DOWN else ("deserter" if side == Vector2.UP else "raider")
		_seed("road."+mark,kind,local,"",offset + side * 127.0 + tangent * 19.0)
		if local != "" and _game.war.states.has(local):
			_seed("guard."+local+"."+mark,"patrol",local,local,offset + side * 83.0 - tangent * 56.0,place.id)
			var enemies := _game.war.enemies(local)
			if not enemies.is_empty() and side == Vector2.DOWN:
				var siege: Dictionary = _game.war.council.camps.get(place.id,{})
				var foe: String = siege.get("a",enemies[posmod(hash(place.id),enemies.size())])
				_seed("scout."+local+"."+foe+"."+mark,"vanguard",local,foe,offset + side * 355.0 - tangent * 67.0,place.id)


func _wilderness() -> void:
	var ll := _ll(_here)
	# 纬向带决定一圈的格数，越过日期变更线仍引用同一个驻点。
	var band := floori((ll.y+90.0)*160.0)
	for y in range(band-2,band+3):
		var lat := (y+0.5)/160.0-90.0
		var steps := maxi(1, roundi(57600.0 * cos(deg_to_rad(lat))))
		var ix := floori((ll.x+180.0)*steps/360.0)
		for dx in range(-2,3):
			var x := posmod(ix+dx,steps)
			var cell := "trail.%d.%d" % [x,y]
			var seed_value := absi(hash([cell,209]))
			if seed_value % 4 == 0:
				continue
			var long := (x+0.24+0.51*float(seed_value%97)/97.0)*360.0/steps-180.0
			var latitude := lat + (float(seed_value%137)/137.0-0.5)*0.0036
			var pos: Vector2 = _terrain.world_xz(long,latitude)
			var kind: String = ["outlaw","outlaw","deserter","raider"][posmod(seed_value / 41,4)]
			var home := _game._clock.country
			_seed(cell,kind,home,"",pos)


func scan() -> void:
	_here = _point()
	_last = _here
	_next_scan = 12.0
	_politics = _game.war.revision
	_field.pinned.clear()
	for id: String in _game.battle.current.get("lost",{}):
		_field.pinned[id] = true
	nearby.clear()
	for id: String in _field.groups:
		var persisted: Dictionary = _field.groups[id]
		if _field.is_active(persisted) and point(persisted).distance_squared_to(_here) <= INFO_RADIUS * INFO_RADIUS:
			_field.pinned[id] = true
	var place: Dictionary = _world.recruit_street.place
	_site = place.get("id","")
	_country = _game._clock.country
	if not place.is_empty():
		_roads(place)
	if not _world.recruit_street.inside():
		_wilderness()
	for id: String in _field.groups:
		var row: Dictionary = _field.groups[id]
		if not _field.is_active(row) and not _game.battle.current.get("lost",{}).has(id):
			if id == _field.tracking:
				_field.tracking = ""
			continue
		if point(row).distance_squared_to(_here) > INFO_RADIUS * INFO_RADIUS:
			continue
		if row.units.is_empty() and row.resume <= _field.local_time(row.local):
			_field.ensure(id,row.kind,row.local,row.country,Vector2(row.lon,row.lat))
		if not row.units.is_empty():
			nearby[id] = row
	# 未进入近景的小队也可能留下追逃状态。离开扫描区时一并回收。
	for id: String in modes.keys():
		if not nearby.has(id):
			_unload(id)
	for id: String in bodies.keys():
		if not nearby.has(id) or bodies[id].size() != Parties.count(nearby[id].units):
			_unload(id)


func _unload(id: String) -> void:
	for a: Fighter in bodies.get(id,[]):
		if is_instance_valid(a):
			a.hide()
			a.collision_layer = 0
			a.queue_free()
	bodies.erase(id)
	modes.erase(id)
	_directions.erase(id)


func _instantiate(row: Dictionary, at: Vector2) -> void:
	var list := []
	var keys: Array = row.units.keys()
	keys.sort()
	var total := Parties.count(row.units)
	for unit: String in keys:
		for j in int(row.units[unit]):
			var a := Fighter.new()
			add_child(a)
			a.setup(row.id,unit,j,_game.armies.template(unit),_field.status(row) == "敌对")
			a.challenged.connect(_hit)
			var p := at + Ranks.offset(0,list.size(),total)
			a.global_position = Vector3(p.x,_surface.call(p.x,p.y),p.y)
			list.append(a)
	bodies[row.id] = list


func _hit(a: Fighter) -> void:
	if not _game.active_battle:
		engage(a.company)


func interact() -> bool:
	if _selected == "" or _game.active_battle or not nearby.has(_selected) or _world.recruit_street.inside():
		return false
	var row: Dictionary = nearby[_selected]
	var status := _field.status(row)
	if status == "敌对" or row.units.is_empty() or not _field.is_active(row) \
			or point(row).distance_to(_point()) > TALK_DISTANCE or not _visible_path(point(row)):
		return false
	_world.toast("%s · %s　%s" % [_field.label(row),status,"出示军籍，继续同行。" if status == "友军" else "双方各自赶路。"])
	return true


func engage(id: String) -> bool:
	if _game.active_battle or not nearby.has(id) or _world.recruit_street.inside() or _hero.is_defeated() \
			or _world._traveling or _world._soul or _world.boot_layer != null:
		return false
	if _game.rules.origin == "":
		_world._begin_recruit({})
		return true
	if point(nearby[id]).distance_to(_point()) > DETAIL + 12.0:
		return false
	var busy: Dictionary = _world.recruit_street.departing()
	if not _game.battle.begin(id,busy,_ll(_point())):
		return false
	_game.active_battle = true
	_game.revision += 1
	_deploy()
	_world.toast("遭遇%s　·　0 选全军，F1 下达移动指令" % _field.label(nearby[id]))
	return true


func _deploy() -> void:
	var c := _game.battle.current
	if c.is_empty():
		return
	_ended = false
	brief.clear()
	# 不在本场名单内的旧实体先离场，避免旁观者阻挡箭矢和玩家。
	for id: String in bodies.keys():
		if not c.lost.has(id):
			_unload(id)
	var hero := _point()
	var target := point(_field.groups[c.target])
	var forward := hero.direction_to(target)
	if forward == Vector2.ZERO:
		forward = Vector2.DOWN
	line.deploy(Battle.PLAYER,hero-forward*4.2,forward,false)
	for n in _world.field_column.ranks.orders:
		var order: Dictionary = _world.field_column.ranks.orders[n]
		for option in ["hold_fire","dismount","delegate","blunt"]:
			if order.get(option,false):
				line.issue([n],option,true,forward)
	for id: String in c.foes + c.friends:
		var at := point(_field.groups[id])
		if at.distance_to(hero) > 135.0:
			at = hero.move_toward(at,50.0)
		line.deploy(id,at,at.direction_to(hero),id in c.foes,bodies.get(id,[]))
		bodies.erase(id)
	if c.has("layout"):
		line.resume_layout(c.layout)
		c.erase("layout")
	_selected = ""
	_next_help = 0.0
	_world.field_column.clear_prompt()


func finish(result: String) -> Dictionary:
	if not _game.active_battle or _game.battle.current.is_empty() or _ended:
		return {}
	var b := _game.battle
	var outcome := b.finish(_game,result,_ll(_point()),_world.ground_items.battle_sites)
	if outcome.is_empty():
		return {}
	_ended = true
	line.clear()
	_world.commands.hide()
	_world.field_column.ranks.regroup()
	_world.field_column._refresh = true
	_selected = ""
	prompt.hide()
	_next_scan = 0.0
	_think = 0.0
	brief.present(outcome,_game.money.gold,_game.rules.cost(1))
	_world._save_game()
	return outcome


func _aid(dt: float) -> void:
	_next_help -= dt
	var b := _game.battle
	if _next_help > 0.0 or b.current.is_empty():
		return
	_next_help = 1.0
	if b.current.has("marching"):
		var added := b.muster(_world.recruit_street.departing())
		if added > 0:
			_world.toast("新兵 %d 人赶到，加入战列" % added)
	if _game._clock.minute - b.current.start > Battle.WINDOW:
		return
	for id: String in nearby:
		var row: Dictionary = nearby[id]
		if b.current.lost.has(id):
			continue
		var dist := point(row).distance_to(_here)
		if dist > 120.0:
			continue
		if b.reinforce(id,dist):
			line.deploy(id,point(row),point(row).direction_to(_here),id in b.current.foes,bodies.get(id,[]))
			bodies.erase(id)
			_world.toast("%s赶来%s" % [_field.label(row),"助战" if id in b.current.friends else "增援敌军"])
			break


func _advance_row(row: Dictionary, dt: float, protected: bool) -> void:
	var at := point(row)
	var dist := _here.distance_to(at)
	if dist > 460.0 or row.units.is_empty():
		if bodies.has(row.id):
			_unload(row.id)
		return
	var id: String = row.id
	var intent := "巡行"
	var base := _base(row)
	var goal := base
	var seconds := _tick + posmod(hash(id),99)
	goal += Vector2.from_angle(seconds * 0.072) * 21.0
	# 已察觉的目标拉开一段距离才脱离。巡军追出辖区后先回防，避免在边缘反复折返。
	var previous: String = modes.get(id,"")
	var sight := LOSE_SIGHT if previous in ["追击","避战"] else SIGHT
	var limit := PATROL_RANGE if row.kind == "patrol" else ROAM_RANGE
	var returning := at.distance_to(base) > limit * (0.4 if previous == "回防" else 1.0)
	if row.resume > _field.local_time(row.local):
		intent = "整队"
		goal = at
	elif returning:
		intent = "回防"
		goal = base
	elif not protected and dist < sight and _game._clock.minute >= _game.battle.grace_until:
		var h: float = _surface.call(at.x,at.y)
		var slope := absf(h - _hero.global_position.y) / maxf(dist,2.0)
		intent = _field.approach(row,_game.morale,_danger,slope)
		if intent == "追击":
			goal = _here
		elif intent == "避战":
			goal = at + _here.direction_to(at) * 36.0
	# 有实际守军的城门将追至近处的敌队赶离城墙。不得借巡军或截击目标再次越墙。
	var repelled := false
	var local: Dictionary = _world.recruit_street.place
	if protected and not local.is_empty() and _field.status(row)=="敌对" and _game.war.garrisons.has(local.id) and _field._available_guards(local.id)>0:
		var center := Vector2(local.center.x,local.center.z)
		var margin := maxf(absf(at.x-center.x),absf(at.y-center.y))-float(local.half)
		if margin < 52.0 and dist<96.0:
			repelled = true
			intent = "避战"
			goal = at + center.direction_to(at)*62.0
	var best := minf(4.0 if returning else 52.0,dist if intent == "追击" else INF)
	for other: Dictionary in nearby.values():
		if repelled:
			break
		if other.id == id or other.units.is_empty() or not _field.rivals(row,other) \
				or row.resume > _field.local_time(row.local) or other.resume > _field.local_time(other.local):
			continue
		var d := at.distance_to(point(other))
		if d >= best:
			continue
		best = d
		if d < 4.0:
			if not _field.clash(row,other).is_empty():
				_unload(id)
				_unload(other.id)
			_next_scan = 0.0
			return
		if _field.power(row.units,row.morale) >= _field.power(other.units,other.morale) * 0.66:
			goal = point(other)
			intent = "截击"
		else:
			goal = at + point(other).direction_to(at) * 40.0
			intent = "避战"
	var pace := float(Parties.TYPES[row.kind][3])
	if intent == "巡行":
		pace *= 0.45
	var next := at.move_toward(goal,dt * pace)
	if next != at and _outside(next,12.0) and _dry(next):
		var offset := next - base
		row.dx = offset.x
		row.dz = offset.y
	if goal != at:
		_directions[id] = at.direction_to(goal)
	modes[id] = intent
	if dist <= DETAIL and not bodies.has(id) and not _world.recruit_street.inside():
		_instantiate(row,at)
	elif (dist > DETAIL + 19.0 or _world.recruit_street.inside()) and bodies.has(id):
		_unload(id)
	if bodies.has(id):
		var hostile := _field.status(row) == "敌对"
		for a: Fighter in bodies[id]:
			if a.hostile != hostile:
				a.set_hostility(hostile)


func _visible_path(at: Vector2) -> bool:
	var start := _hero.global_position + Vector3.UP * 1.3
	var goal := Vector3(at.x,_surface.call(at.x,at.y)+1.2,at.y)
	var q := PhysicsRayQueryParameters3D.create(start,goal,1,[_hero.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider is Fighter


func _show_units(dt: float, allow: bool) -> void:
	var best := TALK_DISTANCE
	var can_attack := allow and _game._clock.minute >= _game.battle.grace_until
	_selected = ""
	for id: String in bodies.keys():
		var row: Dictionary = nearby.get(id,{})
		if row.is_empty() or row.units.is_empty():
			_unload(id)
			continue
		var pos := point(row)
		var dist := _here.distance_to(pos)
		var dir: Vector2 = _directions.get(id,Vector2.DOWN)
		var right := Vector2(dir.y,-dir.x)
		var list: Array = bodies[id]
		var status := _field.status(row)
		var focus := allow and status != "敌对" and dist < best and _visible_path(pos)
		var hostile: bool = can_attack and status == "敌对" and row.resume <= _field.local_time(row.local)
		var pursuing: bool = modes.get(id,"") == "追击"
		if focus:
			_selected = id
			best = dist
		for i in list.size():
			var a: Fighter = list[i]
			var offset := Ranks.offset(0,i,list.size())
			a.march_to(pos+right*offset.x+dir*offset.y,dir,dt,_surface)
			if hostile and a.can_engage(_hero,pursuing) and engage(id):
				return


func _text(value: String) -> void:
	prompt.visible = value != ""
	if prompt.visible and prompt.text != value:
		prompt.text = value


func directory() -> Array:
	var entries := []
	for row: Dictionary in nearby.values():
		if row.units.is_empty():
			continue
		var delta := point(row) - _point()
		var bearing: String = DIRS[posmod(roundi(delta.angle() * 4.0 / PI),8)]
		var mode: String = modes.get(row.id,"巡行")
		var men := Parties.count(row.units)
		if _game.battle.current.get("lost",{}).has(row.id):
			mode = "交战"
			men = _game.battle.remaining(row.id)
		entries.append({"id":row.id, "name":_field.label(row), "status":_field.status(row), "mode":mode,
				"direction":bearing, "distance":delta.length(), "ll":_ll(point(row)), "men":men, "row":row})
	entries.sort_custom(func(a,b):return a.distance < b.distance)
	return entries


func _guide() -> String:
	if _selected!="" and nearby.has(_selected):
		return _field.label(nearby[_selected])+"　·　"+Keys.caption("interact")+" 交谈"
	if _field.tracking == "" or not _field.groups.has(_field.tracking):
		return ""
	var row: Dictionary = _field.groups[_field.tracking]
	var d := point(row) - _here
	var dir: String = DIRS[posmod(roundi(d.angle() * 4.0/PI),8)]
	return "%s　·　%s %d 米" % [_field.label(row),dir,roundi(d.length())]


func chased_into(post: String) -> bool:
	if post=="":
		return false
	if _game.active_battle or (post==_threat_post and _tick<=_threat_until):
		return true
	for id: String in modes:
		if modes[id]=="追击" and nearby.has(id) and not nearby[id].units.is_empty() and _point().distance_to(point(nearby[id])) <= LOSE_SIGHT:
			return true
	return false


func _gate_check(street) -> void:
	if street.place.is_empty():
		return
	var post: String = street.place.get("id","")
	var center: Vector3 = street.place.center
	var span := maxf(absf(_here.x-center.x),absf(_here.y-center.z)) - float(street.place.half)
	if absf(span)>35.0:
		return
	if _game.active_battle:
		_threat_post = post
		_threat_until = _tick+6.
		return
	# 进保护范围的前一帧记下追兵，不能让回防先清掉此次入城状态。
	for id: String in modes:
		if modes[id]=="追击" and nearby.has(id) and not nearby[id].units.is_empty() and _here.distance_to(point(nearby[id]))<=LOSE_SIGHT:
			_threat_post = post
			_threat_until = _tick+6.
			break


func _physics_process(delta: float) -> void:
	if _world == null or not is_instance_valid(_hero) or _world.state != _world.St.GAME \
			or _world._traveling or _world.boot_layer != null or _world._soul:
		if is_instance_valid(prompt):
			prompt.hide()
			brief.hide()
		return
	if _game.parties != _field:
		reset()
		_field = _game.parties
	if _hero.is_defeated():
		if _game.active_battle:
			finish("defeat")
		return
	var street = _world.recruit_street
	var hidden: bool = _world.sheet_open or _world.map_open or _world.wait_menu.visible or _world.tab_held or _world.journey.book.visible or _world.journey.town_menu.expanded
	if not brief.report.is_empty():
		brief.refresh_stock(_game.ground.pieces)
		brief.step(delta,hidden or street.inside())
	_here = _point()
	_tick += delta
	_gate_check(street)
	if _game.active_battle:
		if _game.battle.current.is_empty():
			prompt.hide()
			return
		if not line.deployed(Battle.PLAYER):
			scan()
			_deploy()
		if hidden:
			prompt.hide()
			return
		var b := _game.battle
		var c := b.current
		if street.inside() or _here.distance_to(_terrain.world_xz(c.lon,c.lat)) > 180.0:
			finish("retreat")
			return
		_aid(delta)
		var result := line.step(delta,true)
		if result != "":
			finish(result)
		elif not b.current.is_empty():
			prompt.position.y = 71.0
			_text("我方 %d　·　遭遇 %s　·　敌方 %d　　　撤离战场可脱战" % [1+b.side_count(false),_field.label(_field.groups[c.target]),b.side_count(true)])
		return
	_next_scan -= delta
	if _next_scan <= 0.0 or _here.distance_squared_to(_last) > 14400.0 or _site != street.place.get("id","") or _country != _game._clock.country or _politics != _game.war.revision:
		scan()
	if hidden:
		prompt.hide()
		_selected = ""
		return
	var protected: bool = street.inside() or _game.rules.origin == "" or not _outside(_here,9.0)
	_think -= delta
	if _think <= 0.0:
		var interval := minf(0.60,0.32 - _think)
		_think = 0.32
		if _game.armies.revision != _last_revision or _last_morale != _game.morale or _last_departing != street.runners.size():
			_last_departing = street.runners.size()
			_last_morale = _game.morale
			_last_revision = _game.armies.revision
			_danger = _field.player_power(_game.morale,street.departing())
		for row: Dictionary in nearby.values():
			_advance_row(row,interval,protected)
			if _game.active_battle:
				return
	if not bodies.is_empty():
		_show_units(delta,not protected)
		if _game.active_battle:
			prompt.hide()
			return
	else:
		_selected = ""
	var guide := _guide()
	if guide != "":
		var below_column: bool = _world.field_column != null and _world.field_column.waiting_offset().length()>6.0
		prompt.position.y = 93.0 if below_column else 60.0
	_text(guide)
