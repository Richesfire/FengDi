extends SceneTree
## 从工程内原始树模离线补接小枝，不修改 GLB。近树共享一个表面，远树由 bake_tree_views.gd 从这里取景。
## godot --headless --path game --script res://tools/bake_crowns.gd
const Terrain := preload("res://scripts/terrain/terrain.gd")
const DEST := "res://assets/trees/crowns.res"
var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _idx: PackedInt32Array


func _twig(a: Vector3,b: Vector3,radius: float) -> void:
	var axis := (b-a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y)<.88 else Vector3.RIGHT).normalized()
	var w := axis.cross(u)
	var first := _v.size()
	for j in 3:
		var d := float(j)*TAU/3.
		var n := cos(d)*u+sin(d)*w
		_v.append(a+n*radius-axis*.021)
		_v.append(b+n*radius*.37+axis*.018)
		_n.append(n)
		_n.append(n)
		_uv.append(Vector2(.057+j*.063,.72))
		_uv.append(Vector2(.057+j*.063,.542))
		var k := first+j*2
		var m := first+((j+1)%3)*2
		_idx.append_array(PackedInt32Array([k,k+1,m,m,k+1,m+1]))


## 较长的二级枝在分叉处抽出一簇侧叶。叶脊比边缘略高，掠视时仍有厚度。
func _sprig(a: Vector3, branch: Vector3, size: float) -> void:
	var spin := fposmod(a.dot(Vector3(19.9,7.8,4.9)),TAU)
	var side := branch.cross(Vector3.UP if absf(branch.y)<.86 else Vector3.RIGHT).normalized()
	var along := (branch*.61 + side*cos(spin)+branch.cross(side)*sin(spin)*.62+Vector3.UP*.25).normalized()
	var across := along.cross(Vector3.UP if absf(along.y)<.9 else Vector3.BACK).normalized().rotated(along,cos(spin)*.73)
	var normal := across.cross(along)
	if normal.y<0.:
		normal = -normal
	var first := _v.size()
	for j in 3:
		var u := float(j-1)
		var bend := normal*absf(u)*size
		_v.append(a+size*(across*u*.32-along*.052)-bend*.05)
		_v.append(a+size*(across*u*.47+along)-bend*.24)
		var n := (normal+across*u*.44+Vector3.UP*.23).normalized()
		_n.append(n)
		_n.append(n)
		_uv.append(Vector2(.51,.25+.24*u))
		_uv.append(Vector2(.99,.25+.24*u))
		if j>0:
			var k := first+2*j
			_idx.append_array(PackedInt32Array([k-2,k-1,k,k-1,k+1,k]))


func _crown(mesh: Mesh) -> Mesh:
	var data := mesh.surface_get_arrays(0)
	_v = data[Mesh.ARRAY_VERTEX]
	_n = data[Mesh.ARRAY_NORMAL]
	_uv = data[Mesh.ARRAY_TEX_UV]
	_idx = data[Mesh.ARRAY_INDEX]
	var source := _idx.duplicate()
	var anchors := PackedVector3Array()
	var stems := PackedVector3Array()
	var seen := {}
	# 每片叶簇沿 U 方向生长。沿两条根侧顶点的中点，向图集实绘的主脉前进一小段。
	for i in range(0,_idx.size(),3):
		var a := _idx[i]
		var b := _idx[i+1]
		var c := _idx[i+2]
		if _uv[a].y>.5:
			var point := (_v[a]+_v[b]+_v[c])/3.
			var key := Vector3i((point*8.).round())
			if not seen.has(key):
				seen[key]=true
				stems.append(point)
		elif _uv[a].x>.5:
			var root := Vector3.ZERO
			var tip := Vector3.ZERO
			var count := 0
			for j: int in [a,b,c]:
				if _uv[j].x<.54:
					root += _v[j]
					count += 1
				else:
					tip = _v[j]
			if count==2:
				anchors.append((root*.5).lerp(tip,.105))
	if anchors.is_empty() or stems.is_empty():
		return null
	# 沿主干由内向外生长，外梢可连到已经长好的次枝。每个分支都有实际的木质起点。
	var order: Array = Array(anchors)
	order.sort_custom(func(a: Vector3,b: Vector3): return a.length_squared()<b.length_squared())
	for end: Vector3 in order:
		var start := stems[0]
		var best := start.distance_squared_to(end)
		for stem in stems:
			var cost := stem.distance_squared_to(end)
			if cost<best:
				start = stem
				best = cost
		if best>.0081:
			var radius := clampf(.01+.012*sqrt(best),.014,.042)
			if best>1.21:
				var mid := start.lerp(end,.53)+Vector3.UP*minf(.13,.078*sqrt(best))
				_twig(start,mid,radius)
				_twig(mid,end,radius*.65)
				var branch := (end-mid).normalized()
				_sprig(mid,branch,clampf(sqrt(best)*.38,.56,1.12))
				if best>2.25:
					_sprig(mid.lerp(end,.78),branch,.63)
				stems.append(mid)
				stems.append(mid.lerp(end,.72))
			else:
				_twig(start,end,radius)
				stems.append(start.lerp(end,.86))
	if source.size()==_idx.size():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_TEX_UV] = _uv
	arr[Mesh.ARRAY_INDEX] = _idx
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr,[],{.088:source})
	return result


func _initialize() -> void:
	var library := MeshLibrary.new()
	var terrain := Terrain.new()
	var n := 0
	for path: String in terrain._asset_files():
		var base := path.get_basename()
		var family := base.rsplit("_",true,1)[0]
		var kind := int(Terrain.TREE_SPECIES.get(family,-1))
		if kind<4 or kind in [11,12,15]:
			continue
		var tree: Node = load("res://assets/trees/"+path).instantiate()
		var src := terrain._find_mesh_node(tree)
		if src and src.mesh:
			var mesh := _crown(src.mesh)
			if mesh:
				library.create_item(n)
				library.set_item_name(n,base)
				library.set_item_mesh(n,mesh)
				n += 1
		tree.free()
	terrain.free()
	if n==0:
		push_error("没有找到可以补枝的树种")
		quit(1)
		return
	var err := ResourceSaver.save(library,DEST,ResourceSaver.FLAG_COMPRESS)
	print("[林木] 已烘焙 %d 株阔叶树，%s" % [n,error_string(err)])
	quit(int(err!=OK))
