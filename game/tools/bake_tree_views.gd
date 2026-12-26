extends SceneTree
## 离线从工程内树模采集四个方向的树冠，供远处小于数十像素的林木使用。
## 需要图形设备。先导入工程并执行 bake_crowns.gd，再运行本脚本。
const Terrain := preload("res://scripts/terrain/terrain.gd")
const DEST := "res://assets/trees/tree_views.res"
const N := 8
const SIDE := 256
const ANGLES := [Vector2(0.,0.),Vector2(90.,0.),Vector2(0.,43.),Vector2(0.,90.)]
# 各树独立取九个方向的深度。运行时只留带遮蔽的颜色和两通道法线。
const HEMISPHERE := 9
const CAPTURE := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray depths : filter_nearest, repeat_disable;
uniform vec3 rays[9];
uniform float grid;
uniform int pass_id = 0;
instance uniform int kind;
instance uniform vec4 slot;
varying float light;
varying flat float limit;
varying flat float foliage;
varying vec3 local;
varying vec3 outward;

// 让不带颜色含义的两通道数据在 sRGB 视口回读时保持原值。
vec3 raw_values(vec3 encoded) {
	return mix(encoded/12.92,pow((encoded+.055)/1.055,vec3(2.4)),step(vec3(.04045),encoded));
}

