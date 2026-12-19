extends SceneTree

const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")


func _regional_relief() -> bool:
	Terrain.ensure_loaded()
	if Terrain._regions.size()!=2:
		return false
	var ok := true
	# 栅格坏点原值约 -3016 和 -1312 米，修复后应落在周边平地的高度范围。
	var a := Terrain.base_height(106.235,31.3103515625)
	var b := Terrain.base_height(114.76478585996,38.78358881876)
	ok = ok and a>0 and a<700 and b>0 and b<400
	var delta := absf(Terrain.base_height(109.0,33.9)-Terrain.dem_at(109.0,33.9))
	ok = ok and delta>20.0
	for edge in [Vector2(105.0,34.2),Vector2(111.5,37.7),Vector2(113.0,36.0),Vector2(116.5,39.0)]:
		var west := Terrain.base_height(edge.x-0.000001,edge.y)
		var east := Terrain.base_height(edge.x+0.000001,edge.y)
		ok = ok and absf(east-west)<1.0
	ok = ok and Terrain.base_height(90.0,35.0)==Terrain.dem_at(90.0,35.0)
	print("[区域高程] 秦岭底图差值 ",delta," m，修复后 ",a," / ",b,"，边界 ",ok)
	return ok


func _surface_mesh(g: int) -> bool:
	var hs := PackedFloat32Array()
	var colors := PackedColorArray()
	var shore := PackedFloat32Array()
	for j in g:
		for i in g:
			hs.append(317.0+sin(i*0.7)+cos(j*0.9))
			# 三个相距很远的类别，禁止穿过中间的类别编号。
			var code := 2 if i<9 else (78 if j<14 else 46)
			colors.append(Color(0.3,0.5,0.25,code/128.0))
			shore.append(0.5)
	if g==Grid.FINE:
		Grid.lock_edges(hs)
	var prepared := Grid.prepare_mesh(hs,colors,shore)
	var arr: Array = prepared[0]
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var edges := [{},{},{},{}]
	var area := 0.0
	var mixed := 0
	for t in range(0,idx.size(),3):
		var a := vs[idx[t]]
		var b := vs[idx[t+1]]
		var c := vs[idx[t+2]]
		var plan := -(b-a).cross(c-a).y
		if plan<=0.0:
			return false
		area += plan*0.5
		var pair := uv[idx[t]]
		var codes := [int(pair.x)>>7,int(pair.x)%128,int(pair.y)]
		var transition: bool = codes[0]!=codes[1] or codes[0]!=codes[2]
		if transition:
			mixed += 1
		for k in 3:
			var n := idx[t+k]
			var p := vs[n]
			if uv[n]!=pair or codes[k] not in [2,46,78] or uv2[n].y!=-0.5:
				return false
			if transition and (col[n].a!=float(k==0) or uv2[n].x!=float(k==1)):
				return false
			for side in 4:
				if (p.x if side<2 else p.z)==(side%2)*Grid.TILE_M:
					edges[side][p.z if side<2 else p.x] = true
	if not edges.all(func(e): return e.size()==Grid.DENSE):
		return false
	print("[地表材质] ",g," 边界各 ",Grid.DENSE," 点，三角形 ",idx.size()/3," 混合 ",mixed," 水平面积 ",area)
	return mixed>0 and area==Grid.TILE_M*Grid.TILE_M and colors.size()==g*g


func _stone_shells() -> bool:
	var crag := preload("res://scripts/terrain/ecology/outcrop_mesh.gd")
	for v in 6:
		var mesh := crag.make(v)
		var faces := mesh.get_faces()
		if faces.is_empty() or faces!=crag.make(v).get_faces():
			return false
		var directed := {}
		var ids := {}
		var volume := 0.0
		for j in range(0,faces.size(),3):
			var a := faces[j]
			var b := faces[j+1]
			var c := faces[j+2]
			var n := (c-a).cross(b-a)
			if not n.is_finite() or n.length_squared()<1e-12:
				return false
			volume += a.dot(n)/6.0
			for k in 3:
				var x := faces[j+k]
				var y := faces[j+(k+1)%3]
				if not ids.has(x):
					ids[x] = ids.size()
				if not ids.has(y):
					ids[y] = ids.size()
				var edge := Vector2i(ids[x],ids[y])
				if directed.has(edge):
					return false
				directed[edge] = true
		if volume<=0.0:
			return false
		for edge: Vector2i in directed:
			if not directed.has(Vector2i(edge.y,edge.x)):
				return false
	print("[岩层] 六种封闭外壳通过，三角面无退化，边方向相反")
	return true


func _initialize() -> void:
	var samples := {}
	for key: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var g := Grid.FINE if key == Vector2i.ZERO else Grid.COARSE
		var h := PackedFloat32Array()
		for j in g:
			for i in g:
				var x := key.x + float(i) / (g-1)
				var z := key.y + float(j) / (g-1)
				h.append(300.0 + 100.0 * sin(x * 12.0) + 30.0 * cos(z * 17.0))
		samples[key] = h
	var before := Grid.inspect(samples)
	var center: PackedFloat32Array = samples[Vector2i.ZERO]
	var original := center.duplicate()
	Grid.lock_edges(center)
	var after := Grid.inspect(samples)
	var ok: bool = _stone_shells() and _surface_mesh(Grid.COARSE) and _surface_mesh(Grid.FINE) and _surface_mesh(Grid.DENSE) and _regional_relief() and before.peak > 0.1 and after.mixed == 4 and after.peak <= 0.001
	for j in range(1, Grid.FINE - 1):
		for i in range(1, Grid.FINE - 1):
			var k := j * Grid.FINE + i
			ok = ok and center[k] == original[k]
	# 降级回收的样本必须来自同一批细地形，接缝仍连续。
	var colors := PackedColorArray()
	colors.resize(center.size())
	colors[2 * Grid.FINE + 4] = Color.RED
	var coarse_data := Grid.coarse_copy(center, colors)
	ok = ok and coarse_data[1][Grid.COARSE + 2] == Color.RED
	samples[Vector2i.ZERO] = coarse_data[0]
	var reduced := Grid.inspect(samples)
	ok = ok and reduced.peak <= 0.001 and reduced.mixed == 0
	samples[Vector2i.ZERO] = center
	# 2km 以内细化，3.5km 外降级，中间区间保留此前精度，含对角和负坐标。
	ok = ok and Grid.detail_level(Vector2(3000, 0), 0) == 1
	ok = ok and Grid.detail_level(Vector2(-3001, 0), 0) == 0
	ok = ok and Grid.detail_level(Vector2(-3001, 0), 1) == 1
	ok = ok and Grid.detail_level(Vector2(4501, 0), 1) == 0
	ok = ok and Grid.detail_level(Vector2(2450, -2450), 0) == 0
	ok = ok and Grid.detail_level(Vector2(1000, 1000), -1) == 1
	center[Grid.FINE * 7] += 1.0
	var damaged := Grid.inspect(samples)
	ok = ok and damaged.peak > 0.99
	print("[地块回归] ", "PASS" if ok else "FAIL", " before=", before, " after=", after, " damaged=", damaged)
	quit(0 if ok else 1)
