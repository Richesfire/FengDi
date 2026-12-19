extends Node3D

const WorldMap := preload("res://scripts/ui/map/world_map.gd")
const WorldInput := preload("res://scripts/input/world_input.gd")
const SceneChecks := preload("res://scripts/debug/scene_checks.gd")
var atlas: WorldMap
var _scene_checks: SceneChecks

const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const GP := preload("res://scripts/core/game_paths.gd")
## 主场景协调开局、世界状态、镜头和旅行。按键分发与舆图界面由独立节点或脚本处理。

const TG := preload("res://scripts/terrain/terrain_gen.gd")
const CityScript := preload("res://scripts/settlements/city.gd")
const MapDetail := preload("res://scripts/terrain/map_detail.gd")
const TestHarness := preload("res://scripts/debug/test_harness.gd")


const WorldTime := preload("res://scripts/world/world_time.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const CampaignController := preload("res://scripts/ui/town/campaign_controller.gd")
const Recruitment := preload("res://scripts/settlements/recruitment.gd")
const RecruitStreet := preload("res://scripts/settlements/recruit_street.gd")
const CommandMenu := preload("res://scripts/ui/army/command_menu.gd")
var commands: CommandMenu
const GroundItems := preload("res://scripts/items/ground_items.gd")
const FieldColumn := preload("res://scripts/army/field_column.gd")
const RecruitDialog := preload("res://scripts/ui/town/recruit_dialog.gd")
const InformationSheet := preload("res://scripts/ui/character/information_sheet.gd")
const DirectionWheel := preload("res://scripts/ui/navigation/direction_wheel.gd")
const ArmySheet := preload("res://scripts/ui/army/army_sheet.gd")
const WorldRegions := preload("res://scripts/world/world_regions.gd")
const DefeatScreen := preload("res://scripts/ui/menus/defeat_screen.gd")
## 行军速度表（公里/天）：见 scripts/army/march.gd
## 快速旅行按它折算耗时；带不带部队/辎重是真实选择，不只是数字
const MARCH_KM_SOLO := 70.0        # 单人快马轻装
const MARCH_KM_PARTY := 30.0       # 带部队步行
const MARCH_KM_CART := 22.0        # 带辎重车
## 长按 Tab 的轮盘：直接按鼠标移动方向判定（平滑后位移阈值 + 主方向优势比）
const TAB_MOVE_MIN := 8.0
const TAB_DIR_BIAS := 1.45
const CLOCK_START := WorldTime.START      # 公元前 209 年正月初一辰时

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
var _soul_cam_xform := Transform3D.IDENTITY
const SOUL_SPEED := 150.0

var ui_layer: CanvasLayer
var menu_box: Control
var hud_minimap: Control
var _t_hud := 0
var compass: Control
var _compass_yaw := 1e9
var _compass_tex: GradientTexture2D
var tab_cross: DirectionWheel
var clock_label: Label
var info_label: Label
var toast_label: Label
var city_hint: Label
var world_regions := WorldRegions.new()
var _region_last_pos := Vector2(INF, INF)
var _hint_now := ""
var toast_timer: Timer

var world_time := WorldTime.new()
var armies := WorldArmies.new(world_time)
var recruitment := Recruitment.new(world_time, armies)
var recruit_street: RecruitStreet
var field_column: FieldColumn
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
var _clock_acc := 0.0
var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial = null
var _star_dome: MeshInstance3D = null
var _star_mat: ShaderMaterial = null
var _env: Environment = null
var _was_underwater := false
const WorldLocation := preload("res://scripts/world/world_location.gd")
const TileStream := preload("res://scripts/terrain/tile_stream.gd")
var _stream_tiles: TileStream
var _debug_center := Vector2(INF, INF)
var _debug_up := 0.0          # --up=米：把出生点抬高，调试看水面/地形用
var _debug_fresh := false
var _save_read_only := false
var _debug_soul := false
var _debug_shot := ""
var _debug_shot_delay := 3.0
var _debug_shots: Array = []
var _preview_args: Array = []
var _debug_citypanel := ""
var _debug_sitepanel := ""
var _debug_countypanel := ""
var _debug_mapcenter := Vector2(INF, INF)
var _debug_mapzoom := 0.0
var _debug_sheet := ""        # --sheet=char|troops|bag：开局直接打开整页界面（调试截图用）
var _debug_yaw := INF
var _debug_air := 0.0
var _debug_air_y := 0.0
var _debug_pitch := 0.0
var _debug_hour := -1.0
var _debug_demtest := PackedStringArray()
var soul_hint: Label
var _flash := 0.0
var _mini_pos := Vector2(1e9, 1e9)
var _mini_yaw := 999.0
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
var tab_held := false
const TAB_HOLD_MS := 230
var _tab_since := -1
var tab_sel := -1
var _wheel_hidden: Array[CanvasLayer] = []
# 信息类页面。物品与技能使用对应的行囊、修习界面。
var sheet_panel: InformationSheet
var sheet_open := false
var army_sheet: ArmySheet
var _army_revision := -1
var _army_campaign_revision := -1
var _army_day := -1
var _sheet_input_was_enabled := false
var _sheet_hidden: Array[CanvasLayer] = []
var _short_interact := false
var _tab_acc := Vector2.ZERO
var map_open: bool:
	get: return atlas != null and atlas.map_open
var loading_box: Control = null

var _prof_t := 0.0
var _perf_acc := 0.0
var _perf_shapes_c := -1
var _perf_bodies_c := -1

func _perf_shapes() -> int:
	if _perf_shapes_c < 0:
		_perf_shapes_c = get_tree().root.find_children("*", "CollisionShape3D", true, false).size()
	return _perf_shapes_c

func _perf_bodies() -> int:
	if _perf_bodies_c < 0:
		_perf_bodies_c = get_tree().root.find_children("*", "PhysicsBody3D", true, false).size()
	return _perf_bodies_c
var _perf_n := 0
var _bb_d = null
var _bb_t0 := 0
var _harness: TestHarness = null   # 自检/基准（test_harness.gd）
var _prof_max := 0.0
var _argv: PackedStringArray = []   # `--` 之后的用户参数：启动时取一次
var _flags := {}                    # 上面参数的集合，避免逐帧 OS.get_cmdline_user_args()


func _ready() -> void:
	if not InputMap.has_action("sprint"):
		InputMap.add_action("sprint", 0.2)
		var sk := InputEventKey.new()
		sk.keycode = KEY_SHIFT
		InputMap.action_add_event("sprint", sk)
	process_priority = 100   # 灵魂相机要在玩家镜头跟随之后写
	atlas = WorldMap.new()
	atlas.name = "WorldMap"
	add_child(atlas)
	_parse_args()
	atlas.configure(_player_lonlat, _flags, _argv, _debug_fresh)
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
		print("[速度] 本次取 %.0f km/日（单人 70 / 部队 30 / 车 22）" % _march_km_per_day())
		get_tree().quit()
		return
	MapDetail.dbg_state = _flags.has("--dbgstate")
	MapDetail.dbg_bakelog = _flags.has("--bakelog")
	MapDetail.cache_on = not _flags.has("--nocache")
	if _flags.has("--bakebench"):
		_bb_d = MapDetail.new()
		_bb_d.setup(100.0, 27.0, 106.0, 23.0, 920, 570)
		_bb_t0 = Time.get_ticks_msec()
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
	if _debug_demtest.size() > 0:
		_th()._dem_test(_debug_demtest)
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
	_setup_world()
	_build_ui()
	boot_layer.set_message("正在烘焙世界地图……")
	await get_tree().process_frame
	atlas._build_world_tex()
	var uargs := _argv
	if not _preview_args.is_empty():
		_th()._preview_tile(float(_preview_args[0]), float(_preview_args[1]), float(_preview_args[2]),
				int(_preview_args[3]), String(_preview_args[4]))
		return
	if uargs.has("--start") or uargs.has("--bugtest"):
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
		elif _debug_shot != "":
			_checks().take_shot(_debug_shot, _debug_shot_delay)
		if not _debug_shots.is_empty():
			_checks().run_shots(_debug_shots)
		if uargs.has("--mapbench"):
			_th()._map_bench()
	else:
		_hide_boot()
		if _debug_shot != "":
			_checks().take_shot(_debug_shot, _debug_shot_delay)
		if not _debug_shots.is_empty():
			_checks().run_shots(_debug_shots)


## 灵魂观察（世界侧功能，不属于 IAS 玩家）
func _enter_soul() -> void:
	if _soul or player == null or map_open:
		return
	_short_interact = false
	_soul = true
	if ground_items != null:
		ground_items.clear_prompt()
	if field_column != null:
		field_column.clear_prompt()
	player.release_world_controls()
	if _cam != null:
		_soul_cam_xform = _cam.transform            # 先存"挂回身体后"要恢复的局部变换
		_cam.top_level = true
		_cam.current = true
		if _stream_tiles != null:
			_stream_tiles.observer = _cam.global_position
		_soul_pos = _cam.global_position
		_soul_pitch = 0.0
		_soul_yaw = _cam.global_rotation.y
	# 只停玩家的 _process（镜头跟随/表现）和输入；physics 保留 → 骑乘跟随、马、世界继续跑
	player.set_process_input(false)
	player.set_process(false)
	print("[世界] 灵魂观察")


func _exit_soul() -> void:
	if not _soul:
		return
	_soul = false
	if _stream_tiles != null:
		_stream_tiles.observer = null
	if _cam != null:
		_cam.top_level = false
		_cam.transform = _soul_cam_xform        # 视角归位（位置 + 朝向都恢复）
	player.set_process(true)
	player.set_process_input(true)
	_soul_restore_moves()
	_soul_pitch = 0.0
	_update_hud()                     # 退出灵魂立刻把左下角坐标切回人物（用户 2026-12-12 要求）
	if compass != null and _cam != null:
		_compass_yaw = _cam_yaw()
		compass.queue_redraw()
	print("[世界] 回到身体")


func _soul_fly(delta: float) -> void:
	if not _soul or _cam == null:
		return
	# 直接读键：灵魂期间移动动作会被释放，身体不会跟着走
	var left := Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var right := Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var fwd := Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var back := Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var dir := Vector3(
			(1.0 if right else 0.0) - (1.0 if left else 0.0), 0.0,
			(1.0 if back else 0.0) - (1.0 if fwd else 0.0))
	if Input.is_key_pressed(KEY_SPACE):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_Z):
		dir.y -= 1.0
	var fast := Input.is_key_pressed(KEY_SHIFT)
	var sp := SOUL_SPEED * (4.0 if fast else 1.0)
	# Shift 只加速：把 FOV 钉回默认，避免 IAS 冲刺变焦（player 的 _physics_process 还在跑）
	if _cam != null:
		var base_fov: float = 75.0
		if player != null and player.get("default_fov") != null:
			base_fov = float(player.get("default_fov"))
		_cam.fov = base_fov
	var yaw_s: float = _soul_yaw
	var b := Basis.from_euler(Vector3(_soul_pitch, yaw_s, 0.0), EULER_ORDER_YXZ)
	_soul_pos += b * dir.normalized() * sp * delta
	if _stream_tiles != null:
		_stream_tiles.observer = _soul_pos
	_cam.global_transform = Transform3D(
		Basis.from_euler(Vector3(_soul_pitch, yaw_s, 0.0), EULER_ORDER_YXZ), _soul_pos)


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
	print("[马] 已放在玩家旁边（前方 4.5 m 偏右 1.5 m）")


