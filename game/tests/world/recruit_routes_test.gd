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
	for layout in city.get_children():
		if not layout is Layout:
			continue
		# 铺面与后排民居没有物理碰撞，检查平面投影，防止路线穿过可见建筑。
		for key in ["cn_house_a", "cn_house_b", "cn_shop", "cn_wine_house", "cn_inn", "cn_stable"]:
			var mesh := city._mod(key)
			if mesh == null:
				continue
			for placement: Transform3D in layout._inst.get(key, []):
				var box := placement * mesh.get_aabb()
				bounds.append(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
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
		print("[募兵路线] ", row.name, " 候选=", routes.size(), " 扫描路段=", segments)
		city.free()
	print("[募兵路线] ", "PASS" if _errors == 0 else "FAIL 共 %d 项" % _errors)
	quit(0 if _errors == 0 else 1)
