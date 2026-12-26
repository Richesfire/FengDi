extends SceneTree
## 从离线采样的同一组货物生成游戏模型库和图标库。模型落地，不保留编辑册中的排版位移。
const SIZE := 192
var _binary: FileAccess
var _material: StandardMaterial3D
var _triangles := 0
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
	env.ambient_light_energy = .66
	env.ssao_enabled = true
	env.ssao_radius = .056
	env.ssao_intensity = 2.6
	env.ssao_power = 1.22
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_camera.environment = env
	for setup in [[Vector3(-27, -29, 26), 1.91, "ffecd1"], [Vector3(28, 35, 5), .81, "bdd9fa"],
			[Vector3(-29, 154, -8), 1.18, "ffcc93"]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = setup[0]
		sun.light_energy = setup[1]
		sun.light_color = Color(setup[2])
		_view.add_child(sun)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		push_error(message)


## 尺寸固定的无缝明暗细纹。只在重导时制作，不占运行脚本时间。
func _grain() -> ImageTexture:
	var dim := 128
	var image := Image.create(dim, dim, false, Image.FORMAT_L8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2143
	var layers := []
	for spec: Vector3 in [Vector3(4, 6, .059), Vector3(8, 18, .047), Vector3(21, 58, .061),
			Vector3(9, 115, .050), Vector3(1, 99, .025), Vector3(105, 104, .069)]:
		var samples := PackedFloat32Array()
		for i in int(spec.x * spec.y):
			samples.append(rng.randf_range(-spec.z, spec.z))
		layers.append([int(spec.x), int(spec.y), samples])
	for y in dim:
		for x in dim:
			var light := .845
			for layer: Array in layers:
				var w: int = layer[0]
				var h: int = layer[1]
				var field: PackedFloat32Array = layer[2]
				var u := x * float(w) / dim
				var v := y * float(h) / dim
				var a := int(u)
				var b := int(v)
				var c := (a + 1) % w
				var d := (b + 1) % h
				var upper := lerpf(field[a + b * w], field[c + b * w], u - a)
				var lower := lerpf(field[a + d * w], field[c + d * w], u - a)
				light += lerpf(upper, lower, v - b)
			light += rng.randf_range(-.066, .066)
			if rng.randf() < .024:
				light -= rng.randf_range(.10, .37)
			image.set_pixel(x, y, Color(light, light, light))
	# 顺着长轴的窄划痕，越过贴图边缘时接回另一端。
	for i in 44:
		var start := rng.randi_range(0, dim - 1)
		var line := rng.randi_range(0, dim - 1)
		var length := rng.randi_range(2, 12)
		var cut := rng.randf_range(.54, .98)
		for k in length:
			var x := (start + k) % dim
			var value := lerpf(image.get_pixel(x, line).r, cut, sin(PI * (k + 1.0) / (length + 1)))
			image.set_pixel(x, line, Color(value, value, value))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## 同一件的木、铜、革、漆合为一个绘制面。顶点色保留原色，UV 查询小张金属度与粗糙度表。
func _finish() -> StandardMaterial3D:
	var image := Image.create(16, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 16:
			image.set_pixel(x, y, Color(1.0, y / 15.0, x / 15.0))
	var channel := ImageTexture.create_from_image(image)
	var result := StandardMaterial3D.new()
	result.resource_name = "锋镝 · 行旅织物、漆木与金属"
	result.vertex_color_use_as_albedo = true
	result.vertex_color_is_srgb = true
	result.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	result.detail_enabled = true
	result.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	result.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	result.detail_albedo = _grain()
	result.metallic = 1.0
	result.roughness = 1.0
	result.metallic_texture = channel
	result.roughness_texture = channel
	result.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	result.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	return result


func _mesh(row: Dictionary) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var grain := PackedVector2Array()
	var chunk: Array = row.chunk
	_binary.seek(int(chunk[0]))
	var values := _binary.get_buffer(int(chunk[1])).to_float32_array()
	var indices := _binary.get_buffer(int(chunk[2])).to_int32_array()
	_check(values.size() % 11 == 0 and indices.size() % 3 == 0, row.id + " 二进制截断")
	for j in range(0, values.size(), 11):
		var at := Vector3(values[j], values[j+1], values[j+2])
		var n := Vector3(values[j+3], values[j+4], values[j+5])
		_check(n.is_finite() and n.length_squared() > .98 and at.is_finite(), row.id + " 坐标或法线无效")
		positions.append(at)
		normals.append(n)
		colors.append(Color(values[j+6], values[j+7], values[j+8]).linear_to_srgb())
		uv.append((Vector2(values[j+9], values[j+10]) * 15.0).round() / 16.0 + Vector2.ONE / 32.0)
		grain.append(Vector2(4.8 * at.x + 1.9 * at.y, 6.7 * at.z - 5.2 * at.y))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = grain
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, _material)
	result.resource_name = row.id
	result.set_meta(&"source_sha256", row.digest)
	result.set_meta(&"source_file", row.source_file)
	_triangles += indices.size() / 3
	return result


func _frame(row: Dictionary, mesh: ArrayMesh) -> void:
	for old in _items.get_children():
		old.free()
	var prop := MeshInstance3D.new()
	prop.mesh = mesh
	_items.add_child(prop)
	var angles: Array = row.angles
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(angles[0]))
	var yaw := Basis(Vector3.UP, deg_to_rad(angles[1]))
	prop.basis = Basis(Vector3.BACK, deg_to_rad(angles[2])) * tilt * yaw
	var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var box := AABB(prop.basis * points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(prop.basis * p)
	_items.position = -box.get_center()
	_camera.size = maxf(box.size.x, box.size.y) * 1.105


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var output := args[0]
	var png := args[1]
	DirAccess.make_dir_recursive_absolute(png)
	var library := SpriteFrames.new()
	library.remove_animation(&"default")
	var props := MeshLibrary.new()
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
	_binary = FileAccess.open("res://models.bin", FileAccess.READ)
	_material = _finish()
	_setup()
	for row: Dictionary in rows:
		var key: String = row.id
		var mesh := _mesh(row)
		var box := mesh.get_aabb()
		var center := box.get_center()
		_check(box.is_finite() and box.has_volume() and box.size.length() < 1.8 and box.size.length() > .045,
				key + " 几何尺寸不合理")
		_check(Vector3(center.x, box.position.y, center.z).length() < .00001, key + " 未居中落地")
		var idx := props.get_last_unused_item_id()
		props.create_item(idx)
		props.set_item_name(idx, key)
		props.set_item_mesh(idx, mesh)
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
	_binary.close()
	var mesh_path := output.path_join("qin_goods.res")
	var icon_path := output.path_join("qin_goods_icons.res")
	if not _errors:
		_check(ResourceSaver.save(props, mesh_path, ResourceSaver.FLAG_COMPRESS) == OK, "货物模型库保存失败")
		_check(ResourceSaver.save(library, icon_path, ResourceSaver.FLAG_COMPRESS) == OK, "货物图标库保存失败")
	if not _errors:
		var models := ResourceLoader.load(mesh_path, "MeshLibrary", ResourceLoader.CACHE_MODE_IGNORE) as MeshLibrary
		var frames := ResourceLoader.load(icon_path, "SpriteFrames", ResourceLoader.CACHE_MODE_IGNORE) as SpriteFrames
		_check(models and models.get_item_list().size() == rows.size(), "货物重读数量不符")
		_check(frames and frames.get_animation_names().size() == rows.size(), "图标重读数量不符")
		if not _errors:
			for row: Dictionary in rows:
				var key: String = row.id
				var idx := models.find_item_by_name(key)
				var model := models.get_item_mesh(idx) as ArrayMesh
				var icon := frames.get_frame_texture(key, 0)
				_check(model.get_meta(&"source_sha256", "") == row.digest and icon.get_meta(&"source_sha256", "") == row.digest,
						key + " 模型与图标不同源")
				_check(model.get_surface_count() == 1 and model.get_aabb().has_volume() and icon.get_width() == SIZE, key + " 重读校验失败")
	if not _errors:
		print("[GOODS-BAKE] PASS ", rows.size(), " items, ", _triangles, " triangles")
	quit(1 if _errors else 0)