## 出生点：地形中心若落在某座城的平台内，就落在城台中心（有碰撞），否则落在地形上。
## 只决定"放哪里"，之后完全交给物理（重力/碰撞），不做逐帧吸附。
func _spawn_position() -> Vector3:
	var plat: Dictionary = CityScript.platform_at(terrain.center_lon, terrain.center_lat)
	if plat.is_empty():
		return Vector3(0.0, terrain.height_xyz(0, 0) + 0.2, 0.0)
	var mx: float = (float(plat["lon"]) - terrain.center_lon) * 111320.0 * cos(deg_to_rad(terrain.center_lat))
	var mz: float = -(float(plat["lat"]) - terrain.center_lat) * 110540.0
	print("[城池] 出生在城台：海拔 %.1f m" % (float(plat["h"]) + 0.25))
	return Vector3(mx, float(plat["h"]) + 0.25, mz)


## 已有随行人员按带队速度计算，保留原来的调试覆盖。
func _march_km_per_day() -> float:
	if _flags.has("--cart"):
		return MARCH_KM_CART
	if _flags.has("--party"):
		return MARCH_KM_PARTY
	if journey != null:
		return campaign.speed(player != null and player.get("riding"))
	return MARCH_KM_PARTY if armies.has_companions() else MARCH_KM_SOLO


