extends Node3D
## 一处县治只生成身边这条街。主世界决定创建与卸载时机，路径始终用世界坐标。
const CityModels := preload("res://scripts/settlements/city.gd")
const HALF := 32.0
const EXIT := 72.0
const ROWS := [-22.0, -8.0, 8.0, 22.0]
const HOUSES := ["cn_house_a", "cn_house_d", "cn_shop", "cn_house_c"]
# 墙体尺寸扣除挑檐。各构件原点在地面，正面朝局部 +Z。
const SOLIDS := {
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
	for side: float in [-1.0, 1.0]:
		var first := rng.randi_range(0, HOUSES.size() - 1)
		for i in ROWS.size():
			var z: float = ROWS[i]
			var x := side * rng.randf_range(11.0, 12.5)
			var model: String = HOUSES[(first + i) % HOUSES.size()]
			_place(body, model, Vector2(x, z), -side * PI * 0.5, center, ground)
			# 由屋前斜入街心，沿就近的街口出镇，不穿过出生点。
			var route := PackedVector3Array()
			var direction := signf(z)
			route.append(_point(center, side * 5.5, z, ground))
			route.append(_point(center, side * 1.6, z + direction * 4.0, ground))
			for distance: float in [HALF, 52.0, EXIT]:
				route.append(_point(center, side * 1.6, direction * distance, ground))
			routes.append(route)
		_place(body, "cn_lantern", Vector2(side * 7.5, side * 14.5), 0.0, center, ground)
		_place(body, "cn_tree_city_huai", Vector2(side * 10.0, -side * 14.5), 0.0, center, ground)
	_place(body, "cn_well", Vector2(-15.0, 0.0), 0.0, center, ground)
	return {"id": town.id, "name": town.name, "kind": "县治", "faction": town.country,
			"center": center, "half": HALF, "routes": routes}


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

