extends SceneTree
## 将美术马具按游戏栗马蒙皮的绑定顺序写入独立资源，不往裸马和车马网格烘鞍具。
const BASE := preload("res://action/assets/models/horse.glb")


func _piece(piece: Dictionary, order: Dictionary) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for v in piece.vertices:
		verts.append(Vector3(v[0],v[1],v[2]))
		normals.append(Vector3(v[3],v[4],v[5]))
		colors.append(Color(v[6],v[7],v[8]).linear_to_srgb())
		for j in 4:
			var bound: bool = j < v[9].size()
			if bound and not order.has(v[9][j][0]):
				return null
			bones.append(order[v[9][j][0]] if bound else 0)
			weights.append(v[9][j][1] if bound else 0.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(piece.indices)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = .68
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	for id in ["left", "right"]:
		if piece.has(id):
			var point: Array = piece[id]
			mesh.set_meta(id, Vector3(point[0],point[1],point[2]))
	return mesh


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var horse := BASE.instantiate()
	var rig := horse.get_node("ma/Skeleton3D") as Skeleton3D
	var skin: Skin = rig.get_node("FD_Ma_LOD0").skin
	var order := {}
	for i in skin.get_bind_count():
		var b := skin.get_bind_name(i)
		order[String(rig.get_bone_name(skin.get_bind_bone(i)) if b.is_empty() else b)] = i
	horse.free()
	var library := MeshLibrary.new()
	for id in ["bridle","pad"]:
		var mesh := _piece(data[id],order)
		if not mesh or mesh.get_surface_count() != 1 or mesh.get_aabb().size.length() > 2.5:
			push_error("马具静置骨、顶点或尺寸不符 " + id)
			quit(1)
			return
		var index := library.get_last_unused_item_id()
		library.create_item(index)
		library.set_item_name(index,id)
		library.set_item_mesh(index,mesh)
	if ResourceSaver.save(library, args[1], ResourceSaver.FLAG_COMPRESS) != OK:
		quit(1)
		return
	print("TACK_BAKE_OK")
	quit()
