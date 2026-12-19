extends RefCounted
## 建成后由坊门反推候选位置，不靠人物出生点拼一条直线。
const Layout := preload("res://scripts/settlements/city_kit2.gd")


static func build(layout: Layout, center: Vector3, half: float,
		exit: PackedVector3Array, names: Array = []) -> Array[PackedVector3Array]:
	var routes: Array[PackedVector3Array] = []
	var x := center.x
	var z := center.z
	for dz: float in [0.0, -3.3, 3.3]:
		for gate: Dictionary in layout.quarter.gates:
			var px := float(gate.x) - float(gate.side) * (5.8 if dz == 0.0 else 4.4)
			var pz := float(gate.z) + dz
			_add(routes, names, layout, exit, gate.name, [Vector2(px, pz), Vector2(x, pz)])
	if not layout.audit_wards.is_empty():
		for ward in layout.audit_wards:
			var wz := float(ward[1]) - z
			var dx := float(ward[0]) - x
			var label := "%s%s里·%d坊" % ["北" if wz < 0 else "南", "东" if dx > 0 else "西",
					1 + floori(absf(wz) / 300.0) * 5 + floori(absf(dx) / 300.0)]
			if absf(dx) < 160.0:
				if wz < 0.0:
					# 北墙小坊沿北横街去外侧大街，避开宫城。
					var cross := z + wz + 150.0
					var bypass := x + signf(dx) * 1200.0
					_add(routes, names, layout, exit, label, [Vector2(x + dx, z + wz + float(ward[2]) + 6.0),
							Vector2(x + dx, cross), Vector2(bypass, cross), Vector2(bypass, z), Vector2(x, z)])
				else:
					var front_x := x + dx - signf(dx) * (float(ward[2]) + 6.0)
					_add(routes, names, layout, exit, label, [Vector2(front_x, z + wz), Vector2(x, z + wz)])
				continue
			var side := -1.0 if wz + 150.0 >= half - 0.1 else 1.0
			var front := z + wz + side * (float(ward[2]) + 6.0)
			var cross := z + wz + side * 150.0
			var points := [Vector2(x + dx, front), Vector2(x + dx, cross)]
			if cross < z - 1.0:
				var bypass := x + signf(dx) * 1200.0
				points.append_array([Vector2(bypass, cross), Vector2(bypass, z), Vector2(x, z)])
			else:
				points.append(Vector2(x, cross))
			_add(routes, names, layout, exit, label, points)
	else:
		for yard in layout.audit_yards:
			var dx := float(yard[0]) - x
			var dz := float(yard[1]) - z
			if absf(dx) < 50.0 and dz > 65.0 and absf(dz - half * 0.55) > 9.0:
				_add(routes, names, layout, exit, "南街%s坊" % ("东" if dx > 0 else "西"),
						[Vector2(x + signf(dx) * 6.0, z + dz), Vector2(x, z + dz)])
			if absf(dz) < 46.0 and absf(dx) > 50.0:
				var street_z := z + signf(dz) * 4.0
				_add(routes, names, layout, exit, "%s街%s坊" % ["东" if dx > 0 else "西", "北" if dz < 0 else "南"],
						[Vector2(x + dx, street_z), Vector2(x, street_z)])
	return routes


static func _add(routes: Array[PackedVector3Array], names: Array, layout: Layout,
		exit: PackedVector3Array, title: String, points: Array) -> void:
	var path := PackedVector3Array()
	for pt: Vector2 in points:
		path.append(Vector3(pt.x, layout._ground_y(pt.x, pt.y), pt.y))
	path.append_array(exit)
	names.append(title)
	routes.append(path)
