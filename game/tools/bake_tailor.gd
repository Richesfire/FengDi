extends SceneTree
## 从 12 号试装源导出的独立 GLB 构建主角和装备库。输出为本机文件，无需运行时导入。
## godot --headless --path game --script res://tools/bake_tailor.gd -- FD_Tailor.glb 输出目录
const Base := preload("res://action/assets/models/character.glb")
var problems := 0
var garments := MeshLibrary.new()
var order := {}
var named := {}
var sections := {}
var original: Skeleton3D
var shared: StandardMaterial3D
var cloth: StandardMaterial3D
var lacquer: StandardMaterial3D


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		problems += 1
		push_error(what)


func _material(mat: StandardMaterial3D) -> StandardMaterial3D:
	if shared:
		return shared
	shared = mat
	for key: String in ["albedo_texture", "normal_texture", "roughness_texture"]:
		var tex: Texture2D = mat.get(key)
		if tex == null:
			_check(false, "缺人物材质 " + key)
			continue
		var im := tex.get_image()
		if not im.has_mipmaps():
			im.generate_mipmaps(key == "normal_texture")
		var packed := PortableCompressedTexture2D.new()
		packed.keep_compressed_buffer = true
		packed.create_from_image(im, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		mat.set(key, packed)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.metallic_specular = .31
	mat.roughness = 1.0
	mat.resource_name = "素衣与肤发"
	mat.vertex_color_use_as_albedo = false
	return mat


## 漆札、织物、铜饰共用一套图集。贴图与法线只打包一次，活动肩片仍可用第二组 UV 编号。
func _lacquer(mat: StandardMaterial3D) -> StandardMaterial3D:
	if lacquer:
		return lacquer
	lacquer = mat
	var textures := {}
	for key in ["albedo_texture", "normal_texture", "roughness_texture", "metallic_texture"]:
		var tex: Texture2D = mat.get(key)
		if not tex:
			_check(false, "札甲材质缺图 " + key)
			continue
		if not textures.has(tex):
			var pixels := tex.get_image()
			if not pixels.has_mipmaps():
				pixels.generate_mipmaps(key == "normal_texture")
			var packed := PortableCompressedTexture2D.new()
			packed.keep_compressed_buffer = true
			packed.create_from_image(pixels, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
			textures[tex] = packed
		mat.set(key, textures[tex])
	mat.resource_name = "秦甲 · 漆革与铜饰"
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return lacquer


func _import_part(part: MeshInstance3D, rig: Skeleton3D) -> void:
	var key := str(part.name)
	_check(not named.has(key) and not sections.has(key), "重名 " + key)
	_check(part.transform.is_equal_approx(Transform3D.IDENTITY), "网格原点不符 " + key)
	if not part.skin or part.skin.get_bind_count() != 20:
		_check(false, "需要 20 骨蒙皮 " + key)
		return
	var remap := PackedInt32Array()
	for i in part.skin.get_bind_count():
		var bone := part.skin.get_bind_name(i)
		if bone.is_empty():
			bone = rig.get_bone_name(part.skin.get_bind_bone(i))
		var j := original.find_bone(bone)
		if j < 0 or not order.has(bone):
			_check(false, "无法匹配骨骼 " + bone)
			return
		var delta := original.get_bone_global_rest(j) * part.skin.get_bind_pose(i)
		_check(delta.origin.length() < .0001 and delta.basis.x.distance_to(Vector3.RIGHT) < .0001 and delta.basis.y.distance_to(Vector3.UP) < .0001 and delta.basis.z.distance_to(Vector3.BACK) < .0001, "骨位不符 " + bone)
		remap.append(order[bone])
	var piece := ArrayMesh.new()
	piece.resource_name = key
	var is_body := key.begins_with("Ren")
	var pos := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()
	var ids := PackedInt32Array()
	var skin_weights := PackedFloat32Array()
	var guard_rows := PackedInt32Array()
	var drape := PackedFloat32Array()
	var colors := PackedColorArray()
	var texcoords := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var mesh := part.mesh
	if key == "RenBody":
		var source := mesh as ArrayMesh
		piece.blend_shape_mode = source.blend_shape_mode
		for j in source.get_blend_shape_count():
			piece.add_blend_shape(source.get_blend_shape_name(j))
		_check(piece.get_blend_shape_count() == 5 and piece.get_blend_shape_name(2) == &"UnderGuard" and piece.get_blend_shape_name(3) == &"UnderVest" and piece.get_blend_shape_name(4) == &"UnderWrap", "人物需要左右握姿、肩下内搭、身甲压衣与行縢束裤")
	if is_body:
		_check(mesh.get_surface_count() == 1, "基础网格只用一张图集")
	for s in mesh.get_surface_count():
		var data := mesh.surface_get_arrays(s)
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		if key.ends_with("Guard"):
			var uv = data[Mesh.ARRAY_TEX_UV2]
			if uv == null or uv.size() != vertices.size():
				_check(false, "披膊需要保留第二组 UV 的排号 " + key)
				return
			for tag: Vector2 in uv:
				guard_rows.append(roundi(tag.x))
				# glTF 的 V 与 Blender 方向相反：这里 0 为上沿，1 为下沿。
				drape.append(clampf(tag.y, 0.0, 1.0))
		var original_bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		_check(original_bones.size() == vertices.size() * 4 and weights.size() == original_bones.size(), "顶点权重数量 " + key)
		for i in vertices.size():
			var total := 0.0
			for k in 4:
				var ix := i * 4 + k
				original_bones[ix] = remap[original_bones[ix]]
				total += weights[ix]
			_check(absf(total - 1.) < .001 and vertices[i].is_finite(), "网格数值 " + key)
		var mat := mesh.surface_get_material(s) as StandardMaterial3D
		if key == "RenBody":
			var tint = data[Mesh.ARRAY_COLOR]
			var has_tunic := false
			var has_skin := false
			if tint != null:
				for color: Color in tint:
					has_tunic = has_tunic or color.get_luminance() < 0.25
					has_skin = has_skin or color.get_luminance() > 0.95
			_check(has_tunic and has_skin, "内衫和肤色必须分别保留 UnderCoat 顶点色")
		if is_body:
			data[Mesh.ARRAY_BONES] = original_bones
			piece.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data, mesh.surface_get_blend_shape_arrays(s))
			piece.surface_set_material(0, _material(mat))
			continue
		# 新甲保留图集和切线，未换材质的布巾、布衣仍按原件合并为顶点色。
		var offset := pos.size()
		if mat.albedo_texture:
			_check(mat.resource_name.begins_with("FD_Qin_Lacquer") or mat == lacquer, "需要使用秦甲共用图集 " + key)
			_lacquer(mat)
			if data[Mesh.ARRAY_TEX_UV] == null or data[Mesh.ARRAY_TANGENT] == null:
				_check(false, "缺少图集坐标或切线 " + key)
				return
			texcoords.append_array(data[Mesh.ARRAY_TEX_UV])
			tangents.append_array(data[Mesh.ARRAY_TANGENT])
		else:
			for i in vertices.size():
				colors.append(mat.albedo_color)
		if data[Mesh.ARRAY_INDEX] == null:
			for i in vertices.size():
				indices.append(offset + i)
		else:
			for i in data[Mesh.ARRAY_INDEX]:
				indices.append(offset + i)
		pos.append_array(vertices)
		norms.append_array(data[Mesh.ARRAY_NORMAL])
		ids.append_array(original_bones)
		skin_weights.append_array(weights)
	if not is_body:
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = pos
		out[Mesh.ARRAY_NORMAL] = norms
		if not texcoords.is_empty():
			_check(texcoords.size() == pos.size() and colors.is_empty(), "同件混合了两类材质 " + key)
			out[Mesh.ARRAY_TEX_UV] = texcoords
			out[Mesh.ARRAY_TANGENT] = tangents
		else:
			out[Mesh.ARRAY_COLOR] = colors
		out[Mesh.ARRAY_BONES] = ids
		out[Mesh.ARRAY_WEIGHTS] = skin_weights
		out[Mesh.ARRAY_INDEX] = indices
		piece.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		piece.surface_set_material(0, cloth if texcoords.is_empty() else lacquer)
	if key.begins_with("qin_body_") or key.begins_with("qin_shoulder_"):
		if not guard_rows.is_empty():
			piece.set_meta("rows", guard_rows)
			piece.set_meta("drape", drape)
		sections[key] = piece
	else:
		_save_piece(key, piece)


func _save_piece(key: String, piece: ArrayMesh) -> void:
	# 仅为新甲生成距离细节，沿用原始蒙皮、贴图和裙甲铰点。人物形态键不参与简化。
	if lacquer and piece.surface_get_material(0) == lacquer:
		var importer := ImporterMesh.new()
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, piece.surface_get_arrays(0), [], {}, lacquer)
		var rest := []
		rest.resize(order.size())
		rest.fill(Transform3D.IDENTITY)
		importer.generate_lods(25., 60., rest)
		if importer.get_surface_lod_count(0) > 0:
			var reduced := importer.get_mesh()
			reduced.resource_name = piece.resource_name
			for tag in piece.get_meta_list():
				reduced.set_meta(tag, piece.get_meta(tag))
			piece = reduced
			print("LOD ", key, " ", importer.get_surface_lod_count(0))
	var number := garments.get_last_unused_item_id()
	garments.create_item(number)
	garments.set_item_name(number, key)
	garments.set_item_mesh(number, piece)
	named[key] = number


