extends "res://tools/bake_tailor.gd"
## 继承 12 号衣甲的 20 骨校验、八片裙甲和披膊铰点转换。
## 新分件逐件保存，不嵌入重复的贴图。使用时和 12 号正本共享漆革材质。
var _catalog := {}
var _directory := ""
var _rendered := 0


func _lacquer(mat: StandardMaterial3D) -> StandardMaterial3D:
	if not lacquer:
		lacquer = mat
	return lacquer


func _save_piece(key: String, piece: ArrayMesh) -> void:
	var item := key.trim_suffix("_skirt")
	if not _catalog.has(item):
		_check(false, "未登记的网格 " + key)
		return
	var data: Dictionary = _catalog[item]
	_check(piece.get_surface_count() == 1, "每件限一个绘制面 " + key)
	if data.vest:
		piece.set_meta("under_vest", true)
	if data.wrap:
		piece.set_meta("under_wrap", true)
	if key.ends_with("_skirt"):
		piece.set_meta("stiffness", float(data.stiffness))
	var tint := str(data.dye)
	if not tint.is_empty():
		var arr := piece.surface_get_arrays(0)
		var coords: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var colors := PackedColorArray()
		var color := Color.from_string(tint, Color.WHITE).srgb_to_linear()
		var dyed := false
		for uv in coords:
			# 图集末格为本色布，缝线、甲片、铜饰都保持原色。
			if floori(uv.x * 8) + 8 * floori(uv.y * 4) == 31:
				colors.append(color)
				dyed = true
			else:
				colors.append(Color.WHITE)
		if dyed:
			arr[Mesh.ARRAY_COLOR] = colors
			piece.clear_surfaces()
			piece.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			piece.surface_set_material(0, lacquer)
			piece.set_meta("dyed", true)
	super._save_piece(key, piece)
	var mesh := garments.get_item_mesh(named[key])
	mesh.surface_set_material(0, null)
	if problems == 0:
		var path := _directory.path_join(key + ".res")
		_check(ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) == OK, "写入失败 " + path)
		_rendered += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("需要 21 号衣甲 GLB 和输出目录")
		quit(2)
		return
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0].get_basename() + ".json"))
	if not manifest is Dictionary or manifest.is_empty():
		push_error("缺少同名衣甲装配清单")
		quit(2)
		return
	_catalog = manifest
	_directory = args[1]
	DirAccess.make_dir_recursive_absolute(_directory)
	var state := GLTFState.new()
	var doc := GLTFDocument.new()
	if doc.append_from_file(args[0], state) != OK:
		quit(2)
		return
	var model := doc.generate_scene(state)
	var rig := model.get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if not rig or rig.get_bone_count() != 20:
		push_error("需要原始 ren 骨架")
		model.free()
		quit(2)
		return
	var reference := Base.instantiate()
	original = reference.get_node("ren/Skeleton3D")
	var skin := (original.get_node("Body") as MeshInstance3D).skin
	for i in skin.get_bind_count():
		order[skin.get_bind_name(i)] = i
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_import_part(part, rig)
	var expected := _catalog.size()
	for key: String in _catalog:
		if not key.is_valid_identifier() or not key.begins_with("qin_"):
			_check(false, "错误编号 " + key)
			continue
		match _catalog[key].kind:
			"body":
				_assemble(key, ["", "__Front", "__Back", "__Straps"], false)
				var flaps := []
				for i in 8:
					flaps.append("__Flap%d" % i)
				_assemble(key, flaps, true)
				expected += 1
			"shoulder":
				_assemble(key, ["__LeftGuard", "__RightGuard"], true)
		_check(named.has(key), "缺少 " + key)
	_check(_rendered == expected, "手工衣甲分件数量不符")
	print("[秦地衣甲] ", _catalog.size(), " 件，", _rendered, " 网格，错误 ", problems)
	model.free()
	reference.free()
	quit(1 if problems else 0)
