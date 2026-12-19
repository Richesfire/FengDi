extends SceneTree
## 直接验证线上网格、放置与分批安装，不加载角色或触碰存档。
## godot --headless --path game --script res://tests/stream/outcrop_test.gd -- --fresh
const Out := preload("res://scripts/terrain/ecology/outcrop_mesh.gd")
const Stream := preload("res://scripts/terrain/tile_stream.gd")
const Eco := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const STEP := Grid.TILE_M/(Grid.FINE-1)
var errors := 0


func _check(ok: bool,note: String) -> void:
	if not ok:
		errors += 1
		if errors<=8:
			print("[裸岩] FAIL ",note)


func _mesh_and_collision() -> void:
	var stream := Stream.new()
	stream._bind_rocks()
	var tile := MeshInstance3D.new()
	stream._tiles[Vector2i.ZERO] = tile
	var count := 0
	for k in 8:
		var mesh := Out.make(k)
		var solid := k<Out.SOLID_COUNT
		_check(mesh==Out.make(k) and mesh.get_surface_count()==1 and mesh.get_meta("solid")==solid,"单表面共享资源")
		var arrays := mesh.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		_check(vertices.size()==colors.size() and normals.size()==colors.size(),"顶点遮蔽和法线齐全")
		var darkest := 1.0
		for i in colors.size():
			var c := colors[i]
			darkest = minf(darkest,c.r)
			_check(vertices[i].is_finite() and absf(normals[i].length()-1.0)<0.001 and c.r>0 and c.g>0 and c.b>=0,"烘焙数据有效")
		_check(darkest<0.993,"裂隙含遮蔽 "+mesh.resource_name)
		var group := Vector2i(Eco.ROCK+k if solid else Eco.GRAVEL,0 if k!=7 else 4)
		var pose := Basis.from_euler(Vector3(0.17,0.84,-0.24)).scaled_local(Vector3(7.2,4.1,3.2))
		var xf := Transform3D(pose,Vector3(803,1458,590))
		var xf2 := Transform3D(pose,Vector3(809,1462,598))
		stream._plant_progress[Vector2i.ZERO] = {group:[[xf,xf2],[Color.WHITE,Color.WHITE]]}
		_check(stream._plant_step(Vector2i.ZERO,Time.get_ticks_usec()+1000000),"安装批次")
		var node := tile.get_child(0) as MultiMeshInstance3D
		_check(node.multimesh.mesh==mesh and node.multimesh.instance_count==2,"绑定子类与数量")
		if solid:
			var body := tile.get_child(1) as StaticBody3D
			var actual: PackedVector3Array = body.get_child(0).shape.get_faces()
			var expected := xf*mesh.get_faces()
			expected.append_array(xf2*mesh.get_faces())
			_check(actual==expected,"每一个碰撞点与变换后的可见三角面相同")
			count += actual.size()/3
		else:
			_check(tile.get_child_count()==1 and not stream._rock_faces.has(group.x),"两种碎砾都不能挡脚")
			_check(node.name.begins_with("Outcrop107_") and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"碎砾编号与阴影预算")
			_check(node.visibility_range_end>=955.0 and node.visibility_range_end<1500.0,"碎砾分批半径须覆盖 1 km 方格四角")
		for child in tile.get_children():
			child.free()
	tile.free()
	stream.free()
	print("[裸岩] 八种共享网格，逐顶点核对碰撞 ",count," 面")


func _real_tile(origin: Vector2,key: Vector2i) -> void:
	var hs := PackedFloat32Array()
	var east := 111320.0*cos(deg_to_rad(origin.y))
	for z in Grid.FINE:
		for x in Grid.FINE:
			var lon := origin.x+(key.x*Grid.TILE_M+x*STEP)/east
			var lat := origin.y-(key.y*Grid.TILE_M+z*STEP)/110540.0
			hs.append(TG.height_ll(lon,lat,0.0))
	Grid.lock_edges(hs)
	var eco := Eco.new()
	var data := eco.generate(key,origin,hs)
	_check(data==Eco.new().generate(key,origin,hs),"固定地理坐标重载一致")
	var counts := Vector3i.ZERO
	var batches := 0
	for group: Vector2i in data:
		if group.x<Eco.ROCK or group.x>=Eco.SHRUB:
			continue
		batches += 1
		var solid := group.x!=Eco.GRAVEL
		var bank := group.y>=4
		_check((group.x<106 and not bank) or group.x==107,"保留岩体编号")
		for xf: Transform3D in data[group][0]:
			var p := Vector2(xf.origin.x,xf.origin.z)
			var g := eco._rock_ground(p)
			var ll := eco._ll(p)
			var river := TG.RiverSurface.profile(ll.x,ll.y)
			_check(xf.basis.determinant()>0 and xf.origin.y<g.x and absf(g.x-eco.surface(p.x,p.y).x)<0.001,"无翻面，根部埋在实际三角面")
			_check(not Eco.excluded(ll,g.x,river),"避开城镇和河床")
			if bank:
				_check(Eco.bank_band(ll,g.x,river),"卵砾只落在岸带")
				counts.z += 1
			elif solid:
				_check(xf.basis.y.normalized().dot(Vector3(-g.y,1,-g.z).normalized())>0.96,"岩层贴合坡向")
				counts.x += 1
			else:
				counts.y += 1
	_check(batches<=32,"单地块上限 4 个方格 × 8 种岩体")
	if origin.y>34.0:
		_check(counts.z>0,"渭河岸带存在可复查的水磨卵砾")
	else:
		_check(counts.x>0 and counts.y>0,"秦岭露头与坡脚角砾")
	print("[裸岩] ",origin," ",key," 大岩 / 坡砾 / 岸砾 ",counts," 批次 ",batches)


func _initialize() -> void:
	_mesh_and_collision()
	TG.ensure_loaded()
	TG._tl("warm")
	TG._ensure_grade()
	TG._ensure_towns()
	TG.prepare_relief()
	_check(Eco.rock_family(TG.LF_MTN_GRANITE,0.4,0.5)==0 and Eco.rock_family(TG.LF_MTN_VOLCANIC,0.4,0.5)==2 and Eco.rock_family(TG.LF_HILL_DANXIA,0.4,0.5)==4,"地貌选岩")
	_check(Eco.excluded(Vector2(108.71,34.33),400,Vector3(1000,0,0)),"咸阳城内禁放")
	_check(not Eco.bank_band(Vector2(108.81,34.33),376,Vector3(48,67,376)),"水中禁放")
	_real_tile(Vector2(108.5983,33.9554),Vector2i.ZERO)
	_real_tile(Vector2(108.81,34.33),Vector2i.LEFT)
	print("[裸岩] ","PASS" if errors==0 else "FAIL"," 错误 ",errors)
	quit(0 if errors==0 else 1)
