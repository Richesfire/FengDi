extends SceneTree
## 离线把项目已有的秦式服饰绑定到 IAS 角色。传入原始 GLB 目录，不修改来稿。
## godot --headless --path game --script res://tools/bake_attire.gd -- <目录>
const BASE := preload("res://action/assets/models/character.glb")
const FAMILIES := {"头盔": "helm", "身甲": "body", "护臂": "arm", "鞋": "boot", "内衬": "cloth"}
var _points: PackedVector3Array
var _bones: PackedInt32Array
var _weights: PackedFloat32Array
var _index := {}
var _lost := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not DirAccess.dir_exists_absolute(args[0]):
		quit(2)
		return
	var person := BASE.instantiate()
	var body := person.get_node("ren/Skeleton3D/Body") as MeshInstance3D
	var arrays := body.mesh.surface_get_arrays(0)
	_points = arrays[Mesh.ARRAY_VERTEX]
	_bones = arrays[Mesh.ARRAY_BONES]
	_weights = arrays[Mesh.ARRAY_WEIGHTS]
	for i in body.skin.get_bind_count():
		_index[str(body.skin.get_bind_name(i))] = i
	print("[衣装] 骨架 ", _index)
	var files := DirAccess.get_files_at(args[0])
	var target := "res://assets/attire/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target))
	for series: String in FAMILIES:
		for tier in range(1, 7):
			var output := ArrayMesh.new()
			var count := 0
			for file in files:
				if file.begins_with("%s_T%d_" % [series, tier]) and file.ends_with(".glb"):
					if _append(args[0].path_join(file), series, tier, output):
						count += 1
			var id := "qin_%s_t%d" % [FAMILIES[series], tier]
			if count != (2 if series in ["护臂", "鞋"] else 1) or output.get_surface_count() == 0:
				_lost += 1
				print("[衣装] 缺少 ", id)
				continue
			output.resource_name = id
			if ResourceSaver.save(output, target + id + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
				_lost += 1
	person.free()
	print("[衣装] 30 件，失败 ", _lost)
	quit(0 if _lost == 0 else 1)


func _append(path: String, part: String, tier: int, mesh: ArrayMesh) -> bool:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	if gltf.append_from_file(path, state) != OK:
		return false
	var source := gltf.generate_scene(state)
	var instances := source.find_children("*", "MeshInstance3D", true, false)
	for node: MeshInstance3D in instances:
		for i in node.mesh.get_surface_count():
			var data := node.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			var tint := PackedColorArray()
			for j in points.size():
				var p := points[j]
				_bind(part, p, bones, weights)
				tint.append(_dye(part, tier, p))
				if part == "头盔":
					# 来稿的下缘是一整圈，在 IAS 的脸部前方提到眉线。
					var front := smoothstep(-0.015, 0.055, p.z)
					var edge := 1.700 if tier == 1 else 1.690 - mini(3, tier - 1) * 0.022
					var lift := (1.773 - edge) * (1.0 - smoothstep(edge, 1.84, p.y))
					p.y += lerpf(lift * 0.32, lift, front)
					p.x *= 1.065
					p.z *= 1.045
				elif part == "内衬":
					if p.y < 0.9:
						var leg := signf(p.x) * 0.135
						p.x = leg + (p.x - leg) * 1.045
					p.z *= 1.035
				elif part == "身甲":
					p.x *= 1.05
					p.z *= 1.10
				points[j] = p
			data[Mesh.ARRAY_VERTEX] = points
			data[Mesh.ARRAY_COLOR] = tint
			data[Mesh.ARRAY_BONES] = bones
			data[Mesh.ARRAY_WEIGHTS] = weights
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
			var material := StandardMaterial3D.new()
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			material.vertex_color_use_as_albedo = true
			material.vertex_color_is_srgb = true
			material.roughness = 0.60 if tier >= 3 else 0.92
			material.metallic = 0.21 if tier >= 4 and part in ["头盔", "身甲"] else 0.0
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	source.free()
	return not instances.is_empty()


static func _dye(part: String, tier: int, p: Vector3) -> Color:
	var plates := ["937953", "684833", "474949", "424b50", "493936", "333941"]
	var cloth := ["79634f", "82705c", "566462", "575748", "764136", "873e2a"]
	var panel := Color(plates[tier - 1])
	var trim := Color("bc9252") if tier >= 4 else Color("816044")
	match part:
		"头盔":
			if p.y > 1.915:
				return Color("9f3221")
			if p.y > 1.869 or p.z > 0.141:
				return trim
			return panel.darkened(0.14)
		"身甲":
			if p.y > 1.452 or p.y < 0.995:
				return trim
			if tier >= 3 and fposmod(p.y, 0.065) < 0.010:
				return panel.lightened(0.15)
			return panel
		"内衬": return Color("52463d") if p.y < 0.88 else Color(cloth[tier-1])
		"鞋": return Color("372921") if p.y < 0.16 else panel
		"护臂": return panel if tier > 3 else Color("543926")
	return panel


func _bind(part: String, p: Vector3, bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	if part == "头盔":
		bones.append_array(PackedInt32Array([_index.Head, 0, 0, 0]))
		weights.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
		return
	# 由最邻近的身体三点插值，同一顶点的所有硬边副本获得完全相同的绑定。
	var nearest := [-1, -1, -1]
	var dist := [INF, INF, INF]
	for j in _points.size():
		var d := p.distance_squared_to(_points[j])
		if d >= dist[2]:
			continue
		var k := 2
		while k > 0 and d < dist[k - 1]:
			dist[k] = dist[k - 1]
			nearest[k] = nearest[k - 1]
			k -= 1
		nearest[k] = j
		dist[k] = d
	var votes := {}
	for n in nearest:
		var factor := 1.0 / (0.00002 + p.distance_squared_to(_points[n]))
		for k in 4:
			var ix: int = n * 4 + k
			var bone := _bones[ix]
			votes[bone] = float(votes.get(bone, 0.0)) + _weights[ix] * factor
	var order := votes.keys()
	order.sort_custom(func(a, b): return votes[a] > votes[b])
	var total := 0.0
	for i in mini(order.size(), 4):
		total += votes[order[i]]
	for i in 4:
		bones.append(order[i] if i < order.size() else 0)
		weights.append(float(votes[order[i]]) / total if i < order.size() else 0.0)
