extends RefCounted
## 仅在已加载地面的外侧补一圈水平三角网。内侧逐点接实际地面，外侧复用远山的顶点。
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const LAST := Grid.DENSE-1
const TILE := int(Grid.TILE_M)
const DIR := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
var _surface: Dictionary
var _normals: Dictionary
var _axis := {}
var _g := 0
var _far: Array
var _patches := {}
var _mat: ShaderMaterial


func setup(axis: PackedInt32Array, far: Array, center: Vector2i, mat: ShaderMaterial, samples: Dictionary, rims: Dictionary) -> void:
	_far = far
	_g = axis.size()
	for i in _g:
		_axis[axis[i]] = i
	_surface = samples
	_normals = rims
	_mat = mat.duplicate(false)
	_mat.set_shader_parameter("joining",true)
	_center = center


var _center := Vector2i.ZERO


func sync(parent: Node3D, mask: Image) -> void:
	var wanted := {}
	for key: Vector2i in _surface:
		for j in range(-1,2):
			for i in range(-1,2):
				var k := key+Vector2i(i,j)
				if _surface.has(k):
					continue
				var local := k-_center
				if local.x < -52 or local.x >= 52 or local.y < -52 or local.y >= 52:
					continue
				wanted[k] = int(wanted.get(k,0)) | (1 << ((j+1)*3+i+1))
	for k: Vector2i in _patches.keys():
		if wanted.get(k,-1) != _patches[k][0]:
			_patches[k][1].queue_free()
			_patches.erase(k)
	for k: Vector2i in wanted:
		mask.set_pixelv(k-_center+Vector2i(64,64),Color.WHITE)
		if _patches.has(k):
			continue
		var part := MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,build(k))
		part.mesh = mesh
		part.material_override = _mat
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(part)
		_patches[k] = [wanted[k],part]


func _point(key: Vector2i, side: int, i: int) -> Array:
	var h: PackedFloat32Array = _surface[key]
	var rim: PackedVector3Array = _normals[key]
	var stride := LAST/(Grid.COARSE-1)
	var n := side*Grid.COARSE+i/stride
	var normal := rim[n]
	if i%stride!=0:
		var half := (rim[n]+rim[n+1]).normalized()
		normal = half if i%stride==2 else ((rim[n] if i%stride==1 else rim[n+1])+half).normalized()
	var x := side*LAST if side < 2 else i
	var z := i if side < 2 else (side-2)*LAST
	return [Vector3(key.x*TILE+x*Grid.TILE_M/LAST,Grid._edge(h,side,i,Grid.DENSE),key.y*TILE+z*Grid.TILE_M/LAST),normal]


func _corner(key: Vector2i, x: int, z: int, nx: int, nz: int, far_i: int) -> Array:
	# 拐角仅有斜对面的地块时，其余三面也必须共同抬升这个端点。
	if x == 0 and _surface.has(key+Vector2i.LEFT):
		return _point(key+Vector2i.LEFT,1,z*LAST/nz)
	if x == nx and _surface.has(key+Vector2i.RIGHT):
		return _point(key+Vector2i.RIGHT,0,z*LAST/nz)
	if z == 0 and _surface.has(key+Vector2i.UP):
		return _point(key+Vector2i.UP,3,x*LAST/nx)
	if z == nz and _surface.has(key+Vector2i.DOWN):
		return _point(key+Vector2i.DOWN,2,x*LAST/nx)
	if (x == 0 or x == nx) and (z == 0 or z == nz):
		var diagonal := key+Vector2i(-1 if x == 0 else 1,-1 if z == 0 else 1)
		if _surface.has(diagonal):
			return _point(diagonal,1 if x == 0 else 0,LAST if z == 0 else 0)
	return [_far[Mesh.ARRAY_VERTEX][far_i],_far[Mesh.ARRAY_NORMAL][far_i]]


func build(key: Vector2i) -> Array:
	var base := (key-_center)*TILE
	var ix: int = _axis[base.x]
	var iz: int = _axis[base.y]
	var nx := int(_axis[base.x+TILE])-ix
	var nz := int(_axis[base.y+TILE])-iz
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	for z in nz+1:
		for x in nx+1:
			var fi := (iz+z)*_g+ix+x
			var pair := _corner(key,x,z,nx,nz,fi)
			v.append(pair[0])
			n.append(pair[1])
			c.append(_far[Mesh.ARRAY_COLOR][fi])
	for z in nz:
		for x in nx:
			var a := z*(nx+1)+x
			var corners := [a,a+1,a+nx+2,a+nx+1]
			var border := [z == 0,x == nx-1,z == nz-1,x == 0]
			var loop := PackedInt32Array()
			for k in 4:
				loop.append(corners[k])
				var side: int = [2,1,3,0][k]
				var other: Vector2i = key+DIR[side]
				if not border[k] or not _surface.has(other):
					continue
				var step := LAST/(nx if side >= 2 else nz)
				var start := (x if side >= 2 else z)*step
				for j in range(1,step):
					var pair := _point(other,side^1,start+(j if k<2 else step-j))
					loop.append(v.size())
					v.append(pair[0])
					n.append(pair[1])
					c.append(c[a])
			if loop.size() == 4:
				idx.append_array(PackedInt32Array([a,a+1,a+nx+1,a+1,a+nx+2,a+nx+1]))
				continue
			var mid := v.size()
			v.append((v[a]+v[a+1]+v[a+nx+1]+v[a+nx+2])*0.25)
			n.append((n[a]+n[a+1]+n[a+nx+1]+n[a+nx+2]).normalized())
			c.append(c[a])
			for k in loop.size():
				idx.append_array(PackedInt32Array([mid,loop[k],loop[(k+1)%loop.size()]]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_INDEX] = idx
	return arr
