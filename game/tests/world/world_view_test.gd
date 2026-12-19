extends SceneTree
## 只使用进程内的地形、相机和临时角色，不需要存档或真实时间等待。
const SkyScene := preload("res://scripts/world/world_sky.gd")
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Travel := preload("res://scripts/world/world_travel.gd")
const Hud := preload("res://scripts/ui/hud/world_hud.gd")
const Calendar := preload("res://scripts/ui/common/world_calendar.gd")
const Clock := preload("res://scripts/world/world_time.gd")
var _failed := 0
var _count := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_count += 1
	if not ok:
		_failed += 1
		print("[世界显示] FAIL ", label)


func _run() -> void:
	var ground := Terrain.new()
	root.add_child(ground)
	var sky := SkyScene.new()
	sky.setup({})
	root.add_child(sky)
	var camera := Camera3D.new()
	root.add_child(camera)
	sky.configure_camera(camera, true, ["--no-autoexp"])
	camera.position = Vector3(37, 4000, 24)
	sky.follow_camera(camera, ground)
	_check(camera.attributes == null and camera.near == 0.5 and camera.far == 100000.0, "相机参数")
	_check(sky._star_dome.global_position == camera.global_position, "天空跟随相机")
	_check(is_equal_approx(sky._star_dome.mesh.radius, camera.far * 0.95), "星空在远裁剪面内")
	sky.update_sun(0)
	var night := sky.environment.fog_light_color
	_check(not sky._sun.shadow_enabled and sky._star_mat.get_shader_parameter("night") == 1.0, "午夜星空")
	SkyScene.apply_exposure(camera, true, [])
	var attr := camera.attributes as CameraAttributesPractical
	_check(attr != null and attr.auto_exposure_enabled and attr.auto_exposure_scale == 0.5, "开启自动曝光")
	SkyScene.apply_exposure(camera, false, [])
	_check(camera.attributes == null, "关闭自动曝光")
	_check(SkyScene.below_surface(Vector3(5, 30, 98), 95), "河床内低于水面")
	_check(not SkyScene.below_surface(Vector3(500, 30, 98), 95), "岸外低地不套用附近河流的雾")
	_check(not SkyScene.below_surface(Vector3(5, 30, 98), 101), "水面上方保持陆地视效")
	sky.update_sun(720)
	_check(sky._sun.shadow_enabled and sky._star_mat.get_shader_parameter("night") == 0.0, "正午太阳")
	_check(sky.environment.fog_light_color != night, "雾随日照变化")
	sky.set_underwater(true)
	var underwater := sky.environment.fog_light_color
	sky.update_sun(0)
	_check(sky.environment.fog_light_color == underwater and is_equal_approx(sky.environment.fog_density, 0.012), "水下保留雾色")
	sky.set_underwater(false)
	_check(sky.environment.fog_light_color == night and is_equal_approx(sky.environment.tonemap_exposure, 0.46), "出水立即还原当前时辰")
	_check(Calendar.clock_text(Clock.START) == "公元前 209 年 正月初一 · 辰时", "开局时辰")
	_check(Calendar.clock_text(Clock.YEAR) == "公元前 208 年 正月初一 · 子时", "跨年")
	var hud := Hud.new()
	root.add_child(hud)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	hud.build(layer, func(): return 0.0)
	var hero := Node3D.new()
	root.add_child(hero)
	hud.bind(hero, ground, null, null)
	ground.center_lon = 179.999
	ground.center_lat = 0.0
	var town := {"lon": -179.999, "lat": 0.0}
	var east := hud.city_offset(town)
	_check(east.x > 220 and east.x < 225, "经度边界取近路")
	hero.position.x = 300
	_check(hud.city_offset(town).x < 0, "越过地点后罗盘换向")
	hud.refresh_minimap()
	_check(hud.minimap_position == Vector2(300, 0), "小地图跟随玩家")
	_check(Hud.heading_degrees(-PI * 0.5) == 90.0, "相机朝东")
	hud.set_region({"name": "咸阳", "country": "秦", "parent": "内史"})
	hud.show_guide(true, "交谈", false, true)
	_check(not hud.city_hint.visible and hud.region_name == "咸阳 · 秦 · 内史", "城务展开时保留区域名，收起提示")
	var start := Vector2(108.81, 34.33)
	var short_trip := Travel.new(start, start, 70, false)
	_check(short_trip.error.is_empty() and short_trip.days == 0.5, "短程半日起算")
	_check(Travel.new(start, start, 0, false).overloaded, "超载拦截")
	_check(not Travel.new(start, Vector2.INF, 70, true).error.is_empty(), "无效目标拦截")
	_check(not Travel.new(start, Vector2(-150, 0), 70, false).error.is_empty(), "自由标记海面拦截")
	_check(Travel.daily_speed({"--cart": true}, null, false, false) == 22, "辎重速度")
	_check(Travel.daily_speed({}, null, false, true) == 30 and Travel.daily_speed({}, null, false, false) == 70, "行军档位")
	_check(not Travel.new(start, Vector2(100, 90), 70, false).error.is_empty(), "舆图边界")
	print("[世界显示] 核对 %d 项，失败 %d" % [_count, _failed])
	quit(int(_failed > 0))
