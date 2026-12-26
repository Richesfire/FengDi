extends SceneTree
## 在内存里测试旧配置、画质切换和模型材质。无窗口时仍检查素材与绑定，有 GPU 时另编译所有着色器。
const SkyScene := preload("res://scripts/world/world_sky.gd")
const Settings := preload("res://scripts/ui/menus/settings_menu.gd")
const Horse := preload("res://action/assets/models/horse.glb")
const ActorSkin := preload("res://action/scripts/actor_skin.gd")
const Tack := preload("res://action/scripts/horse_tack.gd")
const Surface := preload("res://scripts/world/actor_surface.gd")
const TerrainGen := preload("res://scripts/terrain/terrain_gen.gd")
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Shade := preload("res://scripts/terrain/ecology/canopy_shade.gd")
const Canopy := preload("res://scripts/terrain/ecology/terrain_canopy.gd")
const Finish := preload("res://scripts/settlements/town_finish.gd")
const Lamps := preload("res://scripts/settlements/town_lamps.gd")
const Contact := preload("res://scripts/world/contact_shade.gd")
const SHADERS := ["atmosphere","star_sky","stream_horizon","terrain","meadow","stream_foliage",
		"forest_distance","water","outcrop","rammed_earth","town_finish","horse_coat","linen_skin","saddle_weave","horse_mane"]
var errors := 0
var count := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, note: String) -> void:
	count += 1
	if not ok:
		errors += 1
		push_error(note)


func _forest() -> void:
	var trees := Terrain.new()
	var canopy := Canopy.new()
	var resources := trees._load_tree_assets(canopy.forms)
	canopy.setup(resources)
	check(resources.all(func(asset): return asset.lods[1].surface_get_array_index_len(0)==6),"远树每株只需两个三角形")
	trees.free()
	var views: Texture2DArray = Canopy.VIEWS
	var relief := views.get_meta(&"relief",null) as Texture2DArray
	var paired: bool = relief!=null and relief.has_mipmaps() and relief.get_format()==Image.FORMAT_RG8 \
			and relief.get_layers()==views.get_layers() and relief.get_width()==views.get_width() \
			and relief.get_height()==views.get_height() and canopy._distant.get_shader_parameter("relief")==relief
	check(paired,"树冠颜色与方向各层对齐")
	var frames: Dictionary = views.get_meta(&"forms",{})
	var seen := {}
	var valid := not resources.is_empty() and views.has_mipmaps()
	for asset in resources:
		var entry: Vector3 = frames.get(asset.base,Vector3(-1.,0.,0.))
		var first := int(entry.x)
		valid = valid and entry.z>0. and first>=0 and first%4==0 and first+3<views.get_layers()
		valid = valid and not seen.has(first) and Canopy._card(entry).surface_get_array_index_len(0)==6
		seen[first] = true
	check(valid and seen.size()*4==views.get_layers(),"每种野外树形有独立的四个方向与完整的缩小层")
	if DisplayServer.get_name()!="headless":
		var pixels_ok := true
		for i in views.get_layers():
			var image := views.get_layer_data(i)
			if image==null or image.get_used_rect().get_area()<9 or image.get_pixel(0,0).a>.01:
				pixels_ok = false
				break
		check(pixels_ok,"远树每个方向都有可见树冠和透明留边")
		if paired:
			var normals_ok := true
			for i in relief.get_layers():
				var layer := relief.get_layer_data(i)
				if layer==null or not _has_relief(layer):
					normals_ok = false
					break
			check(normals_ok,"每个远树视角都保留变化的枝叶方向")
	for key in Finish.TREES:
		var crown := Terrain.crown(Finish.TREES[key])
		check(crown!=null and crown.get_surface_count()==1,"行道树保留一批近景枝叶 "+key)
		var source := BoxMesh.new()
		check(Finish.model(key,source)==crown and Finish.model(key,source,true)!=crown,"城内外复用近景，远处采用简模 "+key)
	# 树干偏离片区界线半米。另一侧应获得同一个投影的剩余部分，交界像素逐行相同。
	var tree := Transform3D(Basis.IDENTITY,Vector3(1999.5,0.,1204.))
	var shade := Shade.bake({Vector2i(6,0):[[tree]]})
	check(shade.spill.has(Vector2i.RIGHT) and shade.spill.size()==1,"边缘树冠只覆盖相邻地块")
	if shade.spill.has(Vector2i.RIGHT):
		var neighbor := PackedByteArray()
		neighbor.resize(Shade.SIDE*Shade.SIDE)
		for dot: Vector4 in shade.spill[Vector2i.RIGHT]:
			Shade._stamp(neighbor,dot.x,dot.y,dot.z,dot.w)
		var total := 0
		var matches := true
		for z in Shade.SIDE:
			var val := neighbor[z*Shade.SIDE]
			total += val
			matches = matches and absi(val-shade.data[z*Shade.SIDE+Shade.EDGE])<=1
		check(total>0 and matches,"相邻地块交界树荫连续")
	check(Shade.bake({}).data.is_empty(),"无树地块不分配林下纹理")


