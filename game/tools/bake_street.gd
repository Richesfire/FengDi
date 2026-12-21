extends "res://tools/bake_refined.gd"
## 坊市源在 Blender 中 Z 轴朝上，面向 -Y。输出以米为单位，每组网格一个绘制面。
func _pos(v: Array) -> Vector3:
	return Vector3(v[0],v[2],-v[1])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var library := MeshLibrary.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = .85
	mat.metallic_specular = .18
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for id: String in source:
		var model := _model(id,source[id])
		var box := model.get_aabb()
		_check(id.begins_with("street_") and id.is_valid_identifier(), "道具编号 "+id)
		_check(box.has_volume() and box.size.length()<7.5 and box.size.length()>.35, id+" 尺寸异常")
		_check(absf(box.position.y)<.21, id+" 原点应位于地面")
		model.resource_name = id
		model.surface_set_material(0,mat)
		var num := library.get_last_unused_item_id()
		library.create_item(num)
		library.set_item_name(num,id)
		library.set_item_mesh(num,model)
		print(id, " ", box, " triangles ", source[id].triangles.size())
	_check(library.get_item_list().size()==9,"缺少坊市分件")
	if _errors == 0:
		_check(ResourceSaver.save(library,args[1].path_join("street_goods.res"),ResourceSaver.FLAG_COMPRESS)==OK,"写入坊市资源失败")
	if _errors == 0:
		print("[street] PASS")
	quit(int(_errors>0))
