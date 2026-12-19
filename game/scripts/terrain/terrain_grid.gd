extends RefCounted

# 地块只共享边界采样规则，生成顺序不改变已安装的碰撞。
const COARSE := 33
const FINE := 2 * (COARSE - 1) + 1
# 真实近地网格。先读 65×65 个全球样点，再在工作线程中细分，避免四倍查询河网与底图。
const DENSE := 2 * (FINE - 1) + 1


static func dimension(h: PackedFloat32Array) -> int:
	return DENSE if h.size()==DENSE*DENSE else (FINE if h.size()==FINE*FINE else COARSE)


# 同一个三角面供地表高度、树根和石块贴地使用。返回高度、沿 X 与 Z 的梯度。
static func face(h: PackedFloat32Array, x: float, z: float) -> Vector3:
	var g := dimension(h)
	var scale := float(g-1)/TILE_M
	var gx := clampf(x*scale,0.0,g-1)
	var gz := clampf(z*scale,0.0,g-1)
	var i := mini(floori(gx),g-2)
	var j := mini(floori(gz),g-2)
	var u := gx-i
	var v := gz-j
	var n := j*g+i
	var b := h[n+1]
	var c := h[n+g]
	if u+v<=1.0:
		var a := h[n]
		return Vector3(a+u*(b-a)+v*(c-a),(b-a)*scale,(c-a)*scale)
	var d := h[n+g+1]
	return Vector3(d+(1.0-v)*(b-d)+(1.0-u)*(c-d),(d-c)*scale,(d-b)*scale)


static func lock_edges(h: PackedFloat32Array) -> void:
	assert(h.size() == FINE * FINE)
	for i in range(1, FINE - 1, 2):
		for k: int in [i, FINE * (FINE - 1) + i]:
			h[k] = (h[k-1] + h[k+1]) * 0.5
		for k: int in [i * FINE, i * FINE + FINE - 1]:
			h[k] = (h[k-FINE] + h[k+FINE]) * 0.5


static func _edge(h: PackedFloat32Array, side: int, i: int, count := FINE) -> float:
	var g := dimension(h)
	var t := float(i) * (g - 1) / (count - 1)
	var a := floori(t)
	var b := ceili(t)
	var offset := g - 1 if side == 1 else ((g - 1) * g if side == 3 else 0)
	var stride := g if side < 2 else 1
	return lerpf(h[offset + a * stride], h[offset + b * stride], t - a)


static func inspect(samples: Dictionary) -> Dictionary:
	var peak := 0.0
	var mixed := 0
	var pairs := 0
	for key: Vector2i in samples:
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			if not samples.has(key + direction):
				continue
			var a: PackedFloat32Array = samples[key]
			var b: PackedFloat32Array = samples[key + direction]
			var side := 1 if direction == Vector2i.RIGHT else 3
			pairs += 1
			if a.size() != b.size():
				mixed += 1
			for i in DENSE:
				var gap := absf(_edge(a, side, i, DENSE) - _edge(b, side - 1, i, DENSE))
				peak = maxf(peak, gap) if is_finite(gap) else INF
	return {"pairs": pairs, "mixed": mixed, "peak": peak}

# 到地块最近边的距离决定是否需要精算。回程保留 1.5 km 缓冲，避免反复重建。
const TILE_M := 2000.0
const DETAIL_IN := 2000.0
const DETAIL_OUT := 3500.0


static func detail_level(offset: Vector2, installed: int) -> int:
	var half := TILE_M * 0.5
	var nearest := (offset.abs() - Vector2(half, half)).max(Vector2.ZERO)
	var radius := DETAIL_OUT if installed == 1 else DETAIL_IN
	return 1 if nearest.length_squared() <= radius * radius else 0


# 细网格的偶数行列与粗网格完全重合。降级无需重新读取高程和地貌。
static func coarse_copy(heights: PackedFloat32Array, colors: PackedColorArray, banks := PackedFloat32Array()) -> Array:
	var wet := PackedFloat32Array()
	if not banks.is_empty():
		wet.resize(COARSE*COARSE)
	var h := PackedFloat32Array()
	var c := PackedColorArray()
	h.resize(COARSE * COARSE)
	c.resize(COARSE * COARSE)
	for row in COARSE:
		for col in COARSE:
			var src := 2 * (row * FINE + col)
			var dst := row * COARSE + col
			h[dst] = heights[src]
			c[dst] = colors[src]
			if not banks.is_empty():
				wet[dst] = banks[src]
	return [h, c, wet] if not banks.is_empty() else [h,c]

# 四条边都用同一份 62.5 m 跨界差分。额外读取的只是一圈外邻点。
static func rim_normals(h: PackedFloat32Array, outside: Callable) -> PackedVector3Array:
	var g := FINE if h.size() == FINE * FINE else COARSE
	var stride := 2 if g == FINE else 1
	var step := TILE_M / (COARSE - 1)
	var rim := PackedVector3Array()
	for side in 4:
		for i in COARSE:
			var x := (side * (COARSE - 1) if side < 2 else i)
			var z := (i if side < 2 else (side - 2) * (COARSE - 1))
			var n := (z * g + x) * stride
			# 外邻值先舍入到和高度数组一样的单精度，两侧差分逐位一致。
			var l: float = h[n-stride] if x > 0 else Vector2(outside.call(-step, z*step),0.0).x
			var r: float = h[n+stride] if x+1 < COARSE else Vector2(outside.call(TILE_M+step, z*step),0.0).x
			var u: float = h[n-g*stride] if z > 0 else Vector2(outside.call(x*step, -step),0.0).x
			var d: float = h[n+g*stride] if z+1 < COARSE else Vector2(outside.call(x*step, TILE_M+step),0.0).x
			rim.append(Vector3(l-r, 2.0*step, u-d).normalized())
	return rim