void vertex() {
	bool leaf = UV.y < .5;
	bool willow = kind==7 || kind==11;
	float tip = (UV.x-.51)/.48;
	limit = leaf && UV.x<.5 ? .29 : .37;
	if (leaf && (willow || kind==6 || kind==16)) {
		UV = (UV-vec2(.5,.0))*.5+vec2(willow ? .0 : .25,.75);
		if (kind==7) { VERTEX.y -= .60*tip*tip; }
	} else if (!leaf && kind==4) {
		UV.x += .25;
	}
	light = leaf ? .64+.36*smoothstep(.2,9.5,VERTEX.y) : .8;
	foliage = leaf ? 1. : 0.;
	local = (VERTEX-vec3(0.,slot.z,0.))*slot.w;
	outward = normalize(vec3(VERTEX.x,.74+.46*max(VERTEX.y,0.),VERTEX.z));
}
void fragment() {
	vec4 tex = texture(atlas,UV,-.49);
	if (tex.a<limit) {discard;}
	if (pass_id==0) {
		ALBEDO = raw_values(vec3(clamp(VERTEX.z+4.5,0.,1.)));
	} else {
		vec3 bent = vec3(0.);
		float sky = 0.;
		for (int k=0;k<9;k++) {
			vec3 ray = rays[k];
			vec3 right = k==8 ? vec3(1.,0.,0.) : normalize(cross(vec3(0.,1.,0.),ray));
			vec2 uv = (slot.xy+vec2(dot(local,right),-dot(local,cross(ray,right))))/grid;
			float depth = textureLod(depths,vec3(uv,float(k)),0.).r;
			float open = 1.-smoothstep(.005,.025,depth-dot(local,ray)-.5);
			sky += open;
			bent += ray*open;
		}
		if (pass_id==1) {
			// 针叶簇本身已比阔叶更深，小枝内部仍有透过细针的散射光。
			float sky_factor = smoothstep(.01,.97,sky/9.);
			float ambient = limit<.3 ? mix(.52,1.24,sky_factor) : mix(.26,1.09,sky_factor);
			ALBEDO = tex.rgb*light*ambient;
		} else {
			vec3 face = FRONT_FACING ? NORMAL : -NORMAL;
			mat3 view_basis = mat3(VIEW_MATRIX*MODEL_MATRIX);
			vec3 normal = normalize(mix(face,normalize(view_basis*outward),.77*foliage));
			// 只保留各方向的通透度差异。四面开阔时，采样半球不应把直立树皮的法线拽向天顶。
			bent.y -= .586*sky;
			vec3 light_dir = view_basis*bent/max(.0001,slot.w);
			normal = normalize(normal + light_dir*(.31/max(1.,length(light_dir))));
			// 等面积投影，保留朝后的枝叶。仅沿视轴背向的一小圈需要钳制。
			vec2 rg = normal.xy*inversesqrt(max(.002,2.*(1.+normal.z)));
			ALBEDO = raw_values(vec3(.5+.5*rg,0.));
		}
	}
}
"""


func _initialize() -> void:
	_bake.call_deferred()


func _render(stage: SubViewport,nodes: Array[MeshInstance3D],rotation: Basis) -> Image:
	for i in nodes.size():
		var box: Vector4 = nodes[i].get_instance_shader_parameter("slot")
		var basis := rotation.scaled(Vector3.ONE*box.w)
		var center := Vector3(box.x,-box.y,0.)
		nodes[i].transform = Transform3D(basis,center-basis.y*box.z)
	for t in 3:
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
	var sheet := stage.get_texture().get_image()
	sheet.convert(Image.FORMAT_RGBA8)
	return sheet


func _hemisphere(stage: SubViewport,nodes: Array[MeshInstance3D],mat: ShaderMaterial) -> Error:
	var rays := PackedVector3Array()
	var slices: Array[Image] = []
	for i in HEMISPHERE:
		var yaw := TAU*i/(HEMISPHERE-1.)
		var pitch := PI*.5 if i==HEMISPHERE-1 else deg_to_rad(19. if i%2==0 else 48.)
		var basis := Basis(Vector3.RIGHT,pitch)*Basis(Vector3.UP,-yaw)
		rays.append(basis.transposed().z)
		var depth := await _render(stage,nodes,basis)
		depth.convert(Image.FORMAT_R8)
		slices.append(depth)
	var stack := Texture2DArray.new()
	var err := stack.create_from_images(slices)
	if err==OK:
		mat.set_shader_parameter("depths",stack)
		mat.set_shader_parameter("rays",rays)
	return err


func _frame(sheet: Image,i: int,normal: bool) -> Image:
	var part := sheet.get_region(Rect2i((i%N)*SIDE,(i/N)*SIDE,SIDE,SIDE))
	part.fix_alpha_edges()
	part.shrink_x2()
	part.fix_alpha_edges()
	if normal:
		# 在较低的缩小层中，透明像素应趋向树冠平均朝向，不能让零值把叶缘翻向背面。
		var pad := Image.create(part.get_width(),part.get_height(),false,Image.FORMAT_RGBA8)
		pad.fill(Color(.5,.685,0.,1.))
		pad.blend_rect(part,Rect2i(Vector2i.ZERO,part.get_size()),Vector2i.ZERO)
		part = pad
		part.convert(Image.FORMAT_RG8)
	part.generate_mipmaps()
	return part


# 材质编译失败时也可能得到有轮廓的白色占位图。只检查轮廓会把坏数据写进可用的资源。
func _valid_surface(image: Image,index: int) -> bool:
	var origin := Vector2i(index%N,index/N)*SIDE
	var first := Color.TRANSPARENT
	for y in range(1,SIDE,3):
		for x in range(1,SIDE,3):
			var value := image.get_pixelv(origin+Vector2i(x,y))
			if value.a<.9:
				continue
			if value.b>.04:
				return false
			if first.a==0.:
				first = value
			elif absf(value.r-first.r)+absf(value.g-first.g)>.12:
				return true
	return false


func _bake() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("远景树冠需要图形设备")
		quit(2)
		return
	var terrain := Terrain.new()
	var library := terrain._load_tree_assets()
	if library.size()>N*N or library.is_empty():
		push_error("树形库大小异常")
		quit(1)
		return
	var stage := SubViewport.new()
	stage.size = Vector2i.ONE*N*SIDE
	stage.own_world_3d = true
	stage.transparent_bg = true
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(stage)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(N)
	cam.position = Vector3(N*.5,-N*.5,4.)
	cam.far = 12.
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color(0.,0.,0.,0.)
	cam.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	stage.add_child(cam)
	cam.current = true
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = CAPTURE
	mat.shader = shader
	mat.set_shader_parameter("atlas",Terrain.tree_texture())
	mat.set_shader_parameter("grid",float(N))
	var nodes: Array[MeshInstance3D] = []
	var forms := {}
	for i in library.size():
		var asset: Dictionary = library[i]
		var n := MeshInstance3D.new()
		n.mesh = asset.lods[0]
		n.material_override = mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stage.add_child(n)
		n.set_instance_shader_parameter("kind",int(asset.species))
		var bounds := n.mesh.get_aabb()
		var y := bounds.get_center().y
		var radius := .01
		for p: Vector3 in n.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			radius = maxf(radius,p.distance_to(Vector3.UP*y))
		forms[asset.base] = Vector3(i*ANGLES.size(),y,radius*1.075)
		n.set_instance_shader_parameter("slot",Vector4(i%N+.5,floorf(float(i)/N)+.5,y,.5/forms[asset.base].z))
		nodes.append(n)
	var err := await _hemisphere(stage,nodes,mat)
	if err!=OK:
		push_error("树冠遮挡未能取景 "+error_string(err))
		quit(1)
		return
	var views: Array[Image] = []
	var normals: Array[Image] = []
	views.resize(nodes.size()*ANGLES.size())
	normals.resize(views.size())
	var filled := 0
	for j in ANGLES.size():
		var angle: Vector2 = ANGLES[j]
		var orientation := Basis(Vector3.RIGHT,deg_to_rad(angle.y))*Basis(Vector3.UP,-deg_to_rad(angle.x))
		# 世界 Y 向上。烘焙时把树顶向相机转动，后两层分别供俯瞰和鸟瞰使用。
		mat.set_shader_parameter("pass_id",1)
		var sheet := await _render(stage,nodes,orientation)
		mat.set_shader_parameter("pass_id",2)
		var surface := await _render(stage,nodes,orientation)
		for i in nodes.size():
			if not _valid_surface(surface,i):
				push_error("树冠方向图异常，已保留旧资源。树形 %d，视角 %d" % [i,j])
				stage.free()
				terrain.free()
				quit(1)
				return
			var frame := _frame(sheet,i,false)
			var used := frame.get_used_rect()
			if used.size.x>4 and used.size.y>4 and not used.has_point(Vector2i.ZERO):
				filled += 1
			views[i*ANGLES.size()+j] = frame
			normals[i*ANGLES.size()+j] = _frame(surface,i,true)
		print("[树冠] 取景 ",j+1," 有效 ",filled)
	if filled!=views.size():
		push_error("远树取景缺失")
		quit(1)
		return
	var array := Texture2DArray.new()
	var relief := Texture2DArray.new()
	err = array.create_from_images(views)
	if err==OK:
		err = relief.create_from_images(normals)
	if err==OK:
		array.set_meta(&"forms",forms)
		array.set_meta(&"relief",relief)
		err = ResourceSaver.save(array,DEST,ResourceSaver.FLAG_COMPRESS)
	stage.free()
	terrain.free()
	print("[树冠] ",views.size()," 层，",error_string(err))
	quit(int(err!=OK))
