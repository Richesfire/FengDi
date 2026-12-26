extends SceneTree
## 从原马的鬃束、额发和尾骨蒙皮生成近看的散毛。骨架仍只有原来的一套。
## godot --headless --path game --script res://tools/bake_mane.gd
const HORSE := preload("res://action/assets/models/horse.glb")
const DEST := "res://assets/actors/mane.res"
enum Region { MANE, TAIL, FORELOCK }
var _rng := RandomNumberGenerator.new()
var _points: PackedVector3Array
var _joints: PackedInt32Array
var _weights: PackedFloat32Array
var _parent := PackedInt32Array()
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _uv := PackedVector2Array()
var _tone := PackedColorArray()
var _bind := PackedInt32Array()
var _influence := PackedFloat32Array()
var _indices := PackedInt32Array()


func _root(i: int) -> int:
	while _parent[i]!=i:
		_parent[i] = _parent[_parent[i]]
		i = _parent[i]
	return i


## UV 切缝会让一束鬃毛拆成十几个小岛。先合并同位置的顶点，再按三角形连接关系取束。
func _locks(indices: PackedInt32Array) -> Array:
	var lookup := {}
	for p in _points:
		var key := (p*100000.).round()
		if not lookup.has(key):
			lookup[key] = _parent.size()
		_parent.append(lookup[key])
	for i in range(0,indices.size(),3):
		var a := _root(indices[i])
		_parent[_root(indices[i+1])] = a
		_parent[_root(indices[i+2])] = a
	var result := {}
	for i: int in lookup.values():
		var id := _root(i)
		if not result.has(id):
			result[id] = []
		result[id].append(i)
	return result.values()


## 同一横截面共用权重。混合原束邻近的蒙皮，防止发丝在颈骨或尾骨的分界处被撕开。
func _skin(origin: Vector3,lock: Array) -> void:
	var sum := {}
	for i: int in lock:
		var d := 1./(.00024+origin.distance_squared_to(_points[i]))
		for k in 4:
			var j := i*4+k
			if _weights[j]==0.:
				continue
			var bone := _joints[j]
			sum[bone] = sum.get(bone,0.)+_weights[j]*d*d
	var order := sum.keys()
	order.sort_custom(func(a,b): return sum[a]>sum[b])
	var total := 0.
	var count := mini(4,order.size())
	for i in count:
		total += sum[order[i]]
	for side in 2:
		for k in 4:
			_bind.append(order[k] if k<count else 0)
			_influence.append(sum[order[k]]/total if k<count else 0.)


func _wisp(lock: Array,region: int,box: AABB,tip: Vector3) -> void:
	var tail := region==Region.TAIL
	var st := _rng.randf_range(-1.,1.)
	var phase := _rng.randf()*TAU
	var side := signf(tip.x)
	var edge := _rng.randf_range(.005,.029)
	var crosswise := Vector3.BACK
	var half_width := _rng.randf_range(.009,.027)
	var root: Vector3
	var guide: Vector3
	var bow: Vector3
	var end: Vector3
	if tail:
		var out := Vector3(tip.x,0.,tip.z+1.216).normalized()
		if out.length_squared()<.5:
			out = Vector3(cos(phase),0.,sin(phase))
		root = Vector3(.014*st,box.end.y-.012,box.end.z-.01)
		guide = root+Vector3(.033*st,.008,-.255)+out*.036
		bow = tip+Vector3(.018*st,.412,-.035)+out*edge*2.1
		end = tip+Vector3(.028*st,_rng.randf_range(-.16,.022),-.031)+out*edge
		crosswise = Vector3(out.z,0.,-out.x).rotated(Vector3.UP,st*.67)
		half_width *= 1.24
	elif region==Region.FORELOCK:
		root = Vector3(box.get_center().x*.54,box.end.y-.048,box.position.z+.012)
		guide = root+Vector3(.012*st,.103,.055)
		bow = Vector3(tip.x+.047*st,box.end.y+.027,tip.z+.004)
		end = tip+Vector3(.032*st,-edge,.012)
		crosswise = Vector3.RIGHT.rotated(Vector3.BACK,st*.56)
	else:
		root = Vector3(.002*side,box.end.y-.072,box.end.z-.006)
		guide = Vector3(.027*side,box.end.y+.057+edge,box.end.z-.036+.036*st)
		bow = Vector3(tip.x*1.24,box.end.y-.005,tip.z+.048+.030*st)
		end = tip+Vector3(.5*side*edge,_rng.randf_range(-.087,.021),-.032+.041*st)
		crosswise = Vector3.BACK.rotated(Vector3.UP,.63*st)
		half_width *= 1.24
	var steps := 10 if tail else 7
	var tint := Color(_rng.randf_range(.28,.9),_rng.randf(),float(tail))
	var base := _v.size()
	for k in steps+1:
		var t := float(k)/steps
		var center := root.bezier_interpolate(guide,bow,end,t)
		var tangent := root.bezier_derivative(guide,bow,end,t).normalized()
		var across := crosswise.slide(tangent).normalized()
		var normal := tangent.cross(across)
		var wide := half_width*(.72+.36*sin(PI*t))*(1.-.87*smoothstep(.44,1.,t))
		center += across*(.009*sin(phase+t*8.)*sin(PI*t))
		_skin(center,lock)
		for j in 2:
			var sign_x := -1. if j==0 else 1.
			_v.append(center+across*sign_x*wide)
			_n.append((normal+across*sign_x*.58).normalized())
			_uv.append(Vector2(j,t))
			_tone.append(tint)
		if k>0:
			var v := base+(k-1)*2
			_indices.append_array(PackedInt32Array([v,v+1,v+2,v+1,v+3,v+2]))


