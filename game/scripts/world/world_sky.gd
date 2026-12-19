extends WorldEnvironment
## 世界的天空、日照与水下视效。世界时钟只由主场景推进。
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const WorldTime := preload("res://scripts/world/world_time.gd")
var _flags: Dictionary
var _surface_fog := Color(0.50, 0.60, 0.76)
var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial = null
var _star_dome: MeshInstance3D = null
var _star_mat: ShaderMaterial = null
var _was_underwater := false
const SURFACE_DENSITY := 0.000052
const SURFACE_EXPOSURE := 0.46


func setup(flags: Dictionary) -> void:
	_flags = flags
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.16, 0.34, 0.66)
	psm.sky_horizon_color = Color(0.45, 0.58, 0.78)
	psm.sky_curve = 0.12
	psm.sun_angle_max = 12.0
	psm.sun_curve = 0.08
	# 天空的地面半球要和地平线雾色接近，否则地平线处会出现一道硬灰带
	psm.ground_bottom_color = Color(0.52, 0.58, 0.62)
	psm.ground_horizon_color = Color(0.72, 0.77, 0.84)
	sky.sky_material = psm
	_sky_mat = psm
	env.sky = sky
	# 环境光兜底：天光之外再给一层冷色半球光，避免背光坡/阴影面在黄昏时发黑
	env.ambient_light_sky_contribution = 0.75
	env.ambient_light_color = Color(0.70, 0.75, 0.82)
	env.ambient_light_energy = 0.32
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = not (_flags.has("--no-fog") or _flags.has("--dbgnofog"))
	env.fog_light_color = Color(0.50, 0.60, 0.76)
	env.fog_density = SURFACE_DENSITY   # 近处清澈，远山随视距淡入同一片天色。
	env.fog_aerial_perspective = 0.83
	env.fog_sky_affect = 0.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = SURFACE_EXPOSURE
	if _flags.has("--no-fog"):
		print("[诊断] 雾已关闭")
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

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -128.0, 0.0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	# T27 第 2 件：阴影距离 620 → 120 m（视觉影响最小的一刀）。
	# 城内构件 >150 m 已是 LOD1 且不投影，所以 120 m 之外本来就只有地形/树的影子；
	# 4 级 split 全落在 120 m 内，近景阴影反而更细腻。
	sun.directional_shadow_max_distance = 120.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.shadow_bias = 0.07
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.2
	sun.shadow_opacity = 0.88
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_split_1 = 0.10
	sun.directional_shadow_split_2 = 0.22
	sun.directional_shadow_split_3 = 0.48
	add_child(sun)
	_sun = sun
	print("[世界] 天空 + 太阳已建")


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
		ca.auto_exposure_speed = 0.5
		camera.attributes = ca
		print("[显示] 自动曝光 ON（ISO %.0f..%.0f，scale %.2f，mul %.2f，speed 0.5）"
				% [ev_min, ev_max, ev_scale, ev_mult])


func follow_camera(camera: Camera3D, terrain: Node3D) -> void:
	if camera == null or terrain == null:
		return
	var pos := camera.global_position
	var local := pos - terrain.global_position
	var ll: Vector2 = terrain.lonlat_of(local.x, local.z)
	set_underwater(below_surface(Rivers.profile(ll.x, ll.y), local.y))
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
	environment.fog_density = 0.012 if submerged else SURFACE_DENSITY
	environment.fog_light_color = Color(0.05, 0.16, 0.24) if submerged else _surface_fog
	environment.tonemap_exposure = 0.40 if submerged else SURFACE_EXPOSURE


## 太阳按时辰走：6:00 东升，18:00 西落，夜里只剩一点冷光
func update_sun(clock_min: float) -> void:
	if _sun == null:
		return
	var hour := fmod(maxf(clock_min, 0.0), WorldTime.DAY) / 60.0
	var t := clampf((hour - 6.0) / 12.0, 0.0, 1.0)
	var elev := sin(t * PI) * 68.0
	var az := -90.0 + t * 180.0
	_sun.rotation_degrees = Vector3(-maxf(elev, 2.0), az, 0.0)
	var day := clampf(elev / 20.0, 0.0, 1.0)
	_sun.light_energy = lerpf(0.05, 2.4, day)
	_sun.light_color = Color(1.0, 0.96, 0.88).lerp(Color(0.55, 0.62, 0.85), 1.0 - day)
	_sun.shadow_enabled = day > 0.05
	# 天空/环境光/雾跟着太阳走：白天亮、黄昏偏橙、夜里深蓝且暗
	var lt := clampf(elev / 26.0, 0.0, 1.0)          # 0=夜 1=白天
	var dusk := clampf(1.0 - absf(elev - 8.0) / 10.0, 0.0, 1.0)  # 日出日落附近
	if _sky_mat != null:
		var top := Color(0.19, 0.37, 0.68).lerp(Color(0.02, 0.03, 0.08), 1.0 - lt)
		var hor := Color(0.62, 0.74, 0.86).lerp(Color(0.06, 0.07, 0.12), 1.0 - lt)
		hor = hor.lerp(Color(0.62, 0.36, 0.24), dusk * 0.55)
		# 地平线往远山 haze 色靠，避免地形 haze 与天空之间出现一条白带
		hor = hor.lerp(Color(0.50, 0.60, 0.76), 0.55 * lt)
		_sky_mat.sky_top_color = top
		_sky_mat.sky_horizon_color = Color(1, 0, 0) if _flags.has("--dbgskyred") else hor
		_sky_mat.ground_horizon_color = hor.lerp(Color(0.10, 0.09, 0.08), 0.35)
		_sky_mat.ground_bottom_color = Color(0.24, 0.22, 0.18).lerp(Color(0.02, 0.02, 0.03), 1.0 - lt)
	if _star_mat != null:
		_star_mat.set_shader_parameter("night", 1.0 - lt)
		_star_mat.set_shader_parameter("moon_glow", clampf((1.0 - lt) * 1.2, 0.0, 1.0))
	if environment != null:
		environment.ambient_light_energy = lerpf(0.22, 1.25, lt)
		_surface_fog = Color(0.76, 0.80, 0.86).lerp(Color(0.05, 0.07, 0.12), 1.0 - lt)
		if not _was_underwater:
			environment.fog_light_color = _surface_fog
