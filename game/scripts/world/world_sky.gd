extends WorldEnvironment
## 世界的天空、日照与水下视效。世界时钟只由主场景推进。
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const WorldTime := preload("res://scripts/world/world_time.gd")
var _flags: Dictionary
var _surface_fog := Color(0.50, 0.60, 0.76)
var _sun: DirectionalLight3D
var _sky_mat: ShaderMaterial
const WEATHER := preload("res://assets/weather/weather.res")
const DENSITY := preload("res://assets/weather/cumulus.res")
static var _vapor: ImageTexture3D
var _sky_position := Vector2.ZERO
var _origin := Vector2(INF,INF)
var _wind := Vector2.ZERO
var _surface_light := 1.0
var _sun_power := 1.0
var _lamplight := 0.
var _twilight := 1.0
var _quality := 1
var _latitude := 36.
var _humidity := .64
var _depth_band := 0
var _star_dome: MeshInstance3D = null
var _star_mat: ShaderMaterial = null
var _was_underwater := false
const SURFACE_DENSITY := 0.000105
const SURFACE_EXPOSURE := 0.46


static func _cloud_volume() -> ImageTexture3D:
	if _vapor != null:
		return _vapor
	var stack: Image = DENSITY
	var size := stack.get_width()
	var slices: Array[Image] = []
	for i in size:
		slices.append(stack.get_region(Rect2i(0,i*size,size,size)))
	_vapor = ImageTexture3D.new()
	var err := _vapor.create(Image.FORMAT_R8,size,size,size,false,slices)
	if err != OK:
		push_error("云体贴图建立失败 %s" % error_string(err))
	return _vapor


func setup(flags: Dictionary) -> void:
	_flags = flags
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = preload("res://shaders/atmosphere.gdshader")
	_sky_mat.set_shader_parameter("weather",WEATHER)
	_sky_mat.set_shader_parameter("vapor",_cloud_volume())
	_sky_mat.set_shader_parameter("red_horizon",_flags.has("--dbgskyred"))
	sky.sky_material = _sky_mat
	env.sky = sky
	# 天光带入背光面的环境色，低半球保留一层地面反照。
	env.ambient_light_sky_contribution = .74
	env.ambient_light_color = Color(.72,.75,.79)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = not (_flags.has("--no-fog") or _flags.has("--dbgnofog"))
	env.fog_density = SURFACE_DENSITY
	env.fog_aerial_perspective = .82
	env.fog_sky_affect = 0.
	env.fog_sun_scatter = .10
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = SURFACE_EXPOSURE
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_intensity = .30
	env.glow_strength = .79
	env.glow_hdr_threshold = 1.18
	env.glow_hdr_scale = .78
	env.ssao_radius = .85
	env.ssao_intensity = 1.55
	env.ssao_power = 1.38
	env.ssao_detail = .42
	env.ssao_horizon = .061
	env.ssao_light_affect = .12
	env.ssao_sharpness = .94
	environment = env

	# ---- 星空穹顶（跟着相机走，白天 night=0 自动隐藏）----
	_star_dome = MeshInstance3D.new()
	var dome := SphereMesh.new()
	# 星空半径保持在相机远裁剪面以内。
	dome.radius = 95000.0
	dome.height = 190000.0
	dome.radial_segments = 32
	dome.rings = 16
	_star_dome.mesh = dome
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/star_sky.gdshader")
	sm.render_priority = -128      # 最先画（深度测试已恢复，遮挡交给深度缓冲）
	_star_mat = sm
	_star_dome.material_override = sm
	_star_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star_dome.extra_cull_margin = 16384.0
	add_child(_star_dome)
	if _flags.has("--dbgnodome"):
		_star_dome.visible = false
		print("[诊断] 星空穹顶已隐藏")

	_star_mat.set_shader_parameter("weather",WEATHER)
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.shadow_bias = .051
	_sun.shadow_normal_bias = .78
	_sun.shadow_blur = 1.28
	_sun.shadow_opacity = .93
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_split_2 = .205
	_sun.directional_shadow_split_3 = .47
	add_child(_sun)
	set_quality(1)
	update_sun(WorldTime.START)
	print("[世界] 天空 + 太阳已建")


## 只调世界的渲染成本，不改地形网格、碰撞或行军视距。
func set_quality(level: int) -> void:
	_quality = clampi(level,0,2)
	if _flags.has("--light-sky"):
		_quality = 0
	RenderingServer.global_shader_parameter_set(&"fd_detail",_quality)
	environment.ssao_enabled = _quality > 0
	environment.glow_enabled = _quality>0 and _lamplight>.01 and not _was_underwater
	_sky_mat.set_shader_parameter("simple_clouds",_quality == 0)
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if _quality == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_split_1 = .173 if _quality == 0 else .081
	_sun.directional_shadow_max_distance = [110.,160.,240.][_quality]
	_sun.light_angular_distance = .45 if _quality >= 2 else 0.0


