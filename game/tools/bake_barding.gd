extends SceneTree
## 六套马甲分别合成单表面，按骨名重排到游戏栗马，共用人物札甲的漆革图集。
const BASE := preload("res://action/assets/models/horse.glb")
const IDS := ["ma_bard_t1", "ma_bard_t2", "ma_bard_t3", "ma_bard_t4", "ma_bard_t5", "ma_bard_t6"]
var _issues := 0


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_issues += 1
		push_error(msg)


func _piece(obj: MeshInstance3D, rig: Skeleton3D, original: Skeleton3D, order: Dictionary) -> ArrayMesh:
	var id := String(obj.name)
	if not obj.skin or obj.skin.get_bind_count() != 61 or obj.mesh.get_surface_count() != 1:
		_check(false, id + " 需要单表面、61 骨蒙皮")
		return null
	_check(obj.transform.is_equal_approx(Transform3D.IDENTITY), id + " 网格原点与栗马不一致")
	var remap := PackedInt32Array()
	for j in obj.skin.get_bind_count():
		var bone := obj.skin.get_bind_name(j)
		if bone.is_empty():
			bone = rig.get_bone_name(obj.skin.get_bind_bone(j))
		var ix := original.find_bone(bone)
		if ix < 0 or not order.has(bone):
			_check(false, id + " 找不到栗马骨 " + bone)
			return null
		var diff := original.get_bone_global_rest(ix) * obj.skin.get_bind_pose(j)
		_check(diff.origin.length() < .0002 and diff.basis.x.distance_to(Vector3.RIGHT) < .0002 \
				and diff.basis.y.distance_to(Vector3.UP) < .0002 and diff.basis.z.distance_to(Vector3.BACK) < .0002, id + " 静置位置不符 " + bone)
		remap.append(order[bone])
	var a := obj.mesh.surface_get_arrays(0)
	var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	if a[Mesh.ARRAY_TEX_UV] == null or a[Mesh.ARRAY_TANGENT] == null or bones.size() != p.size() * 4 \
			or weights.size() != bones.size() or p.size() < 100 or a[Mesh.ARRAY_INDEX] == null:
		_check(false, id + " 坐标、切线、三角形或权重不完整")
		return null
	if a[Mesh.ARRAY_TEX_UV2] == null or a[Mesh.ARRAY_TEX_UV2].size() != p.size():
		_check(false, id + " 缺少 FD_Drape 挂甲坐标")
		return null
	var hinges: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var free_length := 0.0
	var used := {}
	for i in p.size():
		var tag := hinges[i]
		_check(tag.is_finite() and absf(tag.x) <= 4.001 and absf(tag.x - roundf(tag.x)) < .001 \
				and tag.y >= -.001 and tag.y <= .8, id + " 挂甲区域或垂长错误")
		free_length = maxf(free_length, tag.y)
		var total := .0
		for k in 4:
			var t := i * 4 + k
			bones[t] = remap[bones[t]]
			total += weights[t]
			if weights[t] > .01:
				used[bones[t]] = true
		_check(p[i].is_finite() and absf(total - 1.0) < .001, id + " 顶点权重错误")
	_check(free_length >= .10, id + " 缺少可动下缘")
	_check(used.size() > 10, id + " 颈胸或马腹未绑到分段骨骼")
	a[Mesh.ARRAY_BONES] = bones
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	var rest := []
	rest.resize(61)
	rest.fill(Transform3D.IDENTITY)
	importer.generate_lods(25.0, 60.0, rest)
	var lods := PackedInt32Array()
	for i in importer.get_surface_lod_count(0):
		lods.append(importer.get_surface_lod_indices(0, i).size() / 3)
	var mesh := importer.get_mesh()
	mesh.resource_name = id
	_check(mesh.get_aabb().size.x < 1.0 and mesh.get_aabb().size.z > 1.8 and mesh.get_aabb().size.y > .85, id + " 马甲尺寸异常")
	mesh.set_meta(&"lod_faces", lods)
	mesh.set_meta(&"free_length", free_length)
	print("[马甲] ", id, " 有效骨 ", used.size(), " 三角 ", a[Mesh.ARRAY_INDEX].size() / 3, " 细节分档 ", lods)
	return mesh


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("需要源 GLB、目标目录")
		quit(2)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(args[0], state) != OK:
		quit(2)
		return
	var src := doc.generate_scene(state)
	var rig := src.get_node_or_null("ma/Skeleton3D") as Skeleton3D
	if not rig or rig.get_bone_count() != 61:
		push_error("缺 61 骨 ma")
		src.free()
		quit(2)
		return
	var horse := BASE.instantiate()
	var original := horse.get_node("ma/Skeleton3D") as Skeleton3D
	var skin: Skin = original.get_node("FD_Ma_LOD0").skin
	var order := {}
	for i in skin.get_bind_count():
		var bone := skin.get_bind_name(i)
		if bone.is_empty():
			bone = original.get_bone_name(skin.get_bind_bone(i))
		order[bone] = i
	var meshes := MeshLibrary.new()
	for id: String in IDS:
		var obj := rig.get_node_or_null(NodePath(id)) as MeshInstance3D
		if not obj:
			_check(false, id + " 没有可见的导出网格")
			continue
		var mesh := _piece(obj, rig, original, order)
		if mesh:
			var number := meshes.get_last_unused_item_id()
			meshes.create_item(number)
			meshes.set_item_name(number, id)
			meshes.set_item_mesh(number, mesh)
	_check(meshes.get_item_list().size() == IDS.size(), "六套马甲必须一起导出")
	if _issues == 0:
		DirAccess.make_dir_recursive_absolute(args[1])
		_check(ResourceSaver.save(meshes, args[1].path_join("ma_barding.res"), ResourceSaver.FLAG_COMPRESS) == OK, "写入失败")
	horse.free()
	src.free()
	print("[马甲] 错误 ", _issues)
	quit(0 if _issues == 0 else 1)
