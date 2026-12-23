extends SceneTree
## 从 Blender 原型位置匹配游戏网格。UV 接缝拆开的同一点须同步，不能用原始顶点序号硬套。
var errors := 0


func _initialize() -> void:
	var cmd := OS.get_cmdline_user_args()
	if cmd.size()!=2:
		quit(2)
		return
	var source = JSON.parse_string(FileAccess.get_file_as_string(cmd[0]))
	var lib := load("res://assets/actors/ren_outfit.res") as MeshLibrary
	if not source is Dictionary or lib==null:
		quit(2)
		return
	var result := Resource.new()
	var parts := {}
	for name: String in source:
		var part: Dictionary = source[name]
		var mesh: Mesh
		var index := lib.find_item_by_name(name)
		if index>=0:
			mesh = lib.get_item_mesh(index)
		parts[name] = _bake(part,mesh)
		print("[容貌] ",name,"　",parts[name].size()," 组")
	if errors>0:
		quit(1)
		return
	result.set_meta("parts",parts)
	var err := ResourceSaver.save(result,cmd[1],ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		print("APPEARANCE BAKE OK")
	quit(0 if err==OK else 1)


func _v(item: Array) -> Vector3:
	return Vector3(item[0],item[1],item[2])


func _vectors(list: Array) -> PackedVector3Array:
	var buffer := PackedVector3Array()
	for v: Array in list:
		buffer.append(_v(v))
	return buffer


func _bake(data: Dictionary, mesh: Mesh) -> Dictionary:
	var src := _vectors(data.positions)
	var mapping := {}
	var out := {}
	var missing := 0
	if mesh:
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		out.count = vertices.size()
		var cells := {}
		for i in src.size():
			cells[Vector3i((src[i]*100000.0).round())] = i
		for j in vertices.size():
			var point := vertices[j]
			var key := Vector3i((point*100000.0).round())
			var idx: int = cells.get(key,-1)
			if idx<0:
				for adj in [Vector3i.LEFT,Vector3i.RIGHT,Vector3i.UP,Vector3i.DOWN,Vector3i.FORWARD,Vector3i.BACK]:
					if cells.has(key+adj):
						idx = cells[key+adj]
						break
			if idx<0 or src[idx].distance_squared_to(point)>0.00000000012:
				missing += 1
				continue
			if not mapping.has(idx):
				mapping[idx] = []
			mapping[idx].append(j)
		# 容貌原型若与实际低模不匹配，禁止覆盖。
		if missing>0:
			push_error("有 %d 个低模顶点无法匹配容貌原型" % missing)
			errors += 1
		for tag in ["颜面肤色","双手肤色","发色"]:
			if data.has(tag):
				var mask := PackedInt32Array()
				for j in data[tag]:
					mask.append_array(PackedInt32Array(mapping.get(int(j),[])))
				out[tag] = mask
	else:
		out.vertices = src
		out.normals = _vectors(data.normals)
		out.indices = PackedInt32Array(data.indices)
	var edits := {}
	for title: String in data["keys"]:
		var shape: Dictionary = data["keys"][title]
		var selection := PackedInt32Array()
		var positions := PackedVector3Array()
		var normals := PackedVector3Array()
		for i in shape.index.size():
			var index := int(shape.index[i])
			var relevant: Array = mapping.get(index,[]) if mesh else [index]
			for dst: int in relevant:
				selection.append(dst)
				positions.append(_v(shape.offset[i]))
				normals.append(_v(shape.normal[i]))
		edits[title] = {"index":selection,"positions":positions,"normals":normals}
	out.shapes = edits
	return out
