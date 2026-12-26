extends SceneTree
## 只使用进程内的地形、相机和临时角色，不需要存档或真实时间等待。
const SkyScene := preload("res://scripts/world/world_sky.gd")
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Travel := preload("res://scripts/world/world_travel.gd")
const Hud := preload("res://scripts/ui/hud/world_hud.gd")
const Calendar := preload("res://scripts/ui/common/world_calendar.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Relief := preload("res://scripts/ui/hud/minimap_relief.gd")
var _failed := 0
var _count := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_count += 1
	if not ok:
		_failed += 1
		print("[世界显示] FAIL ", label)


func _check_relief(ground: Terrain, pitch: float) -> void:
	ground.center_lon = 108.6218
	ground.center_lat = 33.9733
	var map := Relief.new()
	var cell := Vector2i(-73,71)
	map.build(ground,cell,pitch,true)
	for step: Vector2i in [Vector2i.RIGHT,Vector2i(-1,-1),Vector2i.DOWN,Vector2i(3,-2),
			Vector2i(-5,6),Vector2i(70,0),Vector2i(-109,-210),Vector2i.ZERO]:
		cell += step
		var updated := map.build(ground,cell,pitch,false)
		var whole := Relief.new().build(ground,cell,pitch,true)
		var n := Relief.SAMPLES
		var reused := maxi(0,n-absi(step.x))*maxi(0,n-absi(step.y))
		_check(map.last_samples==n*n-reused,"移动 %s 只取新地形" % step)
		_check(updated.get_data()==whole.get_data(),"移动 %s 与完整重绘逐像素一致" % step)
	ground.center_lon = 121.409912
	ground.center_lat = 37.621393
	var reloaded := map.build(ground,cell,pitch,true)
	_check(map.last_samples==Relief.SAMPLES*Relief.SAMPLES and
			reloaded.get_data()==Relief.new().build(ground,cell,pitch,true).get_data(),"换地区不沿用原高程")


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
	var facing := [0.0]
	hud.build(layer, func(): return facing[0])
	_check(Hud.enemy_radius(10)>Hud.enemy_radius(200) and Hud.enemy_radius(200)>Hud.enemy_radius(1600),"敌军圆点随接近放大")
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
	var mini := hud.hud_minimap
	var original := mini._origin
	var sample := mini._sample_center
	for fps in [30,60,120]:
		facing[0] = PI-.012
		hud.update_heading(false,false,true)
		var moved := 0
		for i in 18:
			var last := mini._yaw
			facing[0] = wrapf(facing[0]+.002,-PI,PI)
			hud.update_heading(false,false)
			mini._process(1./fps)
			var turned := angle_difference(last,mini._yaw)
			if turned>0 and turned<.003:
				moved += 1
		_check(moved==18,"慢转跨过正负 π 仍逐帧跟随 %d" % fps)
		for i in fps/2:
			mini._process(1./fps)
		_check(absf(angle_difference(mini._yaw,facing[0]))<.00001,"停止转动后无偏角 %d" % fps)
	hero.position.x += .7
	hud.update_heading(false,false)
	var slide: Vector2 = mini._film.get_shader_parameter("scroll")
	_check(slide.x>0 and mini._origin==original and mini._sample_center==sample,"小步移动平移底图，转向不重采地形")
	hero.position.x -= .7
	facing[0] = 0.
	hud.update_heading(false,false,true)
	hud.set_region({"name": "咸阳", "country": "秦", "parent": "内史"})
	_check(hud.region_name == "咸阳 · 秦 · 内史", "轮盘保留区域名")
	var frame := hud.hud_minimap.get_global_rect()
	_check(frame.end.x == root.size.x - 10 and frame.position.y == 10, "小地图贴齐右上角")
	var start := Vector2(108.81, 34.33)
	var short_trip := Travel.new(start, start, 70, false)
	_check(short_trip.error.is_empty() and short_trip.days == 0.5, "短程半日起算")
	_check(Travel.new(start, start, 0, false).overloaded, "超载拦截")
	_check(not Travel.new(start, Vector2.INF, 70, true).error.is_empty(), "无效目标拦截")
	_check(not Travel.new(start, Vector2(-150, 0), 70, false).error.is_empty(), "自由标记海面拦截")
	_check(Travel.daily_speed({"--cart": true}, null, false, false) == 22, "辎重速度")
	_check(Travel.daily_speed({}, null, false, true) == 30 and Travel.daily_speed({}, null, false, false) == 70, "行军档位")
	_check(not Travel.new(start, Vector2(100, 90), 70, false).error.is_empty(), "舆图边界")
	_check_relief(ground,mini._pitch)
	print("[世界显示] 核对 %d 项，失败 %d" % [_count, _failed])
	quit(int(_failed > 0))
