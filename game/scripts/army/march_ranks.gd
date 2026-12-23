extends Node3D
## 普通兵按阶批绘。英雄使用独立编号安排队位。出场锁定和跑向城外的新募者不再重复绘制。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
const LIMIT := 256
const PEOPLE_LIMIT := 16
const LOOKS := [
	preload("res://assets/march/rank1.res"), preload("res://assets/march/rank2.res"),
	preload("res://assets/march/rank3.res"), preload("res://assets/march/rank4.res"),
	preload("res://assets/march/rank5.res"), preload("res://assets/march/rank6.res"),
	preload("res://assets/march/guest0.res"), preload("res://assets/march/guest1.res"),
	preload("res://assets/march/guest2.res")]
const POSES := preload("res://assets/march/poses.res")
const SKIN := preload("res://shaders/march.gdshader")
var soldiers := 0
var companions: Array[String] = []
var _game: Campaign
var _street: Street
var _surface: Callable
var _revision := -1
var _running := -1
var _ranks := {}
var _order := []
var _skin := ShaderMaterial.new()
var _phase := Vector2.ZERO
var _gait := 0.0
var _dirty := true
var _cars := 0
var orders := {}
var _positions := {}
var _totals := {}
var _animated := false


var _escort := []


func set_escort(ids: Array) -> void:
	if ids!=_escort:
		_escort = ids
		_revision = -1
		_dirty = true


func regroup() -> void:
	if not orders.is_empty():
		orders.clear()
		_revision = -1
		_positions.clear()
		_dirty = true
		_animated = false


func issue(groups:Array,kind:String,value:Variant,facing:Vector2) -> void:
	var lateral := 0.0
	var spans := {}
	for g in groups:
		var span := 3.0+2.4*ceilf(sqrt(float(_totals.get(g,1))))
		spans[g] = lateral+span*0.5
		lateral += span
	for g in groups:
		var order: Dictionary = orders.get(g,{"shape":0,"follow":true,"face":Vector2.ZERO})
		match kind:
			"follow":
				order.follow = true
				order.face = Vector2.ZERO
				order.erase("hold")
			"move":
				order.target = value+Vector2(facing.y,-facing.x)*(float(spans[g])-lateral*0.5)
				order.follow = false
				order.face = facing
				order.erase("hold")
			"hold":
				order.follow = false
				order.hold = true
				order.face = facing
				order.target = _centroid(g)
			"shape":
				order.shape = int(value)
				order.erase("hold")
			"face":
				order.face = facing
			_:
				order[kind] = value
		orders[g] = order
	_dirty = true


func _centroid(group:int) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for row: Array in _order:
		if row[3]==group and _positions.has(row[2]):
			sum += _positions[row[2]]
			n += 1
	return sum/maxi(1,n)


static func offset(shape:int,i:int,n:int) -> Vector2:
	var columns := maxi(1,ceili(sqrt(float(n)*2.5)))
	var step := 1.5
	match shape:
		1:
			step = 1.04
		2:
			step = 2.8
		3:
			return Vector2.from_angle(TAU*i/maxi(1,n))*maxf(1.2,0.27*n) if n>1 else Vector2.ZERO
		4:
			columns = ceili(sqrt(float(n)))
		5:
			var row := floori(sqrt(float(i)))
			return Vector2((i-row*row-row)*1.32,-row*1.68)
		6:
			columns = 1
		7:
			var jitter := Vector2(posmod(hash([i,7]),100),posmod(hash([i,11]),100))/100.0
			return offset(2,i,n)+(jitter-Vector2.ONE*0.5)*1.15
	var line := floori(float(i)/columns)
	var count := mini(columns,n-line*columns)
	return Vector2((i%columns-(count-1)*0.5)*step,-line*step)


