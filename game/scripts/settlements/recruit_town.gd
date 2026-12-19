extends Node3D
## 近处县治共用四坊、十字街与前店后院的布局，离开后随街区卸载。
const CityModels := preload("res://scripts/settlements/city.gd")
const HALF := 32.0
const EXIT := 72.0
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
const HOUSES := ["cn_house_a", "cn_house_d", "cn_house_c"]
# 墙体尺寸扣除挑檐。各构件原点在地面，正面朝局部 +Z。
const SOLIDS := {
	"cn_stall": Vector3(3.9, 1.6, 3.1),
	"cn_inn": Vector3(11.0, 6.3, 9.6),
	"cn_stable": Vector3(6.6, 3.0, 4.6),
	"cn_workshop": Vector3(7.3, 4.2, 6.0),
	"cn_post": Vector3(10.2, 3.8, 7.0),
	"cn_ward_wall": Vector3(6.0, 2.2, 0.65),
	"cn_ward_gate": Vector3.ZERO,
	"cn_wine_flag": Vector3(0.28, 4.4, 0.28),
	"cn_paifang": Vector3.ZERO,
	"cn_stele": Vector3(0.8, 2.0, 0.35),
	"cn_house_a": Vector3(8.0, 4.3, 6.2),
	"cn_house_d": Vector3(6.6, 3.8, 5.5),
	"cn_shop": Vector3(6.8, 4.2, 5.8),
	"cn_house_c": Vector3(7.8, 6.7, 6.3),
	"cn_well": Vector3(2.3, 1.1, 2.2),
	"cn_tree_city_huai": Vector3(0.5, 3.0, 0.5),
	"cn_lantern": Vector3(0.35, 3.2, 0.35),
}
var _scenes := {}


func build(town: Dictionary, center: Vector3, ground: Callable) -> Dictionary:
	if is_inside_tree():
		global_position = center
	else:
		position = center
	var body := StaticBody3D.new()
	add_child(body)
	var routes: Array[PackedVector3Array] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(town.id))
	var wards := []
	var shops := []
	var i := 0
	for direction: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			var yaw := -side * PI * 0.5
			var z := direction * 10.0
			var gate := side * 13.0
			_place(body, "cn_ward_gate", Vector2(gate, z), yaw, center, ground)
			_place(body, "cn_ward_wall", Vector2(gate, z + direction * 7.0), yaw, center, ground)
			_place(body, "cn_lantern", Vector2(gate - side * 2.7, z + direction * 4.5), 0.0, center, ground)
			_place(body, HOUSES[rng.randi_range(0, 2)], Vector2(side * 24.5, z), yaw, center, ground)
			_place(body, "cn_tree_city_huai", Vector2(side * 18.5, z + direction * 5.0), 0.0, center, ground)
			for offset: float in [-2.0, 2.0]:
				var route := PackedVector3Array()
				route.append(_point(center, side * 7.8, z + offset, ground))
				route.append(_point(center, side * 1.6, z + offset + direction * 3.0, ground))
				for distance: float in [HALF, 52.0, EXIT]:
					route.append(_point(center, side * 1.6, direction * distance, ground))
				routes.append(route)
				wards.append(Quarter.NAMES[i])
			i += 1
	# 行装铺、马厩等靠外街。菜市和驿站靠井市，中间留一条通马车的街。
	for j in Quarter.SERVICES.size():
		var row: Array = Quarter.SERVICES[j]
		var side := float(row[3])
		var x := side * (17.9 if j in [1, 5] else 12.0)
		var z := 0.0 if j in [1, 5] else 25.0 * float(row[4])
		_place(body, row[2], Vector2(x, z), -side * PI * 0.5, center, ground)
		var reach := float(SOLIDS[row[2]].z) * 0.5 + 1.95
		var at := _point(center, x - side * reach, z, ground)
		shops.append(Quarter.stall(row[0], row[1], "井市" if z == 0 else ("南街" if z > 0 else "北街"), at, side))
	_place(body, "cn_well", Vector2(-10.5, 0.0), 0.0, center, ground)
	_place(body, "cn_wine_flag", Vector2(-5.9, -20.0), 0.0, center, ground)
	# 街口的铺面、坊门与驿道共用地面标高。留出中间两条出城跑道。
	for direction: float in [-1.0, 1.0]:
		_place(body, "cn_paifang", Vector2(0.0, direction * 31.0), 0.0, center, ground)
		_place(body, "cn_stele", Vector2(direction * 4.2, direction * 31.0), 0.0, center, ground)
		for side: float in [-1.0, 1.0]:
			_place(body, "cn_tree_city_huai", Vector2(side * 6.9, direction * 17.0), 0.0, center, ground)
			_place(body, "cn_lantern", Vector2(side * 4.6, direction * 27.8), 0.0, center, ground)
			_place(body, "cn_tree_city_huai", Vector2(side * 10.1, direction * 31.8), 0.0, center, ground)
	for side: float in [-1.0, 1.0]:
		_place(body, "cn_house_d", Vector2(side * 23.5, -24.0), PI * 0.5, center, ground)
		_place(body, "cn_house_a", Vector2(side * 23.5, 24.0), -side * PI * 0.5, center, ground)
	return {"id": town.id, "name": town.name, "kind": "县治", "faction": town.country,
			"lon": town.lon, "lat": town.lat, "center": center, "half": HALF, "routes": routes,
			"wards": wards, "shops": shops}