## 调试参数：--at lon,lat   --fresh   --shot 路径.png
func _parse_args() -> void:
	_argv = OS.get_cmdline_user_args()
	_flags = {}
	for a in _argv:
		_flags[a] = true
	var ua := _argv
	var i := 0
	while i < ua.size():
		var a: String = ua[i]
		if a.begins_with("--at="):
			var p := a.substr(5).split(",")
			if p.size() >= 2:
				_debug_center = Vector2(float(p[0]), float(p[1]))
			if p.size() >= 3:
				_debug_up = float(p[2])
		elif a == "--fresh":
			_debug_fresh = true
		elif a == "--soul":
			_debug_soul = true
		elif a.begins_with("--pitch="):
			_debug_pitch = float(a.substr(8))
		elif a.begins_with("--shot="):
			_debug_shot = a.substr(7)
		elif a.begins_with("--shotdelay="):
			_debug_shot_delay = float(a.substr(12))
		elif a.begins_with("--mapcenter="):
			var mc := a.substr(12).split(",")
			if mc.size() == 2:
				_debug_mapcenter = Vector2(float(mc[0]), float(mc[1]))
		elif a.begins_with("--citypanel="):
			_debug_citypanel = a.substr(12)
		elif a.begins_with("--sitepanel="):
			_debug_sitepanel = a.substr(12)
		elif a.begins_with("--countypanel="):
			_debug_countypanel = a.substr(14)
		elif a.begins_with("--preview="):
			var pp := a.substr(10).split(",")
			if pp.size() == 5:
				_preview_args = [float(pp[0]), float(pp[1]), float(pp[2]), int(pp[3]), pp[4]]
		elif a.begins_with("--shots="):
			for item in a.substr(8).split("|", false):
				var bits := item.split("@")
				if bits.size() == 2:
					_debug_shots.append([bits[0], float(bits[1])])
		elif a.begins_with("--mapzoom="):
			_debug_mapzoom = float(a.substr(10))
		elif a.begins_with("--sheet="):
			_debug_sheet = a.substr(8)
		elif a.begins_with("--dbgdetail="):
			atlas._detail_dbg = int(a.substr(12))
		elif a.begins_with("--yaw="):
			_debug_yaw = float(a.substr(6))
		elif a.begins_with("--air="):
			_debug_air = float(a.substr(6))
		elif a.begins_with("--pitch="):
			_debug_pitch = float(a.substr(8))
		elif a.begins_with("--hour="):
			_debug_hour = float(a.substr(7))
		elif a.begins_with("--demtest="):
			_debug_demtest = a.substr(10).split(",")
		elif a.begins_with("--pan="):
			var pp := a.substr(6).split(",")
			if pp.size() == 2:
				atlas._pan_test = Vector2(float(pp[0]), float(pp[1]))
		elif a.begins_with("--zoomto="):
			atlas._zoom_test = float(a.substr(9))
		i += 1


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	# 主菜单与设置页共用关中暮景，退场后停止视差。
	var title_screen := preload("res://scripts/ui/menus/title_screen.gd").new()
	menu_box = title_screen
	ui_layer.add_child(menu_box)
	title_screen.start_requested.connect(_start_game)
	title_screen.settings_requested.connect(_open_settings)
	title_screen.quit_requested.connect(func() -> void: get_tree().quit())

	# 小地图（右上）
	# 方位条（上古卷轴式罗盘）
	compass = Control.new()
	compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass.position = Vector2(-260, 6)
	compass.size = Vector2(520, 44)
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(compass)
	compass.draw.connect(_draw_compass)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.82, 1.0])
	g.colors = PackedColorArray([
		Color(0.05, 0.04, 0.03, 0.0), Color(0.05, 0.04, 0.03, 0.72),
		Color(0.05, 0.04, 0.03, 0.72), Color(0.05, 0.04, 0.03, 0.0)])
	_compass_tex = GradientTexture2D.new()
	_compass_tex.gradient = g
	_compass_tex.width = 256
	_compass_tex.height = 2
	_compass_tex.fill_from = Vector2(0, 0)
	_compass_tex.fill_to = Vector2(1, 0)
	compass.visible = false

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

	hud_minimap = Control.new()
	hud_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hud_minimap.position = Vector2(-200, 16)
	hud_minimap.size = Vector2(180, 180)
	ui_layer.add_child(hud_minimap)
	hud_minimap.draw.connect(_draw_minimap)
	hud_minimap.visible = false

	# 世界时间 + 位置（左上）
	clock_label = Label.new()
	clock_label.add_theme_font_size_override("font_size", 26)
	clock_label.add_theme_color_override("font_color", Color(0.92, 0.84, 0.64))
	clock_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	clock_label.add_theme_constant_override("shadow_offset_x", 2)
	clock_label.add_theme_constant_override("shadow_offset_y", 2)
	clock_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	clock_label.offset_left = 24
	clock_label.offset_top = -96
	clock_label.offset_right = 760
	clock_label.offset_bottom = -52
	ui_layer.add_child(clock_label)

	info_label = Label.new()
	info_label.add_theme_font_size_override("font_size", 16)
	info_label.add_theme_color_override("font_color", Color(0.78, 0.74, 0.60))
	info_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	info_label.add_theme_constant_override("shadow_offset_x", 1)
	info_label.add_theme_constant_override("shadow_offset_y", 1)
	info_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	info_label.offset_left = 26
	info_label.offset_top = -54
	info_label.offset_right = 900
	info_label.offset_bottom = -26
	ui_layer.add_child(info_label)

	# 走近定居点提示（名字 · 势力 · 上级），默认隐藏
	city_hint = Label.new()
	city_hint.add_theme_font_size_override("font_size", 19)
	city_hint.add_theme_color_override("font_color", Color(0.93, 0.86, 0.66))
	city_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	city_hint.add_theme_constant_override("shadow_offset_x", 2)
	city_hint.add_theme_constant_override("shadow_offset_y", 2)
	city_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	city_hint.offset_left = 26
	city_hint.offset_top = -132
	city_hint.offset_right = 1160
	city_hint.offset_bottom = -100
	city_hint.visible = false
	ui_layer.add_child(city_hint)

	# 生命条（左下）

	# 来袭方向提示（定向格挡用）

	# 灵魂模式提示
	soul_hint = Label.new()
	soul_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	soul_hint.position = Vector2(-260, 84)
	soul_hint.size = Vector2(520, 30)
	soul_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	soul_hint.add_theme_font_size_override("font_size", 18)
	soul_hint.add_theme_color_override("font_color", Color(0.72, 0.86, 0.95))
	soul_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	soul_hint.add_theme_constant_override("shadow_offset_x", 2)
	soul_hint.add_theme_constant_override("shadow_offset_y", 2)
	soul_hint.text = "灵魂模式 · 空格升 / Z 降 / 左键返回身体"
	soul_hint.visible = false
	ui_layer.add_child(soul_hint)

	# 受伤红屏

	# 提示条（旅行耗时等）
	toast_label = Label.new()
	toast_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_label.position = Vector2(-260, -110)
	toast_label.size = Vector2(520, 40)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 24)
	toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.70))
	toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	toast_label.add_theme_constant_override("shadow_offset_x", 2)
	toast_label.add_theme_constant_override("shadow_offset_y", 2)
	toast_label.visible = false
	ui_layer.add_child(toast_label)

	toast_timer = Timer.new()
	toast_timer.one_shot = true
	toast_timer.wait_time = 4.5
	toast_timer.timeout.connect(func() -> void: toast_label.visible = false)
	add_child(toast_timer)

	# 长按 Tab 打开四向轮盘。单独一层，打开时隐去世界 HUD。
	var wheel_layer := CanvasLayer.new()
	wheel_layer.layer = 48
	add_child(wheel_layer)
	tab_cross = DirectionWheel.new()
	wheel_layer.add_child(tab_cross)

	# 加载遮罩
	loading_box = Control.new()
	loading_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_box.visible = false
	ui_layer.add_child(loading_box)
	var lbg := ColorRect.new()
	lbg.color = Color(0.06, 0.05, 0.04, 0.85)
	lbg.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_box.add_child(lbg)
	var ltxt := Label.new()
	ltxt.name = "Txt"
	ltxt.text = "正在前往……"
	ltxt.add_theme_font_size_override("font_size", 42)
	ltxt.add_theme_color_override("font_color", Color(0.88, 0.80, 0.60))
	ltxt.set_anchors_preset(Control.PRESET_CENTER)
	ltxt.position = Vector2(-120, -30)
	loading_box.add_child(ltxt)

	atlas.build_layers()

	_build_menus()


## 设置面板 + 暂停菜单（主菜单/游戏内共用）
func _build_menus() -> void:
	settings_menu = load("res://scripts/ui/menus/settings_menu.gd").new()
	settings_menu.name = "SettingsMenu"
	ui_layer.add_child(settings_menu)
	settings_menu.setup(null)
	settings_menu.closed.connect(func() -> void:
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
	pause_menu.settings_requested.connect(_open_settings)
	pause_menu.menu_requested.connect(_back_to_menu)
	pause_menu.quit_requested.connect(func() -> void: get_tree().quit())
	defeat_screen = DefeatScreen.new()
	add_child(defeat_screen)
	defeat_screen.wake_requested.connect(_wake_player)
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
	defeat_screen.open(_clock_text())


func _wake_player() -> void:
	if not defeat_screen.visible or not player.recover_from_defeat():
		return
	ui_layer.visible = true
	player.set_process_input(true)
	defeat_screen.close()
	_update_hud()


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
	wait_menu.set_options(armies.has_companions(), not campaign.food.is_empty(), player.get("health") < player.get("max_health"))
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
	if hud_minimap != null:
		hud_minimap.queue_redraw()
	var notes := PackedStringArray(["%s %d 小时" % [activity, hours]])
	var gain := float(player.get("health")) - before
	if gain > 0.0:
		notes.append("生命 +%.1f" % gain)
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


const _SOUL_MOVE_ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "sprint", "jump"]
const _SOUL_KEYS := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A,
		"move_right": KEY_D, "sprint": KEY_SHIFT, "jump": KEY_SPACE}


## 灵魂期间：把移动类动作放掉（身体 physics 轮询到的就是"没按"）
func _soul_release_moves() -> void:
	for a in _SOUL_MOVE_ACTIONS:
		if Input.is_action_pressed(a):
			Input.action_release(a)


## 退出灵魂：仍按着的键把动作重新按下
func _soul_restore_moves() -> void:
	for a in _SOUL_MOVE_ACTIONS:
		if Input.is_key_pressed(_SOUL_KEYS[a]):
			Input.action_press(a)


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


