extends SceneTree
## godot --headless --path game --script res://tools/bake_mount.gd -- GLB目录 输出目录
## 将三档无马具网格绑定到既有的 ma。保留原模型的骑乘锚点、碰撞、步态和转头播放器。
const Original := preload("res://action/assets/models/horse.glb")
const CUTS := [0.0, 24.0, 62.0, 0.0]
var errors := 0
var coat: StandardMaterial3D
var skin: Skin


func _initialize() -> void:
	_run.call_deferred()


func _check(good: bool, why: String) -> void:
	if not good:
		errors += 1
		push_error(why)


func _coat(mesh: Mesh) -> StandardMaterial3D:
	var mat := mesh.surface_get_material(0) as StandardMaterial3D
	if not mat or not mat.albedo_texture or not mat.normal_texture:
		return null
	for key: String in ["albedo_texture", "normal_texture"]:
		var tex: Texture2D = mat.get(key)
		var image := tex.get_image()
		if not image.has_mipmaps():
			image.generate_mipmaps(key == "normal_texture")
		var compressed := PortableCompressedTexture2D.new()
		compressed.keep_compressed_buffer = true
		compressed.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		mat.set(key, compressed)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.metallic_specular = .25
	mat.normal_scale = .64
	mat.roughness = .65
	mat.resource_name = "栗毛"
	return mat


func _same(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) < .0001 and a.basis.x.distance_to(b.basis.x) < .0001 and a.basis.y.distance_to(b.basis.y) < .0001 and a.basis.z.distance_to(b.basis.z) < .0001


func _part(directory: String, target: Node3D, original: Skeleton3D, level: int) -> void:
	var filename := "FD_Ma_LOD%d" % level
	var path := directory.path_join(filename + ".glb")
	var reader := GLTFDocument.new()
	var data := GLTFState.new()
	if reader.append_from_file(path, data) != OK:
		_check(false, path)
		return
	var source := reader.generate_scene(data)
	var rig := source.get_node_or_null("ma/Skeleton3D") as Skeleton3D
	var body := source.find_child(filename, true, false) as MeshInstance3D
	if not rig or not body or not body.skin or rig.get_bone_count() != 61 or body.skin.get_bind_count() != 61 or body.mesh.get_surface_count() != 1:
		_check(false, filename + " 的网格、骨架或材质数量不符")
		source.free()
		return
	_check(body.transform.is_equal_approx(Transform3D.IDENTITY), "网格变换须归零")
	for i in 61:
		var name := rig.get_bone_name(i)
		var idx := original.find_bone(name)
		_check(idx >= 0 and _same(original.get_bone_global_rest(idx), rig.get_bone_global_rest(i)), "骨骼静置位置不符 " + name)
	# glTF 导入器使用编号。逐项取出对应名字，以后即使原 GLB 骨骼排列改变也不影响绑定。
	if not skin:
		skin = Skin.new()
	var seen := {}
	for i in body.skin.get_bind_count():
		var name := body.skin.get_bind_name(i)
		if name.is_empty():
			name = rig.get_bone_name(body.skin.get_bind_bone(i))
		var idx := original.find_bone(name)
		var bind := body.skin.get_bind_pose(i)
		_check(not seen.has(name) and idx >= 0 and _same(bind, original.get_bone_global_rest(idx).affine_inverse()), "绑定不符 " + name)
		seen[name] = true
		if level == 0:
			skin.add_named_bind(name, bind)
		else:
			_check(skin.get_bind_name(i) == name and _same(skin.get_bind_pose(i), bind), "三档绑定顺序不一致")
	if not coat:
		coat = _coat(body.mesh)
	_check(coat != null, "缺毛色或法线")
	if not errors:
		var piece := MeshInstance3D.new()
		piece.name = filename
		piece.mesh = body.mesh
		piece.mesh.resource_name = filename
		piece.mesh.surface_set_material(0, coat)
		piece.skin = skin
		piece.skeleton = ^"../.."
		# 同一中心保证临界距离不会少画或重复绘制。留出头颈与马尾扫动空间。
		piece.custom_aabb = AABB(Vector3(-.9, -.45, -2.15), Vector3(1.8, 3.65, 4.3))
		piece.visibility_range_begin = CUTS[level]
		piece.visibility_range_end = CUTS[level + 1]
		target.add_child(piece)
		piece.owner = target
		piece.set_meta("glb_sha256", FileAccess.get_sha256(path))
		print(filename, "  triangles=", piece.mesh.surface_get_array_index_len(0) / 3, "  bones=", skin.get_bind_count())
	source.free()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("需要 FD_Ma_LOD0/1/2.glb 所在目录与输出目录")
		quit(2)
		return
	var original := Original.instantiate()
	var rig := original.get_node("ma/Skeleton3D") as Skeleton3D
	var asset := Node3D.new()
	asset.name = "Chestnut"
	for level in 3:
		_part(args[0], asset, rig, level)
	_check(asset.get_child_count() == 3, "三档网格不全")
	if errors == 0:
		var pack := PackedScene.new()
		_check(pack.pack(asset) == OK, "打包失败")
		DirAccess.make_dir_recursive_absolute(args[1])
		_check(ResourceSaver.save(pack, args[1].path_join("ma_chestnut.scn"), ResourceSaver.FLAG_COMPRESS) == OK, "保存失败")
	print("[栗马] 错误 ", errors)
	asset.free()
	original.free()
	quit(1 if errors else 0)