func configure_camera(camera: Camera3D, automatic: bool, args: PackedStringArray) -> void:
	if camera == null:
		return
	camera.near = 0.5
	camera.far = 100000.0
	apply_exposure(camera, automatic, args)


## 开局与设置页共用参数。命令行覆盖只在本次运行生效。
static func apply_exposure(camera: Camera3D, automatic: bool, args: PackedStringArray) -> void:
	if not automatic or args.has("--no-autoexp"):
		camera.attributes = null
		print("[显示] 自动曝光 OFF")
	else:
		var ca := CameraAttributesPractical.new()
		ca.auto_exposure_enabled = true
		# ISO 区间要够宽：亮场景靠高 ISO 压、暗场景靠低 ISO 提。
		# 原来 100..400 只有 2 档，实测高原正午压不下去、黄昏城内 0.077 几乎全黑；
		# 25..3200 下同一场景：高原 0.455→0.409、黄昏 0.077→0.263。
		# 注意这个实现对 ISO 的用法和相机相反：**调高 max 是变暗**（实测 175 → 更亮 0.676）。
		var ev_min := 25.0
		var ev_max := 3200.0
		var ev_scale := 0.5     # auto_exposure_scale：越小越暗；0.5 定标到高原平均亮度 0.467
		var ev_mult := 1.0      # exposure_multiplier：线性增益，1 = 不变
		for a in args:
			if str(a).begins_with("--exp="):
				var pp2 := str(a).substr(6).split(",")
				if pp2.size() == 2:
					ev_min = float(pp2[0])
					ev_max = float(pp2[1])
			elif str(a).begins_with("--expscale="):
				ev_scale = float(str(a).substr(11))
			elif str(a).begins_with("--expmul="):
				ev_mult = float(str(a).substr(9))
		ca.auto_exposure_min_sensitivity = ev_min
		ca.auto_exposure_max_sensitivity = ev_max
		ca.auto_exposure_scale = ev_scale
		ca.exposure_multiplier = ev_mult
		ca.auto_exposure_speed = 1.45
		camera.attributes = ca
		print("[显示] 自动曝光 ON（ISO %.0f..%.0f，scale %.2f，mul %.2f，speed 1.45）"
				% [ev_min, ev_max, ev_scale, ev_mult])


func follow_camera(camera: Camera3D, terrain: Node3D) -> void:
	if camera == null or terrain == null:
		return
	var pos := camera.global_position
	var local := pos - terrain.global_position
	var ll: Vector2 = terrain.lonlat_of(local.x, local.z)
	var profile := Rivers.profile(ll.x,ll.y)
	var at_sea: bool = local.y < 0. and terrain.is_sea(ll.x,ll.y)
	var in_river := below_surface(profile,local.y)
	set_underwater(at_sea or in_river)
	terrain.visual_detail = _quality
	terrain.street_lamps.illuminate(terrain,local,_quality,0. if _was_underwater else _lamplight,
			camera.get_process_delta_time())
	if _was_underwater:
		var depth := (profile.z if in_river else 0.)-local.y
		var step := clampi(roundi(depth*8.),0,96)
		if _depth_band != step:
			_depth_band = step
			var water := smoothstep(0.,4.,step*.125)
			environment.fog_density = lerpf(.043,.123,water)
			environment.tonemap_exposure = lerpf(.36,.275,water)
			_apply_lighting()
	# 风场以地理坐标锚定，长距离观察或切换地图时不会把同一片云锁在屏幕上。
	var ground_xz := Vector2(local.x,local.z)
	var region := Vector2(terrain.center_lon,terrain.center_lat)
	if region != _origin:
		_origin = region
		_latitude = region.y
		_humidity = clampf(terrain.TG.moist_at(region.x,region.y)*1.12,.08,.95)
		_sky_mat.set_shader_parameter("humidity",_humidity)
		_sky_position = ground_xz
		_move_clouds()
	elif _sky_position.distance_squared_to(ground_xz)>2.25:
		_sky_position = ground_xz
		_move_clouds()
	_star_dome.global_position = pos
	var radius := camera.far * 0.95
	var sphere := _star_dome.mesh as SphereMesh
	if absf(sphere.radius - radius) > 1.0:
		sphere.radius = radius
		sphere.height = radius * 2.0