func _has_relief(image: Image) -> bool:
	var bg := image.get_pixel(0,0)
	for y in range(0,image.get_height(),3):
		for x in range(0,image.get_width(),3):
			var p := image.get_pixel(x,y)
			if absf(p.r-bg.r)+absf(p.g-bg.g)>.1:
				return true
	return false


func _lanterns() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var lights := Lamps.new()
	var spots := {}
	var pose := Transform3D(Basis(Vector3.UP,PI*.5),Vector3(-6.,.58,0.))
	var offset := Vector3(0.,300.,-1.)
	Lamps.collect(spots,"cn_shop",[pose],offset)
	var eye := pose.origin+offset+Vector3.UP*2.
	lights.set_street(spots)
	lights.illuminate(holder,eye,2,0.,.1)
	check(holder.get_child_count()==0,"日间不创建近灯")
	lights.illuminate(holder,eye,1,1.,.1)
	var wick := pose*Vector3(3.61,2.805,3.34)+offset
	var attached := false
	for p: Vector3 in lights._active:
		if p.is_equal_approx(wick):
			attached = true
	check(lights._active.size()==2 and attached,"灯芯跟随转角、支座高度和街道原点")
	var road := []
	for i in 32:
		road.append(Transform3D(Basis.IDENTITY,eye+Vector3.RIGHT*i*1.7))
	Lamps.collect(spots,"cn_lantern",road)
	lights.set_street(spots)
	for quality in [1,2,1,0,2]:
		lights.illuminate(holder,eye,quality,1.,.17)
		check(lights._active.size()==Lamps.LIMIT[quality],"近灯数量与画质一致")
	for i in 56:
		lights.illuminate(holder,eye+Vector3.RIGHT*i,2,1.,.06)
	check(holder.get_child_count()<=Lamps.LIMIT[2],"沿街行走复用灯池")
	lights.illuminate(holder,eye+Vector3.RIGHT*600.,2,1.,.17)
	check(lights._active.is_empty(),"传送后不残留街灯")
	lights.illuminate(holder,eye,2,1.,.025)
	lights.set_street({})
	check(lights._active.is_empty() and holder.get_children().all(func(light): return not light.visible),"离城关闭补光")
	holder.free()


func _footprints() -> void:
	for mounted in [false,true]:
		var body := Node3D.new()
		root.add_child(body)
		Contact.attach(body,mounted)
		Contact.attach(body,mounted)
		if DisplayServer.get_name()=="headless":
			check(body.get_child_count()==0,"无窗口时跳过人物脚下投影")
		else:
			var shade := body.get_node_or_null(^"ContactShade") as Decal
			check(shade!=null and body.get_child_count()==1,"重复装配不叠加投影")
			if shade:
				check(shade.cull_mask==Contact.GROUND and shade.distance_fade_enabled,"只投到近处地面")
				var tex := shade.texture_albedo
				check(tex==Contact._texture(mounted) and tex!=Contact._texture(not mounted),"人物与马匹各自复用投影")
				var image := tex.get_image()
				check(image!=null and image.has_mipmaps() and image.get_pixel(0,0).a==0.
						and image.get_pixel(Contact.SIDE/2,Contact.SIDE/2).a>.28,"投影有缩小层且边缘透明")
		body.free()


