extends SceneTree
## 同一个离线视口依次渲染秦地兵器。图标保留透明底和原造型，投矛按五支一袋陈列。
const SIZE := 192
var _view: SubViewport
var _camera: Camera3D
var _items := Node3D.new()
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _setup() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(SIZE * 4, SIZE * 4)
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	root.add_child(_view)
	_view.add_child(_items)
	_camera = Camera3D.new()
	_view.add_child(_camera)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.position = Vector3(0, 0, 6)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fff3df")
	env.ambient_light_energy = .85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_camera.environment = env
	for setup in [[Vector3(-27, -29, 26), 2.22, "ffecd1"], [Vector3(28, 35, 5), .91, "bdd9fa"],
			[Vector3(-29, 154, -8), 1.41, "ffcc93"]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = setup[0]
		sun.light_energy = setup[1]
		sun.light_color = Color(setup[2])
		_view.add_child(sun)


func _prop(mesh: ArrayMesh, family: String, n: int) -> void:
	var prop := MeshInstance3D.new()
	prop.mesh = mesh
	_items.add_child(prop)
	# 长杆向镜头纵深放，保留极细的枪尖和横援。各面均为实物正交投影。
	var angle := 45.0
	var pitch := 0.0
	var roll := -13.0
	match family:
		"shield":
			angle = -7.0
			pitch = -12.0
			roll = 173.0
		"polearm", "spear", "lance":
			roll = -82.0
			pitch = -51.0 if family == "polearm" else -58.0
		"side", "great":
			pitch = -24.0
			roll = -16.0
		"bow":
			pitch = 3.5
			roll = -15.0
			angle = 49.0
		"crossbow":
			pitch = -13.0
			roll = -13.0
			angle = 42.0
		"javelin":
			pitch = -47.0
			roll = -83.0
			angle = 45.0 + n * 2.2
			prop.position = Vector3(-n * .043, n * .043, -absf(n) * .034)
		"arrow":
			pitch = -21.0
			roll = -34.0
	prop.basis = Basis(Vector3.BACK, deg_to_rad(angle)) * Basis(Vector3.UP, deg_to_rad(pitch)) * Basis(Vector3.RIGHT, deg_to_rad(roll))


func _frame(row: Dictionary, mesh: ArrayMesh) -> void:
	for old in _items.get_children():
		old.free()
	_items.position = Vector3.ZERO
	if row.family == "javelin":
		for n in range(-2, 3):
			_prop(mesh, row.family, n)
	else:
		_prop(mesh, row.family, 0)
	var box := AABB()
	var first := true
	var points := PackedVector3Array()
	for surface in mesh.get_surface_count():
		points.append_array(mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
	for node: MeshInstance3D in _items.get_children():
		for p in points:
			var v := node.transform * p
			if first:
				box = AABB(v, Vector3.ZERO)
				first = false
			box = box.expand(v)
	_items.position = -box.get_center()
	_camera.size = maxf(box.size.x, box.size.y) * 1.088


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [2, 3] or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var output := args[0]
	var png := args[1]
	DirAccess.make_dir_recursive_absolute(png)
	var library := SpriteFrames.new()
	library.remove_animation(&"default")
	var legacy := args.size() == 3
	var catalog := "res://legacy.json" if legacy else "res://catalog.json"
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(catalog))
	_setup()
	for row: Dictionary in rows:
		var key: String = row.id
		var file := (args[2] if legacy else output).path_join(key + ".res")
		var mesh := ResourceLoader.load(file, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
		var digest := FileAccess.get_sha256(file) if legacy else str(mesh.get_meta(&"source_sha256", "") if mesh else "")
		if not mesh or digest != row.digest:
			push_error("图标与当前源不符 " + key)
			_errors += 1
			continue
		_frame(row, mesh)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := _view.get_texture().get_image()
		var bounds := image.get_used_rect()
		if maxi(bounds.size.x, bounds.size.y) < SIZE * 3 or bounds.position.x < 2 or bounds.position.y < 2 \
				or bounds.end.x >= _view.size.x - 2 or bounds.end.y >= _view.size.y - 2:
			push_error(key + " 取景为空或溢出 " + str(bounds))
			_errors += 1
			continue
		image.fix_alpha_edges()
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		image.fix_alpha_edges()
		if image.save_png(png.path_join(key + ".png")) != OK:
			_errors += 1
		var tex := PortableCompressedTexture2D.new()
		tex.keep_compressed_buffer = true
		tex.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		tex.resource_name = key
		tex.set_meta(&"source_sha256", row.digest)
		library.add_animation(key)
		library.add_frame(key, tex)
	var target := output.path_join("legacy_icons.res" if legacy else "qin_icons.res")
	if not _errors and ResourceSaver.save(library, target, ResourceSaver.FLAG_COMPRESS) == OK:
		var test := ResourceLoader.load(target, "SpriteFrames", ResourceLoader.CACHE_MODE_IGNORE) as SpriteFrames
		if test and test.get_animation_names().size() == rows.size():
			print("[QIN-ICON] PASS ", rows.size())
			quit(0)
			return
	push_error("兵器图标未能完整生成")
	quit(1)
