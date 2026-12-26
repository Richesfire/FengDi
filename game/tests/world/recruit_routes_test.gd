extends SceneTree
## godot --headless --path game --script res://tests/world/recruit_routes_test.gd -- --fresh
## 每种城建包选一处，沿真实城墙与院落逐段扫过人形胶囊，另核对无碰撞街景。
const Cities := preload("res://scripts/settlements/city.gd")
const Layout := preload("res://scripts/settlements/city_kit2.gd")
const SAMPLES := ["咸阳", "邯郸", "栎阳", "佩鲁贾", "张掖", "乌鲁克", "坎奇", "楼兰"]
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		print("[募兵路线] FAIL ", message)


func _facades(city: Cities) -> Array[Rect2]:
	var bounds: Array[Rect2] = []
	var meshes := {}
	for key in ["cn_house_a","cn_house_b","cn_shop","cn_wine_house","cn_inn","cn_stable"]:
		var building := city._mod(key)
		if building!=null:
			# 门窗和檐梁合入近景网格后，须按实际渲染的整座房屋检查通行余量。
			meshes[Layout.Finish.model(key,building)] = true
	for layout in city.get_children():
		if not layout is Layout:
			continue
		# 合批后原始队列已释放。按街区读取实际渲染实例，并统一用近景屋檐检查。
		for batches: Array in layout.districts._draws.values():
			for data: Array in batches:
				var full: Mesh = data[1]
				if not meshes.has(full):
					continue
				var batch: MultiMeshInstance3D = data[0]
				var mm := batch.multimesh
				for i in mm.instance_count:
					var box: AABB = (batch.global_transform*mm.get_instance_transform(i))*full.get_aabb()
					bounds.append(Rect2(box.position.x,box.position.z,box.size.x,box.size.z))
	return bounds


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	var sample := {}
	for row in Cities._load_settlements():
		if row.name in SAMPLES:
			sample[row.name] = row
	_check(sample.size() == SAMPLES.size(), "定居点样本")
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	for row in sample.values():
		var city := Cities.new()
		root.add_child(city)
		Cities._setts = [row]
		# 故意偏离原点，验证坐标随场景中心重算。
		city.rebuild(row.lon + 0.003, row.lat - 0.002)
		await physics_frame
		await physics_frame
		var space := city.get_world_3d().direct_space_state
		query.transform = Transform3D(Basis.IDENTITY, city._body.get_child(0).global_position)
		query.motion = Vector3.ZERO
		_check(not space.intersect_shape(query, 1).is_empty(), row.name + " 城墙碰撞已生效")
		var facades := _facades(city)
		_check(not facades.is_empty(), row.name + " 街景已加载")
		var platform: Dictionary = Cities.platform_at(row.lon, row.lat)
		var center: Vector3 = platform.center
		var routes: Array = platform.get("routes", [])
		_check(platform.id == row.id and platform.faction == row.faction and platform.kind == row.kind,
				row.name + " 编号、国家、等级")
		_check(routes.size() >= 12 and routes[0][0].distance_to(center) < 25.0, row.name + " 候选和近点")
		var group_size := int(platform.gather_size)
		_check(group_size==4 and routes.size()==group_size*4 and platform.wards.size()==routes.size(),row.name+" 四坊各四人")
		for i in routes.size():
			var head := i-i%group_size
			_check(platform.wards[i]==platform.wards[head] and routes[i][0].distance_to(routes[head][0])<4.5,row.name+" 小团体同坊相邻")
		var starts := {}
		var segments := 0
		for path: PackedVector3Array in routes:
			var start := path[0] - center
			_check(not starts.has(start) and maxf(absf(start.x), absf(start.z)) < platform.half,
					row.name + " 城内独立募兵点 " + str(start))
			starts[start] = true
			_check(path[-1].z > center.z + platform.half + 20.0, row.name + " 已出城")
			if row.name != "咸阳":
				_check(path[-1].x > center.x + 20.0, row.name + " 已穿过瓮城侧门")
			for i in path.size() - 1:
				query.transform = Transform3D(Basis.IDENTITY, path[i] + Vector3.UP * 0.96)
				query.motion = Vector3.ZERO
				var clear := space.intersect_shape(query, 1).is_empty()
				query.motion = path[i + 1] - path[i]
				var sweep := space.cast_motion(query)
				_check(clear and sweep.size() == 2 and sweep[0] >= 1.0,
						"%s %s → %s 碰撞 %s" % [row.name, path[i], path[i + 1], sweep])
				var line := Rect2(path[i].x, path[i].z, query.motion.x, query.motion.z).abs().grow(capsule.radius)
				for facade in facades:
					if line.intersects(facade):
						_check(false, "%s %s → %s 穿过街景 %s" % [row.name, path[i], path[i + 1], facade])
						break
				segments += 1
		print("[募兵路线] ", row.name, " 屋面=",facades.size()," 候选=", routes.size(), " 扫描路段=", segments)
		city.free()
	print("[募兵路线] ", "PASS" if _errors == 0 else "FAIL 共 %d 项" % _errors)
	quit(0 if _errors == 0 else 1)