func _ordered(info:Array,normal:Vector2,dt:float,tr:Transform2D) -> Transform2D:
	var g:int = info[3]
	var key:int = info[2]
	var prev:Vector2 = _positions.get(key,normal)
	var order:Dictionary = orders[g]
	var f:Vector2 = order.face if order.face!=Vector2.ZERO else tr.y
	var side := Vector2(f.y,-f.x)
	var destination := normal
	if not order.follow or order.shape!=0:
		var spot := offset(order.shape,info[4],_totals[g])
		var center:Vector2 = order.target if not order.follow else tr.origin+tr.x*float(_wings.get(g,0))
		destination = center+side*spot.x+f*spot.y
	if order.get("hold",false):
		destination = prev
	var next := prev.move_toward(destination,dt*5.6)
	if prev.distance_squared_to(next)>0.00001:
		f = prev.direction_to(next)
		_animated = true
	_positions[key] = next
	return Transform2D(Vector2(f.y,-f.x),f,next)


var _wings := {}


func _space_groups() -> void:
	_wings.clear()
	var size_ := 0.0
	for g in _totals:
		var span := 3.5+2.5*ceilf(sqrt(float(_totals[g])*2.5))
		_wings[g] = size_+span*0.5
		size_ += span
	for g in _wings:
		_wings[g] -= size_*0.5


func setup(game: Campaign, street: Street, ground: Callable) -> void:
	_game = game
	_street = street
	_surface = ground
	_skin.shader = SKIN
	_skin.set_shader_parameter("poses",POSES)


func _rebuild() -> void:
	_revision = _game.armies.revision
	_running = _street.runners.size()
	_cars = _game.carts
	var leaving := _street.departing()
	var army := _game.armies.roster()
	var away: Array = _game.armies.pending_battle("player").get("members",[])
	var counts := {}
	companions.clear()
	_order.clear()
	_totals.clear()
	for p: Dictionary in army.members:
		if p.id in away or p.id in _escort or not p.alive:
			continue
		if companions.size()>=PEOPLE_LIMIT:
			break
		var look := 6+posmod(hash(p.id),3)
		companions.append(p.id)
		_order.append([look,int(counts.get(look,0)),hash(p.id),0,0])
		counts[look] = counts.get(look,0)+1
	soldiers = 0
	for t: Dictionary in army.units:
		var n := mini(LIMIT-soldiers,_game.armies.available(t.id)-int(leaving.get(t.id,0)))
		if n<=0:
			continue
		var look := clampi(int(t.tier)-1,0,5)
		var g := _game.armies.division(t.id)
		var first := int(_totals.get(g,0))
		for i in n:
			_order.append([look,int(counts.get(look,0))+i,hash([t.id,i]),g,first+i])
		_totals[g] = first+n
		counts[look] = counts.get(look,0)+n
		soldiers += n
		if soldiers==LIMIT:
			break
	_space_groups()
	var present := {}
	for row: Array in _order:
		if _positions.has(row[2]):
			present[row[2]] = _positions[row[2]]
	_positions = present
	for key: int in _ranks.keys():
		if not counts.has(key):
			var unused: MultiMeshInstance3D = _ranks[key]
			unused.hide()
			unused.queue_free()
			_ranks.erase(key)
	for key: int in counts:
		if not _ranks.has(key):
			var batch := MultiMeshInstance3D.new()
			add_child(batch)
			var mesh := MultiMesh.new()
			mesh.transform_format = MultiMesh.TRANSFORM_3D
			mesh.use_custom_data = true
			mesh.mesh = LOOKS[key]
			batch.multimesh = mesh
			batch.material_override = _skin
			_ranks[key] = batch
		var group: MultiMesh = _ranks[key].multimesh
		group.instance_count = counts[key]
	for info: Array in _order:
		var seed_: int = info[2]
		_ranks[info[0]].multimesh.set_instance_custom_data(info[1],Color(
				posmod(seed_,107)/107.0, posmod(seed_,53)/53.0, posmod(seed_,29)/28.0, 1.0))
	_dirty = true