func _back_to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _start_game() -> void:
	state = St.GAME
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu_box.visible = false
	hud_minimap.visible = true
	var t0 := Time.get_ticks_msec()

	_show_boot("正在生成地形……")
	boot_layer.set_progress(0.03)
	await get_tree().process_frame
	await get_tree().process_frame

	terrain = load("res://scripts/terrain/terrain.gd").new()
	TG.preload_river_levels()   # 预加载河道水位（必须在地形构建前）
	add_child(terrain)

	_stream_tiles = TileStream.new()
	add_child(_stream_tiles)

	var sv := _load_game()
	var resume := WorldLocation.resume(sv, _debug_center)
	if WorldLocation.valid_origin(sv):
		terrain.center_lon = float(sv["lon"])
		terrain.center_lat = float(sv["lat"])
		var saved_clock: Variant = sv.get("world_time", {})
		var saved_minute: Variant = sv.get("t", CLOCK_START)
		world_time.restore(float(saved_minute) if WorldLocation.valid_number(saved_minute) else CLOCK_START,
				saved_clock if saved_clock is Dictionary else {})
		if not resume.is_empty():
			terrain.center_lon = resume.origin.x
			terrain.center_lat = resume.origin.y
		print("[存档] 已恢复 %.2f, %.2f" % [terrain.center_lon, terrain.center_lat])
	else:
		print("[存档] 新游戏")
	if _debug_center.x != INF:
		terrain.center_lon = _debug_center.x
		terrain.center_lat = _debug_center.y
		print("[调试] 地形中心 -> %.3f, %.3f" % [terrain.center_lon, terrain.center_lat])
	# 先准备城池、河网和地表材质，再让出生地块同步建立碰撞。
	boot_layer.set_progress(0.42)
	terrain.prepare_stream_region()
	boot_layer.set_message("正在加载出生地……")
	boot_layer.set_progress(0.78)
	await get_tree().process_frame

	settings_menu.setup(player if player != null else null)
	player = get_node_or_null("Player")
	if player == null:
		player = load("res://action/scenes/player.tscn").instantiate()
		add_child(player)
	player.set("enable_world_defeat", true)
	player.set("world_handles_interact", true)
	if not player.is_connected("defeated", _show_defeat):
		player.connect("defeated", _show_defeat, CONNECT_DEFERRED)
	_cam = get_node_or_null("CameraPivot/Camera3D") as Camera3D
	# 保留远山和天空的裁剪距离。
	if _cam != null:
		_cam.near = 0.5
		_cam.far = 100000.0
	# 自动曝光：挂在相机属性上（Environment 上那个 auto_exposure_* 是旧 API，本工程不生效）
	if _cam != null:
		# 开关来自设置菜单（user://settings.cfg → [display] auto_exposure），--no-autoexp 可强制关
		var ae_on := true
		var cfg := ConfigFile.new()
		if cfg.load("user://settings.cfg") == OK:
			ae_on = bool(cfg.get_value("display", "auto_exposure", true))
		if _flags.has("--no-autoexp"):
			ae_on = false
		if not ae_on:
			_cam.attributes = null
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
			for a in _argv:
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
			_cam.attributes = ca
			print("[显示] 自动曝光 ON（ISO %.0f..%.0f，scale %.2f，mul %.2f，speed 0.5）"
					% [ev_min, ev_max, ev_scale, ev_mult])
	cam_pivot = get_node_or_null("CameraPivot") as Node3D
	# 相机枢轴的挂接由 player.gd::_ready 负责（这样动作测试场景也生效）
	var sp := _spawn_position() if resume.is_empty() else Vector3(resume.offset.x, 0.0, resume.offset.y)
	_stream_tiles.setup(terrain, player, sp)
	sp.y = _stream_tiles.walk_y(sp.x, sp.z) + 0.2
	player.global_position = sp
	boot_layer.set_progress(0.98)

	if WorldLocation.valid_number(sv.get("yaw")):
		player.rotation.y = float(sv["yaw"])
	if _debug_yaw != INF:
		player.rotation.y = _debug_yaw
	if _debug_air > 0.0:
		_debug_air_y = player.global_position.y + _debug_air   # 调试悬停目标高度
		# 不能关 physics_process：相机跟随在 _update_cam 里，关了就成了固定机位
		if _debug_pitch > 0.0:
			if cam_pivot != null:
				cam_pivot.rotation.x = -deg_to_rad(_debug_pitch)
			_soul_pitch = -deg_to_rad(_debug_pitch)
	if _debug_hour >= 0.0 and _debug_fresh:
		world_time.restore(_debug_hour * 60.0, {})
	# 人物年龄和生死以刚恢复的时钟为准。资料不全时不允许空队伍覆盖原档。
	if not _restore_armies(sv):
		_save_read_only = true
		push_warning("兵种表或军队记录无法恢复，本次不覆盖存档。")
		toast("军队记录无法载入，本次游戏暂停保存。")
	if not _save_read_only and _restore_recruitment(sv):
		recruit_street = RecruitStreet.new()
		recruit_street.name = "RecruitStreet"
		add_child(recruit_street)
		recruit_street.setup(recruitment, player, _street_ground)
	elif not _save_read_only:
		_save_read_only = true
		push_warning("招募资料或钱款记录无法恢复，本次不覆盖存档。")
		toast("招募记录无法载入，本次游戏暂停保存。")
	var saved_world: Variant = sv.get("world_time")
	world_regions.load_world(world_time, not (saved_world is Dictionary and saved_world.get("edges") is Array))
	if not _save_read_only:
		if _restore_campaign(sv):
			journey = CampaignController.new()
			journey.name = "Campaign"
			add_child(journey)
			journey.setup(self, campaign, player, recruit_street)
			journey.book.section_changed.connect(_book_section)
			journey.book.visibility_changed.connect(_book_visibility)
			field_column = FieldColumn.new()
			field_column.name = "FieldColumn"
			add_child(field_column)
			field_column.setup(campaign, player, recruit_street, _column_ground)
			ground_items = GroundItems.new()
			ground_items.name = "GroundItems"
			add_child(ground_items)
			ground_items.setup(campaign, player, terrain, _column_ground)
			commands = CommandMenu.new()
			ui_layer.add_child(commands)
			commands.setup(self)
		else:
			_save_read_only = true
			push_warning("行囊或行军记录无法恢复，本次不覆盖存档。")
			toast("行囊记录无法载入，本次游戏暂停保存。")
	_refresh_region(true, _debug_center.is_finite())
	if _debug_mapzoom > 0.0:
		atlas.map_zoom = _debug_mapzoom
	if _debug_sheet != "":
		_open_sheet(_debug_sheet)
	if _flags.has("--map"):
		_open_map()
	if _debug_mapcenter.x != INF:
		atlas.map_center = _debug_mapcenter
		atlas._clamp_map_center()
	if _flags.has("--hitcenter") or _flags.has("--panelopen") or _flags.has("--pickcenter") \
			or _debug_citypanel != "" or _debug_sitepanel != "" or _debug_countypanel != "" \
			or _flags.keys().any(func(flag): return str(flag).begins_with("--settlepanel=")):
		_checks().open_map_probes()
	if _flags.has("--selftest"):
		_th()._selftest()
	# 调试：--soul 直接进入灵魂模式，配合 --at=lon,lat,高度 可空中观察
	_spawn_horse_beside()
	# 正式调试开关：--mount 直接上马（免手按 F，用于"上马原地不动"这类验证）
	if _flags.has("--mount"):
		await get_tree().process_frame
		var hm: Node3D = null
		for n in get_children():
			if String(n.name).begins_with("Horse"):
				hm = n as Node3D
				break
		if hm != null and player != null and player.has_method("_mount"):
			player._mount(hm, 0)
			print("[调试] 已上马（--mount）")
			if _flags.has("--turntest") and player.has_method("start_turn_probe"):
				player.start_turn_probe()
		else:
			print("[调试] --mount 失败：找不到马或 player")
	if _flags.has("--soulride"):
		_checks()._debug_soul_ride_test()
	if _flags.has("--waittest"):
		_checks()._debug_wait_test()
	if _flags.has("--soultest"):
		_checks()._debug_soul_test()
	if _flags.has("--traveltorture"):
		_checks()._debug_travel_torture()
	if _flags.has("--t6"):
		_checks()._debug_t6()

	if _flags.has("--menutest"):
		_checks()._debug_menutest()


	if _debug_soul and player != null:
		_enter_soul()
		var up_h := _debug_up if _debug_up > 0.0 else 120.0
		var ground := player.global_position.y
		_soul_pos = Vector3(player.global_position.x, ground + up_h, player.global_position.z)
		# 调试截图用：--soulpos=x,y,z 直接把灵魂相机放到世界坐标
		for a in _argv:
			if str(a).begins_with("--soulpos="):
				var pp := str(a).substr(10).split(",")
				if pp.size() == 3:
					_soul_pos = Vector3(float(pp[0]), float(pp[1]), float(pp[2]))
					_cam.global_position = _soul_pos
					print("[调试] 灵魂机位 -> ", _soul_pos)
			if str(a).begins_with("--soulyaw="):
				_soul_yaw = deg_to_rad(float(str(a).trim_prefix("--soulyaw=")))
				print("[调试] 灵魂朝向 -> %.0f°" % rad_to_deg(_soul_yaw))
		_soul_pitch = -deg_to_rad(_debug_pitch if _debug_pitch > 0.0 else 55.0)
		if _stream_tiles != null:
			_stream_tiles.observer = _soul_pos

	# 每 30 秒自动存
	var tmr := Timer.new()
	tmr.wait_time = 30.0
	tmr.autostart = true
	tmr.timeout.connect(_save_game)
	add_child(tmr)

	var _t0 := Time.get_ticks_usec()
	_update_hud()
	_t_hud = Time.get_ticks_usec() - _t0
	_update_sun()
	_hide_boot()
	# 开局直接接管鼠标，不用再点一下
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_restore_hero(sv)
	if sheet_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if journey != null and recruit_street != null and recruitment.origin.is_empty() and (not _debug_fresh or _argv.has("--choose-origin")) \
			and not sheet_open and not map_open and not _soul and not player.is_defeated() and not get_tree().paused:
		# 第一帧玩家尚未走物理回调，暂停前先把镜头从世界原点移到出生地。
		player.call("_update_camera_follow")
		_begin_recruit({})
	print("[游戏] 开始，用时 %d ms" % (Time.get_ticks_msec() - t0))


