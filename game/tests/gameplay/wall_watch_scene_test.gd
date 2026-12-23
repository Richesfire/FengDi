extends "res://tests/gameplay/campaign_scene_test.gd"
## 四门实测。用当前驻军名册控制人数，并检查换区后旧岗哨不会留在原地。
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 100000
	while Time.get_ticks_msec() < deadline and (_world.boot_layer != null or _world.journey == null or not _world.recruit_dialog.visible):
		await process_frame
	if not check(_world.journey != null and not _world._save_read_only and _world.recruit_dialog.visible, "启动并接入主场景"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	await _click("Origin2",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await _frames(12)
	var street := _world.recruit_street
	var city := street.place
	var watch := street.watch
	if not check(city.id=="xianyang" and _game.war.garrisons.has(city.id) and watch.actors.is_empty(),"城心没有远程活动的巡兵"):
		quit(1)
		return
	var g: Dictionary = _game.war.garrisons[city.id]
	var saved := int(g.men)
	var camera := Camera3D.new()
	_world.add_child(camera)
	camera.fov = 53.
	camera.far = 6400.
	if _shots!="":
		for layer in [_world.ui_layer,_hero.get_node("PlayerHUD"),_world.get_node("UI"),_ctl.town_menu]:
			layer.hide()
	for normal: Vector3 in [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]:
		var foot: Vector3 = city.center+normal*(city.half-25.)
		_hero.global_position = Vector3(foot.x,_world._street_ground(foot.x,foot.z)+.15,foot.z)
		_hero.velocity = Vector3.ZERO
		_world._refresh_region(true)
		await create_timer(.65).timeout
		if not check(not watch.actors.is_empty() and watch.actors.size()<=_game.parties._available_guards(city.id),"城门两侧确有当值卫兵 "+str(normal)):
			continue
		_walls(city,normal)
		var patrol: Dictionary = watch.actors.values()[0]
		var now: Vector3 = patrol.actor.global_position
		for row: Dictionary in watch.actors.values():
			var at: Vector3 = row.actor.global_position
			check(absf(at.y-city.wall_top-.025)<.025 and absf((at-city.center).dot(normal)-(city.half-1.65))<.04,"站在步道上，没有悬空或进入门洞")
			check(row.actor._animation.current_animation in ["walk","run","idle"],"沿城墙行走或转身值守")
		if normal==Vector3.BACK and _shots!="":
			camera.make_current()
			camera.global_position = now+Vector3(-6,2.6,-6)
			camera.look_at(now+Vector3.UP*1.17)
			await _shot("Parapet")
			camera.global_position = Vector3(city.center.x+23.,city.wall_top+12.,city.center.z+city.half-65.)
			camera.look_at(Vector3(city.center.x,city.wall_top,city.center.z+city.half))
			await _shot("Gate")
			camera.global_position = Vector3(city.center.x-30.,city.wall_top+1.8,city.center.z+city.half+78.)
			camera.look_at(Vector3(city.center.x,city.wall_top-.9,city.center.z+city.half+10.))
			await _shot("Entrance")
			camera.global_position = Vector3(city.center.x+19.,city.wall_top+4.,city.center.z+city.half-37.)
			camera.look_at(Vector3(city.center.x+38.,city.wall_top-3.5,city.center.z+city.half-15.))
			await _shot("Ramp")
			_hero.camera_3d.make_current()
		await create_timer(2.85).timeout
		check(patrol.actor.global_position.distance_to(now)>.23,"城防巡行实际移动")
		if normal==Vector3.BACK:
			g.men = 0
			await create_timer(.5).timeout
			check(watch.actors.is_empty() and watch.available==0,"驻军枯竭不能复制巡兵")
			g.men = saved
			await create_timer(.5).timeout
			check(not watch.actors.is_empty() and g.men==saved,"恢复驻军按余量值守，名册不增减")
	await _ascend(city)
	_hero.global_position = city.center+Vector3.UP*.3
	_world._refresh_region(true)
	await _frames(12)
	check(watch.actors.is_empty() and g.men==saved,"离开城墙释放近景")
	print("[城防巡行] 核对 ",_checks," 项，失败 ",_errors)
	print("[城防巡行] ","PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _walls(city: Dictionary, normal: Vector3) -> void:
	const Wall := preload("res://scripts/settlements/ramparts.gd")
	var side := Vector3(normal.z,0.,-normal.x)
	var scale: float = city.wall_scale
	var gate: Vector3 = city.center+normal*city.half
	var space := _hero.get_world_3d().direct_space_state
	for height: float in [.85,3.45]:
		var line := gate+Vector3.UP*height
		var through := PhysicsRayQueryParameters3D.create(line-normal*9.,line+normal*9.,1)
		check(space.intersect_ray(through).is_empty(),"门洞从步行到骑乘高度都可穿过")
	var spare: float = city.half-Wall.GATE_HALF*scale
	var span := spare/ceilf(spare/(16.*scale))
	for sign_: float in [-1.,1.]:
		var outwork := gate+side*(Wall.GATE_HALF*scale+span*2.5)*sign_+Vector3.UP*1.4
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(outwork+normal*16.,outwork,1))
		check(not hit.is_empty() and (Vector3(hit.position)-outwork).dot(normal)>10.8*scale,"外侧马面有随街区载入的碰撞")
		var edge := gate+side*Wall.RAMP_OFFSET*sign_-normal*(Wall.WALL_EDGE*scale+Wall.RAMP_RUN*.49)+Vector3.UP*1.2
		var shoulder := space.intersect_ray(PhysicsRayQueryParameters3D.create(edge+side*6.,edge,1))
		check(not shoulder.is_empty() and absf((Vector3(shoulder.position)-edge).dot(side)-3.86)<.10,"马道两侧封闭，不能走进坡身")


## 除了核对生成位置，也实际交给角色移动、碰撞和落地逻辑走一次全程。
func _walk_to(heading: float, axis: Vector3, finish: float, seconds: int) -> void:
	_hero.cam_yaw = heading
	_hero.cam_pitch = -.19
	_hero.camera_pivot.rotation = Vector3(_hero.cam_pitch,heading,0.)
	await physics_frame
	await physics_frame
	Input.action_press("move_forward")
	# 实窗按显示器刷新率设置物理步频，同样长度的路应按秒给时限。
	for step in seconds*Engine.physics_ticks_per_second:
		await physics_frame
		if _hero.global_position.dot(axis)>=finish:
			break
	Input.action_release("move_forward")
	for step in 8:
		await physics_frame


func _ascend(city: Dictionary) -> void:
	const Wall := preload("res://scripts/settlements/ramparts.gd")
	var axis: float = city.center.z+city.half
	var x: float = city.center.x+Wall.RAMP_OFFSET
	var z: float = axis-Wall.WALL_EDGE*city.wall_scale-Wall.RAMP_RUN-2.5
	var y := _world._street_ground(x,z)
	var lane: float = axis-Wall.WALK_INSET*minf(1.,city.wall_scale)
	_hero.global_position = Vector3(x,y+.15,z)
	_hero.velocity = Vector3.ZERO
	_world._refresh_region(true)
	await create_timer(.64).timeout
	check(_hero.is_on_floor() and absf(_hero.global_position.y-y)<.22,"由马道底部平地起步")
	await _walk_to(PI,Vector3.BACK,lane,18)
	var at := _hero.global_position
	print("[登城] 平地 ",Vector3(x,y,z)," → 坡顶 ",at," 预期 ",Vector3(x,city.wall_top,lane))
	if not check(_hero.is_on_floor() and absf(at.y-city.wall_top)<.10 and absf(at.z-lane)<.24,"不跳跃从地面沿马道走上巡道"):
		return
	await _shot("WalkTop")
	await _walk_to(-PI*.5,Vector3.RIGHT,x+14.,8)
	at = _hero.global_position
	check(_hero.is_on_floor() and absf(at.y-city.wall_top)<.10 and absf(at.z-lane)<.27 and at.x>=x+13.95,"沿墙顶跨过步道接缝")
	await _walk_to(PI*.5,Vector3.LEFT,-x,8)
	check(_hero.is_on_floor() and absf(_hero.global_position.x-x)<.24,"折返回马道入口")
	await _walk_to(0.,Vector3.FORWARD,-z,18)
	at = _hero.global_position
	print("[下城] 平地 ",at)
	check(_hero.is_on_floor() and absf(at.y-y)<.25 and absf(at.z-z)<.24,"从马道走回原地，没有卡在上沿")
