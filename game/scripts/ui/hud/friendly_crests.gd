extends Control
## 战阵和行军队列共用一次投影。只给己方与友军绘旗，敌军与中立者不进候选队列。
const Crest := preload("res://scripts/ui/common/army_crest.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const MAX_MARKS := 60
const RANGE_SQ := 96.0*96.0
var _world: Node
var _director: Node
var _game: Campaign
var _camera: Camera3D
var _flags := {}
var _points := []
var _rays := {}
var _time := 0.
var _frame_id := 0
var drawn := 0


func setup(world: Node, director: Node) -> void:
	_world = world
	_director = director
	_game = world.campaign
	name = "FriendlyCrests"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = -1


func _allowed() -> bool:
	return Keys.marker_opacity>0.001 and _world.state==_world.St.GAME and not (_world._traveling or _world._soul or _world.boot_layer!=null \
			or _world.sheet_open or _world.map_open or _world.tab_held or _world.wait_menu.visible or _world.recruit_dialog.visible \
			or _world.journey.book.visible or _world.journey.town_menu.expanded or _world.player.is_defeated())


func _candidate(id: int, at: Vector3, nation: String) -> void:
	var d := _camera.global_position.distance_squared_to(at)
	if d>RANGE_SQ or d<1.2 or _camera.is_position_behind(at):
		return
	var p := _camera.unproject_position(at)
	if not Rect2(Vector2.ZERO,size).grow(-10.).has_point(p):
		return
	_points.append({"id":id,"at":at,"nation":nation,"d":d})


func _actors(rows: Array, battle: bool) -> void:
	for actor in rows:
		if not is_instance_valid(actor) or actor.hostile or actor.is_dead() or not actor.is_visible_in_tree():
			continue
		var side := ""
		if actor.company!=Campaign.Battle.PLAYER:
			var company: Dictionary = _game.parties.groups.get(actor.company,{})
			if company.is_empty() or (not battle and _game.parties.status(company)!="友军"):
				continue
			side = company.country if company.country!="" else actor.company
		_candidate(actor.get_instance_id(),actor.global_position+Vector3.UP*(2.72 if actor.mounted else 2.15),side)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_world) or not is_instance_valid(_director):
		return
	if not _allowed():
		if visible:
			hide()
			_points.clear()
			drawn = 0
		return
	_camera = get_viewport().get_camera_3d()
	if not is_instance_valid(_camera):
		hide()
		return
	show()
	_time += delta
	_frame_id += 1
	_points.clear()
	var watch = _world.recruit_street.watch if is_instance_valid(_world.recruit_street) else null
	if watch!=null and not watch.actors.is_empty() and not Keys.held("names") and _game.war.attitude(watch.nation)=="友军":
		for row: Dictionary in watch.actors.values():
			_candidate(row.actor.get_instance_id(),row.actor.global_position+Vector3.UP*2.11,watch.nation)
	if _game.active_battle:
		_actors(_director.line.actors,true)
	else:
		for rows: Array in _director.bodies.values():
			_actors(rows,false)
		var ranks = _world.field_column.ranks if is_instance_valid(_world.field_column) else null
		if ranks!=null and not Keys.held("names"):
			var escort = _world.field_column.escort
			for id: String in escort.members:
				_candidate(-absi(hash(id))-1,escort.members[id].actor.global_position+Vector3.UP*2.08,"")
		if ranks!=null and ranks.is_visible_in_tree() and not ranks._dirty:
			for row: Array in ranks._order:
				var batch: MultiMeshInstance3D = ranks._ranks[row[0]]
				var pose := batch.global_transform*batch.multimesh.get_instance_transform(row[1])
				_candidate(-absi(int(row[2]))-1,pose.origin+Vector3.UP*2.06,"")
	_points.sort_custom(func(a,b): return a.d<b.d)
	if _points.size()>MAX_MARKS:
		_points.resize(MAX_MARKS)
	var count := 0
	var space := _camera.get_world_3d().direct_space_state
	for row: Dictionary in _points:
		var stamp: Dictionary = _rays.get(row.id,{})
		if stamp.is_empty() or _time>=stamp.until or _camera.global_position.distance_squared_to(stamp.from)>1.4:
			if count>=14:
				continue
			count += 1
			var ray := PhysicsRayQueryParameters3D.create(_camera.global_position,row.at,1)
			ray.exclude = [_world.player.get_rid()]
			var hit := space.intersect_ray(ray)
			var clear := hit.is_empty() or hit.collider is CharacterBody3D
			_rays[row.id] = {"from":_camera.global_position,"clear":clear,"until":_time+0.12+posmod(int(row.id),6)*.009}
	if _frame_id%180==0:
		for id in _rays.keys():
			if _time>_rays[id].until+.7:
				_rays.erase(id)
	queue_redraw()


func _draw() -> void:
	drawn = 0
	if not visible or _points.is_empty() or not is_instance_valid(_camera) or Keys.marker_opacity<=0.001:
		return
	var boxes: Array[Rect2] = []
	var k := clampf(minf(size.x/1440.,size.y/810.),.7,2.6)
	for row: Dictionary in _points:
		if not _rays.get(row.id,{}).get("clear",false) or _camera.is_position_behind(row.at):
			continue
		var at := _camera.unproject_position(row.at)
		var dist := sqrt(float(row.d))
		var radius := lerpf(14.,7.,smoothstep(6.,68.,dist))*k
		var box := Rect2(at-Vector2.ONE*(radius+1),Vector2.ONE*2.*(radius+1))
		var overlap := false
		for taken: Rect2 in boxes:
			if box.intersects(taken):
				overlap = true
				break
		if overlap:
			continue
		var fade := Keys.marker_opacity * smoothstep(1.2,3.45,dist)*(1.-smoothstep(65.,96.,dist))
		if fade<.02:
			continue
		boxes.append(box)
		var own: bool = row.nation==""
		if not own and not _flags.has(row.nation):
			_flags[row.nation] = Crest.Identity.banner(row.nation)
		Crest.badge(self,_game.identity.flag if own else _flags[row.nation],at,radius,not own,fade)
		drawn += 1
