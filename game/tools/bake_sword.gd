extends SceneTree
## 在 10 的源文件全选网格并导出 Y 向上的 GLB，然后运行本工具。
## --headless --path game --script res://tools/bake_sword.gd -- w_greatsword_t1.glb STAGING
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(args[0], state) != OK:
		quit(2)
		return
	var model := doc.generate_scene(state)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := 0
	# 还原局部轴。玩家持剑和携行都用 +X 为剑尖，Y 为剑格宽度。
	var correction := Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3.ZERO)
	for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var tr := part.transform
		var parent := part.get_parent()
		while parent and parent != model:
			if parent is Node3D:
				tr = parent.transform * tr
			parent = parent.get_parent()
		tr = correction * tr
		for surf in part.mesh.get_surface_count():
			var mat := part.mesh.surface_get_material(surf) as BaseMaterial3D
			var tint := mat.albedo_color
			var arrays := part.mesh.surface_get_arrays(surf)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if ids.is_empty():
				ids = PackedInt32Array(range(v.size()))
			for j in range(0,ids.size(),3):
				var a := tr * v[ids[j]]
				var b := tr * v[ids[j+1]]
				var c := tr * v[ids[j+2]]
				var normal := (c-a).cross(b-a).normalized()
				for pos in [a,b,c]:
					tool.set_normal(normal)
					tool.set_color(tint)
					tool.add_vertex(pos)
				faces += 1
	tool.index()
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.vertex_color_is_srgb = true
	metal.metallic = .33
	metal.roughness = .48
	tool.set_material(metal)
	var mesh := tool.commit()
	model.free()
	var box := mesh.get_aabb()
	if absf(box.end.x-.892) > .025 or box.size.x < 1.03 or box.size.x > 1.13 or box.size.y < .11 or box.size.y > .20 or faces > 3500:
		push_error("剑身与现有握点尺寸不符 " + str(box))
		quit(1)
		return
	mesh.set_meta("source",FileAccess.get_sha256(args[0]))
	mesh.resource_name = "双手长剑"
	DirAccess.make_dir_recursive_absolute(args[1])
	var status := ResourceSaver.save(mesh, args[1].path_join("w_greatsword_t1.res"), ResourceSaver.FLAG_COMPRESS)
	print("[长剑] ",box," 面 ",faces," 保存 ",status)
	quit(int(status != OK))
