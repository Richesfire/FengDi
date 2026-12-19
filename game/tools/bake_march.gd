extends SceneTree
## 在 IAS 原始骨架上采样待机、行走、跑步的蒙皮矩阵。行军时按队列批绘，不实例化成百个玩家控制器。
## godot --headless --path game --script res://tools/bake_march.gd
const Attire := preload("res://tools/bake_attire.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const BASE := Actor.CHARACTER
var _target := "res://assets/march/"
const STEPS := 48
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 1:
		_target = args[0]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_target))
	var model := BASE.instantiate() as Node3D
	root.add_child(model)
	var skeleton := model.get_node("ren/Skeleton3D") as Skeleton3D
	var body := skeleton.get_node("Body") as MeshInstance3D
	var anim := model.get_node("AnimationPlayer") as AnimationPlayer
	var source := body.mesh
	var skin := body.skin
	var pixels := Image.create_empty(skin.get_bind_count()*3,3*(STEPS+1),false,Image.FORMAT_RGBAF)
	var clips := ["idle_empty","walk_forward_empty","run_forward_empty"]
	var cache := []
	for i in skin.get_bind_count():
		var index := skeleton.find_bone(skin.get_bind_name(i))
		if index < 0:
			push_error("缺失骨骼 " + str(skin.get_bind_name(i)))
			quit(1)
			return
		cache.append(index)
	for i in clips.size():
		var key: String = clips[i]
		anim.play(key)
		anim.advance(0)
		var length := anim.get_animation(key).length
		for t in range(STEPS+1):
			anim.seek(length*(t%STEPS)/float(STEPS),true)
			skeleton.force_update_all_bone_transforms()
			var row := i*(STEPS+1)+t
			for j in skin.get_bind_count():
				var transform := skeleton.get_bone_global_pose(cache[j])*skin.get_bind_pose(j)
				var tr := transform.basis.transposed()
				for a in 3:
					var v := tr[a]
					pixels.set_pixel(j*3+a,row,Color(v.x,v.y,v.z,transform.origin[a]))
		print("[行军烘焙] ",key," ",length,"s ",STEPS," 帧")
	var texture := ImageTexture.create_from_image(pixels)
	_save(texture,"poses")
	for i in range(1,7):
		var sources := []
		if i==1:
			sources.append(Actor._dress(source,skin,1,1))
		else:
			var wear := {"身":"qin_body_t%d" % i}
			if i >= 3:
				wear["头"] = "qin_helm_t%d" % i
			Outfit.apply_march(model,wear)
			sources.append(body.mesh)
			for key: String in wear:
				var mesh := skeleton.get_node("Wear_"+key) as MeshInstance3D
				sources.append(mesh.mesh)
		_save(_join(sources),"rank%d"%i)
	for i in 3:
		_save(_join([Actor._dress(source,skin,4,i)]),"guest%d"%i)
	model.free()
	print("[行军烘焙] 出错 ",_errors)
	quit(0 if _errors==0 else 1)


func _save(resource: Resource, name_: String) -> void:
	if ResourceSaver.save(resource,_target.path_join(name_+".res"),ResourceSaver.FLAG_COMPRESS) != OK:
		_errors += 1


func _join(sources: Array) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var bones := PackedFloat32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	for mesh: Mesh in sources:
		for i in mesh.get_surface_count():
			var data := mesh.surface_get_arrays(i)
			var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			var binds: PackedInt32Array = data[Mesh.ARRAY_BONES]
			var skin: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
			var offset := positions.size()
			if binds.size()!=verts.size()*4 or skin.size()!=binds.size():
				_errors += 1
				continue
			if data[Mesh.ARRAY_INDEX] == null:
				for n in verts.size():
					indices.append(offset+n)
			else:
				for n in data[Mesh.ARRAY_INDEX]:
					indices.append(offset+n)
			positions.append_array(verts)
			normals.append_array(data[Mesh.ARRAY_NORMAL])
			var tint: PackedColorArray = data[Mesh.ARRAY_COLOR]
			# 历史低模保留原三角和蒙皮，只在离线合批时同步衣甲色板。
			if mesh.resource_name.begins_with("qin_"):
				var part := "头盔" if mesh.resource_name.begins_with("qin_helm_") else "身甲"
				for k in verts.size():
					tint[k] = Attire._dye(part, mesh.resource_name.right(1).to_int(), verts[k])
			for c in tint:
				colors.append(c.srgb_to_linear())
			for index in binds:
				bones.append(float(index))
			weights.append_array(skin)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = bones
	arrays[Mesh.ARRAY_CUSTOM1] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var joined := ArrayMesh.new()
	joined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags)
	joined.custom_aabb = AABB(Vector3(-1.0,-0.2,-1.1),Vector3(2.0,2.5,2.2))
	print("[行军烘焙] 顶点 ",positions.size()," 面 ",indices.size()/3)
	return joined