func _run() -> void:
	_forest()
	_lanterns()
	_footprints()
	for source in [preload("res://assets/city/cartway.png"),preload("res://assets/trees/meadow_floor.png")]:
		var detail := Terrain._with_mips(source)
		check(detail.get_width()==source.get_width() and detail.get_height()==source.get_height(),"近地纹理不丢分辨率")
		if DisplayServer.get_name()!="headless":
			var pixels := detail.get_image()
			check(pixels and pixels.has_mipmaps(),"斜视近景有完整缩小链")
	var old_aa := root.screen_space_aa
	var sky := SkyScene.new()
	root.add_child(sky)
	sky.setup({})
	var menu := Settings.new()
	root.add_child(menu)
	menu.environment_changed.connect(sky.set_quality)
	var cfg := ConfigFile.new()
	cfg.set_value("video","fov",72.)
	menu._load_video(cfg)
	check(menu.environment_detail==1 and menu.edge_filter==2 and menu.fov==72., "旧配置保留视角并使用默认画质")
	for i in 3:
		menu._change(i,"environment_detail")
		menu._change(i,"edge_filter")
		check(sky.environment.ssao_enabled==(i!=0),"接触遮蔽随画质切换")
		check(sky._sky_mat.get_shader_parameter("simple_clouds")== (i==0),"云层分档")
		check(sky._sun.directional_shadow_max_distance==[110.,160.,240.][i],"阴影视距")
		check((sky._sun.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)==(i==0),"流畅档使用两级方向光阴影")
		check(root.screen_space_aa==[Viewport.SCREEN_SPACE_AA_DISABLED,Viewport.SCREEN_SPACE_AA_FXAA,
				Viewport.SCREEN_SPACE_AA_SMAA][i],"抗锯齿立即生效")
		menu._save_video(cfg)
		menu.environment_detail = -1
		menu.edge_filter = -1
		menu._load_video(cfg)
		check(menu.environment_detail==i and menu.edge_filter==i,"画质存取")
	cfg.set_value("video","environment_detail",91)
	cfg.set_value("video","edge_filter",-8)
	menu._load_video(cfg)
	check(menu.environment_detail==2 and menu.edge_filter==0,"越界配置归一")
	for hour in [7.,12.,17.]:
		sky.update_sun(hour*60.)
		var sun: Vector4 = sky._sky_mat.get_shader_parameter("solar")
		var direction := Vector3(sun.x,sun.y,sun.z)
		check(sky._sun.transform.basis.z.is_equal_approx(direction),"日盘与方向光一致")
		check(direction.y>0. and (direction.x>.5 if hour==7. else direction.x<-.5 if hour==17. else direction.z>.05),"日出东、日落西")
	var fog := sky.environment.fog_light_color
	sky.update_sun(0.)
	check(sky.environment.glow_enabled,"夜间保留灯光光晕")
	sky.set_underwater(true)
	check(not sky.environment.glow_enabled,"水下关闭城灯光晕")
	sky.update_sun(17.*60.)
	sky.set_quality(0)
	check(sky.environment.fog_light_color!=fog and not sky._star_dome.visible,"切画质保持水下状态")
	sky.set_underwater(false)
	check(sky.environment.fog_light_color==fog,"出水恢复当前天光")
	check(TerrainGen._in_deep_basin(89.38,42.84) and not TerrainGen._in_deep_basin(121.41,37.62),"低地与海域有别")
	var a := Horse.instantiate()
	var b := Horse.instantiate()
	for animal in [a,b]:
		ActorSkin.configure_horse(animal.get_node("ma/Skeleton3D"))
	var rig := a.get_node("ma/Skeleton3D") as Skeleton3D
	var tip_count := rig.get_child_count()
	ActorSkin.configure_horse(rig)
	var mane := rig.get_node("ManeTips") as MeshInstance3D
	check(rig.get_child_count()==tip_count and mane.mesh==b.get_node("ma/Skeleton3D/ManeTips").mesh,"鬃尾重复装配不累加且共享")
	check(mane.skin==rig.get_node("FD_Ma_LOD0").skin and mane.visibility_range_end<=ActorSkin.CUTS[1],"近景鬃毛沿用同一骨架和皮肤")
	var binds: PackedStringArray = mane.mesh.get_meta(&"bind_names")
	var aligned := binds.size()==mane.skin.get_bind_count()
	for i in mini(binds.size(),mane.skin.get_bind_count()):
		var source := String(mane.skin.get_bind_name(i))
		if source.is_empty():
			source = String(rig.get_bone_name(mane.skin.get_bind_bone(i)))
		aligned = aligned and binds[i]==source
	check(aligned and mane.mesh.surface_get_array_index_len(0)<=4800*3,"鬃毛的绑定骨顺序与现马一致且受面数限制")
	for i in 3:
		var path := "ma/Skeleton3D/FD_Ma_LOD%d" % i
		var part := a.get_node(path) as MeshInstance3D
		var coat := part.get_active_material(0) as ShaderMaterial
		check(coat!=null and coat==b.get_node(path).get_active_material(0),"同档马匹复用材质")
		if coat:
			var positions := coat.get_shader_parameter("rest_shape") as Texture2D
			check(positions!=null and positions.get_width()*positions.get_height()>=part.mesh.surface_get_array_len(0),"毛流数据覆盖模型顶点")
		check(part.mesh.surface_get_material(0) is StandardMaterial3D,"原马模型不被修改")
	a.free()
	b.free()
	for key in ["bridle","pad"]:
		var first := MeshInstance3D.new()
		first.mesh = Tack.TACK.get_item_mesh(Tack.TACK.find_item_by_name(key))
		var other := MeshInstance3D.new()
		other.mesh = first.mesh
		Surface.tack(first)
		Surface.tack(other)
		var material := first.get_active_material(0) as ShaderMaterial
		check(material!=null and material==other.get_active_material(0),"同一马具复用材质 "+key)
		if material:
			var rest := material.get_shader_parameter("rest_shape") as Texture2D
			check(rest!=null and rest.get_width()*rest.get_height()>=first.mesh.surface_get_array_len(0),"马具静置坐标覆盖所有顶点 "+key)
		check(first.mesh.surface_get_material(0) is StandardMaterial3D,"原始马具不被改写 "+key)
		first.free()
		other.free()
	for name in SHADERS:
		var shader := load("res://shaders/"+name+".gdshader") as Shader
		check(shader!=null and not shader.code.is_empty(),"材质加载 "+name)
		if shader and DisplayServer.get_name()!="headless":
			shader.get_shader_uniform_list()
	root.screen_space_aa = old_aa
	menu.free()
	sky.free()
	await process_frame
	print("[环境材质] 核对 %d 项，失败 %d" % [count,errors])
	print("[环境材质] ","PASS" if errors==0 else "FAIL")
	quit(int(errors!=0))
