extends SceneTree
## godot --headless --path game --script res://tools/bake_carry.gd -- <来稿的武器目录>
## 只读取已有模型、配套色板与图标。将通用外形转成 IAS 挂点的本地坐标，供行囊和场景共用。
const Profile := preload("res://action/scripts/carry_profile.gd")
const OUT := "res://assets/carry/"
const OFF := preload("res://action/animations/ias_off.res")
var _root: String
var _palette: Image
var _icons := SpriteFrames.new()
var _errors := 0
var _count := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not DirAccess.dir_exists_absolute(args[0]):
		quit(2)
		return
	_root = args[0].replace("\\","/")
	_palette = Image.load_from_file(_root.path_join("textures/weapon_atlas.png"))
	if _palette == null or _palette.is_empty():
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/generated/equipment.json"))
	_icons.remove_animation("default")
	for row: Dictionary in source.items:
		var id: String = row.id
		var key := Profile.kind(id)
		# 这里只烘焙旧兵器包中确实存在的部件。独立模型由各自的源文件导出。
		var assets := {"w_sword":"dao", "w_shield":"shield", "w_bow":"bow", "w_arrow":"quiver",
				"w_spear":"spear", "w_javelin":"javelin"}
		var base := Profile.model(id).get_slice("_t", 0)
		if not assets.has(base) or Profile.model(id) != id:
			continue
		if key != "" and key != "back":
			var file := "glb/wp_%s_t%d.glb" % [assets[base], int(row.tier)]
			if not _bake(id, key, _root.path_join(file)):
				_errors += 1
				print("[携行] 无法烘焙 ", file)
			else:
				_count += 1
		if key == "back" or key == "":
			# 秦甲图标由试装源离线渲染；沿用旧包时不再索取缺失的肩甲图。
			continue
		var icon := Image.load_from_file(_root.path_join("icons/" + id + ".png"))
		if icon == null or icon.is_empty():
			_errors += 1
			continue
		var texture := PortableCompressedTexture2D.new()
		texture.keep_compressed_buffer = true
		texture.create_from_image(icon, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		_icons.add_animation(id)
		_icons.add_frame(id, texture)
	if ResourceSaver.save(_icons, OUT + "icons.res", ResourceSaver.FLAG_COMPRESS) != OK:
		_errors += 1
	print("[携行] ", _count, " 件模型，", _icons.get_animation_names().size(), " 张图标，失败 ", _errors)
	quit(0 if _errors == 0 else 1)


func _bake(id: String, key: String, file: String) -> bool:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	if gltf.append_from_file(file, state) != OK:
		return false
	var scene := gltf.generate_scene(state)
	var nodes := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		nodes.append(scene)
	var output := ArrayMesh.new()
	var xf := Transform3D.IDENTITY
	match key:
		"side", "pole", "throw":
			xf.basis = Basis(Vector3.UP, Vector3.RIGHT, Vector3.FORWARD)
		"shield":
			xf.basis = Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
			xf.origin = OFF.get_aabb().get_center() + Vector3(0, 0, 0.012)
		"arrows":
			xf.basis = Basis(Vector3.UP, Vector3.RIGHT, Vector3.FORWARD)
	for n: MeshInstance3D in nodes:
		for i in n.mesh.get_surface_count():
			var arr := n.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var shades := PackedColorArray()
			for j in points.size():
				points[j] = xf * points[j]
				normals[j] = xf.basis * normals[j]
				var px := clampi(int(uv[j].x * _palette.get_width()), 0, _palette.get_width() - 1)
				var py := clampi(int(uv[j].y * _palette.get_height()), 0, _palette.get_height() - 1)
				shades.append(_palette.get_pixel(px, py))
			arr[Mesh.ARRAY_VERTEX] = points
			arr[Mesh.ARRAY_NORMAL] = normals
			arr[Mesh.ARRAY_TANGENT] = null
			arr[Mesh.ARRAY_COLOR] = shades
			arr[Mesh.ARRAY_TEX_UV] = null
			output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.roughness = 0.63
			mat.metallic = 0.22 if key in ["side","pole","throw"] else 0.08
			output.surface_set_material(output.get_surface_count() - 1, mat)
	scene.free()
	output.resource_name = id
	output.set_meta("source_sha256", FileAccess.get_sha256(file))
	output.set_meta("bind", "LeftUpperArm" if key == "shield" else ("LeftHand" if key == "bow" else "RightHand"))
	return output.get_surface_count() > 0 and ResourceSaver.save(output, OUT + id + ".res", ResourceSaver.FLAG_COMPRESS) == OK
