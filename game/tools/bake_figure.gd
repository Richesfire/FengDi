extends SceneTree
## godot --headless --path game --script res://tools/bake_figure.gd -- FD_Ren_50_LOD0.glb hands.json STAGING
## 演武预览独用 50 骨和分指数据。只存模型和指骨，动作主体沿用实战资源。
const Source := preload("res://action/assets/models/character.glb")
var issues := 0


func _initialize() -> void:
	_bake.call_deferred()


func _check(ok: bool, note: String) -> void:
	if not ok:
		push_error(note)
		issues += 1


func _bake() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		push_error("请输入角色 GLB、分指动作和输出目录。")
		quit(2)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var raw = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	if doc.append_from_file(args[0], state) != OK or not raw is Dictionary or raw.bones.size() != 30 or raw.rate != 24.0:
		push_error("源文件无效")
		quit(2)
		return
	var figure := doc.generate_scene(state)
	figure.name = "Ren"
	var rig := figure.get_node("ren/Skeleton3D") as Skeleton3D
	var body := rig.get_child(0) as MeshInstance3D
	var reference := Source.instantiate()
	var source := reference.get_node("ren/Skeleton3D") as Skeleton3D
	_check(rig.get_bone_count() == 50 and source.get_bone_count() == 20, "需要完整的 20 + 30 根变形骨")
	for i in source.get_bone_count():
		var key := source.get_bone_name(i)
		var j := rig.find_bone(key)
		_check(j >= 0, key)
		if j == -1:
			continue
		var a := source.get_bone_rest(i)
		var b := rig.get_bone_rest(j)
		_check(a.origin.distance_to(b.origin) < .0001 and a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()) < .003, "静置骨位 " + key)
	for digit: String in raw.bones:
		_check(rig.find_bone(digit) >= 0, digit)
	_check(body.mesh.get_surface_count() == 1 and body.skin.get_bind_count() == 50, "单材质与蒙皮")
	reference.free()
	if issues:
		figure.free()
		quit(1)
		return
	body.name = "Body"
	for child in rig.get_children():
		if child != body:
			child.free()
	# 只引用本文件内的资源，分发时不用调用 glTF 导入器。
	var mat := body.mesh.surface_get_material(0) as StandardMaterial3D
	_check(mat != null and mat.albedo_texture != null and mat.normal_texture != null and mat.roughness_texture != null, "缺少烘焙贴图")
	if not issues:
		for key: String in ["albedo_texture", "normal_texture", "roughness_texture"]:
			var tex: Texture2D = mat.get(key)
			var im := tex.get_image()
			if not im.has_mipmaps():
				im.generate_mipmaps(key == "normal_texture")
			var portable := PortableCompressedTexture2D.new()
			portable.keep_compressed_buffer = true
			portable.create_from_image(im, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
			mat.set(key, portable)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.metallic_specular = .31
		mat.roughness = 1.0
		mat.resource_name = "素衣与肤发"
		body.mesh.resource_name = "Ren_50"
	figure.set_meta("glb_sha256", FileAccess.get_sha256(args[0]))
	var pack := PackedScene.new()
	_check(pack.pack(figure) == OK, "角色打包失败")
	var lib := AnimationLibrary.new()
	lib.set_meta("sources", raw.sources)
	var dynamic := 0
	for id: String in raw.clips:
		var entry: Dictionary = raw.clips[id]
		var anim := Animation.new()
		anim.step = 1.0 / 24.0
		anim.length = maxf(1.0, entry.n - 1) / 24.0
		_check(entry.rotations.size() == 30, "指骨数量 " + id)
		for i in raw.bones.size():
			var track := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(track, NodePath("ren/Skeleton3D:" + raw.bones[i]))
			var values: Array = entry.rotations[i]
			_check(values.size() in [1, int(entry.n)], "分指帧数 " + id)
			dynamic += int(values.size() > 1)
			var prev := Quaternion.IDENTITY
			for f in values.size():
				var v: Array = values[f]
				var q := Quaternion(v[0],v[1],v[2],v[3]).normalized()
				if prev.dot(q) < 0:
					q = -q
				anim.rotation_track_insert_key(track, f / 24.0, q)
				prev = q
		_check(lib.add_animation(id, anim) == OK, "动作无法收录 " + id)
	_check(lib.get_animation_list().size() == 245 and dynamic > 0, "分指动画不完整")
	if not issues:
		DirAccess.make_dir_recursive_absolute(args[2])
		_check(ResourceSaver.save(pack, args[2].path_join("ren_study.scn"), ResourceSaver.FLAG_COMPRESS) == OK,"保存人物")
		_check(ResourceSaver.save(lib, args[2].path_join("ren_hands.res"), ResourceSaver.FLAG_COMPRESS) == OK,"保存分指")
	print("[演武] ",lib.get_animation_list().size()," 段，",dynamic," 条动态指骨轨道，错误 ",issues)
	figure.free()
	quit(1 if issues else 0)