func _initialize() -> void:
	_rng.seed = 19117
	var model := HORSE.instantiate()
	var horse := model.get_node("ma/Skeleton3D") as Skeleton3D
	var body := horse.get_node("FD_Ma_LOD0") as MeshInstance3D
	var a := body.mesh.surface_get_arrays(0)
	_points = a[Mesh.ARRAY_VERTEX]
	_joints = a[Mesh.ARRAY_BONES]
	_weights = a[Mesh.ARRAY_WEIGHTS]
	var names := PackedStringArray()
	for i in body.skin.get_bind_count():
		var name := String(body.skin.get_bind_name(i))
		names.append(String(horse.get_bone_name(body.skin.get_bind_bone(i))) if name.is_empty() else name)
	model.free()
	var count := [0,0,0]
	for lock: Array in _locks(a[Mesh.ARRAY_INDEX]):
		if lock.size()<6 or lock.size()>120:
			continue
		var box := AABB(_points[lock[0]],Vector3.ZERO)
		var tip := box.position
		for i: int in lock:
			var p := _points[i]
			box = box.expand(p)
			if p.y<tip.y:
				tip = p
		var bone := names[_joints[lock[0]*4]]
		var region := -1
		if bone.begins_with("mane_"):
			region = Region.MANE
		elif bone.begins_with("tail."):
			region = Region.TAIL
		elif bone=="head" and box.position.y>1.86 and box.size.z>.15 and box.end.z<1.27:
			region = Region.FORELOCK
			for i: int in lock:
				if _points[i].z>tip.z:
					tip = _points[i]
		if region<0:
			continue
		count[region] += 1
		for j in (4 if region!=Region.FORELOCK else 3):
			_wisp(lock,region,box,tip)
	print("[鬃尾] 鬃束、尾束、额发 ",count," 三角面 ",_indices.size()/3)
	if count[0]<12 or count[1]<8 or count[2]<3 or _indices.size()>3*4800:
		push_error("马模型的发束布局或面数异常，已保留原资源")
		quit(1)
		return
	var mesh := ArrayMesh.new()
	a.fill(null)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _tone
	a[Mesh.ARRAY_TEX_UV] = _uv
	a[Mesh.ARRAY_BONES] = _bind
	a[Mesh.ARRAY_WEIGHTS] = _influence
	a[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	mesh.set_meta(&"bind_names",names)
	var error := ResourceSaver.save(mesh,DEST,ResourceSaver.FLAG_COMPRESS)
	if error!=OK:
		push_error(error_string(error))
	quit(int(error!=OK))