func _restore_armies(sv: Dictionary) -> bool:
	if not armies.load_catalog():
		return false
	if not WorldLocation.valid_origin(sv):
		return true
	if int(sv.get("v", 0)) < 3:
		return armies.restore(WorldArmies.empty_snapshot())
	return armies.restore(sv.get("armies"))


func _restore_recruitment(sv: Dictionary) -> bool:
	if not recruitment.setup():
		return false
	if not WorldLocation.valid_origin(sv) or int(sv.get("v", 0)) < 4:
		return true
	return recruitment.restore(sv.get("recruitment"))


func _restore_campaign(sv: Dictionary) -> bool:
	if not campaign.setup():
		return false
	if not WorldLocation.valid_origin(sv):
		return true
	return campaign.restore(Campaign.empty_snapshot() if int(sv.get("v", 0)) < 5 else sv.get("campaign"))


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
	var offer := recruitment.quote(_talking)
	if offer.is_empty() or recruit_street.place.get("id") != _talking.get("town"):
		_close_recruit()
		return
	offer["town"] = recruit_street.place.name
	recruit_dialog.open_offer(offer)


func _hire_recruit() -> void:
	if not recruit_dialog.visible or _talking.is_empty():
		return
	if not recruit_street.confirm(_talking):
		if recruit_street.candidate() == _talking:
			_offer_recruit()
		else:
			_close_recruit()
		return
	var title: String = _talking.name
	campaign.practice("统御", 0.5)
	_close_recruit()
	_save_game()
	toast("%s已入队，余 %d 钱　　P 查看部队" % [title, recruitment.economy.gold])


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


func _restore_hero(sv: Dictionary) -> void:
	if sv.get("defeated") is bool and sv.defeated:
		player.call("enter_defeat")
	elif WorldLocation.valid_number(sv.get("hero_health")):
		player.set("health", clampf(float(sv.hero_health), 1.0, float(player.get("max_health"))))
		player.call("_update_health_bar")


# ---------------- 输入 ----------------
func _input(e: InputEvent) -> void:
	WorldInput.route(self, e)


## 按鼠标移动方向给方位（0 上 / 1 右 / 2 下 / 3 左）。
## 几乎没动、或者正好卡在 45° 对角线上时返回 -1 —— 保持当前选中，不乱跳。
func _tab_dir_of_motion(d: Vector2) -> int:
	if d.length() < TAB_MOVE_MIN:
		return -1
	var ax := absf(d.x)
	var ay := absf(d.y)
	if ax > ay * TAB_DIR_BIAS:
		return 1 if d.x > 0.0 else 3
	if ay > ax * TAB_DIR_BIAS:
		return 0 if d.y < 0.0 else 2
	return -1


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
	for part in [terrain,_stream_tiles,field_column,ground_items]:
		if part is Node3D and part.visible:
			_map_world.append(part)
			part.hide()


func _open_map() -> void:
	if map_open or _soul:
		return
	_short_interact = false
	if player != null:
		player.set("world_ui_blocked", true)
	if compass != null:
		compass.visible = false
	atlas.open(_player_lonlat())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for hud in [hud_minimap,clock_label,info_label,city_hint,soul_hint,_army_status]:
		if hud is CanvasItem:
			_map_hud.append(hud)
			hud.modulate.a = 0.0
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
	for hud in _map_hud:
		if is_instance_valid(hud):
			hud.modulate.a = 1.0
	_map_hud.clear()
	if recruit_street != null:
		recruit_street.show_labels(true)
	# 回到游戏就把鼠标锁回去，否则关图后摄像机不跟鼠标
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 点到点名的定居点时（from_place=true）：城址常常贴海，2.4 km 底图会把那一格判成水，
## 这时把目标吸附到最近的陆地，而不是直接拒绝。自由右键落的旅行标仍然按海面拦截。
## 能不能落脚：既不是海（掩膜），高程也不低于海平面（2.4 km 底图会把贴海的城址判成水下）
func _land_ok(ll: Vector2) -> bool:
	return not TG.is_water(ll.x, ll.y) and TG.dem_at(ll.x, ll.y) >= 0.5


func _snap_to_land(ll: Vector2) -> Vector2:
	if _land_ok(ll):
		return ll
	var cosl := maxf(cos(deg_to_rad(ll.y)), 0.2)
	for r in [0.02, 0.04, 0.08, 0.12, 0.2, 0.3]:
		for k in 12:
			var a := TAU * float(k) / 12.0
			var p := Vector2(ll.x + cos(a) * r / cosl, ll.y + sin(a) * r)
			if _land_ok(p):
				return p
	return ll