## profile 返回离河心的距离、半宽、水位。附近有河不代表相机位于河道内。
static func below_surface(profile: Vector3, height: float) -> bool:
	return profile.z > -900.0 and profile.y > 0.0 and height < profile.z \
			and profile.x <= Rivers.render_half(profile.y)


func set_underwater(submerged: bool) -> void:
	if submerged == _was_underwater:
		return
	_was_underwater = submerged
	_depth_band = -1
	environment.fog_density = .012 if submerged else SURFACE_DENSITY
	environment.fog_aerial_perspective = .0 if submerged else .82
	environment.fog_sun_scatter = .0 if submerged else .10
	environment.tonemap_exposure = .34 if submerged else SURFACE_EXPOSURE
	_apply_lighting()


func _apply_lighting() -> void:
	environment.glow_enabled = _quality>0 and _lamplight>.01 and not _was_underwater
	environment.fog_light_color = Color(.115,.245,.253) if _was_underwater else _surface_fog
	var tint := environment.fog_light_color.srgb_to_linear()
	var density := environment.fog_density if environment.fog_enabled else 0.
	RenderingServer.global_shader_parameter_set(&"fd_haze",Vector4(tint.r,tint.g,tint.b,density))
	var attenuation := smoothstep(0.,10.,float(_depth_band)*.125)
	environment.ambient_light_energy = _surface_light * (lerpf(.48,.19,attenuation) if _was_underwater else 1.)
	_sun.light_energy = _sun_power * (lerpf(.46,.11,attenuation) if _was_underwater else 1.)
	_star_dome.visible = not _was_underwater and not _flags.has("--dbgnodome") and _twilight < .999


func _move_clouds() -> void:
	var anchor := _origin if _origin.is_finite() else Vector2.ZERO
	var offset := Vector2(fposmod(anchor.x*90.,31.),fposmod(-anchor.y*110.54,31.)) + _wind
	RenderingServer.global_shader_parameter_set(&"fd_cloud_origin",offset)
	var drift := offset + _sky_position*.001
	_sky_mat.set_shader_parameter("drift",drift)
	_star_mat.set_shader_parameter("drift",drift)


## +X 为东，-Z 为北。太阳连续越过地平线，余晖在日落后约半个时辰内消退。
func update_sun(clock_min: float) -> void:
	if _sun == null:
		return
	var hour := fposmod(clock_min,WorldTime.DAY) / 60.0
	var t := (hour - 6.0)/12.0
	var elev := sin(t*PI) * clampf(88.0-absf(_latitude)*.61,22.,84.)
	var az := 90.0-clampf(t,0.,1.)*180.0
	if _latitude < 0.:
		az = 180.0-az
	var angle := Vector3(-deg_to_rad(elev),deg_to_rad(az),0.)
	var sun_dir := Basis.from_euler(angle).z
	var day := smoothstep(-6.,18.,elev)
	_lamplight = 1.-smoothstep(.12,.75,day)
	var warm := 1.-smoothstep(2.,31.,elev)
	var lit := smoothstep(-1.8,12.,elev)
	_twilight = smoothstep(-10.,0.,elev)
	var sun_state := Vector4(sun_dir.x,sun_dir.y,sun_dir.z,day)
	RenderingServer.global_shader_parameter_set(&"fd_sun",sun_state)
	_sky_mat.set_shader_parameter("solar",sun_state)
	# 位移按公里计算。周期回绕要在转成单精度矢量前完成。
	_wind = Vector2(fposmod(-clock_min*.018,31.),fposmod(clock_min*.006,31.))
	_move_clouds()
	# 太阳完全落下才切换到月光，切向时方向光恰好熄灭。
	var moon := 1.-smoothstep(-10.,.1,elev)
	_sun.rotation = angle if elev > .1 else Vector3(deg_to_rad(-29.),deg_to_rad(160.),0.)
	_sun.shadow_enabled = elev > .6
	_sun_power = .255*moon + smoothstep(.1,3.5,elev)*(2.55*lit+.18*day)
	_sun.light_color = Color(.63,.76,1.).lerp(Color(1.,.971,.91).lerp(Color(1.,.653,.374),warm),smoothstep(.1,3.5,elev))
	_surface_light = lerpf(.92,1.22,day)
	environment.ambient_light_color = Color(.43,.545,.735).lerp(Color(.71,.76,.82),day)
	_surface_fog = Color(.187,.245,.345).lerp(Color(.79,.857,.92),day)
	_surface_fog = _surface_fog.lerp(Color(.93,.655,.464),warm*_twilight*.58)
	_star_mat.set_shader_parameter("night",1.-_twilight)
	_apply_lighting()
