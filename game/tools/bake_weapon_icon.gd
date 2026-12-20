extends SceneTree
## 从本项目烘焙的兵器网格生成透明物品图。需要带渲染的 Godot，输出到指定目录。
func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var model := args[0]
	var path := "res://assets/carry/" + model + ".res"
	if model != model.get_file() or not ResourceLoader.exists(path):
		quit(2)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(512,512)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(viewport)
	var body := MeshInstance3D.new()
	body.mesh = load(path)
	viewport.add_child(body)
	var box := body.mesh.get_aabb()
	body.position = -box.get_center()
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0.02,-2.4,3.9)
	camera.look_at(Vector3.ZERO)
	camera.rotate_object_local(Vector3.BACK,-PI/4.0)
	var width := 0.0
	for surface in body.mesh.get_surface_count():
		var points: PackedVector3Array = body.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for p in points:
			var q := camera.to_local(p + body.position)
			width = maxf(width, maxf(absf(q.x), absf(q.y)))
	camera.size = width * 2.18
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("fff4df")
	environment.ambient_light_energy = 0.88
	camera.environment = environment
	for light_setup in [[Vector3(-47, -33, 15), 1.98], [Vector3(37, 158, 5), 0.7]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = light_setup[0]
		sun.light_energy = light_setup[1]
		viewport.add_child(sun)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var pic := viewport.get_texture().get_image()
	if pic.get_used_rect().size.x < 100:
		push_error("图标取景为空 " + str(pic.get_used_rect()))
		quit(1)
		return
	pic.resize(160,160,Image.INTERPOLATE_LANCZOS)
	pic.fix_alpha_edges()
	var texture := ImageTexture.create_from_image(pic)
	texture.resource_name = model
	texture.set_meta("mesh_sha256",FileAccess.get_sha256(path))
	var err := ResourceSaver.save(texture, args[1].path_join(model + ".res"), ResourceSaver.FLAG_COMPRESS)
	pic.save_png(args[1].path_join(model + ".png"))
	print("[兵器图标] ", model, " ", pic.get_used_rect(), " ", err)
	quit(0 if err == OK else 1)