func _travel_ll(ll: Vector2, from_place := false) -> void:
	if _traveling or campaign.active_battle or player == null or player.is_defeated():
		return
	var speed := _march_km_per_day()
	if speed <= 0.0 or not is_finite(speed):
		if map_open:
			_close_map()
		toast("负重超过上限两成，请先减轻行装或购置车马")
		return
	var dest := _snap_to_land(ll) if from_place else ll
	if not _land_ok(dest):
		toast("那里是海面，无法前往")
		return
	_traveling = true
	_close_map()
	player.set("world_ui_blocked", true)
	var dist_km := WorldLocation.distance_km(_player_lonlat(), dest)
	var days := maxf(dist_km / speed, 0.5)
	_show_boot("正在前往……行程 %d 公里（%d 公里/日），约 %s 日"
			% [int(round(dist_km)), int(_march_km_per_day()), _cn(int(round(days)))])
	boot_layer.set_progress(0.02)
	await get_tree().process_frame
	await get_tree().process_frame

	# 快速旅行消耗的是游戏时间，不是无代价传送
	world_time.advance(days * WorldTime.DAY)
	terrain.center_lon = dest.x
	terrain.center_lat = dest.y
	terrain.prepare_stream_region()
	_exit_soul()
	var tsp := _spawn_position()
	_stream_tiles.reset_region(tsp)
	tsp.y = _stream_tiles.walk_y(tsp.x, tsp.z) + 0.2
	var mount: Node3D = player.get("mount_horse")
	if bool(player.get("riding")) and mount != null:
		var horse_sp := tsp + Vector3(1.5, 0.1, 1.5)
		horse_sp.y = _stream_tiles.walk_y(horse_sp.x, horse_sp.z) + 0.3
		mount.global_position = horse_sp
	player.global_position = Vector3(tsp.x, tsp.y + _debug_up, tsp.z)
	_refresh_region(true, true)
	# 不把上一区域的下落速度带到新落点。
	if mount != null and is_instance_valid(mount):
		mount.velocity = Vector3.ZERO
	player.velocity = Vector3.ZERO
	_traveling = false

	boot_layer.set_message("正在抵达……")
	boot_layer.set_progress(0.9)
	await get_tree().process_frame
	var _t0 := Time.get_ticks_usec()
	_update_hud()
	_t_hud = Time.get_ticks_usec() - _t0
	_update_sun()
	toast("行 %d 公里，历时 %s 日" % [int(round(dist_km)), _cn(int(round(days)))])
	print("[旅行] -> %.2f, %.2f（%.0f 公里，%.1f 日）" % [ll.x, ll.y, dist_km, days])

	# 跨区域旅行：旧区域的敌兵不保留
	_mini_pos = Vector2(1e9, 1e9)

	_hide_boot()
	player.set("world_ui_blocked", false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_save_game()
	await get_tree().process_frame


# ---------------- 绘制 ----------------
## 方位条：以正北为 0，顺时针。视野约 ±110°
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
	return fposmod(-rad_to_deg(_cam_yaw()), 360.0)


func _draw_compass() -> void:
	if player == null:
		return
	var w: float = compass.size.x
	var h: float = compass.size.y
	var cx := w * 0.5
	var cy := h * 0.5
	var ppd := 2.4          # 像素 / 度
	var heading := _compass_heading()

	# 底板（两端渐隐）
	compass.draw_texture_rect(_compass_tex, Rect2(0, 4, w, h - 4), false)
	compass.draw_line(Vector2(cx - 210, h - 2), Vector2(cx + 210, h - 2), Color(0.72, 0.62, 0.40, 0.40), 1.0)

	var font: Font = compass.get_theme_default_font()
	var fsz := 13

	# 刻度：每 15° 一根，45° 的写方位名
	for deg in range(0, 360, 15):
		var d := fposmod(float(deg) - heading + 180.0, 360.0) - 180.0
		if absf(d) > 100.0:
			continue
		var x := cx + d * ppd
		var major := deg % 45 == 0
		var col := Color(0.92, 0.84, 0.62, 0.92 if major else 0.45)
		var len := 7.0 if major else 4.0
		compass.draw_line(Vector2(x, h - 4), Vector2(x, h - 4 - len), col, 1.5 if major else 1.0)
		if major:
			var nm: String = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"][deg / 45]
			var ts: Vector2 = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			compass.draw_string(font, Vector2(x - ts.x * 0.5, h - 14), nm,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.95, 0.88, 0.68, 0.95))

	# 中心指示
	compass.draw_colored_polygon(PackedVector2Array([
		Vector2(cx, h - 2), Vector2(cx - 5, h + 5), Vector2(cx + 5, h + 5)]),
		Color(0.96, 0.82, 0.48))
	compass.draw_line(Vector2(cx, 4), Vector2(cx, h - 4), Color(0.96, 0.82, 0.48, 0.35), 1.0)

	# 地标：城市 + 旅行标
	var marks: Array = []
	if terrain != null:
		for c in TG.cities():
			marks.append([Vector2(float(c["lon"]), float(c["lat"])), Color(0.90, 0.72, 0.38), str(c["name"])])

	for m in marks:
		var ll: Vector2 = m[0]
		var dx: float = (ll.x - terrain.center_lon) * 111320.0 * cos(deg_to_rad(terrain.center_lat))
		var dz: float = -(ll.y - terrain.center_lat) * 110540.0
		var brg := fposmod(rad_to_deg(atan2(dx, -dz)), 360.0)
		var d2 := fposmod(brg - heading + 180.0, 360.0) - 180.0
		if absf(d2) > 105.0:
			continue
		var mx := cx + d2 * ppd
		compass.draw_colored_polygon(PackedVector2Array([
			Vector2(mx, 5), Vector2(mx + 4, 10), Vector2(mx, 15), Vector2(mx - 4, 10)]), m[1])


	if field_column != null and not _soul:
		var at := field_column.waiting_offset()
		if at.length()>6.0:
			var relative := wrapf(rad_to_deg(atan2(at.x,-at.y))-heading,-180,180)
			var x := cx+clampf(relative,-81.0,81.0)*ppd
			var label := ("马车" if campaign.carts>0 else "部队")+"  %d 米" % roundi(at.length())
			if absf(relative)>81.0:
				label = "‹  "+label if relative<0.0 else label+"  ›"
			var tint := Color("f2d49a")
			var span := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
			var text_at := Vector2(x-span*0.5,h+26.0)
			compass.draw_string_outline(font,text_at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,4,Color("161817"))
			compass.draw_string(font,text_at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,tint)
			if absf(relative)<=81.0:
				var marker := Vector2(x,h+4.0)
				compass.draw_circle(marker,4.5,Color("20180e"))
				compass.draw_circle(marker,3.5,tint,false,1.4,true)
				compass.draw_circle(marker,1.2,tint)


func _draw_minimap() -> void:
	var c := Vector2(90.0, 90.0)
	var R := 88.0
	# 方形漆底（原来画成圆镜，2026-11-21 用户要求改方形）
	hud_minimap.draw_rect(Rect2(c - Vector2(R + 3.0, R + 3.0), Vector2(R + 3.0, R + 3.0) * 2.0),
			Color(0.12, 0.10, 0.07, 0.97))

	if terrain != null:
		var n := 26
		var span := 1200.0
		var cell := span * 2.0 / float(n)
		var ppm := R / span
		var pcx: float = player.global_position.x if player != null else 0.0
		var pcz: float = player.global_position.z if player != null else 0.0
		var lim := span * 0.97
		for gy in n:
			for gx in n:
				var wx := (float(gx) - float(n) * 0.5 + 0.5) * cell
				var wz := (float(gy) - float(n) * 0.5 + 0.5) * cell
				if absf(wx) > lim or absf(wz) > lim:
					continue
				var ll: Vector2 = terrain.lonlat_of(pcx + wx, pcz + wz)
				var hh: float = TG.dem_at(ll.x, ll.y)
				var lk: int = TG.landform_kind(ll.x, ll.y, hh)
				var col := Color(0.26, 0.33, 0.40) if hh < -8.0 else TG.landform_color(lk)
				var lum := 0.70 + clampf((hh + 300.0) / 4200.0, 0.0, 1.0) * 0.50
				col = Color(col.r * lum, col.g * lum, col.b * lum)
				var p := c + Vector2(wx, wz) * ppm
				var sz: float = maxf(cell * ppm + 0.7, 2.2)
				hud_minimap.draw_rect(Rect2(p - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), col)

		# 城市
		for ct in TG.cities():
			var cx: float = (float(ct["lon"]) - terrain.center_lon) * 111320.0 * cos(deg_to_rad(terrain.center_lat))
			var cz: float = -(float(ct["lat"]) - terrain.center_lat) * 110540.0
			var lx := (cx - pcx) * ppm
			var lz := (cz - pcz) * ppm
			if absf(lx) < R - 12.0 and absf(lz) < R - 12.0:
				var cp := c + Vector2(lx, lz)
				hud_minimap.draw_rect(Rect2(cp - Vector2(3.5, 3.5), Vector2(7, 7)), Color(0.42, 0.17, 0.09))
				hud_minimap.draw_rect(Rect2(cp - Vector2(3.5, 3.5), Vector2(7, 7)), Color(0.92, 0.78, 0.44), false, 1.5)

	# 青铜方框（先秦铜镜感）
	var fr := Rect2(c - Vector2(R + 2.0, R + 2.0), Vector2(R + 2.0, R + 2.0) * 2.0)
	hud_minimap.draw_rect(fr, Color(0.40, 0.36, 0.22, 0.95), false, 4.0)
	hud_minimap.draw_rect(fr.grow(-1.4), Color(0.78, 0.66, 0.36, 0.85), false, 1.4)
	hud_minimap.draw_rect(fr.grow(-4.2), Color(0.16, 0.13, 0.09, 0.95), false, 1.6)

	# 玩家：朝北固定的箭头（北朝上，箭头随视角转）
	var yawv: float = _cam_yaw()
	var f := Vector2(-sin(yawv), -cos(yawv))
	var r := Vector2(-f.y, f.x)
	var tip := c + f * 10.0
	var bl := c - f * 5.0 + r * 6.0
	var br := c - f * 5.0 - r * 6.0
	hud_minimap.draw_colored_polygon(PackedVector2Array([tip, bl, br]), Color(0.98, 0.88, 0.50))
	hud_minimap.draw_polyline(PackedVector2Array([tip, bl, br, tip]), Color(0.32, 0.20, 0.09), 1.6)


