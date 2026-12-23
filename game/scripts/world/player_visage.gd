extends RefCounted
## 只在容貌或穿戴变化时更新，行走和战斗不逐帧改网格。
## 原型、法向差、发髻与须髯均取自 19 号文件。当前人物与试装镜使用相同的绑定与握姿。
const Identity := preload("res://scripts/world/player_identity.gd")
const SOURCE := "res://assets/actors/ren_appearance.res"
static var _data: Dictionary
static var _last := {}
static var _cache := {}
const BEARD_INK := ["291c18","141010","3c261a","563628","544338","796c5c"]


static func _offset(part: Dictionary, settings: Dictionary, vertices: PackedVector3Array, normals: PackedVector3Array) -> void:
	for key: String in part.shapes:
		var intensity := float(settings.get(key,0))*.01
		if is_zero_approx(intensity):
			continue
		var shape: Dictionary = part.shapes[key]
		var picked: PackedInt32Array = shape.index
		var diff: PackedVector3Array = shape.positions
		var rotated: PackedVector3Array = shape.normals
		for i in picked.size():
			var at := picked[i]
			vertices[at] += intensity*diff[i]
			normals[at] = (normals[at]+intensity*rotated[i]).normalized()


static func _tint(mat: StandardMaterial3D) -> StandardMaterial3D:
	var result := mat.duplicate() as StandardMaterial3D
	result.vertex_color_use_as_albedo = true
	result.vertex_color_is_srgb = false
	return result


static func _mesh(src: ArrayMesh, key: String, face: Dictionary, hard: bool) -> ArrayMesh:
	var part: Dictionary = _data[key]
	var arrays := src.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if vertices.size()!=int(part.count):
		push_error("容貌与试装网格不匹配，请重新导出 19 号容貌")
		return src
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var original := vertices.duplicate()
	var n0 := normals.duplicate()
	var body := key=="RenBody"
	var settings := face if body else {Identity.KNOTS[face.knot]:100}
	_offset(part,settings,vertices,normals)
	var tint: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if body and hard else PackedColorArray()
	if tint.is_empty():
		tint.resize(vertices.size())
		tint.fill(Color.WHITE)
	var hair := Color(Identity.HAIR[face.hair])
	if body:
		for mask in ["颜面肤色","双手肤色"]:
			var tone := Color(Identity.SKINS[face.skin])
			for j: int in part[mask]:
				tint[j] = tone
		for j: int in part["发色"]:
			tint[j] = hair
	else:
		tint.fill(hair)
	arrays[Mesh.ARRAY_COLOR] = tint
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var result := ArrayMesh.new()
	result.blend_shape_mode = src.blend_shape_mode
	var keys := src.surface_get_blend_shape_arrays(0)
	var changed := PackedInt32Array()
	if body:
		for i in vertices.size():
			if original[i]!=vertices[i] or n0[i]!=normals[i]:
				changed.append(i)
	for j in src.get_blend_shape_count():
		result.add_blend_shape(src.get_blend_shape_name(j))
		# 试装库的形态键是绝对位置。每个键须叠加面部位移，避免握拳和穿甲时脸又变回去。
		if src.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
			var coordinates: PackedVector3Array = keys[j][Mesh.ARRAY_VERTEX]
			var dirs: PackedVector3Array = keys[j][Mesh.ARRAY_NORMAL]
			for i in changed:
				coordinates[i] += vertices[i]-original[i]
				dirs[i] = (dirs[i]+normals[i]-n0[i]).normalized()
			keys[j][Mesh.ARRAY_VERTEX] = coordinates
			keys[j][Mesh.ARRAY_NORMAL] = dirs
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,keys)
	result.surface_set_material(0,_tint(src.surface_get_material(0) as StandardMaterial3D))
	return result


static func _beard(face: Dictionary, head: int) -> ArrayMesh:
	var part: Dictionary = _data[Identity.BEARDS[face.beard]]
	var pos: PackedVector3Array = part.vertices.duplicate()
	var norm: PackedVector3Array = part.normals.duplicate()
	_offset(part,face,pos,norm)
	var weights := PackedFloat32Array()
	var bones := PackedInt32Array()
	weights.resize(pos.size()*4)
	bones.resize(pos.size()*4)
	for i in pos.size():
		weights[i*4] = 1.
		bones[i*4] = head
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_INDEX] = part.indices
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = norm
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(BEARD_INK[face.hair])
	mat.roughness = .85
	mat.metallic_specular = .17
	mesh.surface_set_material(0,mat)
	return mesh


static func _retain(node: MeshInstance3D, mesh: Mesh) -> void:
	if node.mesh==mesh:
		return
	var keep := {}
	for i in node.get_blend_shape_count():
		keep[node.mesh.get_blend_shape_name(i)] = node.get_blend_shape_value(i)
	node.mesh = mesh
	for i in node.get_blend_shape_count():
		node.set_blend_shape_value(i,keep.get(mesh.get_blend_shape_name(i),0.))


static func dress(model: Node3D, base: ArrayMesh, knot_base: ArrayMesh, hard: bool, helmet: bool) -> void:
	var sk := model.get_node("ren/Skeleton3D") as Skeleton3D
	var beard := sk.get_node_or_null("FacialHair") as MeshInstance3D
	if beard:
		beard.hide()
	if not model.has_meta("fd_face"):
		return
	var face: Dictionary = model.get_meta("fd_face")
	if face==Identity.face():
		return
	if _data.is_empty():
		_data = load(SOURCE).get_meta("parts")
	var body := sk.get_node("Body") as MeshInstance3D
	var knot := sk.get_node_or_null("RenKnot") as MeshInstance3D
	var match_key := {"look":face,"hard":hard}
	if match_key!=_last:
		_cache.clear()
		_last = match_key.duplicate(true)
	if not _cache.has("body"):
		_cache.body = _mesh(base,"RenBody",face,hard)
	_retain(body,_cache.body)
	body.material_override = null
	if knot and not helmet:
		knot.visible = face.knot!=4
		if knot.visible:
			if not _cache.has("knot"):
				_cache.knot = _mesh(knot_base,"RenKnot",face,false)
			knot.mesh = _cache.knot
	if face.beard!=0:
		if not beard:
			beard = MeshInstance3D.new()
			beard.name = "FacialHair"
			beard.skeleton = ^".."
			beard.skin = body.skin
			sk.add_child(beard)
		if not _cache.has("beard"):
			var bones: PackedInt32Array = knot_base.surface_get_arrays(0)[Mesh.ARRAY_BONES]
			_cache.beard = _beard(face,bones[0])
		beard.mesh = _cache.beard
		beard.show()
