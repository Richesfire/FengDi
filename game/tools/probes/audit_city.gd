extends SceneTree
## 独立读场景与碰撞，不创建人物或存档。--script res://tools/probes/audit_city.gd
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const City := preload("res://scripts/settlements/city.gd")
const Blocks := preload("res://scripts/settlements/city_blocks.gd")
const Layout := preload("res://scripts/settlements/city_kit2.gd")
const Plan := preload("res://scripts/settlements/street_plan.gd")
var _errors := 0


func _initialize() -> void:
	_audit.call_deferred()


func _check(value: bool, detail: String) -> void:
	if not value:
		_errors += 1
		if _errors<24:
			print("[布城] FAIL ",detail)


func _audit() -> void:
	TG.ensure_loaded()
	City._load_modules()
	var city := {"name":"咸阳","kind":"都","lon":108.71,"lat":34.33,"id":"xianyang"}
	var plan := Blocks.draw(city.id,1500.)
	var tiles := {}
	var tally := {}
	var roofs := 0
	var lanes := {}
	for road: Rect2 in plan.streets:
		for x in range(floori(road.position.x/32.)-1,floori(road.end.x/32.)+2):
			for y in range(floori(road.position.y/32.)-1,floori(road.end.y/32.)+2):
				lanes.get_or_add(Vector2i(x,y),[]).append(road)
	for item in plan.parts:
		if item.key.is_empty() or item.size.x<2. or item.size.z<2.:
			continue
		roofs += 1
		var mesh: Mesh = City._mods[item.key][0]
		var tr := Transform3D(Basis(Vector3.UP,item.yaw),Vector3(item.at.x,0.,item.at.y))
		var box := tr*mesh.get_aabb()
		var rect := Rect2(box.position.x,box.position.z,box.size.x,box.size.z).grow(-.025)
		var tile := Vector2i((item.at/32.).floor())
		_check(Rect2(-1480.,-1480.,2960.,2960.).encloses(rect),"侵占巡逻道 "+str(item.at))
		_check(not Blocks._reserved(rect),"侵占宫署、军营、仓场 "+str(item.at))
		for s: float in [-1.,1.]:
			_check(not Rect2(750.*s-114.,36.,228.,228.).intersects(rect),"侵占市墙 "+str(item.at))
		for i in range(-1,2):
			for j in range(-1,2):
				for other: Rect2 in tiles.get(tile+Vector2i(i,j),[]):
					_check(not rect.intersects(other),"檐口相交 "+str(item.at))
		for road: Rect2 in lanes.get(tile,[]):
			_check(not road.intersects(rect),"主街穿屋 "+str(item.at))
		tiles.get_or_add(tile,[]).append(rect)
		var key := Vector2i(((item.at+Vector2.ONE*1500.)/300.).floor())
		tally[key] = tally.get(key,0)+1
	print("[布城] 屋面 ",roofs," 已分配街区 ",tally.size(),"/100　铺面 ",plan.squares.size(),"　巷段 ",plan.lanes.size())
	_check(tally.size()>=94 and roofs>=5000,"城内存在大片未规划的街区")
	var kit := Layout.new()
	root.add_child(kit)
	kit.build(city,0.,0.,1500.,TG.height_ll(city.lon,city.lat,0.))
	var initial := kit.districts.active
	var max_count := initial
	var space := kit.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = .38
	cap.height = 1.74
	for shop: Dictionary in kit.quarter.shops:
		var point: Vector3 = shop.at
		kit.districts.update(Vector2(point.x,point.z))
		await physics_frame
		await physics_frame
		max_count = maxi(max_count,kit.districts.active)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = cap
		query.transform = Transform3D(Basis.IDENTITY,point+Vector3.UP*.94)
		query.motion = shop.facing*1.95
		_check(space.intersect_shape(query,1).is_empty() and space.cast_motion(query)[0]>=1.,"门前不能站立 "+shop.name+str(point))
	for pos: Vector2 in [Vector2(1430,1350),Vector2(-1280,-1070),Vector2(0.,-1475),Vector2(0.,1450),Vector2(-1440.,0.),Vector2(1440.,0.)]:
		kit.districts.update(pos)
		await physics_frame
		_check(kit.districts.active>100,"外郭缺碰撞 "+str(pos))
		max_count = maxi(max_count,kit.districts.active)
	kit.districts.update(Vector2(-4000.,8000.))
	_check(kit.districts.active==0,"离城后碰撞未释放")
	kit.districts.update(Vector2.ZERO)
	_check(kit.districts.active==initial and max_count<kit.districts.total/4,"回城激活范围不一致或一次加载过多")
	print("[布城] 入口 ",kit.quarter.shops.size()," 中心碰撞 ",initial," 峰值 ",max_count," 全城 ",kit.districts.total)
	await process_frame
	kit.free()
	print("[布城] ","PASS" if _errors==0 else "FAIL 共 %d 项"%_errors)
	quit(0 if _errors==0 else 1)