## 天空 + 太阳 + 雾
func _setup_world() -> void:
	var we := WorldEnvironment.new()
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
	_env = env
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# 环境光兜底：天光之外再给一层冷色半球光，避免背光坡/阴影面在黄昏时发黑
	env.ambient_light_sky_contribution = 0.75
	env.ambient_light_color = Color(0.70, 0.75, 0.82)
	env.ambient_light_energy = 0.32
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = not (_flags.has("--no-fog") or _flags.has("--dbgnofog"))
	env.fog_light_color = Color(0.50, 0.60, 0.76)
	env.fog_density = 0.000052   # 近处清澈，远山随视距淡入同一片天色。
	env.fog_aerial_perspective = 0.83
	env.fog_sky_affect = 0.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.46
	# 自动曝光不在 Environment 上（那是 4.3 之前的 API），要挂在 Camera3D 的 CameraAttributes 上，
	# 见 _start_game 里拿到 _cam 之后。这里只留 ACES 与基础曝光。
	if _flags.has("--no-fog"):
		print("[诊断] 雾已关闭")
	we.environment = env
	add_child(we)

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


## ---------------- 存档 ----------------
const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 5   # 存档格式版本；字段有增减就 +1，并在 _migrate_save 里补迁移


func _save_snapshot() -> Dictionary:
	var local := player.global_position - terrain.global_position
	return {
		"v": SAVE_VERSION,
		"lon": terrain.center_lon,
		"lat": terrain.center_lat,
		"t": clock_min,
		"world_time": world_time.snapshot(),
		"armies": armies.snapshot(),
		"recruitment": recruitment.snapshot(),
		"campaign": campaign.snapshot(),
		"hero_health": float(player.get("health")),
		"defeated": bool(player.call("is_defeated")),
		"x": local.x,
		"y": local.y,
		"z": local.z,
		"yaw": player.rotation.y,
		"soul": _soul,
	}


func _save_game() -> void:
	if _debug_fresh or _save_read_only or _traveling or boot_layer != null:
		return
	if not is_inside_tree() or terrain == null or player == null:
		return
	if not player.is_inside_tree():
		return
	var d := _save_snapshot()
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "", true, true))
		f.close()


func _load_game() -> Dictionary:
	if _debug_fresh or not FileAccess.file_exists(SAVE_PATH):
		return {}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		_save_read_only = true
		return {}
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if not js is Dictionary or not WorldLocation.valid_origin(js) or not WorldLocation.valid_number(js.get("v", 0)) \
			or js.get("v", 0) < 0 or floorf(js.get("v", 0)) != js.get("v", 0):
		_save_read_only = true
		push_warning("主存档无法读取，本次不覆盖原档。")
		return {}
	var d: Dictionary = js
	var v: int = int(d.get("v", 0))
	if v > SAVE_VERSION:
		_save_read_only = true
		print("[存档] 版本 %d 比本程序(%d)新，忽略该存档" % [v, SAVE_VERSION])
		return {}
	if v < SAVE_VERSION:
		d = _migrate_save(d, v)
		print("[存档] 已从 v%d 迁移到 v%d" % [v, SAVE_VERSION])
	return d


## 旧存档迁移：加字段/改语义都在这里补
func _migrate_save(d: Dictionary, from_v: int) -> Dictionary:
	var out := d.duplicate(true)
	# 旧存档从读入那一刻开始计地区时间，不补算过去的国事。
	if from_v < 2:
		out["world_time"] = {}
		out["defeated"] = false
	if from_v < 3:
		# 旧主世界未保存逐兵名册。空编制不改变已经过的时间与熟人记录。
		out["armies"] = WorldArmies.empty_snapshot()
	if from_v < 4:
		out["recruitment"] = Recruitment.empty_snapshot()
	if from_v < 5:
		out["campaign"] = Campaign.empty_snapshot()
	out["v"] = SAVE_VERSION
	return out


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


# =====================================================================
#  世界时间
# =====================================================================
const MONTH_NAMES := ["正月", "二月", "三月", "四月", "五月", "六月",
		"七月", "八月", "九月", "十月", "十一月", "十二月"]
const SHICHEN := ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
const DIGITS := ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]


func _cn(n: int) -> String:
	if n <= 0:
		return "零"
	if n < 10:
		return DIGITS[n]
	if n < 20:
		return "十" + (DIGITS[n % 10] if n % 10 > 0 else "")
	if n < 100:
		if n % 10 == 0:
			return DIGITS[int(n / 10)] + "十"
		return DIGITS[int(n / 10)] + "十" + DIGITS[n % 10]
	return str(n)


func _clock_text() -> String:
	var total := maxf(clock_min, 0.0)
	var day_i := int(total / 1440.0)
	var hour := fmod(total, 1440.0) / 60.0
	var day := day_i % 30 + 1
	var month := (day_i / 30) % 12 + 1
	var year := WorldTime.year_text(total)
	var shi := int(floor((hour + 1.0) / 2.0)) % 12
	var date := ("初" if day <= 10 else "") + _cn(day)
	return "%s %s%s · %s时" % [year, MONTH_NAMES[month - 1], date, SHICHEN[shi]]


