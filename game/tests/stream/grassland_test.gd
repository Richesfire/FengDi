extends SceneTree
## 草本专用回归。使用独立坡面，既不打开游戏也不读写存档。
const Grass := preload("res://scripts/terrain/ecology/terrain_grass.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const WEST := Vector2(108.6268,34.0566)
var errors := 0


class Field extends Node3D:
	var _level := {Vector2i.ZERO:1}
	var gradient := Vector2(.06,-.08)
	var elevation := 430.0

	func _tile_key(_x:float,_z:float) -> Vector2i:
		return Vector2i.ZERO

	func surface_y(x:float,z:float) -> float:
		return global_position.y+elevation+Vector2(x-global_position.x,z-global_position.z).dot(gradient)


func _initialize() -> void:
	_run.call_deferred()


func _check(ok:bool,message:String) -> void:
	if not ok:
		errors += 1
		print("[草本] FAIL ",message)


func _cover(grass: Grass,field: Field) -> Dictionary:
	var elapsed := PackedInt32Array()
	for tick in 1500:
		var start := Time.get_ticks_usec()
		grass.update(field,Vector2.ZERO,field.global_position.y+field.elevation+1.75)
		elapsed.append(Time.get_ticks_usec()-start)
		if grass._pending.is_empty() and grass._index<0:
			break
	var totals := {}
	var count := 0
	var visible := 0
	var batches := 0
	var signatures := {}
	for key: Vector2i in grass._patches:
		var patch: Dictionary = grass._patches[key]
		var descriptor := []
		for group in patch.groups:
			var mm: MultiMesh = group.node.multimesh
			var name := mm.mesh.resource_name
			batches += 1
			count += mm.instance_count
			visible += mm.visible_instance_count
			totals[name] = totals.get(name,0)+mm.instance_count
			descriptor.append([name,mm.instance_count,group.counts])
		signatures[key] = descriptor
	elapsed.sort()
	print("[草本] 预热帧 ",elapsed.size()," 地格 ",grass._patches.size()," 批 ",batches," 实例 ",count," 可见前缀 ",visible,
			" 耗时中位 / 峰值 μs ",elapsed[elapsed.size()>>1]," / ",elapsed[-1]," 草种 ",totals)
	_check(elapsed.size()<1500 and grass._patches.size()<62,"小格数量有界且能加载完成")
	return {"signatures":signatures,"count":count,"forms":totals.size(),"visible":visible}


func _check_shadows(grass: Grass,field: Field) -> void:
	var initial := {}
	for quality in [1,2,0,1]:
		grass.update(field,Vector2.ZERO,field.global_position.y+field.elevation+1.75,quality)
		var proxies := 0
		var originals := 0
		var valid := true
		for patch: Dictionary in grass._patches.values():
			for group: Dictionary in patch.groups:
				var node: MultiMeshInstance3D = group.node
				var proxy: MultiMeshInstance3D = group.shadow
				valid = valid and node.get_child_count()==int(proxy!=null)
				if node.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					originals += 1
				if proxy==null:
					continue
				if not initial.has(node):
					initial[node] = proxy
				valid = valid and initial[node]==proxy and group.data.is_empty()
				valid = valid and proxy.multimesh.instance_count==node.multimesh.instance_count
				valid = valid and proxy.multimesh.mesh.surface_get_array_index_len(0)<=14*3
				valid = valid and proxy.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				if proxy.visible:
					proxies += 1
		_check(valid,"切档复用同一批草影与落点，精简投影每丛不超过 14 个三角面")
		_check((proxies>0)==(quality==1) and (originals>0)==(quality==2),"静止换档不重复投影，流畅档无草影")


func _run() -> void:
	TG.ensure_loaded()
	TG.preload_river_levels()
	var field := Field.new()
	root.add_child(field)
	field.position = Vector3(15.0,-18.0,44.0)
	var grass := Grass.new()
	var lib := Grass.PLANTS
	_check(lib.get_item_list().size()==Grass.Form.size()*2,"草本原型齐备")
	for id in lib.get_item_list():
		var m := lib.get_item_mesh(id)
		_check(m!=null and m.get_surface_count()==1,"每种一套网格，一个表面")
		var a := m.surface_get_arrays(0)
		if id>=8:
			var near := lib.get_item_mesh(id-8).surface_get_arrays(0)
			_check(a[Mesh.ARRAY_INDEX].size()<=near[Mesh.ARRAY_INDEX].size(),"中景面数不多于原型")
		_check(a[Mesh.ARRAY_VERTEX].size()==a[Mesh.ARRAY_COLOR].size() and a[Mesh.ARRAY_INDEX].size()<=3*350,"低模顶点色与预算")
		var runtime := Grass._clump_mesh(id)
		var geometry := runtime.surface_get_arrays(0)
		var vertices: PackedVector3Array = geometry[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = geometry[Mesh.ARRAY_INDEX]
		var uv: PackedVector2Array = geometry[Mesh.ARRAY_TEX_UV]
		_check(runtime.get_surface_count()==1 and indices.size()<=3*350,"装配后各草种仍在面数和表面预算内")
		_check(vertices.size()==uv.size() and vertices.size()==geometry[Mesh.ARRAY_NORMAL].size()
				and vertices.size()==geometry[Mesh.ARRAY_COLOR].size(),"装配后顶点通道对齐")
		if id>=8:
			_check(indices.size()<=Grass._clump_mesh(id-8).surface_get_array_index_len(0),"装配后中景仍可减面")
		if id%8!=Grass.Form.FORB:
			var valid := true
			var fronds := 0
			for k in range(0,indices.size(),3):
				var page := floori(uv[indices[k]].x)
				if page<2:
					continue
				fronds += 1
				valid = valid and page<=5 and page==floori(uv[indices[k+1]].x) and page==floori(uv[indices[k+2]].x)
			_check(valid and fronds>0,"分蘖图集不能跨格插值")
		_check(m.surface_get_array_len(0)==a[Mesh.ARRAY_VERTEX].size(),"变体不改动原型")
	var data := PackedFloat32Array()
	Grass._write(data,Vector3(3,9,-13),.11,-.25,1.7,.8,.54,.31,1.,.62,63.)
	_check(data.size()==16 and data[3]==3 and data[7]==9 and data[11]==-13 and data[15]==63,"实例打包与行列顺序")
	for i in [0,2]:
		_check(absf(data[4+i]-.11*data[i]+.25*data[8+i])<.0001,"根盘沿坡、秆朝上")
	_check(Grass.shore(Vector3(40,30,202),203.4)>.96 and Grass.shore(Vector3(30,30,202),203.4)==0.0,"水边增强、水内排除")
	_check(Grass.form(.9,.95,.7,.6)==Grass.Form.REED and Grass.form(.08,0.,.2,.16)==Grass.Form.DRY,"岸边芦荻、旱地枯草")
	var lush := Grass.density(1.,.82,.07,.7,.8,210.,.0)
	_check(lush>Grass.density(1.,.35,.45,.7,.8,210.,0.) and Grass.density(1.,.82,.85,.7,.8,210.,0.)==0.,"随干湿和陡坡改变密度")
	for deg in [-80,-60,-30,0,30,60,80]:
		var w := 111320.*cos(deg_to_rad(deg))/Grass._columns(roundi(deg*Grass.ROWS))
		_check(w>35.5 and w<36.5,"高低纬格宽稳定")
	grass.reset(field,WEST)
	var first := _cover(grass,field)
	_check(first.count>0 and first.forms>=2 and first.visible<first.count,"平原混簇，远处逐级缩小可见前缀")
	_check_shadows(grass,field)
	grass.reset(field,WEST)
	await process_frame
	var second := _cover(grass,field)
	_check(first.signatures==second.signatures,"同一位置重载不改变物种与分级")
	_check_shadows(grass,field)
	grass.update(field,Vector2.ZERO,field.elevation+275.)
	await process_frame
	_check(grass._patches.is_empty() and grass._pending.is_empty() and field.get_child_count()==0,"高空释放草本批次")
	field.gradient = Vector2.ZERO
	field.elevation = -3
	grass.reset(field,WEST)
	_check(_cover(grass,field).count==0,"水下不植草")
	grass.reset(field,WEST)
	field.queue_free()
	await process_frame
	print("[草本] ","PASS" if errors==0 else "FAIL"," 错误 ",errors)
	quit(0 if errors==0 else 1)

