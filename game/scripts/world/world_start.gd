extends RefCounted
## 按顺序装配出生地、角色、军队和交互节点。恢复失败时保持存档只读。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const TileStream := preload("res://scripts/terrain/tile_stream.gd")
const WorldLocation := preload("res://scripts/world/world_location.gd")
const WorldTravel := preload("res://scripts/world/world_travel.gd")
const WorldTime := preload("res://scripts/world/world_time.gd")
const CLOCK_START := WorldTime.START      # 公元前 209 年正月初一辰时
const RecruitStreet := preload("res://scripts/settlements/recruit_street.gd")
const CampaignController := preload("res://scripts/ui/town/campaign_controller.gd")
const FieldColumn := preload("res://scripts/army/field_column.gd")
const GroundItems := preload("res://scripts/items/ground_items.gd")
const FieldDirector := preload("res://scripts/army/field_director.gd")
const CommandMenu := preload("res://scripts/ui/army/command_menu.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")

var world: Node3D


func _init(scene: Node3D) -> void:
	world = scene


func start() -> void:
	_setup_terrain()
	var sv: Dictionary = world._load_game()
	var resume := _restore_origin(sv)
	await _prepare_region()
	_place_player(sv, resume)
	_restore_systems(sv)
	_open_initial_panels()
	world._spawn_horse_beside()
	await _run_probes()
	_finish(sv)


func _setup_terrain() -> void:
	world.terrain = load("res://scripts/terrain/terrain.gd").new()
	TG.preload_river_levels()   # 预加载河道水位（必须在地形构建前）
	world.add_child(world.terrain)

	world._stream_tiles = TileStream.new()
	world.add_child(world._stream_tiles)


func _restore_origin(sv: Dictionary) -> Dictionary:
	var resume := WorldLocation.resume(sv, world.options.center)
	if WorldLocation.valid_origin(sv):
		world.terrain.center_lon = float(sv["lon"])
		world.terrain.center_lat = float(sv["lat"])
		var saved_clock: Variant = sv.get("world_time", {})
		var saved_minute: Variant = sv.get("t", CLOCK_START)
		world.world_time.restore(float(saved_minute) if WorldLocation.valid_number(saved_minute) else CLOCK_START,
				saved_clock if saved_clock is Dictionary else {})
		if not resume.is_empty():
			world.terrain.center_lon = resume.origin.x
			world.terrain.center_lat = resume.origin.y
		print("[存档] 已恢复 %.2f, %.2f" % [world.terrain.center_lon, world.terrain.center_lat])
	else:
		print("[存档] 新游戏")
	if world.options.center.x != INF:
		world.terrain.center_lon = world.options.center.x
		world.terrain.center_lat = world.options.center.y
		print("[调试] 地形中心 -> %.3f, %.3f" % [world.terrain.center_lon, world.terrain.center_lat])
	return resume


func _prepare_region() -> void:
	# 先准备城池、河网和地表材质，再让出生地块同步建立碰撞。
	world.boot_layer.set_progress(0.42)
	world.terrain.prepare_stream_region()
	world.boot_layer.set_message("正在加载出生地……")
	world.boot_layer.set_progress(0.78)
	await world.get_tree().process_frame


func _place_player(sv: Dictionary, resume: Dictionary) -> void:
	world.player = world.get_node_or_null("Player")
	if world.player == null:
		world.player = load("res://action/scenes/player.tscn").instantiate()
		world.add_child(world.player)
	world.player.process_mode = Node.PROCESS_MODE_INHERIT
	world.settings_menu.setup(world.player)
	world.player.set("enable_world_defeat", true)
	world.player.set("world_handles_interact", true)
	if not world.player.is_connected("defeated", world._show_defeat):
		world.player.connect("defeated", world._show_defeat, CONNECT_DEFERRED)
	world._cam = world.get_node_or_null("CameraPivot/Camera3D") as Camera3D
	world.sky.configure_camera(world._cam, world.settings_menu.auto_exposure, world._argv)
	world.cam_pivot = world.get_node_or_null("CameraPivot") as Node3D
	# 相机枢轴的挂接由 player.gd::_ready 负责（这样动作测试场景也生效）
	var sp: Vector3 = WorldTravel.spawn_position(world.terrain) if resume.is_empty() else Vector3(resume.offset.x, 0.0, resume.offset.y)
	world._stream_tiles.setup(world.terrain, world.player, sp)
	sp.y = world._stream_tiles.walk_y(sp.x, sp.z) + 0.2
	world.player.global_position = sp
	world.boot_layer.set_progress(0.98)

	if WorldLocation.valid_number(sv.get("yaw")):
		world.player.rotation.y = float(sv["yaw"])
	if world.options.yaw != INF:
		world.player.rotation.y = world.options.yaw
	if world.options.air > 0.0:
		world.options.air_y = world.player.global_position.y + world.options.air   # 调试悬停目标高度
		# 不能关 physics_process：相机跟随在 _update_cam 里，关了就成了固定机位
		if world.options.pitch > 0.0:
			if world.cam_pivot != null:
				world.cam_pivot.rotation.x = -deg_to_rad(world.options.pitch)
			world._soul_pitch = -deg_to_rad(world.options.pitch)
	if world.options.hour >= 0.0 and world.options.fresh:
		world.world_time.restore(world.options.hour * 60.0, {})