func tick(dt: float, route: Callable, speed: float, nearby: bool, moving: bool) -> void:
	if _revision != _game.armies.revision or _running != _street.runners.size() or _cars != _game.carts:
		_rebuild()
	if not nearby or _order.is_empty():
		_dirty = true
		return
	var gait := 0.0 if speed<0.12 else (1.0 if speed<2.6 else 2.0)
	_gait = move_toward(_gait,gait,dt*6.5)
	_phase.x = fposmod(_phase.x+dt/5.833333,1.0)
	_phase.y = fposmod(_phase.y+dt*clampf(speed/2.75,0.48,1.8),1.0)
	_skin.set_shader_parameter("phase",_phase)
	_skin.set_shader_parameter("gait",_gait)
	if not _dirty and not moving and not _animated:
		return
	_animated = false
	_dirty = false
	var width := clampi(ceili(sqrt(soldiers*0.62)),2,10)
	# 第一排在车尾，后排沿前排的弧线转向。最内侧两名士兵仍能留出一个身位。
	var gap := 1.79
	var turn := minf(0.31,0.72/maxf(1.0,(width-1)*0.695))
	var depth := 0.0 if _cars==0 else 4.25+floori((mini(_cars,12)-1)*0.5)*7.15
	var start := 0
	var previous: Transform2D = route.call(depth)
	var origin := previous
	origin.origin -= origin.y*ceilf(companions.size()/4.0)*gap
	while start<_order.size():
		var leader := start<companions.size()
		var count := mini(4,companions.size()-start) if leader else mini(width,_order.size()-start)
		var tr := previous
		if start>0:
			var behind: Transform2D = route.call(depth+2.8)
			var pull := previous.origin-behind.origin
			var steer := previous.y.angle_to(pull) if pull.length_squared()>0.01 else 0.0
			var f := previous.y.rotated(clampf(steer,-turn,turn))
			var mid := (previous.y+f).normalized()
			tr = Transform2D(Vector2(f.y,-f.x),f,previous.origin-mid*gap)
		previous = tr
		var front := Vector3(tr.y.x,0,tr.y.y)
		var axis := Basis(Vector3(tr.x.x,0,tr.x.y),Vector3.UP,front)
		for i in count:
			var info: Array = _order[start+i]
			var seed_: int = info[2]
			var x := (i-(count-1)*0.5)*1.39
			var pos := tr*Vector2(x+(posmod(seed_,19)-9)*0.010,(posmod(seed_,23)-11)*0.014)
			var heading := axis
			var before:Vector2 = _positions.get(seed_,pos)
			var commanded := orders.has(info[3])
			if commanded:
				var chosen := _ordered(info,pos,dt,origin)
				pos = chosen.origin
				heading = Basis(Vector3(chosen.x.x,0,chosen.x.y),Vector3.UP,Vector3(chosen.y.x,0,chosen.y.y))
			else:
				_positions[seed_] = pos
			if commanded or not orders.is_empty():
				var batch:MultiMesh = _ranks[info[0]].multimesh
				var anim := batch.get_instance_custom_data(info[1])
				anim.a = 0.0 if commanded and pos.distance_squared_to(before)<0.00001 else (0.5 if commanded else 1.0)
				batch.set_instance_custom_data(info[1],anim)
			var y := float(_surface.call(pos.x,pos.y))
			var scale_ := 0.932+posmod(seed_,8)*0.008
			var pose := Transform3D(heading.scaled(Vector3.ONE*scale_),Vector3(pos.x,y,pos.y))
			_ranks[info[0]].multimesh.set_instance_transform(info[1],pose)
		start += count
		depth += gap

## 返回当前帧已经绘出的实例。无队列、超出渲染范围或正在出战时不伪造站位。
func member_pose(id: String, hero: bool) -> Variant:
	if _dirty or not is_visible_in_tree():
		return null
	var seed_id := hash(id) if hero else hash([id,0])
	for info: Array in _order:
		if info[2] == seed_id and (int(info[0]) >= 6) == hero:
			var batch: MultiMeshInstance3D = _ranks[info[0]]
			return batch.global_transform * batch.multimesh.get_instance_transform(info[1])
	return null
