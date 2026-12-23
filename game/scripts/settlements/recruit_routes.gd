extends RefCounted
## 建成后由坊门反推候选位置，不靠人物出生点拼一条直线。
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
const Layout := preload("res://scripts/settlements/city_kit2.gd")


static func build(layout: Layout, center: Vector3, _half: float,
		exit: PackedVector3Array, names: Array = []) -> Array[PackedVector3Array]:
	var routes: Array[PackedVector3Array] = []
	var x := center.x
	for gate: Dictionary in layout.quarter.gates:
		for p: Vector2 in Quarter.gathering(gate,false):
			_add(routes,names,layout,exit,gate.name,[p, Vector2(x,p.y)])
	return routes


static func _add(routes: Array[PackedVector3Array], names: Array, layout: Layout,
		exit: PackedVector3Array, title: String, points: Array) -> void:
	var path := PackedVector3Array()
	for pt: Vector2 in points:
		path.append(Vector3(pt.x, layout._ground_y(pt.x, pt.y), pt.y))
	path.append_array(exit)
	names.append(title)
	routes.append(path)
