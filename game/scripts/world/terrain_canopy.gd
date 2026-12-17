extends RefCounted
## 中景以一平方公里为单位合批。近处只替换视点周围的小格，原实例保留位置、颜色和序号。
const CELL := 125.0
const SIDE := 16 # 每块地 2000 米
var species := {}
var _cells := {}
var _owners := {}
var _active := {}
var _focus := Vector2.INF
var _dirty := false


func setup(assets: Array) -> void:
	for asset in assets:
		var id := int(asset.species)
		if not species.has(id):
			species[id] = []
		species[id].append(asset)
	print("[林木] 物种组 ",species.size()," 树形 ",assets.size())


func remove_tile(key: Vector2i) -> void:
	for cell in _owners.get(key,[]):
		# 模型都挂在原地块下，随原地块一起释放。
		_cells.erase(cell)
		_active.erase(cell)
	_owners.erase(key)


func add_batch(tile: Node3D,key: Vector2i,group: Vector2i,batch: Array,mat: ShaderMaterial) -> void:
	var pool: Array = species.get(group.x,species.get(2,[]))
	if pool.is_empty():
		return
	var by_form := {}
	for i in batch[0].size():
		var xf: Transform3D = batch[0][i]
		# 位置和朝向独立于异步安装顺序。每簇内部也允许多种树形。
		var form := posmod(hash(xf.basis.x),pool.size())
		if not by_form.has(form):
			by_form[form] = []
		by_form[form].append(i)
	if not _owners.has(key):
		_owners[key] = []
	for form: int in by_form:
		var ids: Array = by_form[form]
		var asset: Dictionary = pool[form]
		var node := _node(tile,mat,asset.lods[1],ids.size(),false)
		node.name = "Grove_%s_%d" % [asset.base,group.y]
		var mm := node.multimesh
		for n in ids.size():
			var i: int = ids[n]
			var xf: Transform3D = batch[0][i]
			var tint: Color = batch[1][i]
			mm.set_instance_transform(n,xf)
			mm.set_instance_custom_data(n,tint)
			var cell := key*SIDE+Vector2i(floori(xf.origin.x/CELL),floori(xf.origin.z/CELL))
			if not _cells.has(cell):
				_cells[cell] = {}
				_owners[key].append(cell)
			var groups: Dictionary = _cells[cell]
			if not groups.has(node):
				groups[node] = [asset.lods[0],[]]
			groups[node][1].append([n,xf,tint])
			if _active.has(cell):
				_disable(cell)
	_dirty = true


func _node(tile: Node3D,mat: ShaderMaterial,mesh: Mesh,count: int,close: bool) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	node.multimesh = mm
	node.material_override = mat
	node.visibility_range_end = 3150.0
	if not close:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(node)
	return node


func _enable(cell: Vector2i) -> void:
	var nodes := []
	for mid: MultiMeshInstance3D in _cells[cell]:
		var group: Array = _cells[cell][mid]
		var records: Array = group[1]
		var high := _node(mid.get_parent(),mid.material_override,group[0],records.size(),true)
		high.name = "Crown_%s_%d_%d" % [mid.name,cell.x,cell.y]
		for i in records.size():
			var rec: Array = records[i]
			mid.multimesh.set_instance_custom_data(rec[0],Color(0,0,0,0))
			high.multimesh.set_instance_transform(i,rec[1])
			high.multimesh.set_instance_custom_data(i,rec[2])
		nodes.append(high)
	_active[cell] = nodes


func _disable(cell: Vector2i) -> void:
	for mid: MultiMeshInstance3D in _cells[cell]:
		for rec: Array in _cells[cell][mid][1]:
			mid.multimesh.set_instance_custom_data(rec[0],rec[2])
	for node: MultiMeshInstance3D in _active[cell]:
		node.hide()
		node.queue_free()
	_active.erase(cell)


func update(focus: Vector2) -> void:
	if not _dirty and focus.distance_squared_to(_focus)<16.0*16.0:
		return
	_dirty = false
	_focus = focus
	for cell: Vector2i in _active.keys():
		if focus.distance_to((Vector2(cell)+Vector2.ONE*0.5)*CELL)>300.0:
			_disable(cell)
	var center := Vector2i((focus/CELL).floor())
	for j in range(-2,3):
		for i in range(-2,3):
			var cell := center+Vector2i(i,j)
			if not _cells.has(cell) or _active.has(cell):
				continue
			if focus.distance_to((Vector2(cell)+Vector2.ONE*0.5)*CELL)<225.0:
				_enable(cell)
