extends SceneTree
## 真实网格在地表上的投影 + 斜坡县治的物理扫掠。不会读写战役存档。
const City := preload("res://scripts/settlements/city.gd")
const Town := preload("res://scripts/settlements/recruit_town.gd")
const Plan := preload("res://scripts/settlements/street_plan.gd")
const Blocks := preload("res://scripts/settlements/city_blocks.gd")
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
var errors := 0
var checks := 0
var shapes := {}
var slope := 0.0
var origin := Vector3(273.5,38.1,-474.6)


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		if errors < 32:
			print("[街巷] FAIL ",note)
		errors += 1


func _ground(x: float, z: float) -> float:
	return origin.y + slope*((x-origin.x)*.043+(z-origin.z)*.022+sin((z-origin.z)*.38)*.18)


func _roof(item: Plan.Piece) -> Rect2:
	var key := item.key
	if not shapes.has(key):
		var mesh: Mesh = City._mods[key][0]
		shapes[key] = mesh.get_aabb()
	var transform := Transform3D(Basis(Vector3.UP,item.yaw),Vector3(item.at.x,0.,item.at.y))
	var bounds: AABB = transform * shapes[key]
	return Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)


func _roofs(plan: Plan, label: String) -> void:
	# 邻域只查一次，避免几千栋房子两两比较。
	var buckets := {}
	var total := 0
	var street_cells := {}
	for road: Rect2 in plan.streets:
		for ix in range(floori(road.position.x/32.)-1,floori(road.end.x/32.)+2):
			for iz in range(floori(road.position.y/32.)-1,floori(road.end.y/32.)+2):
				street_cells.get_or_add(Vector2i(ix,iz),[]).append(road)
	for item in plan.parts:
		if item.key == "" or item.size.x < 2. or item.size.z < 2.:
			continue
		var rect := _roof(item).grow(-.025)
		var tile := Vector2i((item.at/32.).floor())
		for j in range(-1,2):
			for i in range(-1,2):
				for other in buckets.get(tile+Vector2i(i,j),[]):
					var overlap := rect.intersection(other[0])
					if overlap.has_area():
						_check(false,"%s 檐口相交 %s%s / %s%s 重合%s" % [
								label,item.key,item.at,other[1],other[2],overlap.size])
		buckets.get_or_add(tile,[]).append([rect,item.key,item.at])
		for road: Rect2 in street_cells.get(tile,[]):
			_check(not road.intersects(rect),"%s 大街穿屋 %s %s" % [label,item.key,item.at])
		total += 1
	_check(total > 24,label+" 住宅和商户齐全")
	print("[街巷] ",label," 屋面 ",total," 地块 ",plan.courts.size()+plan.squares.size()," 街巷 ",plan.lanes.size())


func _walk(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, why: String) -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = .44
	capsule.height = 1.8
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY,a+Vector3.UP*.96)
	var clear := space.intersect_shape(query,1).is_empty()
	query.motion = b-a
	var sweep := space.cast_motion(query)
	_check(clear and sweep.size()==2 and sweep[0]>=1.,why+" "+str(a)+" → "+str(b))


func _town(site: String, grade: float) -> void:
	slope = grade
	var town := Town.new()
	root.add_child(town)
	var info := {"name":site,"id":site,"country":"秦","lat":34.4,"lon":109.2}
	var data := town.build(info,origin,_ground)
	var plan := Plan.new(Town.EXIT,site)
	Quarter.draw(plan,true,false)
	_roofs(plan,site)
	_check(data.shops.size()==8 and data.routes.size()==12 and data.wards.size()==12 and data.gather_size==3,"四坊与八处商户、公署")
	_check(data.paving.get_data() == plan.paving().get_data(),"相同编号重建的路网一致")
	await physics_frame
	await physics_frame
	var state := town.get_world_3d().direct_space_state
	for i in data.routes.size():
		var path: PackedVector3Array = data.routes[i]
		_check(absf(path[-1].z-origin.z)>Town.HALF+20. and data.wards[i]==Quarter.NAMES[i/3],"镇外终点和坊名")
		for n in path.size()-1:
			_walk(state,path[n],path[n+1],site+"应募")
	for shop in data.shops:
		var at: Vector3 = shop.at
		_check(absf(at.y-_ground(at.x,at.z))<.005,site+" 店主贴地 "+shop.name)
		var center := Vector3(origin.x,_ground(origin.x,at.z),at.z)
		if shop.has("approach"):
			var path: Array = shop.approach
			for i in path.size():
				var point: Vector2 = path[i]
				var next := origin+Vector3(point.x,0.,point.y)
				next.y = _ground(next.x,next.z)
				if i>0:
					_walk(state,center,next,site+" 通往公署前巷")
				center = next
		_walk(state,center,at,site+" 通往"+shop.name)
		_walk(state,at,at+shop.facing*1.8,site+" F交谈 "+shop.name)
	for gate in plan.gates:
		var a := origin+Vector3(gate.x,0.,gate.z)
		var b: Vector3 = a+Vector3.RIGHT*gate.side*12.
		_walk(state,a-Vector3.RIGHT*gate.side*3.,b,site+" 进入"+gate.name)
	town.free()


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	City._load_modules()
	_check(Plan.GOODS.get_item_list().size()==9,"九组坊市道具")
	for index in Plan.GOODS.get_item_list():
		var model := Plan.GOODS.get_item_mesh(index)
		_check(model.get_surface_count()==1 and model.get_aabb().has_volume() and Plan.goods(model.resource_name)==model,"街景道具同源和绘制面")
	await _town("戏",1.)
	await _town("阳关",-1.)
	await _town("安邑",0.)
	for row in [["咸阳","xianyang",1500.],["栎阳","yueyang",420.],["邯郸","handan",760.]]:
		var plan := Blocks.draw(row[1],row[2])
		_roofs(plan,row[0])
		_check(plan.gates.size()==4 and plan.shops.size()>=10,row[0]+" 主街坊门与商铺")
		var rooms := plan.shops.filter(func(s):return s.page=="inn").size()
		var wine := plan.shops.filter(func(s):return s.page=="tavern").size()
		_check(plan.shops.any(func(s):return s.page=="official") and rooms==wine and rooms>=2,row[0]+" 官署和成对客舍酒肆")
		_check(plan.extent==row[2],row[0]+" 铺地覆盖全城")
		if row[1]=="xianyang":
			var sectors := {}
			var buildings := 0
			for item in plan.parts:
				if item.key.begins_with("cn_house"):
					buildings += 1
					sectors[Vector2i(((item.at+Vector2.ONE*1500.)/300.).floor())] = true
			print("[街巷] 外郭宅舍 ",buildings," 分区 ",sectors.size()," 城务地址 ",plan.shops.size()," 构件 ",plan.parts.size())
			_check(buildings>4000 and sectors.size()>=94 and rooms>=5,"四面外郭、新里巷与客舍全城分布")
	_check(not shapes.is_empty(),"使用真实建筑")
	print("[街巷] 核对 ",checks," 项，失败 ",errors)
	quit(0 if errors==0 else 1)
