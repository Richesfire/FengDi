extends RefCounted
## 远景用原树形的多方向投影合批。镜头周围换回真实枝叶，保留逐株位置、颜色和序号。
const VIEWS := preload("res://assets/trees/tree_views.res")
const DISTANCE := preload("res://shaders/forest_distance.gdshader")
const CELL := 125.0
const SIDE := 16 # 每块地 2000 米
var species := {}
var _cells := {}
var _owners := {}
var _active := {}
var _focus := Vector2.INF
var _dirty := false
var _distant: ShaderMaterial
var _cards := {}
var forms: Dictionary = VIEWS.get_meta(&"forms",{})


static func _card(frame: Vector3) -> ArrayMesh:
	var y := frame.y
	var r := frame.z
	var array := []
	array.resize(Mesh.ARRAY_MAX)
	array[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-r,y+r,0.),Vector3(r,y+r,0.),
			Vector3(-r,y-r,0.),Vector3(r,y-r,0.)])
	array[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE])
	var capture := Vector2(frame.x,y)
	array[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([capture,capture,capture,capture])
	array[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,1,3,2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,array)
	mesh.custom_aabb = AABB(Vector3(-r,y-r,-r),Vector3.ONE*(2.*r))
	return mesh


func setup(assets: Array) -> void:
	_distant = ShaderMaterial.new()
	_distant.shader = DISTANCE
	_distant.set_shader_parameter("views",VIEWS)
	_distant.set_shader_parameter("relief",VIEWS.get_meta(&"relief"))
	for asset in assets:
		if forms.has(asset.base):
			_cards[asset.base] = _card(forms[asset.base])
			asset.lods[1] = _cards[asset.base]
			asset.lods[2] = _cards[asset.base]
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
		var proxy := _cards.get(asset.base) as Mesh
		var node := _node(tile,_distant if proxy else mat,proxy if proxy else asset.lods[1],ids.size(),false)
		node.name = "Grove_%s_%d" % [asset.base,group.y]
		var mm := node.multimesh
		for n in ids.size():
			var i: int = ids[n]
			var xf: Transform3D = batch[0][i]
			var tint: Color = batch[1][i]
			# A<.5 标记近景已就绪，按 1/64 的间隔给着色器传递树种。
			# 保留同一个材质批次，近中两档共用这份记录。
			tint.a = (36.0+group.x)/64.0
			mm.set_instance_transform(n,xf)
			mm.set_instance_custom_data(n,tint)
			var cell := key*SIDE+Vector2i(floori(xf.origin.x/CELL),floori(xf.origin.z/CELL))
			if not _cells.has(cell):
				_cells[cell] = {}
				_owners[key].append(cell)
			var groups: Dictionary = _cells[cell]
			if not groups.has(node):
				groups[node] = [asset.lods[0],[],mat]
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
	# 远景的包围盒最宽一公里。交由着色器逐株处理边缘的疏落。
	node.visibility_range_end = 3650.0
	node.extra_cull_margin = .44
	if not close:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(node)
	return node


func _enable(cell: Vector2i) -> void:
	var nodes := []
	for mid: MultiMeshInstance3D in _cells[cell]:
		var group: Array = _cells[cell][mid]
		var records: Array = group[1]
		var high := _node(mid.get_parent(),group[2],group[0],records.size(),true)
		if mid.material_override==_distant:
			high.set_instance_shader_parameter("near_crown",true)
		high.name = "Crown_%s_%d_%d" % [mid.name,cell.x,cell.y]
		for i in records.size():
			var rec: Array = records[i]
			var tint: Color = rec[2]
			mid.multimesh.set_instance_custom_data(rec[0],Color(tint,0.))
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
			# 距离减半格对角线和两次复核间距后，仍大于着色器最远的交接点 144 米。
			if focus.distance_to((Vector2(cell)+Vector2.ONE*0.5)*CELL)<255.0:
				_enable(cell)
