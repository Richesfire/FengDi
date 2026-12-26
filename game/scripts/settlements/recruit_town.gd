extends Node3D
## 县治由驿路、井市、四处坊门和沿街后院组成。仅近处实例化，同类屋舍与围墙合批。
const Finish := preload("res://scripts/settlements/town_finish.gd")
const Lamps := preload("res://scripts/settlements/town_lamps.gd")
const CityModels := preload("res://scripts/settlements/city.gd")
const Plan := preload("res://scripts/settlements/street_plan.gd")
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
const HALF := 52.0
const EXIT := 88.0
var _meshes := {}


func build(town: Dictionary, center: Vector3, ground: Callable) -> Dictionary:
	if is_inside_tree():
		global_position = center
	else:
		position = center
	var plan := Plan.new(EXIT, str(town.id))
	Quarter.draw(plan,true,false)
	var lamps := _raise(plan,center,ground)
	var routes: Array[PackedVector3Array] = []
	var wards := []
	for gate in plan.gates:
		var side := float(gate.side)
		var direction := signf(gate.z)
		for point: Vector2 in Quarter.gathering(gate,true):
			var z := point.y
			var route := PackedVector3Array()
			route.append(_point(center,point.x,z,ground))
			route.append(_point(center,side*1.25,z,ground))
			for distance: float in [32., HALF, 68., EXIT]:
				route.append(_point(center,side*1.25,direction*distance,ground))
			routes.append(route)
			wards.append(gate.name)
	return {"id":town.id,"name":town.name,"kind":"县治","faction":town.country,
			"lon":town.lon,"lat":town.lat,"center":center,"half":HALF,"routes":routes,
			"gather_size":3,"wards":wards,"shops":Quarter.world_shops(plan,center,ground),
			"paving":plan.paving(),"street_extent":plan.extent,"lamps":lamps}


func _point(center: Vector3, x: float, z: float, ground: Callable) -> Vector3:
	x += center.x
	z += center.z
	return Vector3(x,ground.call(x,z),z)


func _mesh(key: String) -> Mesh:
	if key.begins_with("street_"):
		return Plan.goods(key)
	var lods: Array = CityModels._mods.get(key, [])
	if not lods.is_empty() and lods[0] != null:
		return lods[0]
	if not _meshes.has(key):
		var scene := load("res://assets/city/%s.glb" % key) as PackedScene
		var root := scene.instantiate()
		var part := root as MeshInstance3D
		if not part:
			part = root.find_children("*","MeshInstance3D",true,false).front()
		_meshes[key] = part.mesh
		root.free()
	return _meshes[key]


func _raise(plan: Plan, center: Vector3, ground: Callable) -> Dictionary:
	var lamps := {}
	var body := StaticBody3D.new()
	add_child(body)
	var sets := {}
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("79614a")
	earth.roughness = 1.0
	var foundation := BoxMesh.new()
	foundation.size = Vector3.ONE
	foundation.material = earth
	for item in plan.parts:
		var point := _point(center,item.at.x,item.at.y,ground)
		var low := point.y
		var high := point.y
		var size := item.size
		if size.x > 2.0:
			var span := item.footprint()
			for dx: float in [-.5,.5]:
				for dz: float in [-.5,.5]:
					var h := float(ground.call(point.x+dx*span.x,point.z+dz*span.y))
					low = minf(low,h)
					high = maxf(high,h)
			point.y = maxf(low,high-.08)
		var basis := Basis(Vector3.UP,item.yaw)
		var offset := point-center
		if item.key != "":
			var tr := Transform3D(basis.scaled_local(Vector3(item.scale_x,1,1)),offset)
			sets.get_or_add(item.key,[]).append(tr)
		if size == Vector3.ZERO:
			continue
		var base := point.y-low
		if base > .025:
			var footing := Vector3(size.x,base+.12,size.z)
			var tr := Transform3D(basis.scaled_local(footing),offset-Vector3.UP*footing.y*.5)
			sets.get_or_add("footing",[]).append(tr)
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size+Vector3.UP*(base+.1)
		collider.shape = shape
		collider.position = offset+Vector3.UP*(size.y-shape.size.y*.5)
		collider.rotation.y = item.yaw
		body.add_child(collider)
	for key: String in sets:
		var transforms: Array = sets[key]
		Lamps.collect(lamps,key,transforms,center)
		var mesh := foundation as Mesh if key=="footing" else Finish.model(key,_mesh(key))
		var group := Finish.batch(key,mesh,transforms)
		var prop := MultiMeshInstance3D.new()
		prop.name = key
		prop.multimesh = group
		Finish.dress(prop,key,group.mesh)
		add_child(prop)
	return lamps
