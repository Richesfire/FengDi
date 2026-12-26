extends SceneTree
## 人甲和马甲直接拍摄源网格。游戏内读取同一份透明缩略图，不为每一行创建试装场景。
## godot --path game --script res://tools/bake_armor_icons.gd -- ren_outfit.res 输出目录 [秦地分件目录]
var _view := SubViewport.new()
var _cam := Camera3D.new()
var _piece := MeshInstance3D.new()
var _icons := SpriteFrames.new()
var _mat := StandardMaterial3D.new()
var _library: MeshLibrary
var _barding: MeshLibrary
var _leather: StandardMaterial3D
var _dyed: StandardMaterial3D
var _attire := "res://assets/attire/qin"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [2, 3] or DisplayServer.get_name() == "headless":
		push_error("需要带画面的 Godot、ren_outfit.res 路径与输出目录")
		quit(2)
		return
	if args.size() == 3:
		_attire = args[2]
	_library = load(args[0]) as MeshLibrary
	if not _library:
		quit(2)
		return
	# 全量重建优先使用同批马甲。独立重出人甲图标时保留游戏中已安装的马甲。
	var barding_path := args[1].path_join("ma_barding.res")
	if not FileAccess.file_exists(barding_path):
		barding_path = "res://assets/actors/ma_barding.res"
	_barding = load(barding_path) as MeshLibrary
	if not _barding or _library.find_item_by_name("qin_body_t4") < 0:
		push_error("缺少马甲或共用的漆革图集")
		quit(2)
		return
	_leather = _library.get_item_mesh(_library.find_item_by_name("qin_body_t4")).surface_get_material(0)
	_dyed = _leather.duplicate() as StandardMaterial3D
	_dyed.vertex_color_use_as_albedo = true
	_dyed.vertex_color_is_srgb = false
	DirAccess.make_dir_recursive_absolute(args[1])
	_view.size = Vector2i(288,288)
	_view.transparent_bg = true
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	root.add_child(_view)
	_view.add_child(_cam)
	_view.add_child(_piece)
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.current = true
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.TRANSPARENT
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fff1da")
	env.ambient_light_energy = 1.3
	_cam.environment = env
	for setting in [[Vector3(-37,-28,0), 2.4], [Vector3(-22,138,0), 3.8]]:
		var light := DirectionalLight3D.new()
		_view.add_child(light)
		light.rotation_degrees = setting[0]
		light.light_energy = setting[1]
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.roughness = .68
	_icons.remove_animation(&"default")
	var ids: Array[String] = []
	for kind: String in ["helm", "body", "shoulder", "arm", "boot", "cloth", "bard"]:
		for tier in range(1, 7):
			if kind == "shoulder" and tier < 4:
				continue
			ids.append(("ma_bard_t%d" % tier) if kind == "bard" else ("qin_%s_t%d" % [kind, tier]))
	var sources := {}
	var files := DirAccess.get_files_at(_attire)
	files.sort()
	for file: String in files:
		if not file.begins_with("qin_") or not file.ends_with(".res"):
			continue
		var key := file.get_basename()
		sources[key] = FileAccess.get_sha256(_attire.path_join(file))
		if not key.ends_with("_skirt"):
			ids.append(key)
	if sources.is_empty():
		push_error("缺少秦地衣甲分件 " + _attire)
		quit(1)
		return
	var columns := 12
	var sheet := Image.create_empty(columns * 96, ceili(float(ids.size()) / columns) * 96, false, Image.FORMAT_RGBA8)
	for i in ids.size():
		var id := ids[i]
		var kind := id.get_slice("_", 1)
		var pic := await _render(id, kind)
		if pic == null or pic.get_used_rect().size.x < 18:
			push_error("衣装无有效轮廓 " + id)
			quit(1)
			return
		sheet.blit_rect(pic, Rect2i(0, 0, 96, 96), Vector2i(i % columns, i / columns) * 96)
		pic.generate_mipmaps()
		var tex := PortableCompressedTexture2D.new()
		tex.keep_compressed_buffer = true
		tex.create_from_image(pic, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		_icons.add_animation(id)
		_icons.add_frame(id, tex)
	_icons.set_meta("attire_sha256", sources)
	_icons.set_meta("outfit_sha256", FileAccess.get_sha256(args[0]))
	_icons.set_meta("barding_sha256", FileAccess.get_sha256(barding_path))
	var err := ResourceSaver.save(_icons, args[1].path_join("armor_icons.res"), ResourceSaver.FLAG_COMPRESS)
	sheet.save_png(args[1].path_join("armor_icons.png"))
	print("[衣甲图标] ",_icons.get_animation_names().size()," 件；写入 ",err)
	quit(err)


func _render(id: String, kind: String) -> Image:
	var mesh := ArrayMesh.new()
	var bounds := AABB()
	var side := kind in ["shoulder","arm","boot","cloth"]
	var rot := Basis(Vector3.RIGHT, .23) * Basis(Vector3.UP, -.82 if side else -.38)
	var library := _barding if kind == "bard" else _library
	if kind == "bard":
		rot = Basis(Vector3.RIGHT, .19) * Basis(Vector3.UP, 1.02)
	var first := true
	for name_: String in [id,id+"_skirt"] if kind == "body" else [id]:
		var index := library.find_item_by_name(name_)
		var source: Mesh
		if index >= 0:
			source = library.get_item_mesh(index)
		elif kind != "bard":
			source = load(_attire.path_join(name_ + ".res")) as Mesh
		if not source:
			return null
		var arr := source.surface_get_arrays(0)
		var points: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var keep := PackedInt32Array()
		for k in arr[Mesh.ARRAY_INDEX]:
			if not side or points[k].x > 0:
				keep.append(k)
		for k in points.size():
			var visible := not side or points[k].x > 0
			points[k] = rot * points[k]
			normals[k] = rot * normals[k]
			if visible:
				bounds = AABB(points[k],Vector3.ZERO) if first else bounds.expand(points[k])
				first = false
		arr[Mesh.ARRAY_VERTEX] = points
		arr[Mesh.ARRAY_NORMAL] = normals
		if arr[Mesh.ARRAY_TANGENT] != null:
			var tangent: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
			for off in range(0,tangent.size(),4):
				var t := rot * Vector3(tangent[off],tangent[off+1],tangent[off+2])
				tangent[off] = t.x
				tangent[off+1] = t.y
				tangent[off+2] = t.z
			arr[Mesh.ARRAY_TANGENT] = tangent
		arr[Mesh.ARRAY_INDEX] = keep
		arr[Mesh.ARRAY_BONES] = null
		arr[Mesh.ARRAY_WEIGHTS] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
		# 图标用和实装一致的浮雕、旧铜与编绳。拍摄前同步旋转切线。
		var material := source.surface_get_material(0) as StandardMaterial3D
		if kind == "bard" or index < 0:
			material = _dyed if source.get_meta("dyed", false) else _leather
		mesh.surface_set_material(mesh.get_surface_count()-1,material if material and material.albedo_texture else _mat)
	_piece.mesh = mesh
	_cam.position = bounds.get_center() + Vector3.BACK * 3
	_cam.size = maxf(bounds.size.x,bounds.size.y)*1.14
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := _view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(96,96,Image.INTERPOLATE_LANCZOS)
	image.fix_alpha_edges()
	return image
