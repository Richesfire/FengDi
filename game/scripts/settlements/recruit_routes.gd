extends RefCounted
## 每条路径的首点是可供抽取的募兵位置。只读取已经落地的街坊，不消耗建城的随机序列。
const Layout := preload("res://scripts/settlements/city_kit2.gd")


static func build(layout: Layout, center: Vector3, half: float,
		exit: PackedVector3Array) -> Array[PackedVector3Array]:
	var routes: Array[PackedVector3Array] = []
	var x := center.x
	var z := center.z
	var wards := not layout.audit_wards.is_empty()
	# 城心民居街口。与初始人物和马匹错开，保留近处候选。
	var verge := 14.0 if wards else 7.0
	for side: float in [-1.0, 1.0]:
		_add(routes, layout, exit, x + side * verge, z - 12.0, z - 12.0, x)
	if wards:
		# 咸阳的坊门在墙面中点，由坊门外走到相邻横街，再沿御道南行。
		for ward in layout.audit_wards:
			var wz := float(ward[1]) - z
			if wz < 0.0:
				continue
			# 南门内紧靠御道的两坊，北门外有一排无碰撞的民居，改走朝御道的侧门。
			var dx := float(ward[0]) - x
			if absf(dx) < 160.0:
				var front_x := x + dx - signf(dx) * (float(ward[2]) + 6.0)
				_add(routes, layout, exit, front_x, z + wz, z + wz, x)
				continue
			# 最南一排向北接横街，避免沿着城墙或穿过驿舍。
			var side := -1.0 if wz + 150.0 >= half - 0.1 else 1.0
			var front := z + wz + side * (float(ward[2]) + 6.0)
			_add(routes, layout, exit, float(ward[0]), front, z + wz + side * 150.0, x)
	else:
		# 其余城池没有整坊墙。只取临十字大街的一排院落，避开路边井、灯、牌坊。
		for yard in layout.audit_yards:
			var dx := float(yard[0]) - x
			var dz := float(yard[1]) - z
			if absf(dx) < 50.0 and dz > 20.0 and absf(dz - half * 0.55) > 9.0:
				_add(routes, layout, exit, x + signf(dx) * 6.0, z + dz, z + dz, x)
			if absf(dz) < 46.0 and absf(dx) > 24.0:
				var street_z := z + signf(dz) * 6.0
				_add(routes, layout, exit, x + dx, street_z, street_z, x)
	return routes


static func _add(routes: Array[PackedVector3Array], layout: Layout, exit: PackedVector3Array,
		x: float, z: float, street_z: float, axis_x: float) -> void:
	var path := PackedVector3Array([Vector3(x, layout._ground_y(x, z), z)])
	if street_z != z:
		path.append(Vector3(x, layout._ground_y(x, street_z), street_z))
	path.append(Vector3(axis_x, layout._ground_y(axis_x, street_z), street_z))
	path.append_array(exit)
	routes.append(path)