func _process(delta: float) -> void:
	# T24 性能基线：只打印，不改任何渲染/物理参数。每秒一行，10 行后自动退出。
	if _flags.has("--perf") and state == St.GAME and (boot_layer == null or not boot_layer.visible):
		_perf_acc += delta
		if _perf_acc >= 1.0:
			_perf_acc = 0.0
			_perf_n += 1
			print("[perf] fps=%.0f frame=%.1f draw=%.0f prim=%.0f objs=%.0f nodes=%.0f phys=%.2fms proc=%.2fms shapes=%d bodies=%d"
					% [Engine.get_frames_per_second(),
					delta * 1000.0,
					Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
					Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
					Performance.get_monitor(Performance.OBJECT_COUNT),
					Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
					float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0,
					float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0,
					_perf_shapes(),
					_perf_bodies()])
			if _perf_n >= 10:
				print("[perf] 结束（10 行）")
				get_tree().quit()
	_tab_hold_tick()
	if _flags.has("--proftime") and delta > 0.025:
		print("[proftime] 帧 %.1f ms | HUD %.1f ms | fps %.0f"
				% [delta * 1000.0, _t_hud / 1000.0, 1.0 / maxf(delta, 0.001)])
	# 主菜单里鼠标必须可见（IAS 的 player.gd 在 _ready 里会把鼠标捕获走）
	if state == St.MENU and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 星空/月亮穹顶跟着相机，保证永远在"天上"
	# —— 水下视角：镜头低于最近水面 → 蓝色雾 + 压暗（不做游泳）——
	if _env != null and _cam != null and terrain != null:
		var RS2 = load("res://scripts/terrain/river_surface.gd")
		var llx: Vector2 = terrain.lonlat_of(_cam.global_position.x, _cam.global_position.z)
		var lvl2: float = RS2.level(llx.x, llx.y)
		var uw: bool = lvl2 > -900.0 and _cam.global_position.y < lvl2
		if uw != _was_underwater:
			_was_underwater = uw
			if uw:
				_env.fog_density = 0.012
				_env.fog_light_color = Color(0.05, 0.16, 0.24)
				_env.tonemap_exposure = 0.40
			else:
				_env.fog_density = 0.000052
				_env.fog_light_color = Color(0.76, 0.80, 0.86)
				_env.tonemap_exposure = 0.46

	if _star_dome != null and player != null and player.get("camera_3d") != null:
		var cam3: Camera3D = player.get("camera_3d")
		_star_dome.global_position = cam3.global_position
		var want_r: float = cam3.far * 0.95
		var gm: SphereMesh = _star_dome.mesh as SphereMesh
		if gm != null and absf(gm.radius - want_r) > 1.0:
			gm.radius = want_r
			gm.height = want_r * 2.0
	if state == St.GAME and boot_layer == null and not _traveling:
		_refresh_region()
	if _bb_d != null:
		_bb_d.poll()
		if _bb_d.done() or Time.get_ticks_msec() - _bb_t0 > 120000:
			var ms := Time.get_ticks_msec() - _bb_t0
			print("[bench] bake_ms=", ms,
					"  texel/s=", int(524400.0 * 1000.0 / maxf(float(ms), 1.0)),
					"  tiles=", _bb_d.tiles_done, "/", _bb_d.tiles_total)
			_bb_d = null
			get_tree().quit()
		return
	if _flags.has("--prof"):
		_prof_t += delta
		_prof_max = maxf(_prof_max, delta)
		if _prof_t >= 0.25:
			print("[prof] %d ms 最长帧 %.1f ms（%.0f fps）" % [Time.get_ticks_msec(),
					_prof_max * 1000.0, 1.0 / maxf(_prof_max, 0.001)])
			_prof_t = 0.0
			_prof_max = 0.0
	if _soul:
		_soul_fly(delta)
		_soul_release_moves()
		# 灵魂模式以前在这里直接 return，导致方位尺和左下角坐标都不更新；
		# 现在按灵魂相机的朝向/位置刷新（用户 2026-12-12 报）
		if compass != null and _cam != null:
			compass.visible = not map_open
			var cy2: float = _cam_yaw()
			if absf(cy2 - _compass_yaw) > 0.0004:
				_compass_yaw = cy2
				compass.queue_redraw()
		_update_hud()
		return
	atlas.tick(delta)
	if _debug_air > 0.0 and player != null:
		player.velocity = Vector3.ZERO
		player.global_position = Vector3(player.global_position.x, _debug_air_y, player.global_position.z)
	if state != St.GAME:
		return
	if compass != null and player != null:
		compass.visible = not map_open      # 3D 世界显示方位标，地图里隐藏
		var cy: float = _cam_yaw()
		if absf(cy - _compass_yaw) > 0.0004:
			_compass_yaw = cy
			compass.queue_redraw()
	if not _traveling and boot_layer == null:
		world_time.advance(delta * WorldTime.RATE)
		if recruit_street != null:
			var allow := not sheet_open and not map_open and not wait_menu.visible and not tab_held \
					and (journey == null or not journey.town_menu.expanded)
			recruit_street.tick(delta, allow)
			if field_column != null:
				field_column.tick(delta,allow and recruit_street._nearest < 0, sheet_open and sheet_panel.cargo.visible)
			if ground_items != null:
				ground_items.tick(delta, allow and recruit_street._nearest < 0 and (field_column == null or field_column._shown == 0))
			if city_hint != null:
				var guide := recruit_street.guide if recruit_street.inside() else ""
				var caption := _hint_now
				if journey != null and recruit_street.inside():
					caption = ""
					if campaign.job.get("to") == recruit_street.place.get("id"):
						caption += "　J 交信"
				if guide != "":
					caption = guide if caption.is_empty() else caption + "　·　" + guide
				if journey != null and journey.town_menu.expanded:
					caption = ""
				if city_hint.text != caption:
					city_hint.text = caption
					city_hint.visible = caption != ""
	if sheet_open and army_sheet.visible:
		_refresh_army_sheet()
	_clock_acc += delta
	if _clock_acc < 0.25:
		return
	_clock_acc = 0.0
	if compass != null and field_column != null:
		compass.queue_redraw()
	if sheet_open:
		sheet_panel.refresh()
	var _t0 := Time.get_ticks_usec()
	_update_hud()
	_t_hud = Time.get_ticks_usec() - _t0
	_update_sun()
	if hud_minimap != null and player != null:
		var pp := Vector2(player.global_position.x, player.global_position.z)
		var my: float = _cam_yaw()
		if pp.distance_to(_mini_pos) > 12.0 or absf(my - _mini_yaw) > 0.08:
			_mini_pos = pp
			_mini_yaw = my
			hud_minimap.queue_redraw()
	_flash = maxf(_flash - delta * 1.8, 0.0)
	_rescue()


## 每移动 20 米更新一次。快速旅行和读档在落地时立即判定。
func _refresh_region(force := false, relocated := false) -> void:
	if player == null or terrain == null:
		return
	var pos := Vector2(player.global_position.x, player.global_position.z)
	if not force and pos.distance_squared_to(_region_last_pos) < 400.0:
		return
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
	if city_hint == null:
		return
	var label := ""
	if not town.is_empty():
		label = town.name
		if town.country != "":
			label += " · " + town.country
		if town.parent != "" and town.parent != town.country:
			label += " · " + town.parent
	if label != _hint_now:
		_hint_now = label
		city_hint.text = label
		city_hint.visible = label != ""


func _can_wheel() -> bool:
	return state == St.GAME and not (sheet_open or map_open or _soul or _traveling) \
			and boot_layer == null and is_instance_valid(player) and not player.is_defeated() \
			and is_instance_valid(journey) and not journey.book.visible and not journey.town_menu.expanded \
			and not (pause_menu.visible or wait_menu.visible or settings_menu.visible or recruit_dialog.visible)


func _tab_hold_tick() -> void:
	if _tab_since < 0 or tab_held:
		return
	if not _can_wheel():
		_tab_since = -1
		return
	if Time.get_ticks_msec() - _tab_since < TAB_HOLD_MS:
		return
	_tab_since = -1
	tab_held = true
	tab_sel = -1
	_tab_acc = Vector2.ZERO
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
	var where := (_hint_now + "　　　") if _hint_now != "" else ""
	tab_cross.open(where + _clock_text())


func _cancel_wheel() -> void:
	_short_interact = false
	_tab_since = -1
	if not tab_held:
		return
	tab_held = false
	tab_sel = -1
	_tab_acc = Vector2.ZERO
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


func _wheel_input(event: InputEvent) -> void:
	var want := -1
	if event is InputEventMouseMotion:
		# 短窗平滑，快速斜划可直接改选相邻方向。
		_tab_acc = _tab_acc * 0.55 + event.relative
		want = _tab_dir_of_motion(_tab_acc)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_cancel_wheel()
		return
	elif event is InputEventKey and not event.echo:
		if event.keycode == KEY_TAB and not event.pressed:
			var choice := tab_sel
			_cancel_wheel()
			match choice:
				0:
					if journey != null:
						journey.show_page("study")
				1: _open_sheet("char")
				2: _open_map()
				3: _open_sheet("bag")
			return
		if event.pressed and event.keycode == KEY_ESCAPE:
			_cancel_wheel()
			return
		if event.pressed:
			want = [KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT].find(event.keycode)
			if want != -1:
				_tab_acc = Vector2.ZERO
	if want != -1 and want != tab_sel:
		tab_sel = want
		tab_cross.point_to(want)


func _update_hud() -> void:
	if _flags.has("--fps"):
		print("[帧率] %.1f fps  绘制调用 %d  三角形 %d" % [Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	if clock_label == null or terrain == null:
		return
	clock_label.text = _clock_text()
	# 使用玩家或观察相机当前位置的经纬度
	var clon: float = terrain.center_lon
	var clat: float = terrain.center_lat
	var ref_pos: Vector3 = _soul_pos if _soul else (player.global_position if player != null else Vector3.ZERO)
	if _soul or player != null:
		var ll2: Vector2 = terrain.lonlat_of(ref_pos.x, ref_pos.z)
		clon = ll2.x
		clat = ll2.y
	var h: float = TG.macro_height(clon, clat)
	if _stream_tiles != null:
		var ground: float = _stream_tiles.surface_y(ref_pos.x,ref_pos.z)
		if is_finite(ground):
			h = ground
	var b: int = TG.biome_at(clon, clat, h)
	var lf: int = TG.landform_kind(clon, clat, h)
	info_label.text = "东经 %.4f°  北纬 %.4f°   海拔 %d 米   %s · %s" % [
			clon, clat, int(round(h)), TG.biome_name(b), TG.LF_NAMES[clampi(lf, 0, TG.LF_COUNT - 1)]]


## 太阳按时辰走：6:00 东升，18:00 西落，夜里只剩一点冷光
func _update_sun() -> void:
	if _sun == null:
		return
	var hour := fmod(maxf(clock_min, 0.0), 1440.0) / 60.0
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
	if _env != null:
		_env.ambient_light_energy = lerpf(0.22, 1.25, lt)
		_env.fog_light_color = Color(0.76, 0.80, 0.86).lerp(Color(0.05, 0.07, 0.12), 1.0 - lt)


func toast(s: String) -> void:
	if toast_label == null:
		return
	toast_label.text = s
	toast_label.visible = true
	toast_timer.start()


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