func _point(center: Vector3, x: float, z: float, ground: Callable) -> Vector3:
	x += center.x
	z += center.z
	return Vector3(x, ground.call(x, z), z)


func _model(key: String) -> Node3D:
	# 主世界已随地形载入全套城建网格。单独建镇时按需取用，避免载入整套。
	var lods: Array = CityModels._mods.get(key, [])
	if not lods.is_empty() and lods[0] != null:
		var instance := MeshInstance3D.new()
		instance.mesh = lods[0]
		return instance
	if not _scenes.has(key):
		_scenes[key] = load("res://assets/city/%s.glb" % key)
	var scene: PackedScene = _scenes[key]
	return scene.instantiate() as Node3D if scene != null else null


func _place(body: StaticBody3D, model: String, at: Vector2, yaw: float, center: Vector3,
		ground: Callable) -> void:
	var prop := _model(model)
	if prop == null:
		return
	var size: Vector3 = SOLIDS[model]
	var p := _point(center, at.x, at.y, ground)
	var low := p.y
	var high := p.y
	# 民居旋转 90 度后，进深沿世界 X 轴。坡地用薄台基接到最低角，避免悬空。
	if size.x > 2.0:
		var footprint := Vector2(size.z, size.x) if yaw != 0.0 else Vector2(size.x, size.z)
		for dx: float in [-0.5, 0.5]:
			for dz: float in [-0.5, 0.5]:
				var h := float(ground.call(p.x + dx * footprint.x, p.z + dz * footprint.y))
				low = minf(low, h)
				high = maxf(high, h)
		p.y = maxf(low, high - 0.10)
	prop.position = p - center
	prop.rotation.y = yaw
	add_child(prop)
	if size == Vector3.ZERO:
		return
	var base := p.y - low
	if base > 0.02:
		var footing := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size.x, base + 0.1, size.z)
		var earth := StandardMaterial3D.new()
		earth.albedo_color = Color("756550")
		earth.roughness = 1.0
		box.material = earth
		footing.mesh = box
		footing.position.y = -box.size.y * 0.5
		prop.add_child(footing)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size + Vector3.UP * (base + 0.1)
	collider.shape = shape
	collider.position = prop.position + Vector3.UP * (size.y - shape.size.y * 0.5)
	collider.rotation.y = yaw
	body.add_child(collider)
