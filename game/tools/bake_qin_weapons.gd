extends SceneTree
## 由 tools/rebuild_qin_weapons.py 调用。独立小工程不加载游戏地图和存档。
var _binary: FileAccess
var _material: StandardMaterial3D
var _errors := 0
var _triangles := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		push_error(message)


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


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
	result.resource_name = "锋镝 · 兵器漆木与金属"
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


func _mesh(row: Dictionary, parts: Array) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var grain := PackedVector2Array()
	var shield: bool = row.family == "shield"
	var indices := PackedInt32Array()
	for piece: String in parts:
		var chunk: Array = row.chunks[piece]
		_binary.seek(int(chunk[0]))
		var values := _binary.get_buffer(int(chunk[1])).to_float32_array()
		var faces := _binary.get_buffer(int(chunk[2])).to_int32_array()
		var base := positions.size()
		_check(values.size() % 11 == 0 and faces.size() % 3 == 0, row.id + " 二进制截断")
		for j in range(0, values.size(), 11):
			positions.append(Vector3(values[j], values[j+1], values[j+2]))
			var at := positions[-1]
			if shield:
				grain.append(Vector2(1.75 * at.y + at.z, 3.35 * at.x + 2.0 * at.z))
			else:
				grain.append(Vector2(2.55 * at.x - 1.4 * at.z, 5.8 * at.y + 4.3 * at.z))
			var n := Vector3(values[j+3], values[j+4], values[j+5])
			_check(n.is_finite() and n.length_squared() > .98, row.id + " 法线无效")
			normals.append(n)
			colors.append(Color(values[j+6], values[j+7], values[j+8]).linear_to_srgb())
			uv.append((Vector2(values[j+9], values[j+10]) * 15.0).round() / 16.0 + Vector2.ONE / 32.0)
		for index in faces:
			indices.append(index + base)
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
	var box := result.get_aabb()
	_check(box.is_finite() and box.has_volume() and box.size.length() < 4.15, row.id + " 几何尺寸不合理")
	return result


func _write(row: Dictionary, out: String) -> void:
	var mesh := _mesh(row, ["body", "string"] if row.chunks.has("string") else ["body"])
	var key: String = row.id
	var box := mesh.get_aabb()
	if row.family in ["spear", "polearm", "lance", "side", "great", "javelin"]:
		_check(box.position.x < -.04 and box.end.x > .35 and box.size.x > box.size.y, key + " 请检查刃尖朝向和握柄")
	if row.chunks.has("string"):
		var frame := _mesh(row, ["body"])
		frame.resource_name = key + "_frame"
		var hooks := PackedVector3Array([_vector(row.nocks[0]), _vector(row.nocks[1])])
		_check(hooks[0].distance_to(hooks[1]) > .50, key + " 弭点距离过近")
		for pos in hooks:
			_check(frame.get_aabb().grow(.008).has_point(pos), key + " 弦端不在弓臂上")
		mesh.set_meta(&"nocks", hooks)
		mesh.set_meta(&"frame", frame)
	if row.chunks.has("missile"):
		var missile := _mesh(row, ["missile"])
		missile.resource_name = key + "_missile"
		var shaft := missile.get_aabb()
		_check(absf(shaft.position.x) < .001 and shaft.end.x > .55 and shaft.end.x < 1.0,
				key + " 单箭需将箭尾放在局部原点，+X 指向箭镞")
		mesh.set_meta(&"missile", missile)
	mesh.set_meta(&"source_file", row.source_file)
	mesh.set_meta(&"source_sha256", row.digest)
	mesh.set_meta(&"grip_source", row.grip_source)
	mesh.set_meta(&"grip_adjust", _vector(row.grip_adjust))
	_triangles += mesh.surface_get_array_index_len(0) / 3
	var target := out.path_join(key + ".res")
	_check(ResourceSaver.save(mesh, target, ResourceSaver.FLAG_COMPRESS) == OK, "保存失败 " + key)
	var check := ResourceLoader.load(target, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	_check(check != null and check.get_meta(&"source_sha256") == row.digest and check.get_aabb().is_equal_approx(box),
			key + " 重读校验失败")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not DirAccess.dir_exists_absolute(args[0]):
		quit(2)
		return
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
	_binary = FileAccess.open("res://models.bin", FileAccess.READ)
	_material = _finish()
	for row: Dictionary in rows:
		_write(row, args[0])
	_binary.close()
	if not _errors:
		print("[QIN-MESH] PASS ", rows.size(), " meshes, ", _triangles, " triangles")
	quit(0 if not _errors else 1)