func _restore_systems(sv: Dictionary) -> void:
	# 人物年龄和生死以刚恢复的时钟为准。资料不全时不允许空队伍覆盖原档。
	if not _restore_armies(sv):
		world._save_read_only = true
		push_warning("兵种表或军队记录无法恢复，本次不覆盖存档。")
		world.toast("军队记录无法载入，本次游戏暂停保存。")
	if not world._save_read_only and world._restore_recruitment(sv):
		world.recruit_street = RecruitStreet.new()
		world.recruit_street.name = "RecruitStreet"
		world.add_child(world.recruit_street)
		world.recruit_street.setup(world.recruitment, world.player, world._street_ground)
	elif not world._save_read_only:
		world._save_read_only = true
		push_warning("招募资料或钱款记录无法恢复，本次不覆盖存档。")
		world.toast("招募记录无法载入，本次游戏暂停保存。")
	var saved_world: Variant = sv.get("world_time")
	var has_edges := saved_world is Dictionary and saved_world.get("edges") is Array
	var saved_game: Variant = sv.get("campaign")
	# 最早的主世界没有开局邻接数据，空边表且无战局时只迁移一次。
	var legacy_empty: bool = has_edges and saved_world.edges.is_empty() and not (saved_game is Dictionary and saved_game.has("war"))
	world.world_regions.load_world(world.world_time, not has_edges or legacy_empty)
	if not world._save_read_only:
		if _restore_campaign(sv):
			world.recruit_street.watch.game = world.campaign
			world.journey = CampaignController.new()
			world.journey.name = "Campaign"
			world.add_child(world.journey)
			world.journey.setup(world, world.campaign, world.player, world.recruit_street)
			world.journey.book.section_changed.connect(world._book_section)
			world.journey.book.visibility_changed.connect(world._book_visibility)
			world.field_column = FieldColumn.new()
			world.field_column.name = "FieldColumn"
			world.add_child(world.field_column)
			world.field_column.setup(world.campaign, world.player, world.recruit_street, world._column_ground)
			world.ground_items = GroundItems.new()
			world.ground_items.name = "GroundItems"
			world.add_child(world.ground_items)
			world.ground_items.setup(world.campaign, world.player, world.terrain, world._column_ground)
			world.commands = CommandMenu.new()
			world.ui_layer.add_child(world.commands)
			world.commands.setup(world)
			world.wilds = FieldDirector.new()
			world.wilds.name = "FieldForces"
			world.add_child(world.wilds)
			world.wilds.setup(world)
		else:
			world._save_read_only = true
			push_warning("行囊或行军记录无法恢复，本次不覆盖存档。")
			world.toast("行囊记录无法载入，本次游戏暂停保存。")
	world.hud.hud_minimap.street = world.recruit_street
	world.hud.wilds = world.wilds
	world.hud.bind(world.player, world.terrain, world.field_column, world.campaign)
	world._refresh_region(true, world.options.center.is_finite())


func _open_initial_panels() -> void:
	if world.options.mapzoom > 0.0:
		world.atlas.map_zoom = world.options.mapzoom
	if world.options.sheet != "":
		world._open_sheet(world.options.sheet)
	if world._flags.has("--map"):
		world._open_map()
	if world.options.mapcenter.x != INF:
		world.atlas.map_center = world.options.mapcenter
		world.atlas._clamp_map_center()
	if world._flags.has("--hitcenter") or world._flags.has("--panelopen") or world._flags.has("--pickcenter") \
			or world.options.citypanel != "" or world.options.sitepanel != "" or world.options.countypanel != "" \
			or world._flags.keys().any(func(flag): return str(flag).begins_with("--settlepanel=")):
		world._checks().open_map_probes()
	if world._flags.has("--selftest"):
		world._th()._selftest()