## 仅在导入时合并绘制。服装作者保持独立网格，身甲沿用 ren，裙片使用八个铰点，肩甲单独穿戴，肩系和上两排固定，下部按排让位。
func _assemble(id: String, labels: Array, flaps: bool) -> void:
	var shoulder := id.begins_with("qin_shoulder_")
	var target := id + ("_skirt" if flaps and not shoulder else "")
	var mesh := ArrayMesh.new()
	mesh.resource_name = target
	var joined := []
	joined.resize(Mesh.ARRAY_MAX)
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var weights := PackedFloat32Array()
	var bones := PackedInt32Array()
	var indices := PackedInt32Array()
	var hinges := PackedVector3Array()
	var texcoords := PackedVector2Array()
	var tangents := PackedFloat32Array()
	for index in labels.size():
		var i := index + (8 if shoulder else 0)
		var key: String = id + labels[index]
		if not sections.has(key):
			_check(false, "缺分件 " + key)
			return
		var part: ArrayMesh = sections[key]
		var data := part.surface_get_arrays(0)
		var base := positions.size()
		for j in data[Mesh.ARRAY_INDEX]:
			indices.append(base + j)
		positions.append_array(data[Mesh.ARRAY_VERTEX])
		normals.append_array(data[Mesh.ARRAY_NORMAL])
		if data[Mesh.ARRAY_TEX_UV] != null:
			texcoords.append_array(data[Mesh.ARRAY_TEX_UV])
			tangents.append_array(data[Mesh.ARRAY_TANGENT])
		else:
			colors.append_array(data[Mesh.ARRAY_COLOR])
		if not flaps:
			weights.append_array(data[Mesh.ARRAY_WEIGHTS])
			bones.append_array(data[Mesh.ARRAY_BONES])
			continue
		# 从片顶两端取中心。无需把铰点写死在动画中，改模型后可重烘。
		var top := part.get_aabb().end.y
		var bound := AABB()
		var found := false
		var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var src_bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var src_weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		var rows: PackedInt32Array = part.get_meta("rows", PackedInt32Array())
		var falls: PackedFloat32Array = part.get_meta("drape", PackedFloat32Array())
		var attached := false
		var articulated := false
		for j in verts.size():
			var v := verts[j]
			if top - v.y <= .004:
				bound = bound.expand(v) if found else AABB(v, Vector3.ZERO)
				found = true
			# 校验肩系连接。排号决定哪个铰点驱动该片，第 8 骨和身甲上胸同步。
			var harness := 0.0
			if i >= 8:
				for k in 4:
					if src_bones[4 * j + k] == order["UpperChest"]:
						harness += src_weights[4 * j + k]
				attached = attached or harness > .999
				articulated = articulated or (harness > .01 and harness < .99)
			var joint := i
			if i >= 8:
				var row := rows[j]
				_check(row >= 0 and row <= 5, "披膊排号越界 " + key)
				if row >= 3:
					joint = 9 + 2 * (row - 3) + (i - 8)
				else:
					joint = 8
			# 相邻叠片共享接缝，只有外侧自由边完全受下一排驱动。
			var tip := falls[j] if joint > 8 else 1.0
			var hinge := (joint - 2 if joint >= 11 else 8) if joint > 8 else 0
			bones.append_array(PackedInt32Array([joint, hinge, 0, 0]))
			weights.append_array(PackedFloat32Array([tip, 1.0 - tip, 0, 0]))
		if i >= 8:
			_check(attached and articulated, "缺少披膊到身甲的肩鞍权重 " + key)
		if i < 8:
			_check(found and bound.size.length() > .035, "裙片顶部太窄 " + key)
			hinges.append(bound.get_center())
	joined[Mesh.ARRAY_VERTEX] = positions
	joined[Mesh.ARRAY_NORMAL] = normals
	if texcoords.is_empty():
		joined[Mesh.ARRAY_COLOR] = colors
	else:
		_check(texcoords.size() == positions.size() and colors.is_empty(), "须整套使用共用图集 " + target)
		joined[Mesh.ARRAY_TEX_UV] = texcoords
		joined[Mesh.ARRAY_TANGENT] = tangents
	joined[Mesh.ARRAY_BONES] = bones
	joined[Mesh.ARRAY_WEIGHTS] = weights
	joined[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, joined)
	mesh.surface_set_material(0, cloth if texcoords.is_empty() else lacquer)
	if flaps and not shoulder:
		mesh.set_meta("hinges", hinges)
	_save_piece(target, mesh)
	print(target, " 分件 ", labels.size(), " 三角 ", indices.size() / 3)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("需要试装 GLB 和输出目录")
		quit(2)
		return
	var doc := GLTFDocument.new()
	var data := GLTFState.new()
	if doc.append_from_file(args[0], data) != OK:
		quit(2)
		return
	var model := doc.generate_scene(data)
	var rig := model.get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if not rig or rig.get_bone_count() != 20:
		push_error("需要原始 ren 骨架")
		model.free()
		quit(2)
		return
	var reference := Base.instantiate()
	original = reference.get_node("ren/Skeleton3D")
	var legacy := original.get_node("Body") as MeshInstance3D
	for i in legacy.skin.get_bind_count():
		order[legacy.skin.get_bind_name(i)] = i
	cloth = StandardMaterial3D.new()
	cloth.resource_name = "衣甲与鞋帽"
	cloth.vertex_color_use_as_albedo = true
	cloth.vertex_color_is_srgb = true
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.roughness = .78
	cloth.metallic_specular = .24
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_import_part(part, rig)
	for tier in range(1, 7):
		var id := "qin_body_t%d" % tier
		var parts := [""]
		if tier >= 2:
			parts.append_array(["__Front", "__Back", "__Straps"])
		_assemble(id, parts, false)
		var hems := []
		for j in 8:
			hems.append("__Flap%d" % j)
		_assemble(id, hems, true)
		if tier >= 4:
			_assemble("qin_shoulder_t%d" % tier, ["__LeftGuard", "__RightGuard"], true)
	for n: String in ["RenBody", "RenFeet", "RenKnot"]:
		_check(named.has(n), "缺少 " + n)
	for kind: String in ["arm", "helm", "body", "boot", "cloth"]:
		for tier in range(1, 7):
			_check(named.has("qin_%s_t%d" % [kind,tier]), "缺少 %s %d" % [kind,tier])
	if not problems:
		garments.set_meta("glb_sha256", FileAccess.get_sha256(args[0]))
		DirAccess.make_dir_recursive_absolute(args[1])
		_check(ResourceSaver.save(garments, args[1].path_join("ren_outfit.res"), ResourceSaver.FLAG_COMPRESS) == OK, "无法写入主角试装库")
	print("[试装] 网格 ", named.size(), "，骨骼 ", order.size(), "，错误 ", problems)
	reference.free()
	model.free()
	quit(1 if problems else 0)
