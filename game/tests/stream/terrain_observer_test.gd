extends SceneTree
## 固定视点飞越，既验角色脚下的碰撞，也验镜头附近的地表、林木和远山衔接。只跑临时新局。
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const Eco := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
var world
var stream
var shots := ""
var errors := 0
var rock := Vector3.INF
var _view := Vector3.ZERO
var _pitch := 0.0
var _yaw := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	if not ok:
		errors += 1
		print("[观察] FAIL ",note)


func _aim() -> void:
	world._soul_pos = _view
	world._soul_pitch = -deg_to_rad(_pitch)
	world._soul_yaw = deg_to_rad(_yaw)
	world._cam.global_transform = Transform3D(Basis.from_euler(Vector3(world._soul_pitch,world._soul_yaw,0),EULER_ORDER_YXZ),_view)
	stream.observer = _view


func _settle(p: Vector3,pitch: float,yaw: float) -> void:
	_view = p
	_pitch = pitch
	_yaw = yaw
	_aim()
	var start := Time.get_ticks_msec()
	var calm := 0
	while Time.get_ticks_msec()-start < 95000:
		await process_frame
		_aim()
		if stream._horizon == null or stream._horizon_busy or stream._near_done<0 or not stream._pending.is_empty() or not stream._plant_queue.is_empty():
			calm = 0
			continue
		calm += 1
		if calm >= 12:
			break
	var key: Vector2i = stream._tile_key(p.x,p.z)
	var body: Vector3 = world.player.global_position
	_check(calm >= 12 and stream._level.get(key)==1,"相机地块精算完成")
	_check(is_finite(stream.walk_y(body.x,body.z)) and stream._level.get(stream._tile_key(body.x,body.z))==1,"肉身保留碰撞")
	print("[观察] 镜头 ",p," 角色 ",body," 地面 ",stream.surface_y(p.x,p.z)," 活跃块 ",stream._tiles.size()," 衔接 ",stream._join._patches.size()," 耗时 ",Time.get_ticks_msec()-start," ms")