static func edge_index(side: int, i: int, g: int) -> int:
	match side:
		0: return i*g
		1: return i*g+g-1
		2: return i
		_: return g*(g-1)+i


# 沿海拔粗采样点之间的直边递归细分。实际顶点、法线与材质权重都采用相同的中点规则。
static func _divide_border(a: int,b: int,stride: int,segments: int,mids: Dictionary,
		verts: PackedVector3Array,normals: PackedVector3Array,colors: PackedColorArray,uv2: PackedVector2Array) -> void:
	if segments<=1:
		return
	var mid := (a+b)>>1
	if stride==1:
		mid = verts.size()
		mids[Vector2i(mini(a,b),maxi(a,b))] = mid
		verts.append((verts[a]+verts[b])*.5)
		normals.append(Vector3.UP)
		colors.append(Color.WHITE)
		uv2.append(Vector2.ZERO)
	normals[mid] = (normals[a]+normals[b]).normalized()
	colors[mid] = colors[a].lerp(colors[b],.5)
	colors[mid].a = colors[a].a
	uv2[mid] = (uv2[a]+uv2[b])*.5
	if segments>2:
		_divide_border(a,mid,maxi(1,stride>>1),segments>>1,mids,verts,normals,colors,uv2)
		_divide_border(mid,b,maxi(1,stride>>1),segments>>1,mids,verts,normals,colors,uv2)


# 只细分贴边三角形，两个界面始终共用同一行几何点，不挂裙边。
static func _triangle(a: int, b: int, c: int, mids: Dictionary, idx: PackedInt32Array) -> void:
	for k in 3:
		var mid := int(mids.get(Vector2i(mini(a,b),maxi(a,b)), -1))
		if mid >= 0:
			_triangle(a,mid,c,mids,idx)
			_triangle(mid,b,c,mids,idx)
			return
		var tmp := a
		a = b
		b = c
		c = tmp
	idx.append_array(PackedInt32Array([a,b,c]))


# 编号只做查表，不做线性插值。仅交界三角形需要独立顶点，三个角携带同一组编号。
# UV 存 (A*128+B,C)，COLOR.a、UV2.x 存 A/B 的重心权重，-UV2.y 留给河岸。
static func _recipes(arr: Array) -> void:
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var uv := PackedVector2Array()
	var ids := PackedInt32Array()
	var uniform_code := true
	for i in colors.size():
		var code := clampi(roundi(colors[i].a*128.0),0,127)
		ids.append(code)
		uniform_code = uniform_code and code==ids[0]
		uv.append(Vector2(code*129,code))
		colors[i].a = 0.0
	arr[Mesh.ARRAY_TEX_UV] = uv
	if uniform_code:
		return
	for t in range(0,idx.size(),3):
		var a := ids[idx[t]]
		var b := ids[idx[t+1]]
		var c := ids[idx[t+2]]
		if a == b and a == c:
			continue
		for k in 3:
			var n := idx[t+k]
			idx[t+k] = verts.size()
			verts.append(verts[n])
			normals.append(normals[n])
			var col := colors[n]
			col.a = 1.0 if k == 0 else 0.0
			colors.append(col)
			uv.append(Vector2(a*128+b,c))
			uv2.append(Vector2(1.0 if k == 1 else 0.0,uv2[n].y))
	arr[Mesh.ARRAY_TEX_UV] = uv


static func prepare_mesh(hs: PackedFloat32Array, source: PackedColorArray, banks := PackedFloat32Array(),
		rim := PackedVector3Array()) -> Array:
	var g := dimension(hs)
	var step := TILE_M / float(g - 1)
	var verts := PackedVector3Array()
	var colors := source.duplicate()
	var normals := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var below_sea := false
	var shape_heights := PackedFloat32Array()
	for j in g:
		for i in g:
			var n := j*g+i
			below_sea = below_sea or hs[n] < 0.0
			verts.append(Vector3(i*step, hs[n], j*step))
			shape_heights.append(hs[n]/step)
			var l := maxi(i-1,0)
			var r := mini(i+1,g-1)
			var u := maxi(j-1,0)
			var d := mini(j+1,g-1)
			normals.append(Vector3((hs[j*g+l]-hs[j*g+r])/(r-l), step, (hs[u*g+i]-hs[d*g+i])/(d-u)).normalized())
			uv2.append(Vector2(0.0, -banks[n] if not banks.is_empty() else 0.0))
	var mids := {}
	var stride := (g-1)/(COARSE-1)
	for side in 4:
		for i in COARSE:
			var n := edge_index(side,i*stride,g)
			if not rim.is_empty():
				normals[n] = rim[side*COARSE+i]
		for i in COARSE-1:
			var a := edge_index(side,i*stride,g)
			var b := edge_index(side,(i+1)*stride,g)
			_divide_border(a,b,stride,(DENSE-1)/(COARSE-1),mids,verts,normals,colors,uv2)
	var idx := PackedInt32Array()
	for j in g-1:
		for i in g-1:
			var a := j*g+i
			if g < DENSE and (i == 0 or j == 0 or i == g-2 or j == g-2):
				_triangle(a,a+1,a+g,mids,idx)
				_triangle(a+1,a+g+1,a+g,mids,idx)
			else:
				idx.append_array(PackedInt32Array([a,a+1,a+g,a+1,a+g+1,a+g]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	_recipes(arr)
	return [arr,shape_heights,below_sea,idx.size()]
