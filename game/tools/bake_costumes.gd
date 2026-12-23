extends SceneTree
## 入城人物专用罩衫，按实际角色 Skin 顺序重排，五种外衣各用一个绘制表面。
const HUMAN := preload("res://action/assets/models/character.glb")
const KEYS := ["prefect","envoy","scholar","keeper","seller"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=2:
		quit(2)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Dictionary or not parsed.get("pieces") is Dictionary or parsed.pieces.size()!=KEYS.size():
		quit(2)
		return
	var base := HUMAN.instantiate()
	var body := base.get_node("ren/Skeleton3D/Body") as MeshInstance3D
	var bindings := {}
	for i in body.skin.get_bind_count():
		bindings[str(body.skin.get_bind_name(i))] = i
	base.free()
	var remap := PackedInt32Array()
	for bone: String in parsed.joints:
		if not bindings.has(bone):
			push_error("缺少骨骼 "+bone)
			quit(3)
			return
		remap.append(bindings[bone])
	var library := MeshLibrary.new()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = .86
	material.metallic_specular = .22
	for name_: String in KEYS:
		var mesh := _part(parsed.pieces.get(name_,{}),remap,material)
		if not mesh:
			push_error("无法烘焙城内服饰 "+name_)
			quit(3)
			return
		var i := library.get_last_unused_item_id()
		library.create_item(i)
		library.set_item_name(i,name_)
		library.set_item_mesh(i,mesh)
		print(name_,"  vertices ",mesh.surface_get_array_len(0),"  triangles ",mesh.surface_get_array_index_len(0)/3)
	if ResourceSaver.save(library,args[1],ResourceSaver.FLAG_COMPRESS)!=OK:
		quit(1)
		return
	print("COSTUME BAKE OK")
	quit(0)


func _vectors(values: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if values.size()%3==0:
		for i in range(0,values.size(),3):
			out.append(Vector3(values[i],values[i+1],values[i+2]))
	return out


func _part(row: Dictionary, remap: PackedInt32Array, material: Material) -> ArrayMesh:
	if row.is_empty():
		return null
	var positions := _vectors(row.positions)
	var normals := _vectors(row.normals)
	var shade := PackedFloat32Array(row.colors)
	var colors := PackedColorArray()
	var weights := PackedFloat32Array(row.weights)
	var bones := PackedInt32Array(row.joints)
	var index := PackedInt32Array(row.indices)
	var n := positions.size()
	if n<3 or n>100000 or normals.size()!=n or shade.size()!=n*3 or bones.size()!=4*n or weights.size()!=bones.size() or index.is_empty() or index.size()%3!=0:
		return null
	for i in n:
		if not positions[i].is_finite() or positions[i].length()>2.35 or not normals[i].is_finite():
			return null
		var sum := 0.
		for j in 4:
			var k := 4*i+j
			if bones[k]<0 or bones[k]>=remap.size() or not is_finite(weights[k]) or weights[k]<0.:
				return null
			bones[k] = remap[bones[k]]
			sum += weights[k]
		if absf(sum-1.)>.0001:
			return null
		colors.append(Color(shade[i*3],shade[3*i+1],shade[3*i+2]))
	for i in index:
		if i<0 or i>=n:
			return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	return mesh