func _run_probes() -> void:
	# 正式调试开关：--mount 直接上马（免手按 F，用于"上马原地不动"这类验证）
	if world._flags.has("--mount"):
		await world.get_tree().process_frame
		var hm: Node3D = null
		for n in world.get_children():
			if String(n.name).begins_with("Horse"):
				hm = n as Node3D
				break
		if hm != null and world.player != null and world.player.has_method("_mount"):
			world.player._mount(hm, 0)
			print("[调试] 已上马（--mount）")
			if world._flags.has("--turntest") and world.player.has_method("start_turn_probe"):
				world.player.start_turn_probe()
		else:
			print("[调试] --mount 失败：找不到马或 player")
	if world._flags.has("--soulride"):
		world._checks()._debug_soul_ride_test()
	if world._flags.has("--waittest"):
		world._checks()._debug_wait_test()
	if world._flags.has("--soultest"):
		world._checks()._debug_soul_test()
	if world._flags.has("--traveltorture"):
		world._checks()._debug_travel_torture()
	if world._flags.has("--t6"):
		world._checks()._debug_t6()

	if world._flags.has("--menutest"):
		world._checks()._debug_menutest()


	if world.options.soul and world.player != null:
		world._enter_soul()
		var up_h: float = world.options.up if world.options.up > 0.0 else 120.0
		var ground: float = world.player.global_position.y
		world._soul_pos = Vector3(world.player.global_position.x, ground + up_h, world.player.global_position.z)
		# 调试截图用：--soulpos=x,y,z 直接把灵魂相机放到世界坐标
		for a in world._argv:
			if str(a).begins_with("--soulpos="):
				var pp := str(a).substr(10).split(",")
				if pp.size() == 3:
					world._soul_pos = Vector3(float(pp[0]), float(pp[1]), float(pp[2]))
					world._cam.global_position = world._soul_pos
					print("[调试] 灵魂机位 -> ", world._soul_pos)
			if str(a).begins_with("--soulyaw="):
				world._soul_yaw = deg_to_rad(float(str(a).trim_prefix("--soulyaw=")))
				print("[调试] 灵魂朝向 -> %.0f°" % rad_to_deg(world._soul_yaw))
		world._soul_pitch = -deg_to_rad(world.options.pitch if world.options.pitch > 0.0 else 55.0)
		if world._stream_tiles != null:
			world._stream_tiles.observer = world._soul_pos


func _finish(sv: Dictionary) -> void:
	# 每 30 秒自动存
	var tmr := Timer.new()
	tmr.wait_time = 30.0
	tmr.autostart = true
	tmr.timeout.connect(world._save_game)
	world.add_child(tmr)

	world._update_hud()
	world._update_sun()
	world._hide_boot()
	# 开局直接接管鼠标，不用再点一下
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	world._restore_hero(sv)
	world.atlas.marks.restore(sv.get("cartography",{}))
	world.hud.refresh_minimap(true)
	if world.sheet_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if world.journey != null and world.recruit_street != null and world.recruitment.origin.is_empty() and (not world.options.fresh or world._argv.has("--choose-origin")) \
			and not world.sheet_open and not world.map_open and not world._soul and not world.player.is_defeated() and not world.get_tree().paused:
		# 第一帧玩家尚未走物理回调，暂停前先把镜头从世界原点移到出生地。
		world.player.call("_update_camera_follow")
		world._begin_recruit({})


func _restore_armies(sv: Dictionary) -> bool:
	if not world.armies.load_catalog():
		return false
	if not WorldLocation.valid_origin(sv):
		return true
	if int(sv.get("v", 0)) < 3:
		return world.armies.restore(WorldArmies.empty_snapshot())
	return world.armies.restore(sv.get("armies"))


func _restore_campaign(sv: Dictionary) -> bool:
	if not world.campaign.setup():
		return false
	if not WorldLocation.valid_origin(sv):
		return true
	return world.campaign.restore(Campaign.empty_snapshot() if int(sv.get("v", 0)) < 5 else sv.get("campaign"))
