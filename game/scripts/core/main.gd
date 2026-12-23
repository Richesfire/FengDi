extends Node3D

const LaunchOptions := preload("res://scripts/debug/launch_options.gd")
const WorldStart := preload("res://scripts/world/world_start.gd")
const WorldLocation := preload("res://scripts/world/world_location.gd")
const WorldSave := preload("res://scripts/world/world_save.gd")
const WorldObserver := preload("res://scripts/world/world_observer.gd")
const WorldPackage := preload("res://scripts/core/world_package.gd")
const SAVE_VERSION := WorldSave.SAVE_VERSION
var options := LaunchOptions.new()
var _observer := WorldObserver.new(self)
var _saves := WorldSave.new(self)
const SaveMenu := preload("res://scripts/ui/menus/save_menu.gd")
var save_menu: SaveMenu
var _returning := false

const WorldMap := preload("res://scripts/ui/map/world_map.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const WorldInput := preload("res://scripts/input/world_input.gd")
const SceneChecks := preload("res://scripts/debug/scene_checks.gd")
var atlas: WorldMap
var _scene_checks: SceneChecks

const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const GP := preload("res://scripts/core/game_paths.gd")
## 主场景协调开局、世界状态、镜头和旅行。按键分发与舆图界面由独立节点或脚本处理。

const TG := preload("res://scripts/terrain/terrain_gen.gd")
const WorldSky := preload("res://scripts/world/world_sky.gd")
const WorldTravel := preload("res://scripts/world/world_travel.gd")
const WorldHud := preload("res://scripts/ui/hud/world_hud.gd")
const Calendar := preload("res://scripts/ui/common/world_calendar.gd")
var sky: WorldSky
var hud: WorldHud
const TestHarness := preload("res://scripts/debug/test_harness.gd")


const WorldTime := preload("res://scripts/world/world_time.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const CampaignController := preload("res://scripts/ui/town/campaign_controller.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
const RecruitStreet := preload("res://scripts/settlements/recruit_street.gd")
const FieldDirector := preload("res://scripts/army/field_director.gd")
const CommandMenu := preload("res://scripts/ui/army/command_menu.gd")
var commands: CommandMenu
var wilds: FieldDirector
const GroundItems := preload("res://scripts/items/ground_items.gd")
const FieldColumn := preload("res://scripts/army/field_column.gd")
const RecruitDialog := preload("res://scripts/ui/town/recruit_dialog.gd")
const InformationSheet := preload("res://scripts/ui/character/information_sheet.gd")
const DirectionWheel := preload("res://scripts/ui/navigation/direction_wheel.gd")
const ArmySheet := preload("res://scripts/ui/army/army_sheet.gd")
const WorldRegions := preload("res://scripts/world/world_regions.gd")
const DefeatScreen := preload("res://scripts/ui/menus/defeat_screen.gd")
const TabGesture := preload("res://scripts/input/tab_gesture.gd")

enum St { MENU, GAME }

var state := St.MENU
var terrain: Node3D
var player: Node3D
var _cam: Camera3D
var cam_pivot: Node3D
var _soul := false
var look_locked := false
var _soul_pos := Vector3.ZERO
var _soul_pitch := 0.0
var _soul_yaw := 0.0

var ui_layer: CanvasLayer
var menu_box: Control
var tab_cross: DirectionWheel
var world_regions := WorldRegions.new()
var _region_last_pos := Vector2(INF, INF)

var world_time := WorldTime.new()
var armies := WorldArmies.new(world_time)
var recruitment := Recruitment.new(world_time, armies)
var recruit_street: RecruitStreet
var field_column: FieldColumn
const HorseLot := preload("res://scripts/army/horse_lot.gd")
var remounts: HorseLot
const HorseWheel := preload("res://scripts/ui/army/horse_wheel.gd")
var horse_wheel: HorseWheel
var ground_items: GroundItems
var recruit_dialog: RecruitDialog
var _talking := {}
var _recruit_hud: Array[CanvasLayer] = []
var _army_status: Label
var campaign := Campaign.new(world_time, armies, recruitment, world_regions)
var journey: CampaignController
var _wait_paused := false
var clock_min: float:
	get: return world_time.minute
var defeat_screen: DefeatScreen
var _refuge := {}
var _clock_acc := 0.0
const TileStream := preload("res://scripts/terrain/tile_stream.gd")
var _stream_tiles: TileStream
var _save_read_only := false
var _traveling := false
const LoadingScreen := preload("res://scripts/ui/menus/loading_screen.gd")
var boot_layer: LoadingScreen
var settings_menu: Control
var wait_menu: Control
var pause_menu: Control

const WheelCamera := preload("res://scripts/ui/navigation/wheel_camera.gd")
var _wheel_camera := WheelCamera.new()
var _map_hidden: Array[CanvasLayer] = []
var _map_hud: Array[CanvasItem] = []
var _map_world: Array[Node3D] = []
var tab := TabGesture.new()
var tab_held: bool:
	get: return tab.active
var tab_sel: int:
	get: return tab.selected
var _wheel_hidden: Array[CanvasLayer] = []
# 信息类页面。物品与技能使用对应的行囊、修习界面。
var sheet_panel: InformationSheet
var sheet_open := false
var army_sheet: ArmySheet
var _army_revision := -1
var _last_owner_revision := -1
var _army_campaign_revision := -1
var _army_day := -1
var _sheet_input_was_enabled := false
var _sheet_hidden: Array[CanvasLayer] = []
var _short_interact := false
var _interact_target := ""
var map_open: bool:
	get: return atlas != null and atlas.map_open

const WorldDiagnostics := preload("res://scripts/debug/world_diagnostics.gd")
var _diagnostics: WorldDiagnostics
var _harness: TestHarness = null   # 自检/基准（test_harness.gd）
var _argv: PackedStringArray = []   # `--` 之后的用户参数：启动时取一次
var _flags := {}                    # 上面参数的集合，避免逐帧 OS.get_cmdline_user_args()


func _ready() -> void:
	if not WorldPackage.restore():
		get_tree().quit(1)
		return
	if not InputMap.has_action("sprint"):
		InputMap.add_action("sprint", 0.2)
		var sk := InputEventKey.new()
		sk.keycode = KEY_SHIFT
		InputMap.action_add_event("sprint", sk)
	process_priority = 100   # 灵魂相机要在玩家镜头跟随之后写
	atlas = WorldMap.new()
	atlas.name = "WorldMap"
	add_child(atlas)
	options.parse(atlas, OS.get_cmdline_user_args())
	_argv = options.argv
	_flags = options.flags
	atlas.configure(_player_lonlat, _flags, _argv, options.fresh)
	atlas.travel_requested.connect(_travel_ll)
	atlas.message_requested.connect(toast)
	# 诊断用：--tick=N 改物理步频、--fpscap=N 改渲染上限。
	# 用来在真机上做「同一次转弯、两个步频」的 A/B，不改 project.godot。
	var tick_set := false
	for a in _argv:
		if str(a).begins_with("--tick="):
			Engine.physics_ticks_per_second = clampi(int(str(a).substr(7)), 30, 240)
			tick_set = true
			print("[诊断] physics_ticks_per_second = ", Engine.physics_ticks_per_second)
		elif str(a).begins_with("--fpscap="):
			Engine.max_fps = clampi(int(str(a).substr(9)), 0, 480)
			print("[诊断] max_fps = ", Engine.max_fps)
	# 展示节拍对齐刷新率（T6）：物理 60 Hz + 120 Hz 屏 = 每两帧只有一帧在动，
	# 高速转弯时表现为人物/画面"抖、重影"。实测 118 fps 下 50% 的帧画面完全没变；
	# 把物理步频提到跟刷新率一致后是 0%。60 Hz 屏不动，行为与以前完全一样。
	if not tick_set:
		var hz := int(round(DisplayServer.screen_get_refresh_rate()))
		if hz >= 90:
			Engine.physics_ticks_per_second = mini(hz, 144)
			print("[显示] 刷新率 %d Hz → 物理步频对齐到 %d Hz" % [hz, Engine.physics_ticks_per_second])
	if _flags.has("--speedcheck"):
		print("[速度] 本次取 %.0f km/日" % _march_km_per_day())
		get_tree().quit()
		return
	if WorldDiagnostics.requested(_flags):
		_diagnostics = WorldDiagnostics.new(_flags)
		if _diagnostics.benchmarking():
			return
	if _flags.has("--citytest"):
		_th()._city_test()
		return
	if _flags.has("--maptest"):
		_th()._map_test()
		return
	if _flags.has("--sitestats"):
		_th()._site_stats()
		return
	if _flags.has("--worldstats"):
		_checks()._world_stats()
		return
	if _flags.has("--hash"):
		TG.ensure_loaded()
		print("[稳定] 校验和 %d" % _th()._hash_samples())
		get_tree().quit()
		return
	if _flags.has("--nooverlay"):
		TG.disable_overlay()
	if _flags.has("--seamtest"):
		_th()._seam_test()
		return
	if options.demtest.size() > 0:
		_th()._dem_test(options.demtest)
		get_tree().quit()
		return
	if _flags.has("--probe"):
		_th()._probe()
		get_tree().quit()
		return
	_show_boot("正在载入地形数据……")
	await get_tree().process_frame
	await get_tree().process_frame
	for a in _argv:
		if a.begins_with("--bootshot="):
			_checks().take_shot(a.substr(11), 0.4)
	await get_tree().process_frame
	sky = WorldSky.new()
	sky.name = "WorldSky"
	sky.setup(_flags)
	add_child(sky)
	_build_ui()
	boot_layer.set_message("正在烘焙世界地图……")
	await get_tree().process_frame
	atlas._build_world_tex()
	var uargs := _argv
	if not options.preview_args.is_empty():
		_th()._preview_tile(float(options.preview_args[0]), float(options.preview_args[1]), float(options.preview_args[2]),
				int(options.preview_args[3]), String(options.preview_args[4]))
		return
	if _saves._selected or (not _returning and (uargs.has("--start") or uargs.has("--bugtest"))):
		boot_layer.set_message("正在生成地形……")
		await get_tree().process_frame
		await get_tree().process_frame
		await _start_game()
		print("[启动] 世界就绪 %d ms" % Time.get_ticks_msec())
		if _flags.has("--collprobe"):
			var until := Time.get_ticks_msec() + 90000
			while _stream_tiles._near_done < 0 and Time.get_ticks_msec() < until:
				await get_tree().physics_frame
			var passed := false
			if _stream_tiles._near_done >= 0:
				var check: Dictionary = _stream_tiles.probe_collision()
				passed = check.n == 100 and check.over == 0 and check.seams.pairs > 0 and check.seams.peak <= 0.001
			print("[流式验收] ", "PASS" if passed else "FAIL")
			get_tree().quit(0 if passed else 1)
			return
		if uargs.has("--bugtest"):
			_th()._bug_test()
		elif options.shot != "":
			_checks().take_shot(options.shot, options.shot_delay)
		if not options.shots.is_empty():
			_checks().run_shots(options.shots)
		if uargs.has("--mapbench"):
			_th()._map_bench()
	else:
		_hide_boot()
		if options.shot != "":
			_checks().take_shot(options.shot, options.shot_delay)
		if not options.shots.is_empty():
			_checks().run_shots(options.shots)


func _enter_soul() -> void:
	if campaign.active_battle:
		toast("交战中无法进入观察")
		return
	_observer.enter()


func _exit_soul() -> void:
	_observer.leave()


## 马放在玩家旁边（IAS 的 horse.tscn，horse.gd 自己会进 group "horse"）
func _spawn_horse_beside() -> void:
	if player == null:
		return
	var ps: PackedScene = load("res://action/scenes/horse.tscn")
	if ps == null:
		return
	var h: Node3D = ps.instantiate()
	h.name = "Horse"
	add_child(h)
	if h.has_method("apply_barding") and campaign != null:
		h.apply_barding(str(campaign.gear.hero.get("equip", {}).get("马甲", "")))
	var fwd := -player.global_transform.basis.z
	var right := player.global_transform.basis.x
	var pos := player.global_position + fwd * 1.2 + right * 2.0
	# 跟玩家同一层地面（城里就是城台高度），否则马会掉到城台下面
	pos.y = player.global_position.y + 0.1
	if _stream_tiles != null:
		# 远离原点数十公里时，默认 1 mm 的容差已小于单精度坐标间隔。
		# 保留马的原碰撞形状与跳跃，避免沿坡滑动时反复撞同一个面。
		if h is CharacterBody3D:
			h.safe_margin = 0.05
			h.floor_snap_length = 0.4
		var ground: float = _stream_tiles.walk_y(pos.x, pos.z)
		if not is_nan(ground):
			pos.y = ground + 0.3
	h.global_position = pos
	# 马的 MountArea 节点带 0.36 缩放（shape 4.01×2.5×5 实际只有 1.44×0.9×1.8）
	for a in h.find_children("*", "Area3D", true, false):
		(a as Area3D).scale = Vector3.ONE
	for c in h.find_children("*", "CollisionShape3D", true, false):
		var cs := c as CollisionShape3D
		if cs.get_parent() is Area3D:
			var box := BoxShape3D.new()
			box.size = Vector3(4.0, 2.5, 4.0)
			cs.shape = box
			cs.transform = Transform3D(Basis(), Vector3.ZERO)
	if campaign and field_column:
		remounts = HorseLot.new()
		remounts.name = "Remounts"
		add_child(remounts)
		remounts.setup(self)
		player.mount_chosen.connect(remounts.mounted)
		var gear_layer := CanvasLayer.new()
		gear_layer.layer = 79
		gear_layer.name = "HorseEquipment"
		add_child(gear_layer)
		horse_wheel = HorseWheel.new()
		gear_layer.add_child(horse_wheel)
		horse_wheel.setup(self)
	print("[马] 已放在玩家旁边")


func _march_km_per_day() -> float:
	return WorldTravel.daily_speed(_flags, campaign if journey != null else null,
			player != null and bool(player.get("riding")), armies.has_companions())


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	# 主菜单与设置页共用关中暮景，退场后停止视差。
	var title_screen := preload("res://scripts/ui/menus/title_screen.gd").new()
	title_screen.has_saves = _saves.has_saves()
	menu_box = title_screen
	ui_layer.add_child(menu_box)
	title_screen.start_requested.connect(_new_game)
	title_screen.continue_requested.connect(_continue_game)
	title_screen.load_requested.connect(_open_saves.bind(false))
	title_screen.settings_requested.connect(_open_settings)
	title_screen.quit_requested.connect(func() -> void: get_tree().quit())

	hud = WorldHud.new()
	hud.name = "WorldHUD"
	add_child(hud)
	hud.build(ui_layer, _cam_yaw)

	atlas.build_panel(ui_layer)
	# 右划信息页，菜单和快捷键共用真实名册。
	var sheet_layer := CanvasLayer.new()
	sheet_layer.layer = 30
	add_child(sheet_layer)
	sheet_panel = InformationSheet.new()
	sheet_layer.add_child(sheet_panel)
	army_sheet = sheet_panel.army
	_army_status = sheet_panel.status
	sheet_panel.dismissed.connect(_close_sheet)
	sheet_panel.changed.connect(func(page: String):
		if page == "troops":
			_refresh_army_sheet(true))

	# 长按 Tab 打开四向轮盘。单独一层，打开时隐去世界 HUD。
	var wheel_layer := CanvasLayer.new()
	wheel_layer.layer = 48
	add_child(wheel_layer)
	tab_cross = DirectionWheel.new()
	wheel_layer.add_child(tab_cross)
	tab.tapped.connect(_open_town_from_tab)
	tab.opened.connect(_show_wheel)
	tab.pointed.connect(tab_cross.point_to)
	tab.closed.connect(_close_wheel)

	atlas.build_layers()

	_build_menus()


## 设置面板 + 暂停菜单（主菜单/游戏内共用）
func _build_menus() -> void:
	settings_menu = load("res://scripts/ui/menus/settings_menu.gd").new()
	settings_menu.name = "SettingsMenu"
	ui_layer.add_child(settings_menu)
	settings_menu.setup(null)
	if is_instance_valid(menu_box):
		menu_box.refresh_keys()
	settings_menu.closed.connect(func() -> void:
		if is_instance_valid(journey):
			journey.town_menu.queue_redraw()
		if state == St.MENU:
			menu_box.visible = true
			menu_box.restore_focus()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif get_tree().paused:
			pause_menu.visible = true          # 从暂停里进设置 → 回来还是暂停菜单
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)

	pause_menu = load("res://scripts/ui/menus/pause_menu.gd").new()
	pause_menu.name = "PauseMenu"
	ui_layer.add_child(pause_menu)
	wait_menu = load("res://scripts/ui/menus/wait_menu.gd").new()
	wait_menu.name = "WaitMenu"
	ui_layer.add_child(wait_menu)
	wait_menu.wait_requested.connect(_do_wait)
	wait_menu.closed.connect(_close_wait)

	pause_menu.resume_requested.connect(_resume_game)
	pause_menu.save_requested.connect(_open_saves.bind(true))
	pause_menu.load_requested.connect(_open_saves.bind(false))
	pause_menu.settings_requested.connect(_open_settings)
	pause_menu.menu_requested.connect(_back_to_menu)
	pause_menu.quit_requested.connect(_quit_game)
	save_menu = SaveMenu.new()
	save_menu.name = "SaveMenu"
	ui_layer.add_child(save_menu)
	save_menu.closed.connect(_close_saves)
	save_menu.load_requested.connect(_load_slot)
	defeat_screen = DefeatScreen.new()
	add_child(defeat_screen)
	defeat_screen.wake_requested.connect(_wake_player)
	defeat_screen.retreat_requested.connect(_return_to_safety)
	recruit_dialog = RecruitDialog.new()
	add_child(recruit_dialog)
	recruit_dialog.origin_selected.connect(_select_origin)
	recruit_dialog.hire_requested.connect(_hire_recruit)
	recruit_dialog.cancelled.connect(func() -> void:
		_close_recruit()
		if journey != null:
			journey.after_origin(false))


## 附近有没有活着的敌兵（等不到天亮那种）
func _enemies_near() -> bool:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e):
			continue
		if e.has_method("is_dead") and bool(e.call("is_dead")):
			continue
		if e.global_position.distance_to(player.global_position) < 30.0:
			return true
	return false


func _show_defeat() -> void:
	if not is_instance_valid(player) or not player.is_defeated():
		return
	if campaign.active_battle and wilds != null:
		wilds.finish("defeat")
	if recruit_dialog.visible:
		_close_recruit()
	_cancel_wheel()
	if journey != null:
		journey.close_town()
		journey.close()
	if _wait_paused:
		_close_wait()
	if map_open:
		_close_map()
	if sheet_open:
		_close_sheet()
	_exit_soul()
	wait_menu.visible = false
	_short_interact = false
	look_locked = false
	player.set_process_input(false)
	ui_layer.visible = false
	_refuge = {}
	var details := ""
	var label := ""
	if journey != null and recruitment.origin != "":
		if wilds != null and wilds.brief.report.get("result") == "defeat":
			var result := wilds.brief.report
			details = "阵亡 %d 人　·　负伤 %d 人　·　失陷 %d 人" % [result.lost,result.wounded,0 if result.missing=="" else 1]
		if not recruit_street.inside() and _march_km_per_day()>0.0:
			var site := world_regions.refuge(_player_lonlat(),campaign.war.attitude)
			if not site.is_empty():
				var route := WorldTravel.new(_player_lonlat(),Vector2(site.lon,site.lat),_march_km_per_day(),true)
				if route.error.is_empty():
					_refuge = site
					var destination: String = site.name + ("镇" if site.kind == "县治" and site.name.length() == 1 else "")
					label = "撤往%s　约 %d 小时" % [destination,ceili(route.days*24.0)]
	defeat_screen.open(_clock_text(),label,details)


func _return_to_safety() -> void:
	if not defeat_screen.visible or _refuge.is_empty() or not player.is_defeated():
		return
	var site := _refuge
	_wake_player()
	if player.is_defeated() or campaign.active_battle:
		return
	await _travel_ll(Vector2(site.lon,site.lat),true)
	if journey != null and journey.town().get("id","")==site.id:
		if campaign.money.gold < recruitment.cost(1) or not campaign.job.is_empty():
			toast("抵达%s　·　按 %s 办理驿书，可赚取盘缠" % [site.name,Keys.caption("post")])
		else:
			toast("抵达%s　·　按 %s 养伤，进坊按 %s 募兵" % [site.name,Keys.caption("wait"),Keys.caption("interact")])


func _wake_player() -> void:
	if not defeat_screen.visible or not player.recover_from_defeat():
		return
	ui_layer.visible = true
	player.set_process_input(true)
	_refuge = {}
	defeat_screen.close()
	_update_hud()
	_save_game()


func _open_wait() -> void:
	if player == null or _soul or map_open or sheet_open or wait_menu.visible or boot_layer != null or _traveling or player.is_defeated():
		return
	if _enemies_near() or campaign.active_battle:
		toast("附近有敌人，无法等待")
		return
	if not player.kit_ready() or player.get("lmb_held") or player.get("is_holding_cam"):
		toast("当前动作结束后才能等待")
		return
	_short_interact = false
	player.set_process_input(false)
	player.set("world_ui_blocked", true)
	wait_menu.set_options(armies.has_companions(), not campaign.food.is_empty(), player.get("health") < player.get("max_health") or armies.wounded()>0)
	wait_menu.open(clock_min, "当前　%s" % _clock_text())
	_wait_paused = not get_tree().paused
	get_tree().paused = true


func _close_wait() -> void:
	wait_menu.visible = false
	if _wait_paused:
		_wait_paused = false
		get_tree().paused = false
	if player != null:
		player.set("world_ui_blocked", false)
		if not player.is_defeated():
			player.set_process_input(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _do_wait(hours: int) -> void:
	if player == null or player.is_defeated() or hours < 1 or hours > 191 or campaign.active_battle:
		if _wait_paused:
			_close_wait()
		return
	var activity: String = wait_menu.activity() if _wait_paused else "休整"
	_close_wait()
	var before := float(player.get("health"))
	var spent := recruitment.economy.gold
	var morale_before := campaign.morale
	var injured_before := armies.wounded()
	var qualified_before := armies.promotion_count()
	# 按开始时的资源判断可进行的活动，之后只推进一次世界时钟。
	if journey != null:
		campaign.study(activity, hours)
		player.apply_equipment(campaign.gear.incoming(), campaign.gear.outgoing(), campaign.gear.movement())
	world_time.advance(float(hours) * 60.0)
	if recruit_street != null:
		recruit_street.move_runners(float(hours) * 60.0 / WorldTime.RATE)
		recruit_street.sync()
	_update_sun()
	_update_hud()
	hud.refresh_minimap(true)
	var notes := PackedStringArray(["%s %d 小时" % [activity, hours]])
	var gain := float(player.get("health")) - before
	if gain > 0.0:
		notes.append("生命 +%.1f" % gain)
	if injured_before > armies.wounded():
		notes.append("伤愈归队 %d 人" % (injured_before-armies.wounded()))
	if qualified_before < armies.promotion_count():
		notes.append("可升阶 %d 人" % armies.promotion_count())
	if spent != recruitment.economy.gold:
		notes.append("开销 %d 钱" % (spent - recruitment.economy.gold))
	if morale_before != campaign.morale:
		notes.append("士气 %+d" % (campaign.morale - morale_before))
	toast("　".join(notes))
	print("[等待] +%d 小时 → %s　%s" % [hours, _clock_text(), "　".join(notes)])
	_save_game()


func _open_settings() -> void:
	# 在菜单里打开设置：保留主菜单做背景（设置页自带全屏压暗）
	if state != St.MENU:
		menu_box.visible = false
	if pause_menu != null and pause_menu.visible:
		pause_menu.visible = false
	settings_menu.setup(player if state == St.GAME else null)
	settings_menu.open()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _open_pause() -> void:
	if state != St.GAME:
		return
	if player != null:
		player.release_world_controls()
	_short_interact = false
	pause_menu.open()


func _resume_game() -> void:
	if settings_menu != null:
		settings_menu.visible = false
	pause_menu.close()


func _new_game() -> void:
	_saves.begin()
	_start_game()


func _continue_game() -> void:
	var rows := _saves.catalog()
	for row in rows:
		if row.issue == "":
			_load_slot(row.id)
			return
	_open_saves(false)


func _open_saves(saving: bool) -> void:
	if state == St.MENU:
		menu_box.show_saves()
	else:
		pause_menu.hide()
	save_menu.open(_saves, saving, state == St.GAME)


func _close_saves() -> void:
	if state == St.MENU:
		menu_box.leave_saves(_saves.has_saves())
	else:
		pause_menu.show()


func _load_slot(slot: String) -> void:
	var data := _saves.prepare(slot)
	if data.is_empty():
		var reason := _saves.error
		if not save_menu.visible:
			_open_saves(false)
		save_menu.message(reason)
		return
	if state == St.MENU:
		save_menu.hide()
		_saves.begin(data, slot)
		_start_game()
	else:
		_replace_scene(data, slot)


func _replace_scene(data: Dictionary, slot: String) -> void:
	# 在新场景启动前传入已经校验的快照，旧场景不再写入正在读取的档位。
	var next := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	next._returning = data.is_empty()
	if not data.is_empty():
		next._saves.begin(data, slot)
	var tree := get_tree()
	var status := tree.change_scene_to_node(next)
	if status != OK:
		next.free()
		if save_menu.visible:
			save_menu.message("场景未能载入，请重试。")
		return
	tree.paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _back_to_menu() -> void:
	_save_game()
	_replace_scene({}, "")


func _quit_game() -> void:
	_save_game()
	get_tree().quit()


func _start_game() -> void:
	state = St.GAME
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu_box.visible = false
	var t0 := Time.get_ticks_msec()

	_show_boot("正在生成地形……")
	boot_layer.set_progress(0.03)
	await get_tree().process_frame
	await get_tree().process_frame

	await WorldStart.new(self).start()
	print("[游戏] 开始，用时 %d ms" % (Time.get_ticks_msec() - t0))


func _restore_hero(sv: Dictionary) -> void:
	if sv.get("defeated") is bool and sv.defeated:
		player.call("enter_defeat")
	elif WorldLocation.valid_number(sv.get("hero_health")):
		player.set("health", clampf(float(sv.hero_health), 1.0, float(player.get("max_health"))))
		player.call("_update_health_bar")


func _restore_recruitment(sv: Dictionary) -> bool:
	if not recruitment.setup():
		return false
	if not WorldLocation.valid_origin(sv) or int(sv.get("v", 0)) < 4:
		return true
	return recruitment.restore(sv.get("recruitment"))


func _street_ground(x: float, z: float) -> float:
	if _stream_tiles != null:
		var y: float = _stream_tiles.walk_y(x, z)
		if is_finite(y):
			return y
	return terrain.height_xyz(x, z)


func _column_ground(x: float, z: float) -> float:
	if _stream_tiles != null:
		var y: float = _stream_tiles.surface_y(x,z)
		if is_finite(y):
			return y
	return _street_ground(x,z)


func _begin_recruit(ticket: Dictionary) -> void:
	_short_interact = false
	_talking = ticket
	recruit_street.show_labels(false)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for layer in [ui_layer, player.get_node_or_null("PlayerHUD"), get_node_or_null("UI")]:
		if layer is CanvasLayer and layer.visible:
			_recruit_hud.append(layer)
			layer.visible = false
	if recruitment.origin.is_empty():
		recruit_dialog.open_origin(campaign.origin_options())
	else:
		_offer_recruit()


func _select_origin(id: String) -> void:
	if journey == null or not campaign.choose_origin(id, recruit_dialog.root_id):
		_close_recruit()
		if journey != null:
			journey.after_origin(false)
		toast("无法领取初始行装，请检查出身与装备配置")
		return
	journey.apply_origin()
	_save_game()
	if _talking.is_empty():
		_close_recruit()
		toast("%s出身　%s　%d 钱" % [recruitment.origin_name(), campaign.growth.roots().name, recruitment.economy.gold])
		if journey != null:
			journey.after_origin(true)
	else:
		_offer_recruit()


func _offer_recruit() -> void:
	var offer := recruit_street.group_offer(_talking)
	if offer.is_empty() or recruit_street.place.get("id") != _talking.get("town"):
		_close_recruit()
		return
	var row: Dictionary = recruit_street.people[_talking.slot]
	recruit_dialog.open_offer(journey.book,row.actor,row.label,offer,recruit_street.place.name)


func _hire_recruit(selected: Array) -> void:
	if not recruit_dialog.visible or _talking.is_empty():
		return
	if not recruit_street.confirm_group(_talking,selected):
		if recruit_street.candidate() == _talking:
			_offer_recruit()
		else:
			_close_recruit()
		return
	var title: String = selected[0].name if selected.size()==1 else "%d 名应募者"%selected.size()
	campaign.practice("统御", 0.5*selected.size())
	_close_recruit()
	_save_game()
	var next := "长按 %s 右划，在军队里看野外军情"%Keys.caption("wheel") if armies.soldier_count()==selected.size() else "%s 查看部队"%Keys.caption("troops")
	toast("%s已入队，余 %d 钱　　%s" % [title,recruitment.economy.gold,next])


func _close_recruit() -> void:
	recruit_dialog.close()
	recruit_street.show_labels(true)
	_talking = {}
	for layer in _recruit_hud:
		if is_instance_valid(layer):
			layer.visible = true
	_recruit_hud.clear()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------- 输入 ----------------
func _input(e: InputEvent) -> void:
	if save_menu != null and save_menu.visible:
		return
	WorldInput.route(self, e)


## 信息页与旧调试入口。
func _open_sheet(kind: String, vehicle := 0) -> void:
	if kind == "bag" and journey != null:
		journey.show_page("bag")
		return
	if sheet_panel == null:
		return
	if kind == "cargo" and not sheet_panel.display_cart(self,vehicle):
		return
	_short_interact = false
	if ground_items != null:
		ground_items.clear_prompt()
	if field_column != null:
		field_column.clear_prompt()
	if not sheet_open and player != null:
		_sheet_input_was_enabled = player.is_processing_input()
		player.set_process_input(false)
		player.set("world_ui_blocked", true)
		# 三个界面层分别来自主场景、动作系统和原场景里的交互提示。
		for layer in [ui_layer, player.get_node_or_null("PlayerHUD"), get_node_or_null("UI")]:
			if layer is CanvasLayer and layer.visible:
				_sheet_hidden.append(layer)
				layer.visible = false
	sheet_open = true
	if kind != "cargo":
		sheet_panel.display(self, kind)
	if player != null:
		look_locked = true
	if recruit_street != null:
		recruit_street.show_labels(false)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _refresh_army_sheet(force := false) -> void:
	var today := floori(clock_min / WorldTime.DAY)
	if not force and _army_revision == armies.revision and _army_day == today and _army_campaign_revision == campaign.revision:
		return
	var rows := armies.roster()
	rows["march"] = _march_km_per_day()
	rows["carts"] = campaign.carts
	army_sheet.refresh(rows)
	var pressure := "编制内" if recruitment.over() == 0 else "超编 %d 人　每日多耗 %d 钱" % [
			recruitment.over(), recruitment.over() * Recruitment.COST_PER_DAY]
	_army_status.text = "统御 %d　　常规编制 %d 人　　%s　　士气 %d" % [recruitment.command, recruitment.limit(), pressure, campaign.morale]
	_army_day = today
	_army_revision = armies.revision
	_army_campaign_revision = campaign.revision


func _close_sheet() -> void:
	if sheet_panel == null or not sheet_open:
		return
	sheet_open = false
	_short_interact = false
	army_sheet.visible = false
	if player != null:
		player.set("world_ui_blocked", false)
	if player != null and _sheet_input_was_enabled and not _soul and not wait_menu.visible and not player.is_defeated():
		player.set_process_input(true)
	_sheet_input_was_enabled = false
	for layer in _sheet_hidden:
		if is_instance_valid(layer):
			layer.visible = true
	_sheet_hidden.clear()
	sheet_panel.visible = false
	sheet_panel.cargo.hide()
	if recruit_street != null:
		recruit_street.show_labels(true)
	if player != null:
		look_locked = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _player_lonlat() -> Vector2:
	if player == null:
		return Vector2(terrain.center_lon, terrain.center_lat)
	var p: Vector3 = player.global_position - terrain.global_position
	return terrain.lonlat_of(p.x, p.z)


func _sheet_char_text() -> String:
	if terrain == null:
		return "无名旅人"
	var here := _player_lonlat()
	var lon := here.x
	var lat := here.y
	var h: float = TG.macro_height(lon, lat)
	var b: int = TG.biome_at(lon, lat, h)
	var lf: int = TG.landform_kind(lon, lat, h)
	var mode := "灵魂观察" if _soul else "步行"
	if player != null:
		if not _soul and bool(player.get("riding")):
			mode = "骑乘"
		mode += "　生命 %.0f / %.0f" % [float(player.get("health")), float(player.get("max_health"))]
	var area := world_time.country if not world_time.country.is_empty() else "未确认"
	return "姓名　无名旅人　　 出身　%s　　 盘缠　%d 钱\n时间　%s\n位置　东经 %.2f°　北纬 %.2f°\n海拔　%d 米\n地貌　%s · %s\n最近确认的政权　%s\n状态　%s" % [
			recruitment.origin_name(), recruitment.economy.gold, _clock_text(), lon, lat, int(round(h)), TG.biome_name(b),
			TG.LF_NAMES[clampi(lf, 0, TG.LF_COUNT - 1)], area, mode]


func _book_visibility() -> void:
	if not journey.book.visible and _wheel_camera.mode == WheelCamera.SKY:
		_wheel_camera.cancel()


func _book_section(section: String) -> void:
	if section == "skills" and journey.book.visible and is_instance_valid(player):
		_wheel_camera.begin(self,WheelCamera.SKY,[journey.book._root],player.global_position)
	elif _wheel_camera.mode == WheelCamera.SKY:
		_wheel_camera.cancel()


func _map_covered() -> void:
	# 地图完全遮住画面后停止绘制户外场景。只恢复被这次打开操作藏起来的对象。
	if not map_open:
		return
	for part in [terrain,_stream_tiles,field_column,ground_items,wilds]:
		if part is Node3D and part.visible:
			_map_world.append(part)
			part.hide()


func _open_map() -> void:
	if map_open or _soul:
		return
	_short_interact = false
	if player != null:
		player.set("world_ui_blocked", true)
	atlas.places.apply_owners(campaign.war.garrisons)
	atlas.open(_player_lonlat())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for part in hud.hide_for_map() + [_army_status]:
		if part is CanvasItem:
			_map_hud.append(part)
			part.modulate.a = 0.0
	if player != null:
		for layer in [player.get_node_or_null("PlayerHUD"),get_node_or_null("UI")]:
			if layer is CanvasLayer and layer.visible:
				_map_hidden.append(layer)
				layer.hide()
	if recruit_street != null:
		recruit_street.show_labels(false)
	if ground_items != null:
		ground_items.clear_prompt()
	if field_column != null:
		field_column.clear_prompt()
	# 屏幕到经纬度的换算保持不动，刚打开就能拖图和选城。
	if is_instance_valid(player):
		_wheel_camera.begin(self,WheelCamera.MAP,atlas.transition_layers(),
				player.global_position,_map_covered)
	else:
		_map_covered()


func _close_map() -> void:
	if not atlas.close():
		return
	_wheel_camera.cancel()
	if player != null:
		player.set("world_ui_blocked", false)
	for part in _map_world:
		if is_instance_valid(part):
			part.show()
	_map_world.clear()
	for layer in _map_hidden:
		if is_instance_valid(layer):
			layer.show()
	_map_hidden.clear()
	for part in _map_hud:
		if is_instance_valid(part):
			part.modulate.a = 1.0
	_map_hud.clear()
	if recruit_street != null:
		recruit_street.show_labels(true)
	# 回到游戏就把鼠标锁回去，否则关图后摄像机不跟鼠标
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _travel_ll(ll: Vector2, from_place := false) -> void:
	if _traveling or campaign.active_battle or player == null or player.is_defeated():
		return
	var route := WorldTravel.new(_player_lonlat(), ll, _march_km_per_day(), from_place)
	if not route.error.is_empty():
		if map_open and route.overloaded:
			_close_map()
		toast(route.error)
		return
	_traveling = true
	_close_map()
	player.set("world_ui_blocked", true)
	var distance := "%d 米" % roundi(route.distance_km*1000.0) if route.distance_km < 1.0 else "%d 公里" % roundi(route.distance_km)
	var duration := "%d 小时" % ceili(route.days*24.0) if route.days < 1.0 else Calendar.number(roundi(route.days))+"日"
	_show_boot("正在前往……行程 %s（%d 公里/日），约 %s" % [distance,int(route.speed),duration])
	boot_layer.set_progress(0.02)
	await get_tree().process_frame
	await get_tree().process_frame

	world_time.advance(route.days * WorldTime.DAY)
	_exit_soul()
	route.arrive(terrain, _stream_tiles, player, options.up)
	_refresh_region(true, true)
	boot_layer.set_message("正在抵达……")
	boot_layer.set_progress(0.9)
	await get_tree().process_frame
	_update_hud()
	_update_sun()
	hud.refresh_minimap(true)
	toast("行 %s，历时 %s" % [distance,duration])
	print("[旅行] -> %.2f, %.2f（%.0f 公里，%.1f 日）" % [
			route.destination.x, route.destination.y, route.distance_km, route.days])
	_hide_boot()
	player.set("world_ui_blocked", false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_traveling = false
	_save_game()
	await get_tree().process_frame


## 当前相机朝向（方位尺/小地图都跟它，而不是人物模型朝向）
func _cam_yaw() -> float:
	# 灵魂模式：方位尺/小地图跟灵魂相机（原来只读 cam_pivot，灵魂模式下它不转）
	if _soul and _cam != null:
		return _cam.global_rotation.y
	if cam_pivot != null:
		return cam_pivot.rotation.y
	if player != null:
		return float(player.rotation.y)
	return 0.0


## 方位尺的朝向（度，0=北，顺时针）——跟相机，不跟人物
func _compass_heading() -> float:
	return WorldHud.heading_degrees(_cam_yaw())


func _save_snapshot() -> Dictionary:
	return _saves._save_snapshot()


func _save_game() -> void:
	_saves._save_game()


func _load_game() -> Dictionary:
	return _saves._load_game()


func _migrate_save(d: Dictionary, from_v: int) -> Dictionary:
	return _saves._migrate_save(d, from_v)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree():
		_cancel_wheel()
		_wheel_camera.finish()
		if is_instance_valid(player) and player.has_method("release_world_controls"):
			player.release_world_controls()
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_save_game()

## 只在已加载的落脚面上就地救回。离起点的距离不影响骑行。
func _rescue() -> void:
	if player == null or _stream_tiles == null:
		return
	var p := player.global_position
	var surface := _stream_tiles.walk_y(p.x, p.z)
	if not is_finite(surface) or p.y >= surface - 40.0:
		return
	p.y = surface + 0.6
	player.global_position = p
	player.velocity = Vector3.ZERO
	var riding_horse: Node3D = player.get("mount_horse")
	if riding_horse != null:
		riding_horse.global_position = p
		riding_horse.velocity = Vector3.ZERO
	print("[救回] 原地回到地面 ", p)


func _clock_text() -> String:
	return Calendar.clock_text(clock_min)


func _process(delta: float) -> void:
	if _diagnostics != null:
		if _diagnostics.benchmarking():
			_diagnostics.poll_benchmark(get_tree())
			return
		_diagnostics.tick(delta, state == St.GAME and (boot_layer == null or not boot_layer.visible), get_tree())
	if tab.pending:
		tab.tick(Time.get_ticks_msec(), _can_wheel())
	# 主菜单里鼠标必须可见（IAS 的 player.gd 在 _ready 里会把鼠标捕获走）
	if state == St.MENU and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if sky != null:
		sky.follow_camera(_cam, terrain)
	if state == St.GAME and boot_layer == null and not _traveling:
		_refresh_region()
	if _soul:
		_observer.fly(delta)
		_observer.release_moves()
		hud.update_heading(map_open, true)
		_update_hud()
		return
	atlas.tick(delta)
	if options.air > 0.0 and player != null:
		player.velocity = Vector3.ZERO
		player.global_position = Vector3(player.global_position.x, options.air_y, player.global_position.z)
	if state != St.GAME:
		return
	hud.update_heading(map_open, false)
	if not _traveling and boot_layer == null:
		if not (campaign.active_battle and (map_open or sheet_open or tab_held)):
			world_time.advance(delta * WorldTime.RATE)
		if recruit_street != null:
			var allow := not campaign.active_battle and not sheet_open and not map_open and not wait_menu.visible and not tab_held \
					and (journey == null or not journey.town_menu.expanded)
			recruit_street.tick(delta, allow)
			if field_column != null:
				field_column.tick(delta,allow and recruit_street._nearest < 0 and recruit_street._service < 0, sheet_open and sheet_panel.cargo.visible)
			if remounts!=null:
				remounts.tick(delta)
			if ground_items != null:
				ground_items.tick(delta, allow and recruit_street._nearest < 0 and recruit_street._service < 0 and (field_column == null or field_column._shown == 0))
			var inside := recruit_street.inside()
			hud.show_guide(inside and journey != null, recruit_street.guide if inside else "",
					inside and campaign.job.get("to") == recruit_street.place.get("id"),
					journey != null and journey.town_menu.expanded)
	if sheet_open and army_sheet.visible:
		_refresh_army_sheet()
	_clock_acc += delta
	if _clock_acc < 0.25:
		return
	_clock_acc = 0.0
	if sheet_open:
		sheet_panel.refresh()
	_update_hud()
	_update_sun()
	hud.refresh_minimap()
	_rescue()


## 每移动 20 米更新一次。快速旅行和读档在落地时立即判定。
func _refresh_region(force := false, relocated := false) -> void:
	if player == null or terrain == null:
		return
	var pos := Vector2(player.global_position.x, player.global_position.z)
	var changed := campaign.war.ownership_revision != _last_owner_revision
	if not force and not changed and pos.distance_squared_to(_region_last_pos) < 400.0:
		return
	_last_owner_revision = campaign.war.ownership_revision
	_region_last_pos = pos
	var here := _player_lonlat()
	terrain.update_city_window(pos, here)
	var town := world_regions.visit(world_time, here, relocated)
	if recruit_street != null:
		recruit_street.locate(town, terrain, relocated)
	if field_column != null and relocated:
		field_column.reset()
	if ground_items != null and relocated:
		ground_items.reset()
	if wilds != null and relocated:
		wilds.reset()
	hud.set_region(town)


func _can_wheel() -> bool:
	return state == St.GAME and not (sheet_open or map_open or _soul or _traveling) \
			and boot_layer == null and is_instance_valid(player) and not player.is_defeated() \
			and is_instance_valid(journey) and not journey.book.visible and not journey.town_menu.expanded \
			and not (pause_menu.visible or wait_menu.visible or settings_menu.visible or recruit_dialog.visible)


func _open_town_from_tab() -> void:
	if _can_wheel() and not journey.town().is_empty():
		journey.open_town()


func _show_wheel() -> void:
	look_locked = true
	player.set("world_ui_blocked", true)
	for layer in [ui_layer, player.get_node_or_null("PlayerHUD"), get_node_or_null("UI")]:
		if layer is CanvasLayer and layer.visible:
			_wheel_hidden.append(layer)
			layer.visible = false
	if recruit_street != null:
		recruit_street.show_labels(false)
	if ground_items != null:
		ground_items.clear_prompt()
	if field_column != null:
		field_column.clear_prompt()
	var where := (hud.region_name + "　　　") if hud.region_name != "" else ""
	tab_cross.open(where + _clock_text())


func _cancel_wheel() -> void:
	_short_interact = false
	tab.cancel()


func _close_wheel(choice: int) -> void:
	_short_interact = false
	look_locked = false
	tab_cross.hide()
	for layer in _wheel_hidden:
		if is_instance_valid(layer):
			layer.visible = true
	_wheel_hidden.clear()
	if is_instance_valid(player):
		player.set("world_ui_blocked", false)
	if recruit_street != null:
		recruit_street.show_labels(true)
	# 先归还镜头和 HUD，再让目标界面接管。
	match choice:
		0:
			if journey != null:
				journey.show_page("study")
		1: _open_sheet("forces")
		2: _open_map()
		3: _open_sheet("bag")


func _update_hud() -> void:
	if hud == null or terrain == null:
		return
	var start := _diagnostics.begin_hud() if _diagnostics != null else 0
	var pos := _soul_pos if _soul else (player.global_position if player != null else Vector3.ZERO)
	hud.update_readout(_clock_text(), pos, _stream_tiles)
	if _diagnostics != null:
		_diagnostics.end_hud(start)


func _update_sun() -> void:
	if sky != null:
		sky.update_sun(clock_min)


func toast(s: String) -> void:
	if hud != null:
		hud.toast(s)

func _show_boot(text: String) -> void:
	if boot_layer == null:
		boot_layer = LoadingScreen.new()
		add_child(boot_layer)
	boot_layer.set_message(text)


func _hide_boot() -> void:
	if boot_layer != null:
		boot_layer.queue_free()
		boot_layer = null


## 调试命令按需创建检查节点，复用当前世界与舆图。
func _th() -> TestHarness:
	if _harness == null:
		_harness = TestHarness.new()
		_harness.m = self
		add_child(_harness)
	return _harness


func _checks() -> SceneChecks:
	if _scene_checks == null:
		_scene_checks = SceneChecks.new()
		_scene_checks.world = self
		add_child(_scene_checks)
	return _scene_checks