func _shot(label: String,hour := 11.0) -> void:
	if shots=="" or DisplayServer.get_name()=="headless":
		return
	world.world_time.restore(hour*60.0,{})
	world._update_sun()
	world._update_hud()
	# 跳时后让正常自动曝光追上亮度，再取图。只加快测试镜头的适应时间。
	var camera := world._cam.attributes as CameraAttributesPractical
	var speed := camera.auto_exposure_speed if camera!=null else 0.0
	if camera!=null:
		camera.auto_exposure_speed = 12.0
	var start := Time.get_ticks_msec()
	var frames := 0
	while frames < 38 or Time.get_ticks_msec()-start < 1100:
		world.world_time.restore(hour*60.0,{})
		await process_frame
		_aim()
		await RenderingServer.frame_post_draw
		frames += 1
	if camera!=null:
		camera.auto_exposure_speed = speed
	var path := shots.path_join("FengDi-"+label+".png")
	_check(root.get_texture().get_image().save_png(path)==OK,label)
	print("[实拍] ",label," ",_view," 方向 ",_yaw," 俯角 ",_pitch," 绘制 ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


func _inspect_canopy() -> void:
	var canopy = stream._canopy
	var forms := {}
	var complete := true
	for id: int in canopy.species:
		for asset in canopy.species[id]:
			complete = complete and not str(asset.base).begins_with("env_")
			complete = complete and asset.lods[0]!=null and asset.lods[1]!=null
			forms[asset.base] = id
	_check(complete and forms.get("cork_oak_a")==5 and forms.get("birch_alt_b")==4,"树库复合前缀或道具混入")
	var covered := 0
	var hidden := 0
	var used := {}
	var visual := DisplayServer.get_name()!="headless"
	for cell: Vector2i in canopy._active:
		var groups: Dictionary = canopy._cells[cell]
		var near: Array = canopy._active[cell]
		_check(groups.size()==near.size(),"高模批数不符")
		var k := 0
		for mid: MultiMeshInstance3D in groups:
			var records: Array = groups[mid][1]
			var high: MultiMesh = near[k].multimesh
			k += 1
			_check(high.mesh==groups[mid][0] and high.instance_count==records.size(),"高模资源或棵数不符")
			used[high.mesh] = true
			for i in records.size():
				covered += 1
				if not visual:
					continue # 无画面渲染器不回读实例缓冲
				var rec: Array = records[i]
				var original := mid.multimesh.get_instance_transform(rec[0])
				_check(original.is_equal_approx(high.get_instance_transform(i)),"切换树形后移位")
				if mid.multimesh.get_instance_custom_data(rec[0]).a<0.5 and high.get_instance_custom_data(i).a>0.5:
					hidden += 1
	_check(covered>0 and used.size()>1 and (not visual or hidden==covered),"近景重复显示或缺失")
	print("[近林] 树库 ",forms.size()," 当前近景树形 ",used.size()," 单树替换 ",covered," 中景隐藏 ",hidden if visual else "无画面跳过回读")


func _inspect_halo(key: Vector2i,eco: RefCounted) -> void:
	var count := 0
	var delta := 0.0
	for side: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var other := key+side
		if stream._level.get(other)!=1:
			continue
		var hs: PackedFloat32Array = stream._samples[other]
		for depth: int in [1,2,3]:
			for i in range(0,Grid.FINE,4):
				var x := (depth if side.x>0 else 64-depth) if side.x!=0 else i
				var z := (depth if side.y>0 else 64-depth) if side.y!=0 else i
				var h: float = eco._sample(x+side.x*64,z+side.y*64)
				delta = maxf(delta,absf(h-hs[z*Grid.FINE+x]))
				count += 1
	_check(count>0 and delta<0.001,"跨界树丛未使用相邻实际地表 "+str(delta))
	print("[林缘] 跨边样点 ",count," 最大高差 ",delta)


func _inspect() -> void:
	var trees := 0
	var bushes := 0
	var rocks := 0
	var peak := 0.0
	var pairs := 0
	var triangles := 0
	var edges := 0
	var gap := 0.0
	var closest := INF
	var rock_body := 0
	var visible_faces := 0
	var physical_faces := 0
	for key: Vector2i in stream._tiles:
		var tile: MeshInstance3D = stream._tiles[key]
		var rim: PackedVector3Array = stream._rims[key]
		for side in 4:
			var other: Vector2i = key+[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN][side]
			if stream._tiles.has(other):
				if side%2 == 0:
					continue
				pairs += 1
				var opposite: PackedVector3Array = stream._rims[other]
				for i in Grid.COARSE:
					peak = maxf(peak,rim[side*Grid.COARSE+i].distance_to(opposite[(side^1)*Grid.COARSE+i]))
			else:
				if not stream._join._patches.has(other):
					_check(false,"过渡块缺失 "+str(other))
					continue
				var patch: MeshInstance3D = stream._join._patches[other][1]
				var verts: PackedVector3Array = patch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				var hs: PackedFloat32Array = stream._surfaces[key]
				var step := Grid.TILE_M/(Grid.DENSE-1)
				for i in Grid.DENSE:
					var px := i if side>=2 else side*(Grid.DENSE-1)
					var pz := i if side<2 else (side-2)*(Grid.DENSE-1)
					var expected := Vector3(key.x*Grid.TILE_M+px*step,Grid._edge(hs,side,i,Grid.DENSE),key.y*Grid.TILE_M+pz*step)
					var nearest := INF
					for v in verts:
						nearest = minf(nearest,expected.distance_to(v))
					edges += 1
					gap = maxf(gap,nearest)
		var arrays := tile.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for j in range(0,ids.size(),3):
			var a := vs[ids[j]]
			var b := vs[ids[j+1]]
			var c := vs[ids[j+2]]
			if (b-a).cross(c-a).y >= 0.0:
				_check(false,"垂直裙边或反面")
				break
			triangles += 1
		for child in tile.get_children():
			if child is StaticBody3D:
				rock_body += 1
				var shape := child.get_child(0).shape as ConcavePolygonShape3D
				if shape:
					physical_faces += shape.get_faces().size()/3
			if not child is MultiMeshInstance3D:
				continue
			var mm: MultiMesh = child.multimesh
			if child.name.begins_with("Grove"):
				trees += mm.instance_count
			elif child.name.begins_with("Shrub"):
				bushes += mm.instance_count
			elif child.name.begins_with("Outcrop"):
				rocks += mm.instance_count
				if not child.name.begins_with("Outcrop107_"):
					visible_faces += mm.instance_count*mm.mesh.get_faces().size()/3
				for j in mm.instance_count:
					var xf := mm.get_instance_transform(j)
					var candidate := tile.global_position+xf.origin
					var dist := candidate.distance_squared_to(_view)
					if xf.basis.y.length()>6.0 and dist<closest:
						closest = dist
						rock = candidate
	print("[连续地表] 三角形 ",triangles," 共边 ",pairs," 最大法线向量差 ",peak," 外沿采样 ",edges," 远近最大差米 ",gap)
	print("[群落] 树 ",trees," 灌 ",bushes," 岩 ",rocks," 岩碰撞批 ",rock_body," 岩例 ",rock)
	print("[岩层] 大岩体可见三角面 ",visible_faces," 碰撞面 ",physical_faces)
	_check(visible_faces>0 and physical_faces==visible_faces,"岩体碰撞与外观不一致")
	_check(peak<0.0001 and gap<0.001 and edges>0 and pairs>0,"法线或过渡带不连续")
	_check(trees>0 and bushes>0 and rock_body>0 and rocks>0,"三层实例和大岩体碰撞")
	var key: Vector2i = stream._tile_key(_view.x,_view.z)
	var hs: PackedFloat32Array = stream._samples[key]
	var eco := Eco.new()
	var one := eco.generate(key,stream._origin,hs,stream._surfaces[key])
	_inspect_halo(key,eco)
	_inspect_canopy()
	var two := Eco.new().generate(key,stream._origin,hs,stream._surfaces[key])
	_check(not one.is_empty() and one==two,"重载植被一致")
	var probe: Dictionary = stream.probe_collision()
	_check(probe.n==100 and probe.over==0,"角色周围百点碰撞")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--fresh") or not args.has("--start"):
		quit(2)
		return
	for a in args:
		if a.begins_with("--ridge-shots="):
			shots = a.trim_prefix("--ridge-shots=")
	world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec()-start < 70000:
		await process_frame
		if world._stream_tiles != null and world.player != null and world.boot_layer == null and world._cam != null:
			break
	stream = world._stream_tiles
	world._enter_soul()
	world.set_process_input(false)
	if args.has("--plain"):
		await _settle(Vector3(0,444,0),10,180)
		_inspect_canopy()
		await _shot("PlainAfter")
		await _shot("PlainNight",20.0)
		_view.y = stream.surface_y(0,0)+2.3
		_pitch = 9.0
		await _shot("PlainClose",15.8)
	elif args.has("--mountain"):
		await _settle(Vector3(0,1620,0),42,0)
		await _shot("SeamAfter")
		await _shot("SeamNight",20.0)
		_inspect()
		# 同一岩层固定机位，避免改造后自动挑选了另一块岩石。
		await _settle(Vector3(-12.74097,stream.surface_y(-12.74097,47.91566)+2.1,47.91566),9.0,-180.0)
		await _shot("StoneClose",14.35)
	else:
		var offset := Vector3((108.5983-stream._origin.x)*111320*cos(deg_to_rad(stream._origin.y)),2100,(stream._origin.y-33.9554)*110540)
		await _settle(offset,14,-90)
		await _shot("RidgeRemote")
		await _shot("RidgeRemoteNight",20.0)
		_inspect()
		world._exit_soul()
		await physics_frame
		var p: Vector3 = world.player.global_position
		_check(stream.observer==null and is_finite(stream.walk_y(p.x,p.z)),"回到角色")
	print("[观察] ","PASS" if errors==0 else "FAIL"," 错误 ",errors)
	quit(0 if errors==0 else 1)
