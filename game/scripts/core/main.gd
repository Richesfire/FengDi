extends Node3D

const Palace := preload("res://scripts/core/palace_ui.gd")
const GP := preload("res://scripts/core/game_paths.gd")
## 主控：主菜单 → 游戏；小地图、Tab 轮盘与城务、大地图与世界时间

const TG := preload("res://scripts/world/terrain_gen.gd")
const CityScript := preload("res://scripts/world/city.gd")
const LFDB := preload("res://scripts/world/landform_db.gd")
## 聚落图标：直接用原始 PNG，换图不用重新导入
const ICON_DIR := "res://assets/map_icons"
static var _icon_cache := {}
const MapDetail := preload("res://scripts/world/map_detail.gd")
const TestHarness := preload("res://scripts/core/test_harness.gd")

## 世界地图逻辑尺寸（屏幕矩形按它算；纹理可以更高清地拉伸上去）
const LAT_LIMIT := 85.0      # 裁掉极区（等距圆柱在极点会拉伸）
const MAP_W := 2048
const MAP_H := 1024
## 启动先用这个分辨率快速出图，再在后台线程烘高清版
const MAP_BOOT_W := 1024
const MAP_BOOT_H := 512
const MAP_HI_W := 4096
const MAP_HI_H := 2048

const WorldTime := preload("res://scripts/world/world_time.gd")
const WorldArmies := preload("res://scripts/world/world_armies.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const CampaignController := preload("res://scripts/core/campaign_controller.gd")
const Recruitment := preload("res://scripts/world/recruitment.gd")
const RecruitStreet := preload("res://scripts/world/recruit_street.gd")
const CommandMenu := preload("res://scripts/core/command_menu.gd")
var commands: CommandMenu
const GroundItems := preload("res://scripts/world/ground_items.gd")
const FieldColumn := preload("res://scripts/world/field_column.gd")
const RecruitDialog := preload("res://scripts/core/recruit_dialog.gd")
const InformationSheet := preload("res://scripts/core/information_sheet.gd")
const DirectionWheel := preload("res://scripts/core/direction_wheel.gd")
const ArmySheet := preload("res://scripts/core/army_sheet.gd")
const WorldRegions := preload("res://scripts/world/world_regions.gd")
const DefeatScreen := preload("res://scripts/core/defeat_screen.gd")
## 行军速度表（公里/天）：依据 文工作区\机制\00_时间与世界时钟_V0.2.md §3
## 快速旅行按它折算耗时；带不带部队/辎重是真实选择，不只是数字
const MARCH_KM_SOLO := 70.0        # 单人快马轻装
const MARCH_KM_SOLO_PLAIN := 50.0  # 单人常速（还没接：单人默认取快马轻装）
const MARCH_KM_MOUNTED := 40.0     # 骑马 + 少量随从（还没接）
const MARCH_KM_PARTY := 30.0       # 带部队步行
const MARCH_KM_CART := 22.0        # 带辎重车
## 玩家离网格中心超过这个距离就重建（碰撞跟着玩家走）
const RECENTER_R := 4000.0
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
var _soul_horse: Node3D
const SOUL_SPEED := 150.0

var ui_layer: CanvasLayer
var menu_box: Control
var hud_minimap: Control
var _prof_frame := false
var _t_hud := 0
var compass: Control
var _compass_yaw := 1e9
var _compass_tex: GradientTexture2D
var tab_cross: DirectionWheel
var map_root: Control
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
var _stream_tiles: Node = null
var _stream_on := true
var _debug_center := Vector2(INF, INF)
var _debug_up := 0.0          # --up=米：把出生点抬高，调试看水面/地形用
var _debug_fresh := false
var _save_read_only := false
var _debug_soul := false
var _debug_shot := ""
var _debug_shot_delay := 3.0
var _debug_shots: Array = []
var _preview_args: Array = []
var city_panel: Control
var city_tip: Control
var _panel_city: Dictionary = {}
var _panel_village: Dictionary = {}
var _panel_place: Dictionary = {}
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
var city_labels: Array = []
var soul_hint: Label
var _flash := 0.0
var _mini_pos := Vector2(1e9, 1e9)
var _mini_yaw := 999.0
var _traveling := false
var boot_layer: CanvasLayer
var boot_label: Label
var boot_bar: Control
var settings_menu: Control
var wait_menu: Control
var pause_menu: Control
var _boot_progress := 0.0
var _boot_spin := 0.0
var _recentering := false
var _map_thread: Thread
var _map_hi_done := false
var _map_hi: Array = []
var map_surface: ColorRect
var map_view: Control
var _vil_key := Vector2i(99999, 99999)
var map_hydro: Control
var _settle: Array = []
var _settle_thin: Array = []
var _settle_idx: Dictionary = {}
var _settle_loaded := false
var _settle_water: Array = []
var _city_links: Array = []
var _tm := {}
var _tm_n := 0
var _content_w := 1.0
var _content_h := 1.0
var _vil_cache: Array = []
var _hover: Dictionary = {}
var _pin_probed := false
var map_backdrop: TextureRect
var _map_shader_ok := false
var _map_mat: ShaderMaterial
var _dead := false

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
var map_open := false
var map_center := Vector2(113.72, 36.00)   # 地图中心经纬度
var map_zoom := 1.0
var pin_ll := Vector2(INF, INF)   # 旅行标：经纬度（钉在地图上）
var has_pin := false
var loading_box: Control = null
var dragging := false
var _press_pos := Vector2.ZERO
var pin_drag := false
var _world_tex: ImageTexture = null
var _shade_tex: ImageTexture = null

# —— 高倍细节层：zoom 大时按真源现烘“可见屏幕+外扩”，分块流式填进来 ——
const DETAIL_ZOOM := 9999.0   # 细节层停用（改矢量地形，用户 2026-11-19）
const DETAIL_SCALE := 2.0     # 细档：2 屏幕像素 / texel（靠距离场保持边缘柔和）
const DETAIL_SCALE_CO := 2.0  # 粗档也用 2 屏幕像素 / texel
const DETAIL_KEEP := 4        # 缓存几个窗口（拖回去直接命中）
const DETAIL_MARGIN := 8.0    # 边缘多烘几像素，避免采样到边界
var _detail: MapDetail = null       # 正在烘/最近烘好的窗口
var _detail_shown := false
var _detail_off := false
var _detail_dbg := 0
var _dump_detail := ""      # --dumpdetail=路径：细节层烘完后存 PNG（对位/查色用）
var _pan_test := Vector2.ZERO       # --pan=dx,dy：开图 5 秒后平移这么多像素（测流式）
var _zoom_test := 0.0               # --zoomto=Z：开图 5 秒后切到这个倍率
var _pan_acc := 0.0
var _vel_px := Vector2.ZERO
var _prev_center := Vector2(1e9, 1e9)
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
	_parse_args()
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
	_vec_on = not _flags.has("--novec")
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
		_world_stats()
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
			_take_shot(a.substr(11), 0.4)
	await get_tree().process_frame
	_setup_world()
	_build_ui()
	_boot_text("正在烘焙世界地图……")
	await get_tree().process_frame
	_build_world_tex()
	var uargs := _argv
	if not _preview_args.is_empty():
		_th()._preview_tile(float(_preview_args[0]), float(_preview_args[1]), float(_preview_args[2]),
				int(_preview_args[3]), String(_preview_args[4]))
		return
	if uargs.has("--start") or uargs.has("--bugtest"):
		_boot_text("正在生成地形……")
		await get_tree().process_frame
		await get_tree().process_frame
		await _start_game()
		print("[启动] 世界就绪 %d ms" % Time.get_ticks_msec())
		if _flags.has("--collprobe") or _argv.has("--collprobe"):
			var until := Time.get_ticks_msec() + 90000
			while _stream_tiles != null and _stream_tiles._near_done < 0 and Time.get_ticks_msec() < until:
				await get_tree().physics_frame
			var passed := false
			if _stream_tiles != null and _stream_tiles._near_done >= 0:
				var check: Dictionary = _stream_tiles.probe_collision()
				passed = check.n == 100 and check.over == 0 and check.seams.pairs > 0 and check.seams.peak <= 0.001
			print("[流式验收] ", "PASS" if passed else "FAIL")
			get_tree().quit(0 if passed else 1)
			return
		if uargs.has("--bugtest"):
			_th()._bug_test()
		elif _debug_shot != "":
			_take_shot(_debug_shot, _debug_shot_delay)
		_run_shots()
		if uargs.has("--mapbench"):
			_th()._map_bench()
	else:
		_hide_boot()
		if _debug_shot != "":
			_take_shot(_debug_shot, _debug_shot_delay)
		_run_shots()

	_bug_unused()


## 灵魂观察（世界侧功能，不属于 IAS 玩家）
func _enter_soul() -> void:
	if _soul or player == null:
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


## 把 IAS 的 8 个敌人搬到咸阳（围绕玩家传送落点），配置照抄 IAS main.tscn
func _spawn_guards() -> void:
	if player == null:
		return
	var ps: PackedScene = load("res://action/scenes/enemy.tscn")
	if ps == null:
		return
	var specs := [
		{"n": "AttackLeft", "dir": "left", "blk": false},
		{"n": "AttackRight", "dir": "right", "blk": false},
		{"n": "AttackUp", "dir": "up", "blk": false},
		{"n": "AttackThrust", "dir": "thrust", "blk": false},
		{"n": "BlockLeft", "dir": "left", "blk": true},
		{"n": "BlockRight", "dir": "right", "blk": true},
		{"n": "BlockUp", "dir": "up", "blk": true},
		{"n": "BlockDown", "dir": "down", "blk": true},
	]
	var center := player.global_position
	for i in specs.size():
		var sp: Dictionary = specs[i]
		var e: Node3D = ps.instantiate()
		e.name = String(sp["n"])
		add_child(e)
		# 不再强制 test_* 行为：交给 IAS 的敌人原生 AI（绕圈/攻击/挡反）
		e.set("attack_cooldown", 0.5)
		var ang := TAU * float(i) / float(specs.size())
		var pos := center + Vector3(cos(ang), 0.0, sin(ang)) * 6.0
		pos.y = terrain.height_xyz(pos.x, pos.z, 6.0) + 0.05
		e.global_position = pos
	print("[咸阳] 布防 ", specs.size(), " 名")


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
		elif a == "--nodetail":
			_detail_off = true
		elif a.begins_with("--dbgdetail="):
			_detail_dbg = int(a.substr(12))
		elif a.begins_with("--dumpdetail="):
			_dump_detail = a.substr(13)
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
				_pan_test = Vector2(float(pp[0]), float(pp[1]))
		elif a.begins_with("--zoomto="):
			_zoom_test = float(a.substr(9))
		i += 1


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	# 主菜单与设置页共用关中暮景，退场后停止视差。
	var title_screen := preload("res://scripts/core/title_screen.gd").new()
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

	# 目的地面板（点城市/聚落/关城/汉县后弹出）：贴在地图内容区的左上角，
	# 不是屏幕左上角（时间/坐标 HUD 在地图外，不会打架）。
	# 位置每帧由 _place_map_panel() 按 content_rect 重算，所以拖动/缩放时它跟着地图走。
	city_panel = Control.new()
	# 贴右上角（不随地图缩放移动）
	city_panel.anchor_left = 1.0
	city_panel.anchor_top = 0.0
	city_panel.anchor_right = 1.0
	city_panel.anchor_bottom = 0.0
	city_panel.offset_left = -316.0
	city_panel.offset_top = 8.0
	city_panel.offset_right = -16.0
	city_panel.offset_bottom = 438.0
	city_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	city_panel.visible = false
	ui_layer.add_child(city_panel)
	var cp_bg := Panel.new()
	cp_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var cp_st := StyleBoxFlat.new()
	cp_st.bg_color = Color(0.12, 0.10, 0.07, 0.97)
	cp_st.border_color = Color(0.62, 0.50, 0.28)
	cp_st.set_border_width_all(2)
	cp_st.set_corner_radius_all(3)
	cp_bg.add_theme_stylebox_override("panel", cp_st)
	city_panel.add_child(cp_bg)
	var cp_title := Label.new()
	cp_title.name = "Title"
	cp_title.position = Vector2(0, 12)
	cp_title.size = Vector2(300, 34)
	cp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cp_title.add_theme_font_size_override("font_size", 22)
	cp_title.add_theme_color_override("font_color", Color(0.94, 0.84, 0.58))
	city_panel.add_child(cp_title)
	# 副标题：关城/邑的类别与年代（城市与村庄留空）
	var cp_sub := Label.new()
	cp_sub.name = "Sub"
	# 展示图（定居点详情页的图，之后按配置表的 image 字段换）
	var cp_pic := TextureRect.new()
	cp_pic.name = "Pic"
	cp_pic.position = Vector2(16, 64)
	cp_pic.size = Vector2(268, 146)
	cp_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cp_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cp_pic.texture = _settle_icon("city")
	city_panel.add_child(cp_pic)
	cp_sub.position = Vector2(0, 46)
	cp_sub.size = Vector2(300, 16)
	cp_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cp_sub.clip_text = true
	cp_sub.add_theme_font_size_override("font_size", 12)
	cp_sub.add_theme_color_override("font_color", Color(0.74, 0.66, 0.50))
	city_panel.add_child(cp_sub)
	var cp_desc := Label.new()
	cp_desc.name = "Desc"
	cp_desc.position = Vector2(18, 220)
	cp_desc.size = Vector2(264, 78)
	cp_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cp_desc.add_theme_font_size_override("font_size", 14)
	cp_desc.add_theme_color_override("font_color", Color(0.80, 0.73, 0.58))
	city_panel.add_child(cp_desc)
	for i in 2:
		var b := Button.new()
		b.name = "Opt%d" % i
		b.position = Vector2(24, 244 + i * 50)
		b.size = Vector2(252, 38)
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_color_override("font_color", Color(0.90, 0.82, 0.60))
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.20, 0.16, 0.11, 0.95)
		bs.border_color = Color(0.46, 0.37, 0.22)
		bs.set_border_width_all(1)
		b.add_theme_stylebox_override("normal", bs)
		var bh := bs.duplicate() as StyleBoxFlat
		bh.bg_color = Color(0.42, 0.24, 0.15, 0.98)
		bh.border_color = Color(0.72, 0.58, 0.32)
		b.add_theme_stylebox_override("hover", bh)
		b.add_theme_stylebox_override("pressed", bh)
		city_panel.add_child(b)
	city_panel.get_node("Opt0").text = "快速前往"
	city_panel.get_node("Opt1").text = "查看详情"
	city_panel.get_node("Opt0").pressed.connect(func() -> void: _city_go("street"))
	city_panel.get_node("Opt1").pressed.connect(func() -> void: _city_go("yamen"))
	city_panel.visible = false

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

	# 帐内背景：暗暖色渐变 + 四角压暗，遮住后面的三维世界
	map_backdrop = TextureRect.new()
	map_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	map_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_grad := Gradient.new()
	bg_grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	bg_grad.colors = PackedColorArray([
		Color(0.22, 0.15, 0.10), Color(0.11, 0.075, 0.05), Color(0.035, 0.028, 0.020)])
	var bg_tex := GradientTexture2D.new()
	bg_tex.gradient = bg_grad
	bg_tex.fill = GradientTexture2D.FILL_RADIAL
	bg_tex.fill_from = Vector2(0.5, 0.42)
	bg_tex.fill_to = Vector2(1.1, 0.42)
	bg_tex.width = 256
	bg_tex.height = 256
	map_backdrop.texture = bg_tex
	map_backdrop.visible = false
	ui_layer.add_child(map_backdrop)

	# 水系层（裁剪到内容区，单次绘制）
	map_hydro = Control.new()
	map_hydro.clip_contents = true
	map_hydro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_hydro.draw.connect(_draw_hydro_layer)
	map_hydro.visible = false
	ui_layer.add_child(map_hydro)

	# 卷轴内容区（裁剪，超出部分不显示）
	map_view = Control.new()
	map_view.clip_contents = true
	map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(map_view)

	# 大地图：着色器直绘（逐像素读高程），失败再退回烘焙纹理
	map_surface = ColorRect.new()
	map_surface.color = Color(0.26, 0.33, 0.40, 1.0)   # 边缘 1px 用海色，避免白线
	map_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_surface.visible = false
	map_view.add_child(map_surface)
	if map_hydro != null:
		ui_layer.move_child(map_hydro, map_view.get_index() + 1)
	_setup_map_shader()

	# 大地图（标记/经纬网/边框画在这一层，位于 map_surface 之上）
	map_root = Control.new()
	map_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_root.visible = false
	map_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map_root.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED   # 布纹用平铺贴图画
	ui_layer.add_child(map_root)
	map_root.draw.connect(_draw_map)
	for c in TG.cities():
		var lb := Label.new()
		lb.text = String(c["name"])
		lb.add_theme_font_size_override("font_size", 18)
		lb.add_theme_color_override("font_color", Color(0.42, 0.20, 0.12))
		lb.visible = false
		map_root.add_child(lb)
		lb.visible = false
		city_labels.append(lb)


	_build_menus()


## 设置面板 + 暂停菜单（主菜单/游戏内共用）
func _build_menus() -> void:
	settings_menu = load("res://scripts/core/settings_menu.gd").new()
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

	pause_menu = load("res://scripts/core/pause_menu.gd").new()
	pause_menu.name = "PauseMenu"
	ui_layer.add_child(pause_menu)
	wait_menu = load("res://scripts/core/wait_menu.gd").new()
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


## 骑乘+灵魂自检：马在灵魂期间不能动，退出后人还在马上
func _debug_soul_ride_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var horse: Node3D = null
	for n in get_children():
		if String(n.name).begins_with("Horse"):
			horse = n as Node3D
			break
	if horse == null:
		print("[灵魂·骑乘] 没有 Horse，跳过")
		get_tree().quit()
		return
	player.global_position = horse.global_position + Vector3(0.0, 0.0, 1.2)
	for _i in 6:
		await get_tree().physics_frame
	var key := InputEventKey.new()
	key.keycode = KEY_F
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.12).timeout
	key.pressed = false
	Input.parse_input_event(key)
	await get_tree().create_timer(1.8).timeout
	var riding0: bool = bool(player.get("riding"))
	var hp0: Vector3 = horse.global_position
	_enter_soul()
	var cam0: Vector3 = _cam.global_position
	var wk := InputEventKey.new()
	wk.keycode = KEY_W
	wk.physical_keycode = KEY_W
	wk.pressed = true
	Input.parse_input_event(wk)
	var max_gap := 0.0
	for _k in 10:
		await get_tree().create_timer(0.1).timeout
		max_gap = maxf(max_gap, player.global_position.distance_to(horse.global_position))
	wk.pressed = false
	Input.parse_input_event(wk)
	var horse_moved: float = hp0.distance_to(horse.global_position)
	var cam_moved: float = cam0.distance_to(_cam.global_position)
	_exit_soul()
	await get_tree().create_timer(0.3).timeout
	var riding1: bool = bool(player.get("riding"))
	var gap: float = player.global_position.distance_to(horse.global_position)
	print("[灵魂·骑乘] 上马=%s 灵魂镜头位移=%.1f m 马位移=%.2f m（应≈0） 人马最大距=%.1f m 退出后骑马=%s → %s"
			% [str(riding0), cam_moved, horse_moved, max_gap, str(riding1),
			"PASS" if riding0 and cam_moved > 5.0 and horse_moved < 1.0 and max_gap < 5.0 and riding1 and gap < 5.0 else "FAIL"])
	get_tree().quit()


## 等待功能自检：T 打开 → 选 6 小时 → 时间应 +360 分钟
func _debug_wait_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var key := InputEventKey.new()
	key.keycode = KEY_T
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.2).timeout
	var opened: bool = wait_menu.visible
	var t0: float = clock_min
	_do_wait(6)
	await get_tree().create_timer(0.1).timeout
	var adv: float = clock_min - t0
	print("[等待] 面板=%s  +%.0f 分钟（应 360）→ %s"
			% [str(opened), adv, "PASS" if opened and absf(adv - 360.0) < 1.0 else "FAIL"])
	get_tree().quit()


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


## 灵魂模式自检：进入 → 前进/转视角 → 相机应移动、玩家不动 → 退出恢复
func _debug_soul_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var rot_before: Vector3 = _cam.global_rotation
	_enter_soul()
	await get_tree().create_timer(0.1).timeout
	var c0: Vector3 = _cam.global_position
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(120, 0)
	Input.parse_input_event(mm)
	var wk := InputEventKey.new()
	wk.keycode = KEY_W
	wk.physical_keycode = KEY_W
	wk.pressed = true
	Input.parse_input_event(wk)
	await get_tree().create_timer(0.8).timeout
	wk.pressed = false
	Input.parse_input_event(wk)
	var c1: Vector3 = _cam.global_position
	var moved_cam: float = c0.distance_to(c1)
	# Shift：只加速、不变焦
	var sk := InputEventKey.new()
	sk.keycode = KEY_SHIFT
	sk.physical_keycode = KEY_SHIFT
	sk.pressed = true
	Input.parse_input_event(sk)
	wk.pressed = true
	Input.parse_input_event(wk)
	var c_fast0: Vector3 = _cam.global_position
	await get_tree().create_timer(0.35).timeout
	var fast_dist: float = c_fast0.distance_to(_cam.global_position)
	var fov_shift: float = _cam.fov
	sk.pressed = false
	Input.parse_input_event(sk)
	print("[灵魂] Shift 时 FOV=%.1f（应 75）  0.35 s 位移 %.1f m" % [fov_shift, fast_dist])
	print("[灵魂] 相机位移 %.1f m，身体 physics=%s → %s"
			% [moved_cam, str(player.is_physics_processing()),
			"PASS" if moved_cam > 3.0 and player.is_physics_processing() else "FAIL"])
	_exit_soul()
	await get_tree().create_timer(0.2).timeout
	var ok_exit: bool = not _soul and not _cam.top_level and player.is_physics_processing()
	var view_err: float = rad_to_deg(rot_before.angle_to(_cam.global_rotation))
	print("[灵魂] 退出恢复 → %s（视角偏差 %.2f°）"
			% ["PASS" if ok_exit and view_err < 3.0 else "FAIL", view_err])
	get_tree().quit()


## 连续快速旅行压力测试：每次落地都应站在地形上、地形网格存在
func _debug_travel_torture() -> void:
	await get_tree().create_timer(1.0).timeout
	var pts := [Vector2(108.7, 34.33), Vector2(114.0, 36.2), Vector2(103.8, 36.0),
			Vector2(121.5, 31.2), Vector2(116.4, 39.9), Vector2(110.0, 30.0)]
	var fails := 0
	for i in pts.size():
		await _travel_ll(pts[i])
		await get_tree().create_timer(0.3).timeout
		var mesh_ok: bool = terrain.get("_mesh") != null
		var ll: Vector2 = terrain.lonlat_of(player.global_position.x, player.global_position.z)
		var gh: float = TG.height_ll(ll.x, ll.y, 0.0)
		var dy: float = player.global_position.y - gh
		var ok: bool = mesh_ok and absf(dy) < 6.0
		if not ok:
			fails += 1
		print("[旅行压测] 第 %d 站 %.2f,%.2f  地形网格=%s  离地高差=%.1f m  → %s"
				% [i + 1, pts[i].x, pts[i].y, str(mesh_ok), dy, "OK" if ok else "FAIL"])
	# 再来一轮：旅行到具体城址（走"从地名前往"的分支，会触发贴海吸附 + 城内落点）
	var city_pts: Array = []
	var cf := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if cf != null:
		var cjs: Variant = JSON.parse_string(cf.get_as_text())
		cf.close()
		if typeof(cjs) == TYPE_DICTIONARY:
			for c in cjs.get("settlements", []):
				var k2 := String(c.get("kind", ""))
				if (k2 == "都" or k2 == "城") and city_pts.size() < 6:
					city_pts.append(Vector2(float(c["lon"]), float(c["lat"])))
	for i in city_pts.size():
		await _travel_ll(city_pts[i], true)
		await get_tree().create_timer(0.3).timeout
		var mesh_ok2: bool = terrain.get("_mesh") != null
		var ll2: Vector2 = terrain.lonlat_of(player.global_position.x, player.global_position.z)
		var gh2: float = TG.height_ll(ll2.x, ll2.y, 0.0)
		var dy2: float = player.global_position.y - gh2
		var ok2: bool = mesh_ok2 and absf(dy2) < 8.0
		if not ok2:
			fails += 1
		print("[旅行压测·城] 第 %d 站 %.2f,%.2f  网格=%s  高差=%.1f m  平台数=%d  → %s"
				% [i + 1, city_pts[i].x, city_pts[i].y, str(mesh_ok2), dy2,
				CityScript.platforms.size(), "OK" if ok2 else "FAIL"])
	# 第三轮：骑马旅行（人会被马钳住，曾经就是这里出虚空）
	var horse: Node3D = get_node_or_null("Horse") as Node3D
	if horse == null:
		for n in get_children():
			if String(n.name).begins_with("Horse"):
				horse = n as Node3D
				break
	if horse != null and player.has_method("_mount"):
		player.call("_mount", horse, 0)
		await get_tree().create_timer(0.6).timeout
		var mounts := [Vector2(112.9, 28.2), Vector2(117.2, 39.1), Vector2(104.1, 30.6)]
		for i in mounts.size():
			await _travel_ll(mounts[i])
			await get_tree().create_timer(0.4).timeout
			var mesh_ok3: bool = terrain.get("_mesh") != null
			var ll3: Vector2 = terrain.lonlat_of(player.global_position.x, player.global_position.z)
			var gh3: float = TG.height_ll(ll3.x, ll3.y, 0.0)
			var dy3: float = player.global_position.y - gh3
			var hoff: float = (horse.global_position - player.global_position).length()
			var ok3: bool = mesh_ok3 and absf(dy3) < 8.0 and hoff < 5.0
			if not ok3:
				fails += 1
			print("[旅行压测·骑乘] 第 %d 站 网格=%s 高差=%.1f m 人马距=%.1f m → %s"
					% [i + 1, str(mesh_ok3), dy3, hoff, "OK" if ok3 else "FAIL"])

	print("[旅行压测] 结果：%s（失败 %d / %d）" % ["全部通过" if fails == 0 else "有失败项", fails, pts.size() + city_pts.size()])
	get_tree().quit()


# =====================================================================
#  T6 取证：骑马高速转弯抖动（用户："旅行一次好、再旅行一次又抖"）
#  只测量、不改行为。三个数各自指一种病：
#    ① 玩家变换变了多少次 / 物理帧数  → >1 表示有东西在渲染帧动玩家
#    ② 渲染帧里"没动"的比例           → 越高说明画面按物理节拍跳（时间基准不一致）
#    ③ 相机-玩家距的摆动 + 节点数     → 涨了就是每次旅行多叠了一层
#  日志同时写 user://t6.log（print 在管道里是块缓冲，会看不到进度）
# =====================================================================
const T6_POINTS := [Vector2(112.9, 28.2), Vector2(117.2, 39.1), Vector2(104.1, 30.6)]

func _t6_log(s: String) -> void:
	print(s)
	var f := FileAccess.open("user://t6.log", FileAccess.READ_WRITE)
	if f != null:
		f.seek_end()
		f.store_line(s)
		f.close()

func _t6_sample(tag: String) -> void:
	if player == null or _cam == null:
		_t6_log("[T6] %s｜没有玩家/相机，跳过" % tag)
		return
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var p_chg := 0
	var c_chg := 0
	var p_max_step := 0.0
	var gap_min := 1e9
	var gap_max := -1e9
	var gap_jump := 0.0
	var last_gap := -1.0
	# 「人物相对马」的鞍座偏移：骑马时理论上恒定，它一摆就是用户说的"人物抖"
	var rel_min := Vector3(1e9, 1e9, 1e9)
	var rel_max := Vector3(-1e9, -1e9, -1e9)
	# 「相机相对马」：相机抖动时这里也会摆
	var crel_min := Vector3(1e9, 1e9, 1e9)
	var crel_max := Vector3(-1e9, -1e9, -1e9)
	var phys0 := Engine.get_physics_frames()
	var frac_min := 2.0
	var frac_max := -1.0
	var mount: Node3D = player.get("mount_horse")
	# 抖动的触发条件：先加速到疾驰（>16 m/s），再按住转向
	Input.action_press("move_forward", 1.0)
	var waited := 0
	while mount != null and absf(float(mount.get("speed"))) < 16.0 and waited < 8000:
		await get_tree().process_frame
		waited = Time.get_ticks_msec() - t0
	Input.action_press("move_right", 1.0)
	var t1 := Time.get_ticks_msec()
	var prev_p: Vector3 = player.global_position
	var prev_c: Vector3 = _cam.global_position
	while Time.get_ticks_msec() - t1 < 2000:
		await get_tree().process_frame
		frames += 1
		var p: Vector3 = player.global_position
		var c: Vector3 = _cam.global_position
		var moved: float = p.distance_to(prev_p)
		if moved > 0.000001:
			p_chg += 1
			p_max_step = maxf(p_max_step, moved)
		if c.distance_to(prev_c) > 0.000001:
			c_chg += 1
		prev_p = p
		prev_c = c
		var gap: float = p.distance_to(c)
		var fr := Engine.get_physics_interpolation_fraction()
		frac_min = minf(frac_min, fr)
		frac_max = maxf(frac_max, fr)
		gap_min = minf(gap_min, gap)
		gap_max = maxf(gap_max, gap)
		if last_gap >= 0.0:
			gap_jump = maxf(gap_jump, absf(gap - last_gap))
		last_gap = gap
		if mount != null and is_instance_valid(mount):
			var inv: Transform3D = mount.global_transform.affine_inverse()
			var rel: Vector3 = inv * p
			rel_min = Vector3(minf(rel_min.x, rel.x), minf(rel_min.y, rel.y), minf(rel_min.z, rel.z))
			rel_max = Vector3(maxf(rel_max.x, rel.x), maxf(rel_max.y, rel.y), maxf(rel_max.z, rel.z))
			var crel: Vector3 = inv * c
			crel_min = Vector3(minf(crel_min.x, crel.x), minf(crel_min.y, crel.y), minf(crel_min.z, crel.z))
			crel_max = Vector3(maxf(crel_max.x, crel.x), maxf(crel_max.y, crel.y), maxf(crel_max.z, crel.z))
	Input.action_release("move_forward")
	Input.action_release("move_right")
	var ms := Time.get_ticks_msec() - t1
	var phys := Engine.get_physics_frames() - phys0
	var horses := get_tree().get_nodes_in_group("horse").size()
	var cams := 0
	var pivots := 0
	var pscripts := 0
	for n in get_tree().root.find_children("*", "Camera3D", true, false):
		cams += 1
	for n in get_tree().root.find_children("CameraPivot", "Node3D", true, false):
		pivots += 1
	for n in get_tree().root.find_children("*", "Node3D", true, false):
		var s = n.get_script()
		if s != null and String(s.resource_path).ends_with("action/scripts/player.gd"):
			pscripts += 1
	_t6_log("[T6] %s｜%.0f ms：渲染帧 %d（%.0f fps）/ 物理帧 %d｜物理 %.2f ms｜玩家每物理帧变了 %.2f 次（单步最大 %.2f m）｜静止帧占 %.0f%%"
			% [tag, float(ms), frames, 1000.0 * float(frames) / maxf(float(ms), 1.0), phys,
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0,
			float(p_chg) / maxf(float(phys), 1.0), p_max_step,
			100.0 * float(frames - p_chg) / maxf(float(frames), 1.0)])
	_t6_log("[T6] %s｜相机变了 %d 次｜相机-玩家距 %.2f~%.2f（摆动 %.2f，单帧最大跳 %.3f）"
			% [tag, c_chg, gap_min, gap_max, gap_max - gap_min, gap_jump])
	_t6_log("[T6] %s｜人物相对马(鞍座偏移) 摆幅 x%.3f y%.3f z%.3f｜相机相对马 摆幅 x%.3f y%.3f z%.3f"
			% [tag, rel_max.x - rel_min.x, rel_max.y - rel_min.y, rel_max.z - rel_min.z,
			crel_max.x - crel_min.x, crel_max.y - crel_min.y, crel_max.z - crel_min.z])
	_t6_log("[T6] %s｜物理插值进度 fraction %.2f~%.2f" % [tag, frac_min, frac_max])
	_t6_log("[T6] %s｜对象数：Object %d / Node %d / Resource %d / 本帧渲染物件 %d / 3D 活跃物理体 %d / 内存 %.0f MB"
			% [tag, int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
			float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0])
	_t6_log("[T6] %s｜节点：主场景子 %d / 玩家子 %d / Pivot 子 %d / Camera3D %d / Pivot %d / horse 组 %d / player.gd 实例 %d｜physics_priority=%d cam.top_level=%s riding=%s 马速=%.1f"
			% [tag, get_child_count(), player.get_child_count(), cam_pivot.get_child_count() if cam_pivot else -1,
			cams, pivots, horses, pscripts, player.process_physics_priority, str(_cam.top_level),
			str(player.get("riding")),
			absf(float(player.get("mount_horse").get("speed"))) if player.get("mount_horse") else 0.0])

## 只数 6 个数（T6 诊断口径）：节点总数 / 对象总数 / Camera3D / CameraPivot / 玩家子节点 / 玩家 incoming 连接
func _t6_counts(tag: String) -> void:
	var cams := 0
	for n in get_tree().root.find_children("*", "Camera3D", true, false):
		cams += 1
	var pivots := 0
	for n in get_tree().root.find_children("CameraPivot", "Node3D", true, false):
		pivots += 1
	var kids := -1
	var conns := -1
	if player != null:
		kids = player.get_child_count()
		conns = player.get_incoming_connections().size()
	_t6_log("[T6] %s｜node_count %d｜object %d｜Camera3D %d｜CameraPivot %d｜玩家子 %d｜玩家连接 %d｜fps %.0f｜物理 %.2f ms"
			% [tag, get_tree().get_node_count(), int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			cams, pivots, kids, conns, Engine.get_frames_per_second(),
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0])

## 物理开销：按 600 个渲染帧平均 TIME_PHYSICS_PROCESS（单帧读数抖动太大，不算数）
func _t6_physms(tag: String, frames := 600) -> void:
	var acc := 0.0
	var n := 0
	for i in frames:
		await get_tree().process_frame
		acc += float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
		n += 1
	_t6_log("[T6] 物理开销 %s｜%d 帧平均 %.3f ms/帧｜tick=%d｜fps %.0f"
			% [tag, n, 1000.0 * acc / maxf(float(n), 1.0),
			Engine.physics_ticks_per_second, Engine.get_frames_per_second()])

func _debug_t6() -> void:
	var n_travel := T6_POINTS.size()
	for a in _argv:
		if str(a).begins_with("--t6n="):
			n_travel = clampi(int(str(a).substr(6)), 0, T6_POINTS.size())
		if str(a).begins_with("--t6fps="):
			Engine.max_fps = int(str(a).substr(8))   # 0=不限；用来模拟"渲染帧率 ≠ 物理 60"
	_t6_log("[T6] 设置：physics_ticks=%d max_fps=%d vsync=%d 日志=%s"
			% [Engine.physics_ticks_per_second, Engine.max_fps,
			DisplayServer.window_get_vsync_mode() if DisplayServer.get_name() != "headless" else -1,
			ProjectSettings.globalize_path("user://t6.log")])
	await get_tree().create_timer(1.2).timeout
	if player == null:
		_t6_log("[T6] 没有玩家，退出")
		get_tree().quit()
		return
	var horse: Node3D = null
	for n in get_children():
		if String(n.name).begins_with("Horse"):
			horse = n as Node3D
			break
	if horse == null or not player.has_method("_mount"):
		_t6_log("[T6] 没有马，退出")
		get_tree().quit()
		return
	player.call("_mount", horse, 0)
	await get_tree().create_timer(0.8).timeout
	_t6_log("[T6] 已上马 riding=%s" % str(player.get("riding")))
	# 物理开销 A/B：锁 60 fps，只改步频，这样「每帧几个物理步」= 1 vs 2，ms/帧 可直接比
	if _flags.has("--t6physms"):
		Engine.max_fps = 60
		for tk in [60, 120, 60]:
			Engine.physics_ticks_per_second = tk
			await get_tree().create_timer(0.5).timeout
			await _t6_physms("tick %d" % tk)
		_t6_log("[T6] 物理开销 A/B 结束")
		get_tree().quit()
		return
	# 原地 A/B：同一地点、同一段「疾驰 + 右转」，只改物理步频，看 fps / 物理毫秒 / 静止帧占比
	if _flags.has("--t6ab"):
		for tk in [60, 120, 60]:
			Engine.physics_ticks_per_second = tk
			await get_tree().create_timer(0.8).timeout
			await _t6_sample("步频 %d" % tk)
		_t6_log("[T6] A/B 结束")
		get_tree().quit()
		return
	await get_tree().create_timer(2.5).timeout      # 等 terrain.build + 植被重建落定再数（中途数只会掉）
	_t6_counts("旅前")
	for i in n_travel:
		var tt := Time.get_ticks_msec()
		await _travel_ll(T6_POINTS[i])
		_t6_log("[T6] 第 %d 次旅行耗时 %d ms" % [i + 1, Time.get_ticks_msec() - tt])
		await get_tree().create_timer(2.5).timeout  # 同上：旧网格先留、新网格挂上才释放
		_t6_counts("旅 %d 次后" % (i + 1))
	_t6_log("[T6] 采样结束")
	get_tree().quit()


## 菜单自检：ESC 打开暂停 → 设置面板能建起来 → 继续游戏恢复
func _debug_menutest() -> void:
	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(1.2).timeout
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.2).timeout
	var paused_ok: bool = get_tree().paused and pause_menu.visible
	print("[菜单] ESC → 暂停: ", "PASS" if paused_ok else "FAIL",
			"  paused=", get_tree().paused, " visible=", pause_menu.visible)

	_open_settings()
	await get_tree().create_timer(0.1).timeout
	var vp := get_viewport().get_visible_rect().size
	var set_ok: bool = settings_menu.visible and settings_menu.size.distance_to(vp) < 2.0
	print("[菜单] 设置页铺满视口: ", "PASS" if set_ok else "FAIL",
			"  尺寸=", settings_menu.size, " 视口=", vp)
	var surface: Rect2 = settings_menu._page.get_global_rect()
	var matches := surface.position.length() < 2.0 and surface.size.distance_to(vp) < 2.0
	print("[菜单] 设置内容铺满四边: ", "PASS" if matches else "FAIL", "  内容=", surface)
	settings_menu._choose_tab(2, true)
	await get_tree().process_frame
	var audio_ok: bool = settings_menu._rows.size() == 2 and settings_menu._tab == 2
	print("[菜单] 切换选项: ", "PASS" if audio_ok else "FAIL")
	settings_menu.close()
	await get_tree().create_timer(0.25).timeout
	var pctr: Vector2 = pause_menu._panel.get_global_rect().get_center()
	print("[菜单] 暂停面板居中: ", "PASS" if pctr.distance_to(vp * 0.5) < 4.0 else "FAIL",
			"  中心=", pctr, " 期望=", vp * 0.5)

	# 暂停 → 设置 → 返回：应回到暂停菜单
	pause_menu.visible = true
	_open_settings()
	await get_tree().process_frame
	var dismiss := InputEventKey.new()
	dismiss.keycode = KEY_ESCAPE
	dismiss.pressed = true
	Input.parse_input_event(dismiss)
	await get_tree().process_frame
	print("[菜单] 设置→返回(暂停中): ", "PASS" if pause_menu.visible and get_tree().paused else "FAIL",
			"  pause=", pause_menu.visible, " paused=", get_tree().paused)

	_resume_game()
	await get_tree().create_timer(0.2).timeout
	print("[菜单] 继续游戏: ", "PASS" if (not get_tree().paused) else "FAIL",
			"  paused=", get_tree().paused)

	# 方位尺/小地图跟相机而不是人物
	if cam_pivot != null and player != null:
		cam_pivot.rotation.y = 1.234
		var cy: float = _cam_yaw()
		var old_body: float = float(player.rotation.y)
		player.rotation.y = old_body + 1.0
		var cy2: float = _cam_yaw()
		player.rotation.y = old_body
		print("[菜单] 方位跟相机: ", "PASS" if absf(cy - 1.234) < 0.001 and absf(cy2 - 1.234) < 0.001 else "FAIL",
				"  相机=", cy, "  人物转后=", cy2)

	# 方位尺朝向 = 相机（不是人物）
	if cam_pivot != null and player != null:
		cam_pivot.rotation.y = 0.0
		var h0: float = _compass_heading()
		var ob: float = float(player.rotation.y)
		player.rotation.y = ob + 1.0
		var h1: float = _compass_heading()
		player.rotation.y = ob
		cam_pivot.rotation.y = PI * 0.5
		var h2: float = _compass_heading()
		print("[菜单] 方位尺跟相机: ",
				"PASS" if absf(h1 - h0) < 0.01 and absf(h2 - 270.0) < 0.5 else "FAIL",
				"  人物转h=", h1, "  相机90°→h=", h2)

	# 存档迁移：旧档（无 v）能被补上版本号
	var mig: Dictionary = _migrate_save({"lon": 1.0, "lat": 2.0}, 0)
	print("[菜单] 存档迁移: ", "PASS" if int(mig.get("v", -1)) == SAVE_VERSION and mig.has("lon") else "FAIL",
			"  v=", mig.get("v"))

	# 主菜单打开设置：菜单背景仍在
	settings_menu.visible = false
	state = St.MENU
	menu_box.visible = true
	_open_settings()
	await get_tree().process_frame
	print("[菜单] 设置保留菜单背景: ", "PASS" if menu_box.visible and settings_menu.visible else "FAIL",
			"  menu_box=", menu_box.visible, " settings=", settings_menu.visible)
	settings_menu.visible = false
	state = St.GAME

	get_tree().quit()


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


func _style_button(b: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.17, 0.14, 0.10, 0.94)
	n.border_color = Color(0.52, 0.42, 0.25)
	n.set_border_width_all(2)
	var h := n.duplicate()
	h.bg_color = Color(0.26, 0.21, 0.14, 0.96)
	h.border_color = Color(0.78, 0.64, 0.38)
	var p := n.duplicate()
	p.bg_color = Color(0.32, 0.25, 0.15, 0.98)
	p.border_color = Color(0.90, 0.76, 0.45)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", h)


func _on_build_progress(p: float) -> void:
	_boot_set(0.05 + p * 0.78)


func _start_game() -> void:
	state = St.GAME
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu_box.visible = false
	hud_minimap.visible = true
	var t0 := Time.get_ticks_msec()

	_show_boot("正在生成地形……")
	_boot_set(0.03)
	await get_tree().process_frame
	await get_tree().process_frame

	terrain = load("res://scripts/world/terrain.gd").new()
	TG.preload_river_levels()   # 预加载河道水位（必须在地形构建前）
	add_child(terrain)

	# 编辑器、普通启动和新游戏共用默认值。仅调试回退时使用 --stream=0。
	_stream_on = not _argv.has("--stream=0")
	if _stream_on:
		var TS = load("res://scripts/world/tile_stream.gd")
		var ts = TS.new()
		add_child(ts)
		_stream_tiles = ts
		print("[瓦片] 已启用流式地形")

	var sv := _load_game()
	var resume := WorldLocation.resume(sv, _stream_on, _debug_center)
	var need_rebuild := false
	if WorldLocation.valid_origin(sv):
		terrain.center_lon = float(sv["lon"])
		terrain.center_lat = float(sv["lat"])
		var saved_clock: Variant = sv.get("world_time", {})
		var saved_minute: Variant = sv.get("t", CLOCK_START)
		world_time.restore(float(saved_minute) if WorldLocation.valid_number(saved_minute) else CLOCK_START,
				saved_clock if saved_clock is Dictionary else {})
		need_rebuild = true
		if not resume.is_empty():
			terrain.center_lon = resume.origin.x
			terrain.center_lat = resume.origin.y
		print("[存档] 已恢复 %.2f, %.2f" % [terrain.center_lon, terrain.center_lat])
	else:
		print("[存档] 新游戏")
	if _debug_center.x != INF:
		terrain.center_lon = _debug_center.x
		terrain.center_lat = _debug_center.y
		need_rebuild = true
		print("[调试] 地形中心 -> %.3f, %.3f" % [terrain.center_lon, terrain.center_lat])
	# 加载完再进游戏：地形和植被都就位之后才把玩家放进去。
	# （试过"先粗后细"的渐进加载，能操作时间压到 2.8 s，但进游戏那几秒是半成品画面，
	#   反而更难受 —— 玩家看到的应该是一个完整的世界，宁可等加载条。）
	var _t_b := Time.get_ticks_msec()
	if _stream_on:
		terrain.prepare_stream_region()
	else:
		await terrain.build(_on_build_progress)
	print("[启动] 地形阶段 %d ms" % (Time.get_ticks_msec() - _t_b))
	if _flags.has("--dbgnomesh") and terrain != null:
		var hid := 0
		for c in terrain.get_children():
			if c is MeshInstance3D:
				var mmi := c as MeshInstance3D
				var sh := "-"
				if mmi.mesh != null and mmi.mesh.get_surface_count() > 0:
					var m := mmi.mesh.surface_get_material(0)
					if m is ShaderMaterial:
						sh = str((m as ShaderMaterial).shader.resource_path)
					elif m != null:
						sh = str(m.get_class())
				print("[诊断] 地形子网格 %s  material=%s" % [mmi.name, sh])
				mmi.visible = false
				hid += 1
		print("[诊断] 地形网格已隐藏（%d 个 MeshInstance3D）" % hid)
	_boot_text("正在布置植被……")
	_boot_set(0.88)
	await get_tree().process_frame
	var _t_v := Time.get_ticks_msec()
	if _stream_on:
		print("[启动] 植被随细地块加载")
	else:
		await terrain._build_vegetation(_on_build_progress)
	print("[启动] 植被阶段 %d ms" % (Time.get_ticks_msec() - _t_v))
	print("[启动] 植被就绪，自开局 %d ms" % (Time.get_ticks_msec() - t0))
	_boot_set(0.98)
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
	# 视距：地面网格本身一直铺到 90 km（R_MAX），以前相机 far=4000 把 4 km 外全裁掉了，
	# 站在秦岭北麓看不到关中平原。near 保持 0.4（原 0.05，深度精度太浪费）。
	if _cam != null:
		_cam.near = 0.5
		# far 要越过地形边缘（R_MAX=90 km），否则裁剪面切在地形里、地平线是一道灰带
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
	if _stream_tiles != null:
		_stream_tiles.setup(terrain, player, sp)
		sp.y = float(_stream_tiles.walk_y(sp.x, sp.z)) + 0.2
	player.global_position = sp
	
	if sv.has("yaw"):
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
		map_zoom = _debug_mapzoom
	if _debug_sheet != "":
		_open_sheet(_debug_sheet)
	if _flags.has("--map"):
		_open_map()
	if _debug_mapcenter.x != INF:
		map_center = _debug_mapcenter
		_clamp_map_center()
	if _flags.has("--hitcenter"):
		# 调试：直接打开离地图中心最近的聚落面板
		var best: Dictionary = {}
		var bd := 9.0
		for v in _settlements_in(map_center.x - 3.0, map_center.y - 3.0,
				map_center.x + 3.0, map_center.y + 3.0, 4):
			var d: float = (v["ll"] as Vector2).distance_to(map_center)
			if d < bd:
				bd = d
				best = v
		if not best.is_empty():
			_open_village_panel({"ll": best["ll"], "name": best["name"], "kind": "village"})
	if _flags.has("--panelopen"):
		var f := TG.cities()
		if f.size() > 0:
			_open_city_panel(f[0])
	for fl in _flags:
		if str(fl).begins_with("--settlepanel="):
			var want := str(fl).substr("--settlepanel=".length())
			_load_settlements()
			for rr in _settle_rows:
				if str(rr.get("name", "")) == want:
					_open_settle_panel(rr)
					print("[调试] 打开聚落面板:", want)
					break
	if _flags.has("--pickcenter"):
		# 调试：打印"屏幕中心点到了什么"，用来校验 _poi_pick 的优先级和半径
		_pick_probe()
	if _debug_citypanel != "":
		var idx := int(_debug_citypanel)
		var cs := TG.cities()
		if idx >= 0 and idx < cs.size():
			_open_city_panel(cs[idx])
	if _debug_sitepanel != "":
		var si := int(_debug_sitepanel)
		var ss := TG.sites()
		if si >= 0 and si < ss.size():
			_open_site_panel({"ll": Vector2(float(ss[si]["lon"]), float(ss[si]["lat"])),
					"site": ss[si]})
	if _debug_countypanel != "":
		var ci := int(_debug_countypanel)
		var cl := TG.counties()
		if ci >= 0 and ci < cl.size():
			_open_county_panel({"ll": cl[ci]["ll"], "county": cl[ci]})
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
		_debug_soul_ride_test()
	if _flags.has("--waittest"):
		_debug_wait_test()
	if _flags.has("--soultest"):
		_debug_soul_test()
	if _flags.has("--traveltorture"):
		_debug_travel_torture()
	if _flags.has("--t6"):
		_debug_t6()

	if _flags.has("--menutest"):
		_debug_menutest()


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
	if settings_menu != null and settings_menu.visible:
		return
	if sheet_open and sheet_panel.editing_name() and e is InputEventKey:
		if e.keycode == KEY_ESCAPE and e.pressed:
			sheet_panel._division_name.release_focus()
			get_viewport().set_input_as_handled()
		return
	if _tab_since >= 0 and not tab_held:
		if e is InputEventKey and e.keycode == KEY_TAB:
			if not e.pressed:
				var elapsed := Time.get_ticks_msec() - _tab_since
				_tab_since = -1
				if elapsed < TAB_HOLD_MS and _can_wheel() and not journey.town().is_empty():
					journey.open_town()
			get_viewport().set_input_as_handled()
			return
		if e is InputEventKey and e.pressed and not e.echo:
			_tab_since = -1
			if e.keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				return
		elif e is InputEventMouseButton and e.pressed:
			_tab_since = -1
	if tab_held:
		_wheel_input(e)
		get_viewport().set_input_as_handled()
		return
	if journey != null and journey.town_menu.expanded:
		return
	if state == St.GAME and e is InputEventKey and e.pressed and not e.echo:
		if not map_open and not _soul and not tab_held and boot_layer == null and not _traveling \
				and not wait_menu.visible and not pause_menu.visible and not settings_menu.visible and not player.is_defeated():
			if commands != null and not sheet_open and not journey.book.visible and not recruit_dialog.visible and commands.handle(e.keycode):
				get_viewport().set_input_as_handled()
				return
			if e.keycode == KEY_TAB and _can_wheel():
				_short_interact = false
				_tab_since = Time.get_ticks_msec()
				get_viewport().set_input_as_handled()
				return
			if e.keycode in [KEY_I, KEY_J, KEY_C, KEY_B] and journey != null:
				journey.show_page({KEY_I:"bag", KEY_J:"post", KEY_C:"study", KEY_B:"army"}[e.keycode])
				get_viewport().set_input_as_handled()
				return
			if e.keycode == KEY_M and not sheet_open:
				_open_map()
				get_viewport().set_input_as_handled()
				return
		if map_open and e.keycode in [KEY_M, KEY_TAB]:
			_close_map()
			get_viewport().set_input_as_handled()
			return
		if sheet_open and sheet_panel.cargo.visible:
			if e.keycode in [KEY_ESCAPE, KEY_P, KEY_F, KEY_TAB]:
				_close_sheet()
			get_viewport().set_input_as_handled()
			return
		if sheet_open and (e.keycode in [KEY_ESCAPE, KEY_F, KEY_TAB] or (e.keycode == KEY_P and army_sheet.visible)):
			_close_sheet()
			get_viewport().set_input_as_handled()
			return
		if e.keycode == KEY_P and not sheet_open and not map_open and not _soul and not tab_held \
				and boot_layer == null and not wait_menu.visible and not pause_menu.visible and not settings_menu.visible:
			_open_sheet("troops")
			get_viewport().set_input_as_handled()
			return
	if sheet_open:
		if e is InputEventKey and e.pressed and not e.echo:
			if e.keycode in [KEY_LEFT, KEY_RIGHT]:
				sheet_panel.cycle(-1 if e.keycode == KEY_LEFT else 1)
				get_viewport().set_input_as_handled()
			elif e.keycode == KEY_P:
				sheet_panel.select("troops")
				get_viewport().set_input_as_handled()
		return
	# T：原地等待（上古卷轴式）
	if state == St.GAME and e is InputEventKey:
		var tk := e as InputEventKey
		if tk.pressed and not tk.echo and tk.keycode == KEY_T \
				and not pause_menu.visible and not settings_menu.visible \
				and not wait_menu.visible and not sheet_open and not map_open and not _soul:
			_open_wait()
			get_viewport().set_input_as_handled()
			return

	# ESC：游戏内打开暂停菜单（暂停后由 pause_menu 自己处理 ESC 恢复）
	if state == St.GAME and e is InputEventKey:
		var pk := e as InputEventKey
		if pk.pressed and not pk.echo and pk.keycode == KEY_ESCAPE \
				and not pause_menu.visible and not settings_menu.visible \
				and not sheet_open and not map_open and not _soul:
			_open_pause()
			get_viewport().set_input_as_handled()
			return

	if state != St.GAME:
		return

	if _soul and e is InputEventMouseMotion:
		_soul_yaw -= e.relative.x * 0.002
		_soul_pitch = clampf(_soul_pitch - e.relative.y * 0.002, -1.4, 1.4)
		return

	# 左键：鼠标可见且没有界面/地图/灵魂观察时，收回捕获（否则转不了视角）
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and not sheet_open and not map_open and not _soul \
			and (wait_menu == null or not wait_menu.visible) \
			and (pause_menu == null or not pause_menu.visible) \
			and (settings_menu == null or not settings_menu.visible) \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if e is InputEventKey:
		var k := e as InputEventKey
		if k.keycode == KEY_F:
			if k.echo:
				return
			if k.pressed:
				_short_interact = false
				if wait_menu.visible or _soul or boot_layer != null:
					return
				if map_open:
					_close_map()
					return
				# F 只交互；松开时确认仍对准有效对象。
				_short_interact = k.is_action("interact")
				return
			var tap := _short_interact
			_short_interact = false
			if tap and player != null and player.is_processing_input() and not _soul and not wait_menu.visible:
				var ticket := recruit_street.candidate() if journey != null and recruit_street != null else {}
				if not ticket.is_empty():
					if not player.lmb_held and not player.is_holding_cam and player.kit_ready() and not _traveling:
						_begin_recruit(ticket)
				else:
					var number := field_column.target() if field_column != null and not _traveling else 0
					var piece := ground_items.target() if ground_items != null and not _traveling else 0
					if number > 0:
						_open_sheet("cargo",number)
					elif piece > 0:
						var pickup := ground_items.collect(piece)
						if pickup.ok:
							_save_game()
							_update_hud()
						toast(pickup.message)
					elif not _traveling:
						player.call("interact_mount")
			return
		elif k.keycode == KEY_BACKSPACE and k.pressed and not k.echo:
			# 退格：进/出灵魂观察
			if _soul:
				_exit_soul()
			elif player != null:
				_enter_soul()
		elif k.keycode == KEY_ESCAPE and k.pressed:
			# 鼠标捕获的开关由 IAS 的 player.gd 负责（它自己处理 ESC）；
			# 这里只关界面/地图，避免两边各切一次导致"鼠标像坏了一样"
			if map_open:
				_close_map()

	if map_open:
		_map_input(e)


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


func _open_map() -> void:
	_short_interact = false
	if player != null:
		player.set("world_ui_blocked", true)
	map_open = true
	if compass != null:
		compass.visible = false
	if map_hydro != null:
		map_hydro.visible = true
	map_root.visible = true
	if map_backdrop != null:
		map_backdrop.visible = true
	pin_drag = false
	if terrain != null:
		map_center = _player_lonlat()
	_clamp_map_center()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 地图是整屏覆盖的，底下的 3D 世界看不见却还在渲染（显卡空转、风扇狂转）。
	# 开图时把地形整棵子树藏掉，关图再放出来。
	if terrain != null:
		terrain.visible = false
	if _stream_tiles != null:
		_stream_tiles.visible = false
	if ground_items != null:
		ground_items.clear_prompt()
	if field_column != null:
		field_column.clear_prompt()
		field_column.visible = false
	if ground_items != null:
		ground_items.visible = false
	# 每次开图都清一次图标缓存：换了同名 PNG 也能立刻生效
	_icon_cache.clear()
	_panel_default()          # 默认就显示咸阳的详情页
	# 地图依照屏幕坐标选点，进场只改变明暗，任何时刻都能拖拽和选城。
	for layer in [map_root, map_hydro, map_surface, city_panel]:
		if layer != null:
			Palace.show_in(layer, Vector2.ZERO, .19)
	map_root.queue_redraw()


func _close_map() -> void:
	if city_panel != null:
		city_panel.visible = false
	if map_hydro != null:
		map_hydro.visible = false
	if not map_open:
		return
	map_open = false
	map_root.visible = false
	if map_backdrop != null:
		map_backdrop.visible = false
	if map_surface != null:
		map_surface.visible = false
	pin_drag = false
	dragging = false
	if player != null:
		player.set("world_ui_blocked", false)
	if terrain != null:
		terrain.visible = true
	if _stream_tiles != null:
		_stream_tiles.visible = true
	if field_column != null:
		field_column.visible = true
	if ground_items != null:
		ground_items.visible = true
	# 回到游戏就把鼠标锁回去，否则关图后摄像机不跟鼠标
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _map_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				dragging = true          # 按下就允许拖动，点在聚落上也能拖
			else:
				dragging = false
				# 松开时没怎么移动才算点击（避免拖动地图时误开面板）
				if _press_pos.distance_to(mb.position) < 6.0:
					var hit := _poi_pick(mb.position, true)
					if not hit.is_empty():
						_poi_open(hit)
						return
					# 点到空白：保持当前面板不动（初始的咸阳是刻意留的）
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			pin_drag = mb.pressed
			if mb.pressed:
				if not _hover.is_empty():
					_hover = {}
					map_root.queue_redraw()
				pin_ll = _screen_to_lonlat(mb.position)
				has_pin = true
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(map_zoom * 1.25)
			map_root.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(map_zoom / 1.25)
			map_root.queue_redraw()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if not dragging and not pin_drag:
			var hit := _poi_pick(mm.position)
			var hv: Dictionary = {}
			var hid := ""
			if not hit.is_empty():
				hv = {"kind": hit["kind"], "ll": hit["ll"]}
				if String(hit["kind"]) == "settle":
					hid = str((hit["data"] as Dictionary).get("id", ""))
			var same: bool = hv.is_empty() == _hover.is_empty() and hid == _hover_id
			if same and not hv.is_empty():
				same = (hv["ll"] as Vector2).is_equal_approx(_hover["ll"])
			if not same:
				_hover = hv
				_hover_id = hid
				map_root.queue_redraw()
		if dragging:
			var sc := _map_scale()
			map_center.x -= mm.relative.x / sc.x
			map_center.y += mm.relative.y / sc.y
			# 地图边界最多停在屏幕中心：中心经度不能越出 [-180+半屏, 180-半屏]
			_clamp_map_center()
			map_root.queue_redraw()
		if pin_drag:
			pin_ll = _screen_to_lonlat(mm.position)
			if Input.mouse_mode != Input.MOUSE_MODE_HIDDEN:
				Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
			map_root.queue_redraw()
	elif e is InputEventKey and e.pressed and (e.keycode == KEY_ENTER or e.keycode == KEY_SPACE):
		if has_pin and not pin_drag:
			_travel_ll(pin_ll)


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
	_boot_set(0.02)
	await get_tree().process_frame
	await get_tree().process_frame

	# 快速旅行消耗的是游戏时间，不是无代价传送
	world_time.advance(days * WorldTime.DAY)
	terrain.center_lon = dest.x
	terrain.center_lat = dest.y
	var _t_b := Time.get_ticks_msec()
	if _stream_on:
		terrain.prepare_stream_region()
	else:
		await terrain.build(_on_build_progress)
	print("[启动] 地形阶段 %d ms" % (Time.get_ticks_msec() - _t_b))

	# 先落地（骑乘时连马一起搬），再做植被 —— 否则植被一旦出错，玩家会被留在旧世界
	_exit_soul()
	var tsp := _spawn_position()
	if _stream_tiles != null:
		_stream_tiles.reset_region(tsp)
		tsp.y = float(_stream_tiles.walk_y(tsp.x, tsp.z)) + 0.2
	var mount: Node3D = player.get("mount_horse")
	if bool(player.get("riding")) and mount != null:
		var horse_sp := tsp + Vector3(1.5, 0.1, 1.5)
		if _stream_tiles != null:
			horse_sp.y = float(_stream_tiles.walk_y(horse_sp.x, horse_sp.z)) + 0.3
		mount.global_position = horse_sp
	player.global_position = Vector3(tsp.x, tsp.y + _debug_up, tsp.z)
	_refresh_region(true, true)
	# 重建那几十秒里世界是停的，但马和玩家还在跑物理：地面已经换了，`is_on_floor()` 变 false
	# 就会一直吃重力，落点把这份竖直速度带进新世界 → 落地后一次"人马错位"的顿挫。
	# T6 实测：旅行 1 次后「人物相对马」y 摆幅 1.05 m（其余各次只有 0.1 m），就是这条。
	if mount != null and is_instance_valid(mount):
		mount.velocity = Vector3.ZERO
	player.velocity = Vector3.ZERO
	_traveling = false

	_boot_text("正在布置植被……")
	_boot_set(0.9)
	await get_tree().process_frame
	var _t_v := Time.get_ticks_msec()
	if _stream_on:
		print("[启动] 植被随细地块加载")
	else:
		await terrain._build_vegetation(_on_build_progress)
	print("[启动] 植被阶段 %d ms" % (Time.get_ticks_msec() - _t_v))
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


## 左右轴杆：接到布帛两侧
func _draw_scroll_rollers(sr: Rect2) -> void:
	var rod_w: float = clampf(20.0 * map_zoom, 12.0, 120.0)
	var over: float = clampf(10.0 * map_zoom, 6.0, 70.0)
	for side in 2:
		var x: float = sr.position.x - rod_w if side == 0 else sr.position.x + sr.size.x
		var top := sr.position.y - over
		var bot := sr.position.y + sr.size.y + over
		map_root.draw_rect(Rect2(x, top, rod_w, bot - top), Color(0.28, 0.21, 0.13))
		map_root.draw_rect(Rect2(x + 3, top, rod_w - 6, bot - top), Color(0.40, 0.42, 0.18))
		map_root.draw_rect(Rect2(x + 7, top, 3, bot - top), Color(0.52, 0.40, 0.24, 0.7))
		for yy in [top - 7.0, bot]:
			map_root.draw_rect(Rect2(x - 3, yy, rod_w + 6, 11), Color(0.24, 0.18, 0.11))
			map_root.draw_rect(Rect2(x - 3, yy, rod_w + 6, 11), Color(0.58, 0.46, 0.26), false, 1.4)


## 布纹平铺纹理（1 格 = 8px，只画一条线）。以前用 while 循环每 7px 画一条线，
## 高倍时卷轴宽 17 万像素 → 两万五千条线 → 开图首帧 48 ms。
static var _brocade_v: ImageTexture
static var _brocade_h: ImageTexture


func _brocade_tex(vertical: bool) -> ImageTexture:
	if vertical and _brocade_v != null:
		return _brocade_v
	if not vertical and _brocade_h != null:
		return _brocade_h
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Color(0.54, 0.43, 0.27, 0.42) if vertical else Color(0.70, 0.58, 0.40, 0.22)
	for i in 8:
		if vertical:
			img.set_pixel(0, i, c)
		else:
			img.set_pixel(i, 0, c)
	var t := ImageTexture.create_from_image(img)
	if vertical:
		_brocade_v = t
	else:
		_brocade_h = t
	return t


## 布帛：左右宽、上下窄，四块拼接，不加内框
func _draw_brocade(sr: Rect2, pad_x: float, pad_y: float) -> void:
	var cloth := Color(0.60, 0.49, 0.32)
	map_root.draw_rect(Rect2(sr.position, Vector2(sr.size.x, pad_y)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(0, sr.size.y - pad_y), Vector2(sr.size.x, pad_y)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(0, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(sr.size.x - pad_x, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), cloth)

	# 上下两条布纹（竖线）+ 左右两条布纹（横线）
	map_root.draw_texture_rect(_brocade_tex(true),
			Rect2(sr.position, Vector2(sr.size.x, pad_y)), true)
	map_root.draw_texture_rect(_brocade_tex(true),
			Rect2(sr.position + Vector2(0, sr.size.y - pad_y), Vector2(sr.size.x, pad_y)), true)
	map_root.draw_texture_rect(_brocade_tex(false),
			Rect2(sr.position + Vector2(0, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), true)
	map_root.draw_texture_rect(_brocade_tex(false),
			Rect2(sr.position + Vector2(sr.size.x - pad_x, pad_y),
					Vector2(pad_x, sr.size.y - pad_y * 2.0)), true)

	map_root.draw_rect(sr, Color(0.22, 0.16, 0.10, 0.9), false, 2.0)


## 聚落层：城市画平面简图，村庄随缩放渐显
func _draw_settlements(sr: Rect2) -> void:
	return    # 大城图标已废弃：统一由 _draw_settle_layer 画（用户 2026-11-27：这些图案不要了）
	@warning_ignore("unreachable_code")
	if terrain == null:
		return
	# 城市：平面简图（城墙 + 十字街 + 街区）
	for ct in TG.cities():
		var lon := float(ct["lon"])
		var lat := float(ct["lat"])
		var p := _lonlat_to_screen_off(Vector2(lon, lat), 0.0)
		if not sr.has_point(p):
			continue
		# 真实尺寸换算：咸阳城墙约 3.7km 见方
		var km_per_px: float = 40075.0 * maxf(cos(deg_to_rad(lat)), 0.05) / (_map_scale().x * 360.0)
		var sz: float = clampf(3.7 / km_per_px, 15.0, 260.0)
		var half := Vector2(sz, sz) * 0.5
		var r := Rect2(p - half, Vector2(sz, sz))
		# 优先用 map_icons/ 里的 PNG（可热替换）；没有就画剪影
		var kind := "capital" if str(ct.get("name", "")) == "咸阳" else "city"
		var ico := _settle_icon(kind)
		if ico != null:
			var s2: float = sz * 2.0
			map_root.draw_texture_rect(ico, Rect2(p - Vector2(s2, s2) * 0.5, Vector2(s2, s2)), false)
			if not _hover.is_empty() and str(_hover.get("kind", "")) == "city" \
					and (_hover["ll"] as Vector2).is_equal_approx(Vector2(float(ct["lon"]), float(ct["lat"]))):
				map_root.draw_arc(p, sz * 1.3, 0.0, TAU, 24, Color(0.98, 0.84, 0.44, 0.95), 2.0)
			continue
		# 古城剪影：城墙 + 两个城楼 + 旗杆
		var wall_h := sz * 0.42
		var wall := Rect2(p.x - sz * 0.5, p.y + sz * 0.18, sz, wall_h)
		map_root.draw_rect(wall, Color(0.70, 0.60, 0.40, 0.95))
		map_root.draw_rect(wall, Color(0.24, 0.16, 0.09), false, maxf(sz * 0.06, 1.2))
		for sx2 in [-0.28, 0.28]:
			var tx: float = p.x + sz * sx2
			var tower := Rect2(tx - sz * 0.16, p.y + sz * 0.02, sz * 0.32, sz * 0.22)
			map_root.draw_rect(tower, Color(0.66, 0.56, 0.36, 0.98))
			map_root.draw_rect(tower, Color(0.22, 0.15, 0.08), false, maxf(sz * 0.05, 1.0))
			var roof := PackedVector2Array([
				Vector2(tx - sz * 0.22, p.y + sz * 0.02),
				Vector2(tx, p.y - sz * 0.10),
				Vector2(tx + sz * 0.22, p.y + sz * 0.02)])
			map_root.draw_colored_polygon(roof, Color(0.30, 0.20, 0.12))
		# 旗
		var flag_x: float = p.x
		map_root.draw_line(Vector2(flag_x, p.y - sz * 0.10), Vector2(flag_x, p.y - sz * 0.38),
				Color(0.25, 0.18, 0.10), maxf(sz * 0.04, 1.0))
		map_root.draw_colored_polygon(PackedVector2Array([
			Vector2(flag_x, p.y - sz * 0.38),
			Vector2(flag_x + sz * 0.22, p.y - sz * 0.32),
			Vector2(flag_x, p.y - sz * 0.26)]), Color(0.55, 0.16, 0.12))
		if not _hover.is_empty() and str(_hover.get("kind", "")) == "city" \
				and (_hover["ll"] as Vector2).is_equal_approx(Vector2(float(ct["lon"]), float(ct["lat"]))):
			map_root.draw_arc(p, sz * 0.85, 0.0, TAU, 24, Color(0.98, 0.84, 0.44, 0.95), 2.0)
		# 城门（够大才画；不写"南/东/北/西"，地图上不落文字）
		if sz >= 40.0:
			for g in _city_gates(ct):
				var gp := _lonlat_to_screen_off(g["ll"], 0.0)
				var gpix: float = clampf(sz * 0.09, 2.0, 5.0)
				map_root.draw_rect(Rect2(gp - Vector2(gpix, gpix) * 0.5, Vector2(gpix, gpix) * 1.6),
						Color(0.52, 0.34, 0.18))
		# 十字街
		map_root.draw_line(Vector2(p.x - half.x + 1.5, p.y), Vector2(p.x + half.x - 1.5, p.y), Color(0.42, 0.21, 0.12, 0.85), maxf(sz * 0.06, 1.0))
		map_root.draw_line(Vector2(p.x, p.y - half.y + 1.5), Vector2(p.x, p.y + half.y - 1.5), Color(0.42, 0.21, 0.12, 0.85), maxf(sz * 0.06, 1.0))



## 秦汉关城 / 邑 / 要地（data/sites_han.json，史书点名的第三层点位）
## 地图上**不落文字**，只画朱砂色 + 米色描边的舆图符号（底图村庄是褐色小方块/圆环，
## 不带描边的话分不出来）；名字和年代走点击面板，悬停只用高亮表示"这个是可点的"。
func _draw_sites(cr: Rect2) -> void:
	if true: return   # 改由 settlements.json 统一绘制
	var list := TG.sites()
	if list.is_empty():
		return
	_poi_dedup()
	var fade := clampf((map_zoom - 3.0) / 3.0, 0.0, 1.0)      # 关隘/城邑
	var fade_v := clampf((map_zoom - 22.0) / 6.0, 0.0, 1.0)   # 邑（小聚落，最后才出）
	if fade <= 0.01 and fade_v <= 0.01:
		return
	var sz := clampf(3.0 + map_zoom * 0.05, 3.0, 7.5)
	for s in list:
		var kind0 := String(s.get("kind", "要地"))
		var a := fade_v if kind0 == "邑" else fade
		if a <= 0.01:
			continue
		if _hid_sites.has(_ll_key(float(s["lon"]), float(s["lat"]))):
			continue
		var ll := Vector2(float(s["lon"]), float(s["lat"]))
		var p := _lonlat_to_screen_off(ll, 0.0)
		if not cr.grow(12.0).has_point(p):
			continue
		var hov: bool = not _hover.is_empty() and String(_hover.get("kind", "")) == "site" \
				and (_hover["ll"] as Vector2).is_equal_approx(ll)
		if hov:
			# 悬停：金盘 + 一圈亮边，符号本身也放大一点（盘别太大，免得盖住旁边那一丛点位）
			map_root.draw_circle(p, sz + 4.5, Color(0.96, 0.82, 0.42, 0.85 * a))
			map_root.draw_arc(p, sz + 6.5, 0.0, TAU, 20, Color(0.99, 0.90, 0.55, 0.90 * a), 1.4)
			_site_marker(p, kind0, sz * 1.2, a)
		else:
			_site_marker(p, kind0, sz, a)


## 关 / 城（都） / 邑 / 津 / 要地（仓、战场）的舆图符号，画在屏幕坐标 p 上，s 为半径像素。
## 朱砂底 + 米色描边：底图上的村庄是褐色小方块/圆环，只靠颜色深浅分不开。
func _site_marker(p: Vector2, kind: String, s: float, a: float) -> void:
	var ink := Color(0.44, 0.15, 0.11, 0.95 * a)
	var cream := Color(0.93, 0.89, 0.76, 0.80 * a)
	match kind:
		"城", "都":
			var r2 := Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0)
			map_root.draw_rect(Rect2(r2.position - Vector2(1.2, 1.2), r2.size + Vector2(2.4, 2.4)),
					cream, false, 2.4)
			map_root.draw_rect(r2, ink)
		"关":
			# 关门：两根立柱 + 门楣 + 一道横挡
			var w := s * 0.85
			var hh := s * 1.05
			var seg := [
				[Vector2(-w, hh), Vector2(-w, -hh)], [Vector2(w, hh), Vector2(w, -hh)],
				[Vector2(-w, -hh), Vector2(w, -hh)],
				[Vector2(-w * 0.45, -hh * 0.35), Vector2(w * 0.45, -hh * 0.35)],
			]
			for g in seg:
				map_root.draw_line(p + (g[0] as Vector2), p + (g[1] as Vector2), cream, 3.4)
			for g in seg:
				map_root.draw_line(p + (g[0] as Vector2), p + (g[1] as Vector2), ink, 1.7)
		"邑":
			map_root.draw_arc(p, s, 0.0, TAU, 16, cream, 3.6)
			map_root.draw_arc(p, s, 0.0, TAU, 16, ink, 1.6)
			map_root.draw_circle(p, maxf(s * 0.30, 0.8), ink)
		"津":
			# 津渡：三道水纹（中间一道短一点）
			var wy := s * 0.62
			for k in 3:
				var yy := (float(k) - 1.0) * wy
				var ww: float = s * (0.95 if k != 1 else 0.62)
				map_root.draw_line(p + Vector2(-ww, yy), p + Vector2(ww, yy), cream, 3.2)
				map_root.draw_line(p + Vector2(-ww, yy), p + Vector2(ww, yy), ink, 1.6)
		_:
			# 要地 / 仓 / 战场：实心三角（先用放大的米色三角描边）
			var big := PackedVector2Array([
				p + Vector2(0.0, -s * 1.1), p + Vector2(s, s * 0.85), p + Vector2(-s, s * 0.85)])
			var under := PackedVector2Array([
				p + Vector2(0.0, -s * 1.45), p + Vector2(s * 1.35, s * 1.15),
				p + Vector2(-s * 1.35, s * 1.15)])
			map_root.draw_colored_polygon(under, cream)
			map_root.draw_colored_polygon(big, ink)




## 域外定居点（world_settlements.json）：城邦=褐圈+圆心点（1 倍就可见），
## 附邑/镇=更小的空心圈（2 倍淡入）。只画图上，不写文字。
func _draw_world_cities(cr: Rect2) -> void:
	if true: return   # 改由 settlements.json 统一绘制
	if map_zoom < 1.0:
		return
	var list := TG.world_settlements()
	if list.is_empty():
		return
	var ink := Color(0.30, 0.17, 0.08, 0.92)
	var ink2 := Color(0.34, 0.22, 0.12, 0.70)
	for w in list:
		var tier := int(w.get("tier", 1))
		if tier >= 3 and map_zoom < 10.0:
			continue
		if tier == 2 and map_zoom < 3.0:
			continue
		var p := _lonlat_to_screen_off(w["ll"], 0.0)
		if not cr.has_point(p):
			continue
		var hov: bool = not _hover.is_empty() and String(_hover.get("kind", "")) == "world" \
				and (_hover["ll"] as Vector2).is_equal_approx(w["ll"])
		if tier <= 1:
			# 城：双圈 + 中心点（看到就知道是城郭）
			var r := clampf(3.2 + map_zoom * 0.04, 4.0, 8.0)
			map_root.draw_arc(p, r, 0.0, TAU, 16, ink, 1.6)
			map_root.draw_arc(p, r * 0.52, 0.0, TAU, 12, ink, 1.1)
			map_root.draw_circle(p, maxf(r * 0.16, 0.9), ink)
			if hov:
				map_root.draw_arc(p, r + 3.0, 0.0, TAU, 18, Color(0.98, 0.84, 0.44, 0.95), 2.0)
		elif tier == 2:
			# 镇：菱形（和城的圆形一眼分开）
			var r2 := clampf(2.6 + map_zoom * 0.03, 3.2, 5.2)
			var pts := PackedVector2Array([p + Vector2(0, -r2), p + Vector2(r2, 0),
					p + Vector2(0, r2), p + Vector2(-r2, 0), p + Vector2(0, -r2)])
			map_root.draw_polyline(pts, ink2, 1.2)
			if hov:
				map_root.draw_arc(p, r2 + 2.6, 0.0, TAU, 14, Color(0.98, 0.84, 0.44, 0.95), 1.5)
		else:
			# 邑：实心小点
			map_root.draw_circle(p, clampf(1.5 + map_zoom * 0.012, 1.8, 3.0), ink2)
			if hov:
				map_root.draw_arc(p, 4.0, 0.0, TAU, 12, Color(0.98, 0.84, 0.44, 0.95), 1.4)


## 汉书·地理志的县（CHGIS V6 点位，1134 处）：一群小空心方框，20 倍淡入。
## 只画图标不写文字；和聚落的实心方块/关城的朱砂方块分开，悬停才高亮。
func _draw_counties(cr: Rect2) -> void:
	if true: return   # 改由 settlements.json 统一绘制
	var list := TG.counties()
	if list.is_empty():
		return
	_poi_dedup()
	var fade := clampf((map_zoom - 10.0) / 6.0, 0.0, 1.0)
	if fade <= 0.01:
		return
	var sc := _map_scale()
	var half_lon: float = (cr.size.x * 0.5) / maxf(sc.x, 0.0001) + 1.0
	var half_lat: float = (cr.size.y * 0.5) / maxf(sc.y, 0.0001) + 1.0
	var cx := map_center.x
	var cy := map_center.y
	var r := clampf(1.0 + map_zoom * 0.012, 1.0, 2.4)
	var ink := Color(0.36, 0.24, 0.14, 0.80 * fade)
	var hov_ll: Vector2 = Vector2(INF, INF)
	if not _hover.is_empty() and String(_hover.get("kind", "")) == "county":
		hov_ll = _hover["ll"]
	for it in list:
		var ll: Vector2 = it["ll"]
		# 视口外的点先按经纬度框掉（1134 个全画也不卡，但这层是每帧都跑的）
		if absf(ll.x - cx) > half_lon or absf(ll.y - cy) > half_lat:
			continue
		if _hid_counties.has(_ll_key(ll.x, ll.y)):
			continue
		var p := _lonlat_to_screen_off(ll, 0.0)
		if not cr.has_point(p):
			continue
		if ll.is_equal_approx(hov_ll):
			# 悬停：金盘 + 加粗的褐色空框（不改颜色，免得被当成关城那种朱砂点位）
			map_root.draw_circle(p, r + 4.5, Color(0.96, 0.82, 0.42, 0.85 * fade))
			map_root.draw_rect(Rect2(p - Vector2(r + 1.5, r + 1.5), Vector2(r + 1.5, r + 1.5) * 2.0),
					Color(0.30, 0.19, 0.10, 0.95 * fade), false, 2.0)
		else:
			map_root.draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), ink, false, 1.0)




## 面板贴在地图内容区左上角（用户要求：窗口只出现在地图里）。
## 内容区被拖出屏幕时退到屏幕左上角留 8 px，免得点完看不到面板。
## 调试：对比 _proj() 与 _vec_* 两套投影的差异（--projdbg）
func _proj_debug(cr: Rect2) -> void:
	if not _flags.has("--projdbg"):
		return
	var pr := _proj()
	var ppd: float = pr[0]
	var ppy: float = pr[1]
	var vs := get_viewport().get_visible_rect().size
	# _proj 认为(0,0)经纬度对应的屏幕坐标
	var proj_x0: float = vs.x * 0.5 - float(pr[2]) * ppd
	var proj_y0: float = vs.y * 0.5 + float(pr[3]) * ppy
	# _vec 认为(0,0)对应的屏幕坐标
	var vec_x0: float = _vec_org.x + 180.0 * _vec_ppd
	var vec_y0: float = _vec_org.y + LAT_LIMIT * _vec_ppy
	print("[投影] zoom=%.1f  ppd: proj=%.4f vec=%.4f (差 %.4f)  ppy: proj=%.4f vec=%.4f (差 %.4f)  原点差: (%.2f, %.2f) px  内容区=%s"
			% [map_zoom, ppd, _vec_ppd, ppd - _vec_ppd, ppy, _vec_ppy, ppy - _vec_ppy,
				proj_x0 - vec_x0, proj_y0 - vec_y0, str(cr)])


func _place_map_panel(cr: Rect2, vs: Vector2) -> void:
	if city_panel == null or not city_panel.visible:
		return
	var sz := city_panel.size
	# 贴地图内容区右上角
	var p := Vector2(vs.x - sz.x - 16.0, 16.0)
	p.x = clampf(p.x, 8.0, maxf(8.0, vs.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vs.y - sz.y - 8.0))
	city_panel.position = p


## 当前视野内的村庄（确定性生成 + 缓存）
## 加载真实聚落（GeoNames 中国，县城及以上 + 人口>3000 的镇）
func _ensure_settlements() -> void:
	if _settle_loaded:
		return
	_settle_loaded = true
	var f := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if f == null:
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if d == null:
		return
	var thin_cells: Dictionary = {}
	# 海陆校验要用掩膜/底图高程，先确保真源已加载（不然 is_water 恒为 false）
	TG.ensure_loaded()
	var dropped_water := 0
	for p in d.get("places", []):
		var lon := float(p["lon"])
		var lat := float(p["lat"])
		# 落在城池范围内的聚落：沿径向推到城外，不删除
		for c in TG.cities():
			var clon := float(c["lon"])
			var clat := float(c["lat"])
			var dx: float = (lon - clon) * maxf(cos(deg_to_rad(lat)), 0.05)
			var dy: float = lat - clat
			var dist: float = Vector2(dx, dy).length()
			var lim: float = (float(c["radius"]) + 1.5) / 111.0
			if dist < lim:
				var ang := atan2(dy, dx)
				if dist < 1e-6:
					ang = 0.0
				var push: float = lim * 1.15
				lon = clon + (cos(ang) * push) / maxf(cos(deg_to_rad(clat)), 0.05)
				lat = clat + sin(ang) * push
		# 海陆校验：GeoNames 里有落在海面的点（离岸/坐标误差），推到城外之后也要复查
		if _on_water(lon, lat):
			dropped_water += 1
			if _settle_water.size() < 200:
				_settle_water.append({"ll": Vector2(lon, lat), "name": String(p["n"]),
						"h": TG.dem_at(lon, lat)})
			continue
		var item := {"ll": Vector2(lon, lat), "name": String(p["n"]),
				"lvl": int(p["l"]), "pop": int(p["p"])}
		_settle.append(item)
		# 静态抽稀（0.20°，与视野无关）：保证同一倍率下拖动点位不变
		var cell := Vector2i(int(floor(lon / 0.20)), int(floor(lat / 0.20)))
		var keep := true
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				if thin_cells.has(Vector2i(cell.x + dx, cell.y + dy)):
					keep = false
					break
			if not keep:
				break
		if not keep:
			continue
		thin_cells[cell] = true
		_settle_thin.append(item)
		var key := Vector2i(int(floor(lon / 0.5)), int(floor(lat / 0.5)))
		if not _settle_idx.has(key):
			_settle_idx[key] = []
		(_settle_idx[key] as Array).append(item)
	print("[地图] 真实聚落 %d 处（抽稀 %d，海陆校验剔除 %d）"
			% [_settle.size(), _settle_thin.size(), dropped_water])


## 海陆校验：两份数据互相印证，单看任一份都会误杀。
##   · 高程 < -20 m：深水，掩膜再粗也够判了；
##   · 高程 < 0.5 m 且掩膜判水：浅海/河口（掩膜是 4096，约 10 km 一格，
##     会把崇明、长山这种小岛整格判成水，所以必须让高程同意）。
## 珠三角这种低洼地高程会到 -5 m 上下，但掩膜是陆地，按这条规则不会被误删。
func _on_water(lon: float, lat: float) -> bool:
	var h := TG.dem_at(lon, lat)
	if h < -20.0:
		return true
	return h < 0.5 and TG.is_water(lon, lat)


## 视野内的真实聚落（按分数级别过滤）
func _settlements_in(lon0: float, lat0: float, lon1: float, lat1: float, max_lvl: int) -> Array:
	_ensure_settlements()
	var out: Array = []
	var gx0 := int(floor(lon0 / 0.5))
	var gx1 := int(floor(lon1 / 0.5))
	var gy0 := int(floor(lat0 / 0.5))
	var gy1 := int(floor(lat1 / 0.5))
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := Vector2i(gx, gy)
			if not _settle_idx.has(key):
				continue
			for it in _settle_idx[key]:
				var ll: Vector2 = it["ll"]
				if ll.x < lon0 or ll.x > lon1 or ll.y < lat0 or ll.y > lat1:
					continue
				if int(it["lvl"]) > max_lvl:
					continue
				out.append(it)
	out.sort_custom(func(a, b) -> bool: return int(a["lvl"]) < int(b["lvl"]))
	return out








## 江河湖泊：加载时预处理，绘制时按可见范围逐条画
func _draw_hydro_layer() -> void:
	if _flags.has("--nohydro"):
		return
	TG.RiverSurface.ensure_loaded()
	var fade := clampf((map_zoom - 1.0) / 1.6, 0.0, 1.0)
	if fade <= 0.01:
		return
	var vs := get_viewport().get_visible_rect().size
	# 用内容区的等比例投影（_proj 的 y 多了 1.0586 的纬度拉伸，会把河纵向拉偏）
	var ppd: float = _vec_ppd
	var ppy: float = _vec_ppy
	var cx: float = (vs.x * 0.5 - _vec_org.x) / ppd - 180.0
	var cy: float = LAT_LIMIT - (vs.y * 0.5 - _vec_org.y) / ppy
	var tf := Transform2D(Vector2(ppd, 0.0), Vector2(0.0, -ppy),
			Vector2(vs.x * 0.5 - cx * ppd - map_hydro.position.x,
					vs.y * 0.5 + cy * ppy - map_hydro.position.y))
	map_hydro.draw_set_transform_matrix(tf)
	var lon0: float = cx - (vs.x * 0.5 + 40.0) / ppd
	var lon1: float = cx + (vs.x * 0.5 + 40.0) / ppd
	var lat0: float = cy - (vs.y * 0.5 + 40.0) / ppy
	var lat1: float = cy + (vs.y * 0.5 + 40.0) / ppy
	var span := TG.RiverSurface.CELL
	var lo := Vector2i(floori(lon0/span)-1,floori(lat0/span)-1)
	var hi := Vector2i(floori(lon1/span)+1,floori(lat1/span)+1)
	var color := Color(0.16,0.33,0.41,fade*0.68)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var cell: TG.RiverSurface.MapCell = TG.RiverSurface.map_cells.get(Vector2i(x,y))
			if cell == null:
				continue
			var lines := cell.detail if ppd>=82.0 else cell.regional if ppd>=22.0 else cell.overview
			if lines.is_empty():
				continue
			# 发丝线保持一像素宽，放大后按比例增宽。只画可见块内同源的真实河段。
			var width := -1.0 if ppd < 330.0 else minf(8.0, maxf(1.8,ppd*0.003))/ppd
			map_hydro.draw_multiline(lines,color,width)
	map_hydro.draw_set_transform_matrix(Transform2D.IDENTITY)


## 城门位置：城墙四边中点（经纬度）
func _city_gates(c: Dictionary) -> Array:
	var lon := float(c["lon"])
	var lat := float(c["lat"])
	var r_km := float(c["radius"])
	var dlat := r_km / 110.54
	var dlon := r_km / (111.32 * maxf(cos(deg_to_rad(lat)), 0.05))
	return [
		{"name": "北门", "ll": Vector2(lon, lat + dlat)},
		{"name": "东门", "ll": Vector2(lon + dlon, lat)},
		{"name": "南门", "ll": Vector2(lon, lat - dlat)},
		{"name": "西门", "ll": Vector2(lon - dlon, lat)},
	]




## 定居点层级与去重（2026-11-17）：
##   城（cities.json / 域外 tier1）最早显示；关隘、城邑其次；汉县再次；邑（小聚落）最后。
##   同一处叠着的点位只画一个：名字和城一样的史事点位不画（城已经有了），
##   和点位/别的县完全同坐标的县只留第一个。
var _poi_deduped := false
var _hid_sites := {}
var _hid_counties := {}


func _ll_key(lon: float, lat: float) -> String:
	return "%.2f,%.2f" % [lon, lat]


func _poi_dedup() -> void:
	if _poi_deduped:
		return
	_poi_deduped = true
	var names := {}
	for c in TG.cities():
		names[String(c["name"])] = true
	var spots := {}
	for c in TG.cities():
		spots[Vector2i(int(float(c["lon"]) * 100.0), int(float(c["lat"]) * 100.0))] = true
	for st in TG.sites():
		if names.has(String(st["name"])):
			_hid_sites[_ll_key(float(st["lon"]), float(st["lat"]))] = true
		spots[Vector2i(int(float(st["lon"]) * 100.0), int(float(st["lat"]) * 100.0))] = true
	for it in TG.counties():
		var ll2: Vector2 = it["ll"]
		var cell := Vector2i(int(ll2.x * 100.0), int(ll2.y * 100.0))
		if spots.has(cell) or _hid_counties.has(_ll_key(ll2.x, ll2.y)):
			_hid_counties[_ll_key(ll2.x, ll2.y)] = true


## 地图上的可点物：城 / 关城邑 / 汉县（三套数据，一个入口）。
## 命中规则：**取最近的**（各自的命中半径内），距离相同时按 城 → 关城邑 → 汉县 排。
## 以前是"先城、再关城、再汉县"，于是同一处叠着的两个点位（比如咸阳城 12 km 外
## 的渭城/长陵/池阳三个汉县，或者和汉县完全同点的史事点位）永远只能点到排前面的那个，
## 用户看到的就是"点两个不同的定居点，面板都写咸阳"。
## cycle=true 时（左键点击）：同一个位置连点会依次切换叠在这里的候选。
func _poi_cands(pos: Vector2) -> Array:
	_settle_layout()
	var out: Array = []
	for r in _settle_vis:
		var t := str(r.get("type", "village"))
		var mode := _settle_mode(r)
		if mode <= 0:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos.get(id, Vector2(-9999, -9999))
		if p.x < -9998.0:
			continue
		var d := p.distance_to(pos)
		var rad: float = maxf(_settle_size(t) * 1.6, 9.0)
		if d <= rad:
			out.append({"kind": "settle", "ll": Vector2(float(r.get("lon", 0.0)), float(r.get("lat", 0.0))),
					"data": r, "d": d, "pri": 0 if _settle_size(t) >= 8.5 else 1})
	out.sort_custom(func(a, b):
		if absf(float(a["d"]) - float(b["d"])) > 1.5:
			return float(a["d"]) < float(b["d"])
		return int(a["pri"]) < int(b["pri"]))
	return out


var _pick_pos := Vector2(1e9, 1e9)    # 上一次点击的位置（判断"连点同一个地方"）
var _pick_i := 0                      # 同一个地方第几个候选


func _poi_pick(pos: Vector2, cycle: bool = false) -> Dictionary:
	var list := _poi_cands(pos)
	if list.is_empty():
		_pick_pos = Vector2(1e9, 1e9)
		_pick_i = 0
		return {}
	if cycle:
		if _pick_pos.distance_to(pos) < 6.0:
			_pick_i = (_pick_i + 1) % list.size()
		else:
			_pick_i = 0
		_pick_pos = pos
	else:
		_pick_i = 0
		_pick_pos = Vector2(1e9, 1e9)
	var hit: Dictionary = list[_pick_i]
	return {"kind": hit["kind"], "ll": hit["ll"], "data": hit["data"]}


## 点开命中的那个点位（三种面板的差别只在标题/副标题）
func _poi_open(hit: Dictionary) -> void:
	match String(hit.get("kind", "")):
		"settle":
			_open_settle_panel(hit["data"])
		"city":
			_open_city_panel(hit["data"])
		"site":
			_open_site_panel({"ll": hit["ll"], "site": hit["data"]})
		"world":
			var w: Dictionary = hit["data"]
			var wsub := "域外 · %s" % String(w.get("region", ""))
			var wtier := int(w.get("tier", 1))
			if wtier > 1:
				wsub = ("域外镇 · %s" if wtier == 2 else "域外邑 · %s") % String(w.get("region", ""))
				var par := String(w.get("parent", ""))
				if par != "":
					wsub += "（属%s）" % par
			_open_place_panel(String(w["name"]), wsub, hit["ll"])
		"county":
			_open_county_panel({"ll": hit["ll"], "county": hit["data"]})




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



## 缩放下限：地图至少要占屏幕一半高
## 地图边界最多停在屏幕中心：中心不能越出 [-180+半屏, 180-半屏]
## 拖动限制：只有一条 —— 屏幕中心必须落在地图内容区里。
## 换成人话：地图内容区的四条边界，最多只能拉到屏幕正中，再往里就停住。
## 不设"回到中心"、不设倍率阈值，0.7 倍和 120 倍用的是同一条规则。
## 注意：**低倍不强制居中**（用户 2026-11-15 明确：1 倍居中不合适地图），
## 所以 1 倍时整幅世界会偏在一边，这是刻意的，别再"修"。
func _clamp_map_center() -> void:
	map_center.x = clampf(map_center.x, -180.0, 180.0)
	map_center.y = clampf(map_center.y, -LAT_LIMIT, LAT_LIMIT)


func _zoom_min() -> float:
	return 0.7


## 以鼠标位置为轴心缩放
func _zoom_at(target_zoom: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	var mp := get_viewport().get_mouse_position()
	# 先记下鼠标下的经纬度（用旧缩放）
	var sc0 := _map_scale()
	var before := Vector2(map_center.x + (mp.x - vs.x * 0.5) / sc0.x,
			map_center.y - (mp.y - vs.y * 0.5) / sc0.y)
	map_zoom = clampf(target_zoom, _zoom_min(), 500.0)
	var sc1 := _map_scale()
	var after := Vector2(map_center.x + (mp.x - vs.x * 0.5) / sc1.x,
			map_center.y - (mp.y - vs.y * 0.5) / sc1.y)
	map_center.x += before.x - after.x
	map_center.y += before.y - after.y
	_clamp_map_center()
	map_root.queue_redraw()





## 细节层覆盖范围：可见屏幕四角换算成经纬度，四周各外扩「一屏」。
## 超出这个范围的既不烘也不扩散。
const DETAIL_OUT_PAD := 1.0

func _detail_view() -> Vector4:
	var vs := get_viewport().get_visible_rect().size
	var sc := _map_scale()
	var hw := vs.x * 0.5 + 120.0
	var hh := vs.y * 0.5 + 120.0
	return Vector4(
			map_center.x + (-hw) / sc.x,
			map_center.y + hh / sc.y,
			map_center.x + hw / sc.x,
			map_center.y - hh / sc.y)


## 屏幕实际可见范围（不含外扩），用来判断“够不够覆盖”
func _detail_core() -> Vector4:
	var vs := get_viewport().get_visible_rect().size
	var sc := _map_scale()
	return Vector4(
			map_center.x + (-DETAIL_MARGIN - vs.x * 0.5) / sc.x,
			map_center.y + (DETAIL_MARGIN + vs.y * 0.5) / sc.y,
			map_center.x + (DETAIL_MARGIN + vs.x * 0.5) / sc.x,
			map_center.y - (DETAIL_MARGIN + vs.y * 0.5) / sc.y)


## ── 高倍细节层：一块“跟着视野走的画布”（新实现，旧的在下面标了 legacy）──
## 状态只有两个：按倍率缓存的画布（最近 4 个）+ 每块画布自己的 reveal_r。
## 不变量：
##   I1 画布永远覆盖当前屏幕：同倍率下不够大就当场长大（旧内容整块搬，不重烘、不淡出）
##   I2 同一倍率的 texel 网格永不改变，只有换倍率才换画布
##   I3 已烘好的 texel 永不丢弃（只在整屏烘完后裁回一屏）
##   I4 reveal_r 只跟“当前屏幕中心 + 已烘前沿”有关，前沿每次现算
## ── 高倍细节层：跟着视野的一张画布 + 一块一块显示 ─────────────────────────
## 规则：
##   1. zoom < DETAIL_ZOOM(250)：细版整体渐隐，粗版渐显，淡完释放画布
##   2. zoom >= 60：烘好一块就显示一块（按离屏幕中心由近到远），不做圆环遮罩
##   3. 拖动：烘的优先级跟着屏幕中心变；已烘 texel 全部保留
##   4. 换倍率 / 跳区：旧图渐隐退回粗图，新窗口从头烘
##   5. 画布只为一件事长大：覆盖当前屏幕（已烘好的块整块搬过来，不重烘）
const DETAIL_FADE_S := 0.18
const DETAIL_KEEP_ZOOM := 3         # 缓存几个倍率的烘焙结果（只省烘）

var _canvas: MapDetail = null       # 当前显示的画布
var _canvases := {}                 # zoom_key -> MapDetail（烘焙缓存）
var _canvas_order: Array = []
var _cur_zk := -1
var _canvas_zoom := 0.0
var _canvas_ds := 8.0     # 当前画布用的 texel 尺寸（4 或 8）
var _pending_zk := -1               # 防抖：等待停稳的目标倍率
var _zk_settle := 0.0
var _fade := 0.0                    # 0 = 粗版，1 = 细版
var _st_dbg := 0.0


func _detail_tick(delta: float) -> void:
	if _map_mat == null or _detail_off:
		return
	if _flags.has("--dbgstate"):
		_st_dbg += delta
		if _st_dbg > 0.5:
			_st_dbg = 0.0
			print("[状态] fade=%.2f zk=%d canvas=%s tiles=%d/%d zoom=%.1f"
					% [_fade, _cur_zk, str(_canvas != null),
					-1 if _canvas == null else _canvas.tiles_done,
					-1 if _canvas == null else _canvas.tiles_total, map_zoom])
	# 阈值以下：细版渐隐，粗版渐显
	if not map_open or map_zoom < DETAIL_ZOOM:
		if _fade > 0.0:
			_fade = maxf(0.0, _fade - delta / DETAIL_FADE_S)
			_push_detail_uniforms()
			if _fade <= 0.0:
				_map_mat.set_shader_parameter("detail_on", 0.0)
				_canvas = null
				_cur_zk = -1
		return
	# 阈值以上：换倍率（或刚跨过阈值）→ 一律 R=0 重新扩散
	# 两套固定数据：45-90 倍用 8px/texel 的粗档，90 倍以上用 4px/texel 的细档。
	# 带内缩放永不重建（只换用另一套），跨 60 才首次建。
	var zk := int(round(map_zoom * 10.0))
	var want_ds := DETAIL_SCALE if map_zoom >= 90.0 else DETAIL_SCALE_CO
	if _canvas == null:
		_canvas_ds = want_ds
		_canvas = _canvas_for(zk)
		_cur_zk = zk
		_canvas_zoom = map_zoom
		_fade = 0.0
		_bind_canvas(_canvas)
	elif want_ds != _canvas_ds:
		# 先定档位再取画布：_canvas_for 用 _canvas_ds 算 texel 数
		_canvas_ds = want_ds
		# 否则继续显示旧的（最多被拉伸），避免"切过去一片空"的回退
		var cand := _canvas_for(zk)
		if cand.first_ready:
			_canvas_ds = want_ds
			_canvas = cand
			_cur_zk = zk
			_canvas_zoom = map_zoom
			_bind_canvas(_canvas)
	# 画布只长大、不重建：保留所有已烘 texel，只补烘新露出的条带
	# 流式预烘：把要烘的区域按移动方向往前推 0.4 秒位移（最多半屏），
	# 屏幕到达前数据已经烘好，移动时看不到粗版边界。
	var scv := _map_scale()
	if _prev_center.x > 1e8:
		_prev_center = map_center
	var vpx := Vector2((map_center.x - _prev_center.x) * scv.x,
			-(map_center.y - _prev_center.y) * scv.y) / maxf(delta, 0.001)
	_vel_px = _vel_px.lerp(vpx, clampf(delta * 8.0, 0.0, 1.0))
	_prev_center = map_center
	var vsv := get_viewport().get_visible_rect().size
	var ahead := _vel_px * 0.4
	ahead.x = clampf(ahead.x, -vsv.x * 0.5, vsv.x * 0.5)
	ahead.y = clampf(ahead.y, -vsv.y * 0.5, vsv.y * 0.5)
	var base := _detail_view()
	var core := Vector4(base.x + ahead.x / scv.x, base.y - ahead.y / scv.y,
			base.z + ahead.x / scv.x, base.w - ahead.y / scv.y)
	# 只有超出画布 16 texel 以上才长大，避免拖动时每帧重建（重建瞬间会闪粗版）
	var pad16: float = (_canvas.lon_per_texel() * 16.0) if _canvas != null else 0.0
	var core_in := Vector4(core.x + pad16, core.y - pad16, core.z - pad16, core.w + pad16)
	if not _canvas.geom_covers(core_in):
		_grow_canvas(core)
	if not _canvas.done():
		_canvas.reorder_from(map_center.x + ahead.x / scv.x,
				map_center.y - ahead.y / scv.y, core)
		_canvas.poll()
	if _dump_detail != "" and _canvas != null and _canvas.done():
		_canvas.img.save_png(_dump_detail)
		print("[细节] 已存 %s（%dx%d，R=地貌编号 G=阴影 B=水线）"
				% [_dump_detail, _canvas.px_w, _canvas.px_h])
		_dump_detail = ""
	# 不做云雾、不做半径、不做区域限制：烘好一块就整块显示，速度只取决于烘焙吞吐
	_fade = minf(1.0, _fade + delta / DETAIL_FADE_S)
	_push_detail_uniforms()


func _canvas_for(zk: int) -> MapDetail:
	if _canvases.has(zk):
		var cached: MapDetail = _canvases[zk]
		# 缓存命中必须同时满足：盖住当前视野 + texel 与当前档位一致。
		# 否则中国那块画布会被当成欧洲的用，_grow_canvas 再做并集 → texel 暴涨。
		var want_d: float = float(_canvas_ds) / maxf(_map_scale().x, 0.0001)
		var texel_ok: bool = absf(cached.lon_per_texel() / want_d - 1.0) < 0.02
		if texel_ok and cached.geom_covers(_detail_core()):
			_canvas_order.erase(zk)
			_canvas_order.push_front(zk)
			return cached
		_canvases.erase(zk)
		_canvas_order.erase(zk)
		cached.cancel()      # 别再让废画布在后台抢 worker
		if _flags.has("--dbgstate"):
			print("[细节] 缓存 zk=%d 不覆盖/texel 不符，丢弃重建" % zk)
	var vr := _detail_view()
	var sc := _map_scale()
	# texel 数按"区域大小"算（不是按屏幕），保证每个 texel 恒为 DETAIL_SCALE 屏幕像素
	var wpx: float = (vr.z - vr.x) * sc.x
	var hpx: float = (vr.y - vr.w) * sc.y
	var c := MapDetail.new()
	c.setup(vr.x, vr.y, vr.z, vr.w,
			int(ceil(wpx / float(_canvas_ds))),
			int(ceil(hpx / float(_canvas_ds))), _canvas)
	_canvases[zk] = c
	_canvas_order.push_front(zk)
	while _canvas_order.size() > DETAIL_KEEP_ZOOM:
		var old: int = _canvas_order.pop_back()
		if _canvases.has(old) and _canvases[old] != _canvas:
			(_canvases[old] as MapDetail).cancel()
			_canvases.erase(old)
	return c


## 把画布长大到能盖住 core：新画布照抄旧画布已烘好的块（blit，不重烘），R 不变
func _grow_canvas(core: Vector4) -> void:
	# 并集跨度超过 1.5 屏就说明跳区了：不做并集，按当前视野重建（texel 不变）。
	# 并集会得到「中国∪欧洲」那种 110° 宽画布，被 MAX_PX 压完 texel 放大 20 倍。
	var scg := _map_scale()
	var vsg := get_viewport().get_visible_rect().size
	var ok_lon: float = (vsg.x * 2.2) / maxf(scg.x, 0.0001)
	var ok_lat: float = (vsg.y * 2.2) / maxf(scg.y, 0.0001)
	# 判定用「当前视野」而不是带速度预测的 core：拖动时 core 会往前冲半屏，
	# 一冲就超过阈值 → 每帧重建 → 你看到的“一直重新烘焙”。
	var vw0: Vector4 = _detail_view()
	var u0x := minf(_canvas.lon0, vw0.x)
	var u1x := maxf(_canvas.lon1, vw0.z)
	var v0x := maxf(_canvas.lat0, vw0.y)
	var v1x := minf(_canvas.lat1, vw0.w)
	if (u1x - u0x) > ok_lon or (v0x - v1x) > ok_lat:
		# 关键：仍然把旧画布传进去当 adopt —— 重叠部分直接 blit 复用，不重烘。
		# 范围按「当前视野 + 120px」算（不用带预测的 core，避免拖动时每帧换窗口）。
		var vw: Vector4 = _detail_view()
		var fresh := MapDetail.new()
		fresh.setup(vw.x, vw.y, vw.z, vw.w,
				int(ceil((vw.z - vw.x) * scg.x / float(_canvas_ds))),
				int(ceil((vw.y - vw.w) * scg.y / float(_canvas_ds))), _canvas)
		_canvases[_cur_zk] = fresh
		_canvas = fresh
		# 不要重置 _fade：重叠区是继承过来的，淡出到粗版会闪一下
		_bind_canvas(fresh)
		if _flags.has("--dbgstate"):
			print("[细节] 跨区：按当前视野重建画布（不并集）")
		return
	var u0 := minf(_canvas.lon0, core.x)
	var u1 := maxf(_canvas.lon1, core.z)
	var v0 := maxf(_canvas.lat0, core.y)      # 北
	var v1 := minf(_canvas.lat1, core.w)      # 南
	# 像素数用画布自己的 dlon 算（不能用当前缩放，否则尺度会被带偏）
	var dlon: float = _canvas.lon_per_texel()
	var pw := int(ceil((u1 - u0) / dlon))
	var ph := int(ceil((v0 - v1) / dlon))
	# 画布长大：R 不动（只增不减），新条带从旧边界接着往外长
	var c := MapDetail.new()
	c.setup(u0, v0, u1, v1, pw, ph, _canvas)
	if not c.geom_covers(core):
		# 继承后没盖住请求区域：退化成精确画布（不继承），避免每帧反复长大
		c = MapDetail.new()
		c.setup(core.x, core.y, core.z, core.w, pw, ph)
	_canvases[_cur_zk] = c
	_canvas = c
	_bind_canvas(c)


func _bind_canvas(c: MapDetail) -> void:
	_map_mat.set_shader_parameter("detail_tex", c.tex)
	_map_mat.set_shader_parameter("detail_org", Vector2(c.ox, c.oy))
	_map_mat.set_shader_parameter("detail_span", Vector2(c.sx, c.sy))
	_map_mat.set_shader_parameter("detail_on", 1.0)
	_detail_shown = true
	_push_detail_uniforms()


func _push_detail_uniforms() -> void:
	_map_mat.set_shader_parameter("detail_fade", _fade)

## 调试：--pan=dx,dy / --zoomto=Z 开图 5 秒后动一次（测流式重烘 / 缩放降级）
func _pan_probe(delta: float) -> void:
	if not map_open:
		return
	if _pan_test == Vector2.ZERO and _zoom_test <= 0.0:
		return
	_pan_acc += delta
	if _pan_acc < 5.0:
		return
	if _zoom_test > 0.0:
		map_zoom = clampf(_zoom_test, _zoom_min(), 500.0)
		_clamp_map_center()
		print("[缩放] 切到 %.2f" % map_zoom)
		_zoom_test = 0.0
	if _pan_test != Vector2.ZERO:
		var sc := _map_scale()
		map_center.x += _pan_test.x / sc.x
		map_center.y -= _pan_test.y / sc.y
		_clamp_map_center()
		print("[平移] 拖了 %.0f,%.0f 像素" % [_pan_test.x, _pan_test.y])
		_pan_test = Vector2.ZERO
	map_root.queue_redraw()


## 临时基准：连续重绘地图，测每帧耗时
## 打开城市目的地面板
func _open_city_panel(c: Dictionary) -> void:
	_panel_city = c
	_save_last_panel(str(c.get("name", "")))
	var title: Label = city_panel.get_node("Title")
	title.text = String(c["name"])
	var b0 := city_panel.get_node("Opt0") as Button
	b0.text = "快速前往"
	b0.visible = true
	var b1 := city_panel.get_node("Opt1") as Button
	b1.text = "查看详情"
	b1.visible = true
	(city_panel.get_node("Sub") as Label).text = ""
	_settle_fill_panel(String(c["name"]))
	# 面板必须在地图图层之上
	if ui_layer != null and city_panel.get_parent() == ui_layer:
		ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.offset_bottom = 356.0
	city_panel.visible = true
	map_root.queue_redraw()


## 打开村庄面板（只有一个“进村”）
func _open_village_panel(v: Dictionary) -> void:
	_panel_city = {}
	_panel_village = v
	var title: Label = city_panel.get_node("Title")
	title.text = String(v["name"])
	var b0 := city_panel.get_node("Opt0") as Button
	b0.text = "进村"
	b0.visible = true
	(city_panel.get_node("Opt1") as Button).visible = false
	(city_panel.get_node("Sub") as Label).text = ""
	if ui_layer != null and city_panel.get_parent() == ui_layer:
		ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.offset_bottom = 356.0
	city_panel.visible = true
	map_root.queue_redraw()


## 刚开图时的默认详情页：显示咸阳（找不到就退回占位）
func _panel_default() -> void:
	var nm := _load_last_panel()
	if nm != "":
		for c in TG.cities():
			if String(c["name"]) == nm:
				_open_city_panel(c)
				return
	for c in TG.cities():
		if String(c["name"]) == "咸阳":
			_open_city_panel(c)
			return


## 面板常显：没选中任何点位时（刚开图 / 点了空地）恢复上一次点开的聚落，不显示空壳
func _panel_placeholder() -> void:
	_panel_restore_last()
	return


func _panel_restore_last() -> void:
	var nm := _load_last_panel()
	for c in TG.cities():
		if String(c["name"]) == nm:
			_open_city_panel(c)
			return
	_panel_default()


func _save_last_panel(nm: String) -> void:
	_last_panel = nm
	if _debug_fresh:
		return
	var f := FileAccess.open(LAST_PANEL_CFG, FileAccess.WRITE)
	if f != null:
		f.store_line(nm)
		f.close()


func _load_last_panel() -> String:
	if _debug_fresh or _last_panel != "":
		return _last_panel
	var f := FileAccess.open(LAST_PANEL_CFG, FileAccess.READ)
	if f == null:
		return ""
	_last_panel = f.get_line().strip_edges()
	f.close()
	return _last_panel


func _panel_placeholder_old() -> void:
	if city_panel == null:
		return
	_panel_city = {}
	_panel_village = {}
	_panel_place = {}
	(city_panel.get_node("Title") as Label).text = "地 图"
	(city_panel.get_node("Sub") as Label).text = "点城 / 关城 / 汉县查看详情"
	var ph_pic := city_panel.get_node_or_null("Pic") as TextureRect
	if ph_pic != null:
		ph_pic.texture = null
		ph_pic.visible = false
	var ph_desc := city_panel.get_node_or_null("Desc") as Label
	if ph_desc != null:
		ph_desc.text = ""
	city_panel.offset_bottom = 92.0      # 占位时面板矮一点，别留一大块空
	(city_panel.get_node("Opt0") as Button).visible = false
	(city_panel.get_node("Opt1") as Button).visible = false
	if ui_layer != null and city_panel.get_parent() == ui_layer:
		ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.visible = true


## 清空当前选择（面板不收起，回到占位）
func _close_city_panel() -> void:
	_panel_placeholder()


## 通用「点位面板」：关城/邑/要地、汉书县共用（标题 + 副标题 + 前往）
func _open_place_panel(title_txt: String, sub_txt: String, ll: Vector2) -> void:
	_panel_city = {}
	_panel_village = {}
	_panel_place = {"name": title_txt, "ll": ll}
	_save_last_panel(title_txt)
	var title: Label = city_panel.get_node("Title")
	title.text = title_txt
	(city_panel.get_node("Sub") as Label).text = sub_txt
	var b0 := city_panel.get_node("Opt0") as Button
	b0.text = "前往"
	b0.visible = true
	(city_panel.get_node("Opt1") as Button).visible = false
	if ui_layer != null and city_panel.get_parent() == ui_layer:
		ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.offset_bottom = 356.0
	city_panel.visible = true
	map_root.queue_redraw()


## 打开关城/邑/要地面板
func _open_site_panel(hit: Dictionary) -> void:
	var s: Dictionary = hit["site"]
	var era := int(s.get("era", 0))
	var era_txt := ("前%d年" % -era) if era < 0 else ("%d 年" % era)
	_open_place_panel(String(s.get("name", "")),
			"%s · %s" % [String(s.get("kind", "要地")), era_txt], hit["ll"])


## 打开汉书县面板（只要县名 + 前往；"汉县·今地"那行用户不要，去掉）
func _open_county_panel(hit: Dictionary) -> void:
	var c: Dictionary = hit["county"]
	_open_place_panel(String(c.get("n", "")), "", hit["ll"])


## 用配置表填充详情页（图 / 简介 / 副标题）。找不到就保持原样。
## 按名字填面板（旧入口，重名时只会取到最后一条 —— 尽量别用）
func _settle_fill_panel(nm: String) -> void:
	_load_settlements()
	_settle_fill_panel_row(_settle_by_name.get(nm, {}))


## 按**行**填面板：重名（当前 125 组）时不会取错
func _settle_fill_panel_row(row: Dictionary) -> void:
	_load_settlements()
	if row.is_empty():
		return
	var img_name := str(row.get("image", "")).strip_edges()
	if img_name == "" or img_name == "<null>":
		# 表里没填就按 kind 选图 —— 视觉表现由代码决定，不用逐行改配置表
		img_name = _kind_pic(str(row.get("kind", "")))
	if img_name.ends_with(".png"):
		img_name = img_name.substr(0, img_name.length() - 4)
	var pic := city_panel.get_node("Pic") as TextureRect
	if pic != null:
		var tex := _settle_icon(img_name)
		pic.texture = tex
		pic.visible = tex != null
	var parts: Array = []
	var par := str(row.get("parent", ""))
	var reg := str(row.get("region", ""))
	var lv := str(row.get("level", ""))
	var role := str(row.get("role", ""))
	if lv != "" and lv != "<null>":
		parts.append("层级 " + lv)
	if par != "" and par != "<null>":
		parts.append("上级 " + par)
	if reg != "" and reg != "<null>":
		parts.append("区域 " + reg)
	if role != "" and role != "<null>":
		parts.append(role)
	var meta_line := " · ".join(parts)
	var desc := city_panel.get_node("Desc") as Label
	if desc != null:
		var note := str(row.get("note", ""))
		if note == "<null>":
			note = ""
		desc.text = note
	var sub := city_panel.get_node("Sub") as Label
	if sub != null:
		# 外文名放最前（中文名下面一行小字的效果），再接 势力 · 类型 · 答法
		var fac := str(row.get("faction", ""))
		var kd := str(row.get("kind", ""))
		var ans := str(row.get("answer", ""))
		var orig := str(row.get("name_orig", ""))
		var bits: Array = []
		if orig != "" and orig != "<null>":
			bits.append(orig)
		if fac != "" and fac != "<null>":
			bits.append(fac)
		var kd_show := _kind_label(row)
		if kd_show != "" and kd_show != "<null>":
			bits.append(kd_show)
		if ans != "" and ans != "<null>" and ans != "—":
			bits.append("答法「%s」" % ans)
		if par != "" and par != "<null>":
			bits.append(par)
		if reg != "" and reg != "<null>":
			bits.append(reg)
		sub.text = " · ".join(bits)


## 街道 = 城中心；府衙 = 城北偏内
func _city_go(what: String) -> void:
	if not _panel_place.is_empty():
		var pll: Vector2 = _panel_place["ll"]
		var pn := String(_panel_place["name"])
		_close_city_panel()
		toast("前往 %s" % pn)
		_travel_ll(pll, true)
		return
	if not _panel_village.is_empty():
		var vll: Vector2 = _panel_village["ll"]
		var vn := String(_panel_village["name"])
		_close_city_panel()
		toast("前往 %s" % vn)
		_travel_ll(vll, true)
		return
	if _panel_city.is_empty():
		return
	var lon := float(_panel_city["lon"])
	var lat := float(_panel_city["lat"])
	var r := float(_panel_city["radius"])
	if what == "yamen":
		lat += (r * 0.35) / 110.54
	var nm := String(_panel_city["name"])
	_close_city_panel()
	toast("前往 %s · %s" % [nm, "府衙" if what == "yamen" else "街道"])
	_travel_ll(Vector2(lon, lat), true)






func _draw_map() -> void:
	var vs := get_viewport().get_visible_rect().size
	if not _map_shader_ok:
		map_root.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.42, 0.38, 0.28))

	# 先夹取再排版：夹取只夹 ±180/±85（低倍不强制居中），
	# 放在排版前是为了拖动到边界时不用等下一帧才摆正
	_clamp_map_center()
	# 卷轴版式：内容居中，布帛左右宽、上下窄
	# 整张卷轴按 map_zoom 一起缩放，内容恒为 2:1
	var base := _sheet_base(vs)
	var content_w: float = base.x * 0.76 * map_zoom
	var content_h: float = content_w * (LAT_LIMIT * 2.0) / 360.0
	var sheet_w: float = content_w / 0.76
	var sheet_h: float = content_h / 0.92
	var pad_x: float = (sheet_w - content_w) * 0.5
	var pad_y: float = (sheet_h - content_h) * 0.5
	# 整张卷轴按世界坐标摆放：平移时布帛/轴杆/地图一起走
	var ppd2: float = content_w / 360.0
	# 内容区画的是 ±LAT_LIMIT（170°），不是 180°：按 180 算会让整幅地形相对水系/城池
	# 上移（1 倍时几像素，120 倍时一千多像素）
	var ppy2: float = content_h / (LAT_LIMIT * 2.0)
	# 可见纬度范围是 ±LAT_LIMIT，所以内容区上边界对应 LAT_LIMIT
	var content_rect := Rect2(
			Vector2(vs.x * 0.5 - (map_center.x + 180.0) * ppd2,
					vs.y * 0.5 - (LAT_LIMIT - map_center.y) * ppy2),
			Vector2(content_w, content_h))
	var scroll_rect := Rect2(content_rect.position - Vector2(pad_x, pad_y), Vector2(sheet_w, sheet_h))
	_vec_org = content_rect.position
	_vec_ppd = ppd2
	_vec_ppy = ppy2
	_content_w = content_w
	_content_h = content_h
	if _flags.has("--mapsize"):
		print("[尺寸] vs=%.0fx%.0f content=%.0fx%.0f at (%.0f,%.0f) sheet=%.0fx%.0f zoom=%.2f"
				% [vs.x, vs.y, content_w, content_h, content_rect.position.x, content_rect.position.y,
					sheet_w, sheet_h, map_zoom])
	# 可见区上下各内缩 1 像素：贴图最边那一行是极地行（冰色），内缩后落在裁剪区外
	map_view.position = content_rect.position + Vector2(0, 1)
	map_view.size = content_rect.size - Vector2(0, 2)
	if map_hydro != null:
		map_hydro.position = content_rect.position
		map_hydro.size = content_rect.size

	var sc := _map_scale()
	var ppd := sc.x
	var w := ppd * 360.0
	var h := sc.y * 180.0
	if _flags.has("--pintest") and not _pin_probed:
		_pin_probed = true
		var vsz2 := get_viewport().get_visible_rect().size
		var pr := Vector2(vsz2.x * 0.25, vsz2.y * 0.75)
		var llp := _screen_to_lonlat(pr)
		var bk := _lonlat_to_screen_off(llp, 0.0)
		print("[针测] %.0f,%.0f -> %.3f,%.3f -> %.0f,%.0f" % [pr.x, pr.y, llp.x, llp.y, bk.x, bk.y])

	# 一张完整地图（不再左右复制）
	var x0 := vs.x * 0.5 + (-180.0 - map_center.x) * ppd
	var y0 := vs.y * 0.5 - (90.0 - map_center.y) * (h / 180.0)
	var rect := Rect2(Vector2(x0, y0), Vector2(w, h))
	if _map_shader_ok:
		map_surface.visible = true
		# 相对裁剪容器定位
		# 四周各多画 2 像素，把着色器边缘那一行推到裁剪区外，避免出现白线
		map_surface.position = Vector2(-2, -2)
		map_surface.size = content_rect.size + Vector2(4, 4)
		_map_mat.set_shader_parameter("shade_alpha",
				clampf((map_zoom - 1.2) / 9.0, 0.0, 1.0) * 0.46)
		_map_mat.set_shader_parameter("shade_gain", 1.7)
		_map_mat.set_shader_parameter("zoom", map_zoom)
		_map_mat.set_shader_parameter("dbg2", float(_detail_dbg))
	else:
		if _world_tex != null:
			map_root.draw_texture_rect(_world_tex, rect, false)
		if _shade_tex != null:
			var a := clampf((map_zoom - 1.2) / 9.0, 0.0, 1.0) * 0.42
			if a > 0.01:
				map_root.draw_texture_rect(_shade_tex, rect, false, Color(0.32, 0.29, 0.24, a))


	# 地图上不写任何文字（缩放读数也去掉了）：要读倍率用 --mapsize 或看 debug

	var _t0 := Time.get_ticks_usec()
	# 地图上下各压一条 2px 的墨线：遮住贴图边缘那一行（极地行会显示成白色）
	map_root.draw_rect(Rect2(content_rect.position, Vector2(content_rect.size.x, 2)), Color(0.22, 0.16, 0.10))
	map_root.draw_rect(Rect2(content_rect.position + Vector2(0, content_rect.size.y - 2),
			Vector2(content_rect.size.x, 2)), Color(0.22, 0.16, 0.10))
	_draw_scroll_rollers(scroll_rect)
	_draw_brocade(scroll_rect, pad_x, pad_y)
	var _t1 := Time.get_ticks_usec()
	_draw_world_cities(content_rect)
	_draw_counties(content_rect)
	_draw_settlements(content_rect)
	_draw_west_density(content_rect)
	_draw_settle_layer(content_rect)
	_draw_sites(content_rect)
	_proj_debug(content_rect)
	_place_map_panel(content_rect, vs)
	if map_hydro != null:
		map_hydro.queue_redraw()
	var _t4 := Time.get_ticks_usec()
	if _flags.has("--maptime"):
		_tm["frame"] = float(_t1 - _t0) / 1000.0
		_tm["marks"] = float(_t4 - _t1) / 1000.0
		_tm_n += 1
		if _tm_n % 2 == 0:
			print("[计时] 框 %.1f ms / 点位 %.1f ms"
					% [_tm["frame"], _tm["marks"]])

	# 玩家位置
	if terrain != null:
		var pp := _lonlat_to_screen_off(_player_lonlat(), 0.0)
		if pp.x > -12 and pp.x < vs.x + 12:
			map_root.draw_circle(pp, 5.0, Color(0.85, 0.25, 0.15))
			map_root.draw_arc(pp, 8.0, 0.0, TAU, 20, Color(0.55, 0.12, 0.08), 1.5)




	# 手工城市标记（每份可见副本都画；标签放在最靠近屏幕中心的那份）
	# 旅行标（同样按副本绘制，跨循环边界不丢标记）
	if has_pin:
		var ps := _lonlat_to_screen_off(pin_ll, 0.0)
		if ps.x > -20 and ps.x < vs.x + 20 and ps.y > -20 and ps.y < vs.y + 20:
			map_root.draw_arc(ps, 13, 0, TAU, 24, Color(0.42, 0.22, 0.10), 2.0)
			map_root.draw_circle(ps, 3.0, Color(0.42, 0.22, 0.10))


## 经纬度 -> 屏幕（off 用于三份副本：-360 / 0 / +360）
## 地图缩放基准：内容区宽度 × 缩放倍数（1 倍 = 整幅世界图可见）
## sheet 基准：左右布帛各 12%、上下 4%，地图内容 2:1，整体适配屏幕 92%x86%
func _sheet_base(vs: Vector2) -> Vector2:
	var sheet_w := vs.x * 0.92
	var content_w := sheet_w * 0.76
	var content_h := content_w * 0.5
	var sheet_h := content_h / 0.92
	if sheet_h > vs.y * 0.86:
		var k := (vs.y * 0.86) / sheet_h
		sheet_w *= k
		content_w *= k
		content_h *= k
		sheet_h *= k
	return Vector2(sheet_w, sheet_h)


func _map_scale() -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var base := _sheet_base(vs)
	var content_w: float = base.x * 0.76 * map_zoom
	var content_h: float = content_w * 0.5
	# 内容区高度画的是 ±LAT_LIMIT（170°）而不是 180°，经纬每度像素数必须按 170 算，
	# 否则水系/城池/旅行标会越往南越偏（以前一直差 6%，高倍才看得出来）
	return Vector2(content_w / 360.0, content_h / (LAT_LIMIT * 2.0))


## 唯一的投影来源：返回 [经度像素, 纬度像素, 中心经度, 中心纬度]
func _proj() -> Array:
	var sc := _map_scale()
	return [sc.x, sc.y, map_center.x, map_center.y]


func _lonlat_to_screen_off(ll: Vector2, off: float) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var p := _proj()
	return Vector2(vs.x * 0.5 + (ll.x + off - float(p[2])) * float(p[0]),
			vs.y * 0.5 - (ll.y - float(p[3])) * float(p[1]))




## 屏幕 -> 经纬度
func _screen_to_lonlat(p: Vector2) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var sc := _map_scale()
	var ppd := sc.x
	var ppy := sc.y
	var lon: float = map_center.x + (p.x - vs.x * 0.5) / ppd
	var lat: float = map_center.y - (p.y - vs.y * 0.5) / ppy
	lon = wrapf(lon + 180.0, 0.0, 360.0) - 180.0
	return Vector2(lon, clampf(lat, -85.0, 85.0))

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
	env.fog_density = 0.000012   # 远景 10 km ≈14%、30 km ≈36% 的青灰大气；只走雾，不手混
	# 30 km 视距下只加很轻的"远山偏蓝"大气透视（0.35），密雾仍然很稀（1.1e-6），平原不会被盖住
	env.fog_aerial_perspective = 1.0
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
	# 半径 = far*0.95：地形铺到 90 km，必须落在球内才有正确遮挡（见跟随相机那段）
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


## 世界地图底图 + 地势阴影：从“最终地形”（2.4km 底图 + 山体特征）烘焙
## 不再直接读 dem.bin，保证地图山脊与场景里的是同一座山
func _setup_map_shader() -> void:
	var sh: Shader = load("res://shaders/map.gdshader")
	if sh == null:
		print("[地图] 着色器缺失，退回烘焙纹理")
		return
	# 优先用半分辨率（16MB），没有就退回 8192（64MB）
	var w := 4096
	var h := 2048
	var f := FileAccess.open(GP.d("raw/dem_map_lo.bin"), FileAccess.READ)
	if f == null:
		w = 8192
		h = 4096
		f = FileAccess.open(GP.d("raw/dem_map.bin"), FileAccess.READ)
	if f == null:
		print("[地图] 缺少高程纹理，退回烘焙纹理")
		return
	var bytes := f.get_buffer(f.get_length())
	f.close()
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R16, bytes)
	if img == null:
		print("[地图] 高程纹理创建失败，退回烘焙纹理")
		return
	var dem_tex := ImageTexture.create_from_image(img)

	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 3
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.noise = n

	_map_mat = ShaderMaterial.new()
	_map_mat.shader = sh
	_map_mat.set_shader_parameter("dem_tex", dem_tex)
	_map_mat.set_shader_parameter("dem_size", Vector2(float(w), float(h)))
	_map_mat.set_shader_parameter("noise_tex", nt)
	# 地貌编号贴图（预烘焙，调用游戏自己的 landform_kind）
	var lf_f := FileAccess.open(GP.d("generated/landform_id.bin"), FileAccess.READ)
	if lf_f != null:
		var lb := lf_f.get_buffer(lf_f.get_length())
		lf_f.close()
		# 分辨率自适应：R8，宽 = 2 × 高
		var lh := int(sqrt(float(lb.size()) / 2.0))
		var lw := lh * 2
		var lf_img := Image.create_from_data(lw, lh, false, Image.FORMAT_R8, lb)
		_map_mat.set_shader_parameter("landform_tex",
				ImageTexture.create_from_image(lf_img))
		print("[地图] 地貌编号贴图 %d KB" % int(lb.size() / 1024))
	else:
		print("[地图] 缺少 landform_id.bin，配色退回气候带")

	# 地图只有一套调色板：29 类本色（TG.landform_color）。
	# 编号图路径和细节层路径都按同一个地貌号取色，跨 60 倍不会变色。
	var pal := PackedByteArray()
	pal.resize(32 * 3)
	for i in 32:
		var c2: Color = TG.landform_color(i)
		pal[i * 3] = int(clampf(c2.r, 0.0, 1.0) * 255.0)
		pal[i * 3 + 1] = int(clampf(c2.g, 0.0, 1.0) * 255.0)
		pal[i * 3 + 2] = int(clampf(c2.b, 0.0, 1.0) * 255.0)
	_map_mat.set_shader_parameter("palette_tex",
			ImageTexture.create_from_image(
					Image.create_from_data(32, 1, false, Image.FORMAT_RGB8, pal)))
	# 舆图符号层已经取消（用户要求 2D 地图纯色）。landform_db 里的 SYMBOL_* 表暂时留着不用。
	# 离线底图：高程配色 + Hillshade（build_map_layers.py 生成）
	var cf := FileAccess.open(GP.d("generated/map_color.bin"), FileAccess.READ)
	if cf != null:
		var cb := cf.get_buffer(cf.get_length())
		cf.close()
		var cimg := Image.create_from_data(8192, 4096, false, Image.FORMAT_RGB8, cb)
		cimg.generate_mipmaps()
		_map_mat.set_shader_parameter("color_tex", ImageTexture.create_from_image(cimg))
		print("[地图] 配色底图 %d MB" % int(cb.size() / 1048576))
	var sf := FileAccess.open(GP.d("generated/map_shade.bin"), FileAccess.READ)
	if sf != null:
		var sb := sf.get_buffer(sf.get_length())
		sf.close()
		var simg := Image.create_from_data(8192, 4096, false, Image.FORMAT_R8, sb)
		simg.generate_mipmaps()
		_map_mat.set_shader_parameter("hill_tex", ImageTexture.create_from_image(simg))
		print("[地图] 阴影底图 %d MB" % int(sb.size() / 1048576))
	_map_mat.set_shader_parameter("shade_gain", 1.0)
	_map_mat.set_shader_parameter("lat_limit", LAT_LIMIT)
	# 细节层占位（1×1），就绪前 detail_on=0 走编号图
	var blank := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	blank.fill(Color(0, 0, 0, 1))
	_map_mat.set_shader_parameter("detail_tex", ImageTexture.create_from_image(blank))
	_map_mat.set_shader_parameter("detail_on", 0.0)
	_map_mat.set_shader_parameter("detail_org", Vector2.ZERO)
	_map_mat.set_shader_parameter("detail_span", Vector2.ONE)
	_map_mat.set_shader_parameter("detail_fade", 1.0)
	map_surface.material = _map_mat
	_map_shader_ok = true
	print("[地图] 着色器直绘就绪（%d MB 高程纹理）" % int(bytes.size() / 1048576))


func _build_world_tex() -> void:
	# 着色器直绘就绪时这张烘焙纹理根本用不到：别再白烘 1.2 秒
	if _map_shader_ok:
		print("[地图] 着色器直绘，跳过烘焙纹理")
		return
	var t0 := Time.get_ticks_msec()
	var imgs: Array = TG.bake_map(MAP_BOOT_W, MAP_BOOT_H)
	if imgs.is_empty():
		print("[地图] 没有高程数据，跳过烘焙")
		return
	(imgs[0] as Image).generate_mipmaps()
	(imgs[1] as Image).generate_mipmaps()
	_world_tex = ImageTexture.create_from_image(imgs[0])
	_shade_tex = ImageTexture.create_from_image(imgs[1])
	print("[地图] 快速版 %dx%d，用时 %d ms" % [MAP_BOOT_W, MAP_BOOT_H, Time.get_ticks_msec() - t0])
	# 高清版放后台线程烘，烘完替换；测试模式下不烘，保证回归计时稳定
	var args := _argv
	if args.has("--bugtest") or args.has("--selftest") or args.has("--combattest") or args.has("--citytest"):
		print("[地图] 测试模式：跳过高清烘焙")
		return
	_map_thread = Thread.new()
	var t_hi := Time.get_ticks_msec()
	_map_thread.start(func() -> void:
		var t1 := Time.get_ticks_msec()
		_map_hi = TG.bake_map(MAP_HI_W, MAP_HI_H)
		print("[地图] 高清烘焙耗时 %d ms" % (Time.get_ticks_msec() - t1)))


func _poll_map_thread() -> void:
	if _map_thread == null or _map_hi_done:
		return
	if _map_thread.is_alive():
		return
	_map_thread.wait_to_finish()
	_map_hi_done = true
	if _map_hi.size() >= 2:
		(_map_hi[0] as Image).generate_mipmaps()
		(_map_hi[1] as Image).generate_mipmaps()
		_world_tex = ImageTexture.create_from_image(_map_hi[0])
		_shade_tex = ImageTexture.create_from_image(_map_hi[1])
		print("[地图] 高清版 %dx%d 就绪" % [MAP_HI_W, MAP_HI_H])
		if map_open:
			map_root.queue_redraw()
	_map_hi = []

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
		if is_instance_valid(player) and player.has_method("release_world_controls"):
			player.release_world_controls()
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_save_game()

## 玩家走远后把网格重新居中到玩家脚下：网格永远在原点，玩家归零，
## 于是最密的一圈、碰撞、植被始终围着玩家（对应“跟随重建”）。
func _maybe_recenter() -> void:
	if _stream_on or _recentering or terrain == null or player == null or _soul or map_open:
		return
	var px: float = player.global_position.x
	var pz: float = player.global_position.z
	if px * px + pz * pz < RECENTER_R * RECENTER_R:
		return
	_recentering = true
	_do_recenter(px, pz)


func _do_recenter(px: float, pz: float) -> void:
	var t0 := Time.get_ticks_msec()
	_show_boot("正在扩展地形……")
	_boot_set(0.04)
	await get_tree().process_frame
	var clat: float = terrain.center_lat
	terrain.center_lon = wrapf(terrain.center_lon + px / (111320.0 * cos(deg_to_rad(clat))) + 180.0, 0.0, 360.0) - 180.0
	terrain.center_lat = clampf(clat - pz / 110540.0, -85.0, 85.0)
	var _t_b := Time.get_ticks_msec()
	if _stream_on:
		print("[启动] 旧整块地形网格跳过（--stream=1）")
	else:
		await terrain.build(_on_build_progress)
	print("[启动] 地形阶段 %d ms" % (Time.get_ticks_msec() - _t_b))
	_boot_text("正在布置植被……")
	_boot_set(0.9)
	await get_tree().process_frame
	var _t_v := Time.get_ticks_msec()
	if _stream_on:
		print("[启动] 植被随细地块加载")
	else:
		await terrain._build_vegetation(_on_build_progress)
	print("[启动] 植被阶段 %d ms" % (Time.get_ticks_msec() - _t_v))
	# 世界坐标整体平移：其它实体要跟玩家一起挪，否则会悬在半空/埋进地下
	var rsp := _spawn_position()
	player.global_position = Vector3(rsp.x, rsp.y, rsp.z)
	_refresh_region(true, true)
	player.velocity = Vector3.ZERO
	_mini_pos = Vector2(1e9, 1e9)
	_update_hud()
	_hide_boot()
	_recentering = false
	print("[地形] 跟随重建 -> %.3f, %.3f，用时 %d ms"
			% [terrain.center_lon, terrain.center_lat, Time.get_ticks_msec() - t0])


## 掉出地形时救回原点
func _rescue() -> void:
	if player == null or terrain == null:
		return
	var off := Vector2(player.global_position.x, player.global_position.z).length()
	if _stream_tiles != null:
		var p := player.global_position
		var surface: float = _stream_tiles.walk_y(p.x, p.z)
		if is_nan(surface) or p.y >= surface - 40.0:
			return
		p.y = surface + 0.6
		player.global_position = p
		player.velocity = Vector3.ZERO
		var riding_horse: Node3D = player.get("mount_horse")
		if riding_horse != null:
			riding_horse.global_position = p
			riding_horse.velocity = Vector3.ZERO
		print("[救回] 流式瓦片地面（偏移 %.0f m）" % off)
		return
	var gh: float = terrain.height_xyz(player.global_position.x, player.global_position.z)
	if player.global_position.y < gh - 40.0 or off > terrain.R_MAX * 0.92:
		if off <= terrain.R_MAX * 0.92:
			# 只是陷进地里/掉到低处：就地抬到地面，别再传回出生城
			var p2 := player.global_position
			p2.y = gh + 0.6
			player.global_position = p2
			var mount0: Node3D = player.get("mount_horse")
			if bool(player.get("riding")) and mount0 != null:
				mount0.global_position = p2
			print("[救回] 抬到地面（偏移 %.0f m，高差 %.0f m）" % [off, gh - player.global_position.y])
			return
		var rsp2 := _spawn_position()
		var mount: Node3D = player.get("mount_horse")
		if bool(player.get("riding")) and mount != null:
			mount.global_position = Vector3(rsp2.x + 1.5, rsp2.y + 0.1, rsp2.z + 1.5)
		player.global_position = Vector3(rsp2.x, rsp2.y, rsp2.z)
		print("[救回] 玩家回到地面（偏移 %.0f m）" % off)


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
		var RS2 = load("res://scripts/world/river_surface.gd")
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
				_env.fog_density = 0.000012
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
	if boot_bar != null:
		_boot_spin += delta * 3.4
		boot_bar.queue_redraw()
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
	_poll_map_thread()
	_detail_tick(delta)
	_pan_probe(delta)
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
	_maybe_recenter()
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
	if _stream_on:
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
	# 显示玩家脚下的经纬度（原来用的是地形中心：只要没走出重建半径就永远不动）
	var clon: float = terrain.center_lon
	var clat: float = terrain.center_lat
	var ref_pos: Vector3 = _soul_pos if _soul else (player.global_position if player != null else Vector3.ZERO)
	if _soul or player != null:
		var ll2: Vector2 = terrain.lonlat_of(ref_pos.x, ref_pos.z)
		clon = ll2.x
		clat = ll2.y
	var h: float = TG.macro_height(clon, clat)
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


# =====================================================================
#  调试 / 验证
# =====================================================================




















func _show_boot(text: String) -> void:
	if boot_layer != null:
		boot_label.text = text
		return
	boot_layer = CanvasLayer.new()
	boot_layer.layer = 200
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.048, 0.040)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	boot_layer.add_child(bg)

	boot_label = Label.new()
	boot_label.text = text
	boot_label.add_theme_font_size_override("font_size", 24)
	boot_label.add_theme_color_override("font_color", Color(0.88, 0.80, 0.62))
	boot_label.set_anchors_preset(Control.PRESET_CENTER)
	boot_label.position = Vector2(-220, 40)
	boot_label.size = Vector2(440, 40)
	boot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_layer.add_child(boot_label)

	boot_bar = Control.new()
	boot_bar.set_anchors_preset(Control.PRESET_CENTER)
	boot_bar.position = Vector2(-220, -40)
	boot_bar.size = Vector2(440, 60)
	boot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boot_layer.add_child(boot_bar)
	boot_bar.draw.connect(_draw_boot)

	# 标题
	var ttl := Label.new()
	ttl.text = "秦末乱世"
	ttl.add_theme_font_size_override("font_size", 40)
	ttl.add_theme_color_override("font_color", Color(0.90, 0.82, 0.62))
	ttl.set_anchors_preset(Control.PRESET_CENTER)
	ttl.position = Vector2(-200, -170)
	ttl.size = Vector2(400, 56)
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_layer.add_child(ttl)
	add_child(boot_layer)


func _draw_boot() -> void:
	if boot_bar == null:
		return
	var w := 380.0
	var x := (440.0 - w) * 0.5
	var y := 34.0
	# 进度条
	boot_bar.draw_rect(Rect2(x, y, w, 8.0), Color(0.16, 0.13, 0.09, 0.95))
	boot_bar.draw_rect(Rect2(x + 1, y + 1, (w - 2) * clampf(_boot_progress, 0.0, 1.0), 6.0),
			Color(0.78, 0.62, 0.32))
	boot_bar.draw_rect(Rect2(x, y, w, 8.0), Color(0.52, 0.42, 0.25, 0.9), false, 1.0)
	# 转圈
	var c := Vector2(220.0, 8.0)
	boot_bar.draw_arc(c, 14.0, _boot_spin, _boot_spin + 2.2, 24, Color(0.85, 0.72, 0.45), 3.0)
	boot_bar.draw_arc(c, 14.0, 0.0, TAU, 32, Color(0.42, 0.24, 0.16), 1.5)


func _boot_text(text: String) -> void:
	if boot_label != null:
		boot_label.text = text


func _boot_set(p: float) -> void:
	_boot_progress = clampf(p, 0.0, 1.0)
	if boot_bar != null:
		boot_bar.queue_redraw()


func _hide_boot() -> void:
	if boot_layer != null:
		boot_layer.queue_free()
		boot_layer = null
		boot_label = null
		boot_bar = null
	_boot_progress = 0.0


func _bug_unused() -> void:
	pass


func _run_shots() -> void:
	var last := -1.0
	for s in _debug_shots:
		last = maxf(last, float(s[1]))
	for s in _debug_shots:
		_take_shot(String(s[0]), float(s[1]), absf(float(s[1]) - last) < 0.01)


func _take_shot(path: String, delay: float = 3.0, do_quit: bool = true) -> void:
	await get_tree().create_timer(delay).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("[截图] %s err=%d" % [path, err])
	if do_quit:
		get_tree().quit()




func _exit_tree() -> void:
	if _map_thread != null and _map_thread.is_alive():
		_map_thread.wait_to_finish()
	if _detail != null:
		_detail.wait()
	if _canvas != null:
		_canvas.wait()
	for k in _canvases:
		(_canvases[k] as MapDetail).wait()


## 自检/基准的宿主：test_harness.gd 里的函数要读写 main 的 terrain/player/map_*，
## 所以挂成 main 的子节点，懒创建一次。
func _th() -> TestHarness:
	if _harness == null:
		_harness = TestHarness.new()
		_harness.m = self
		add_child(_harness)
	return _harness


## 调试：--worldstats 打印域外定居点（坐标/高程/地貌/落水/同点），查数据用
func _world_stats() -> void:
	TG.ensure_loaded()
	var list := TG.world_settlements()
	var t1 := 0
	var t2 := 0
	var t3 := 0
	var wet := 0
	var dup := 0
	var seen := {}
	print("======== 域外定居点 %d 处 ========" % list.size())
	for w in list:
		var ll: Vector2 = w["ll"]
		var h: float = TG.dem_at(ll.x, ll.y)
		var lf: int = TG.landform_kind(ll.x, ll.y, h)
		var is_wet: bool = (h < 0.5 and TG.is_water(ll.x, ll.y)) or h < -8.0
		var tier := int(w.get("tier", 1))
		if tier <= 1:
			t1 += 1
		elif tier == 2:
			t2 += 1
		else:
			t3 += 1
		if is_wet:
			wet += 1
		var key := "%.2f,%.2f" % [ll.x, ll.y]
		if seen.has(key):
			dup += 1
			print("  [同点] %s 与 %s" % [String(w["name"]), String(seen[key])])
		else:
			seen[key] = w["name"]
		var par := String(w.get("parent", ""))
		var extra := ""
		if is_wet:
			var sn := _snap_to_land(ll)
			extra = "  ← 落水，旅行会吸附到 %.3f,%.3f（%s）" % [
					sn.x, sn.y, "已上岸" if not TG.is_water(sn.x, sn.y) else "仍是水"]
		print("  T%d %-10s %8.2f,%7.2f h=%5.0f %-6s %-5s%s%s"
				% [tier, String(w["name"]), ll.x, ll.y, h, TG.LF_NAMES[lf],
				String(w.get("region", "")), "（属%s）" % par if par != "" else "", extra])
	print("[统计] 城 %d / 镇 %d / 邑 %d；落水 %d；同点 %d" % [t1, t2, t3, wet, dup])
	get_tree().quit()


## 调试：--pickcenter 打印"屏幕中心命中了什么"（校验 _poi_pick 的最近优先/连点切换）
func _poi_name(hit: Dictionary) -> String:
	if hit.is_empty():
		return "无"
	var d: Dictionary = hit["data"]
	return "%s「%s」" % [hit["kind"], String(d.get("name", d.get("n", "?")))]


func _pick_probe() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var vs := get_viewport().get_visible_rect().size
	map_root.queue_redraw()
	await get_tree().process_frame
	if _flags.has("--pickcycle"):
		# 模拟在同一个点连点 4 次：应当依次换出叠在这里的候选
		for i in 4:
			var h := _poi_pick(vs * 0.5, true)
			print("[连点] 第 %d 次 -> %s" % [i + 1, _poi_name(h)])
		get_tree().quit()
		return
	var hit := _poi_pick(vs * 0.5)
	if hit.is_empty():
		print("[拾取] 中心 %.3f,%.3f -> 无（zoom %.1f）" % [map_center.x, map_center.y, map_zoom])
	else:
		var d: Dictionary = hit["data"]
		var nm: String = String(d.get("name", d.get("n", "?")))
		print("[拾取] 中心 %.3f,%.3f -> %s「%s」（zoom %.1f）"
				% [map_center.x, map_center.y, hit["kind"], nm, map_zoom])
		if _flags.has("--pickopen"):
			_poi_open(hit)     # 连面板一起验（配合 --shots 截图）
			return
	get_tree().quit()


## ---------------- 矢量地形（实验） ----------------
## 数据由 ias/tools/build_terrain_contours.py 生成：TCON v2（float32 经纬度）
var _vec_pts := PackedFloat32Array()
var _vec_start := PackedInt32Array()
var _vec_len := PackedInt32Array()
var _vec_cls := PackedByteArray()
var _vec_bbox := PackedFloat32Array()
var _vec_order := PackedInt32Array()
var _vec_buckets := {}
var _line_pts := PackedFloat32Array()
var _line_start := PackedInt32Array()
var _line_len := PackedInt32Array()
var _line_bbox := PackedFloat32Array()
var _line_buckets := {}
var _line_loaded := false
var _vec_loaded := false
var _vec_on := false
var _vec_org := Vector2.ZERO
var _vec_ppd := 1.0
var _vec_ppy := 1.0
const VEC_BUCKET := 10.0
const VEC_ZOOM := 99999.0  # 矢量层暂时停用（高倍改走高程配色 + 阴影）
const VEC_FADE := 24.0     # 交叉淡入的倍率宽度


func _load_vec_terrain() -> void:
	if _vec_loaded:
		return
	_vec_loaded = true
	var path := GP.d("generated/terrain_contours.bin")
	if not FileAccess.file_exists(path):
		print("[矢量] 没有数据：", path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	if f.get_buffer(4).get_string_from_ascii() != "TCON":
		return
	f.get_32()
	var ncls := f.get_32()
	var t0 := Time.get_ticks_msec()
	for ci in ncls:
		var cls := f.get_32()
		var nr := f.get_32()
		for ri in nr:
			var n := f.get_32()
			var bx0 := f.get_float()
			var by0 := f.get_float()
			var bx1 := f.get_float()
			var by1 := f.get_float()
			var buf := f.get_buffer(n * 8)
			_vec_start.append(_vec_pts.size() / 2)
			_vec_len.append(n)
			_vec_cls.append(cls)
			_vec_bbox.append_array(PackedFloat32Array([bx0, by0, bx1, by1]))
			_vec_pts.append_array(buf.to_float32_array())
	var nr := _vec_len.size()
	var idx: Array = []
	for i in nr:
		var w: float = _vec_bbox[i * 4 + 2] - _vec_bbox[i * 4]
		var h: float = _vec_bbox[i * 4 + 3] - _vec_bbox[i * 4 + 1]
		idx.append([w * h, i])
	idx.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	for a in idx:
		_vec_order.append(int(a[1]))
	for i in nr:
		var x0 := int(floor((_vec_bbox[i * 4] + 180.0) / VEC_BUCKET))
		var x1 := int(floor((_vec_bbox[i * 4 + 2] + 180.0) / VEC_BUCKET))
		var y0 := int(floor((90.0 - _vec_bbox[i * 4 + 3]) / VEC_BUCKET))
		var y1 := int(floor((90.0 - _vec_bbox[i * 4 + 1]) / VEC_BUCKET))
		for by in range(y0, y1 + 1):
			for bx in range(x0, x1 + 1):
				var k := Vector2i(bx, by)
				var arr: PackedInt32Array = _vec_buckets.get(k, PackedInt32Array())
				arr.append(i)
				_vec_buckets[k] = arr
	print("[矢量] %d 环 / %d 点，加载 %d ms" % [nr, _vec_pts.size() / 2, Time.get_ticks_msec() - t0])


func _draw_vec_terrain() -> void:
	if not _vec_on:
		return
	if map_zoom < VEC_ZOOM:
		return
	if not _vec_loaded:
		_load_vec_terrain()
	if _vec_cls.is_empty():
		return
	# 交叉淡入：60 倍刚出现是半透明，84 倍以上完全不透明
	var alpha: float = clampf((map_zoom - VEC_ZOOM) / VEC_FADE + 0.25, 0.0, 1.0)
	# 矢量全不透明时把下面的光栅图藏掉，避免多边形之间的缝里露出方块
	if _map_shader_ok:
		map_surface.visible = alpha < 0.999
	# 纯色纸底（高倍不再填地形色，只画轮廓线）——古地图的"素底"。
	var paper_bg := Color(0.90, 0.86, 0.74, alpha)
	map_root.draw_rect(Rect2(_vec_org, Vector2(360.0 * _vec_ppd, LAT_LIMIT * 2.0 * _vec_ppy)), paper_bg)
	# 纸纹：一层很淡的纤维噪点，让素底不像纯色块
	map_root.draw_texture_rect(_paper_tex(), Rect2(_vec_org,
			Vector2(360.0 * _vec_ppd, LAT_LIMIT * 2.0 * _vec_ppy)), true,
			Color(1, 1, 1, 0.55 * alpha))
	var water_col: Color = LFDB.COLORS[11]
	water_col = Color(water_col.r, water_col.g, water_col.b, alpha * 0.55)
	var ink := Color(0.24, 0.17, 0.10, alpha * 0.62)
	# 和贴图完全同一套变换：content_rect + 每度像素数
	var vs := get_viewport().get_visible_rect().size
	var sx := _vec_ppd
	var sy := _vec_ppy
	var lon_min: float = maxf((0.0 - _vec_org.x) / sx - 180.0, -180.0)
	var lon_max: float = minf((vs.x - _vec_org.x) / sx - 180.0, 180.0)
	var lat_max: float = minf(LAT_LIMIT - (0.0 - _vec_org.y) / sy, LAT_LIMIT)
	var lat_min: float = maxf(LAT_LIMIT - (vs.y - _vec_org.y) / sy, -LAT_LIMIT)
	var px2: float = sx * sy
	var min_area: float = 9.0 / maxf(px2, 1e-9)
	# 计里画方：古地图的方格网。间距挑到屏幕上 90-180 px 一格。
	var grid_deg := 10.0
	for cand_g in [0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0]:
		if float(cand_g) * sx >= 90.0:
			grid_deg = float(cand_g)
			break
	var gcol := Color(0.32, 0.24, 0.15, 0.16 * alpha)
	var gx0: float = ceil(lon_min / grid_deg) * grid_deg
	var gy0: float = ceil(lat_min / grid_deg) * grid_deg
	var gx: float = gx0
	while gx <= lon_max:
		var gpx: float = _vec_org.x + (gx + 180.0) * sx
		map_root.draw_line(Vector2(gpx, 0), Vector2(gpx, get_viewport().get_visible_rect().size.y), gcol, 1.0)
		gx += grid_deg
	var gy: float = gy0
	while gy <= lat_max:
		var gpy: float = _vec_org.y + (LAT_LIMIT - gy) * sy
		map_root.draw_line(Vector2(0, gpy), Vector2(get_viewport().get_visible_rect().size.x, gpy), gcol, 1.0)
		gy += grid_deg
	var cand := PackedInt32Array()
	if sx < 60.0:
		for i in _vec_order:
			var w: float = _vec_bbox[i * 4 + 2] - _vec_bbox[i * 4]
			var h: float = _vec_bbox[i * 4 + 3] - _vec_bbox[i * 4 + 1]
			if w * h < min_area:
				break
			cand.append(i)
	else:
		var seen := {}
		var bx0 := int(floor((lon_min + 180.0) / VEC_BUCKET))
		var bx1 := int(floor((lon_max + 180.0) / VEC_BUCKET))
		var by0 := int(floor((90.0 - lat_max) / VEC_BUCKET))
		var by1 := int(floor((90.0 - lat_min) / VEC_BUCKET))
		for by in range(by0, by1 + 1):
			for bx in range(bx0, bx1 + 1):
				var arr: PackedInt32Array = _vec_buckets.get(Vector2i(bx, by), PackedInt32Array())
				for i in arr:
					if not seen.has(i):
						seen[i] = true
						cand.append(i)
	var drawn := 0
	for i in cand:
		var bx0: float = _vec_bbox[i * 4]
		var by0: float = _vec_bbox[i * 4 + 1]
		var bx1: float = _vec_bbox[i * 4 + 2]
		var by1: float = _vec_bbox[i * 4 + 3]
		if bx1 < lon_min or bx0 > lon_max or by1 < lat_min or by0 > lat_max:
			continue
		var n := _vec_len[i]
		var st := _vec_start[i]
		var arr := PackedVector2Array()
		arr.resize(n)
		for k in n:
			var o := (st + k) * 2
			arr[k] = _vec_org + Vector2((_vec_pts[o] + 180.0) * sx, (LAT_LIMIT - _vec_pts[o + 1]) * sy)
		# 共享边界：把每个多边形沿法线往外扩一点点，相邻的就重叠，Chaikin 收缩造成的缝被盖住
		var area2 := 0.0
		for k in n:
			var a0 := _vec_pts[(_vec_start[i] + k) * 2]
			var a1 := _vec_pts[(_vec_start[i] + (k + 1) % n) * 2]
			var b0 := _vec_pts[(_vec_start[i] + k) * 2 + 1]
			var b1 := _vec_pts[(_vec_start[i] + (k + 1) % n) * 2 + 1]
			area2 += a0 * b1 - a1 * b0
		var sgn := 1.0 if area2 > 0.0 else -1.0
		var pad: float = 0.012 / maxf(sx, 0.001)
		for k in n:
			var o := (st + k) * 2
			var ox := _vec_pts[o]
			var oy := _vec_pts[o + 1]
			var op := (st + (k - 1 + n) % n) * 2
			var on := (st + (k + 1) % n) * 2
			var tx := _vec_pts[on] - _vec_pts[op]
			var ty := _vec_pts[on + 1] - _vec_pts[op + 1]
			var tl := maxf(sqrt(tx * tx + ty * ty), 1e-9)
			var nx := -ty / tl * sgn
			var ny := tx / tl * sgn
			arr[k] = _vec_org + Vector2((ox + nx * pad + 180.0) * sx, (LAT_LIMIT - (oy + ny * pad)) * sy)
		var vc: Color = LFDB.COLORS[_vec_cls[i]]
		# 和 shader 同一套：越放大越往纸色靠（最高 30%），地形只当底
		var pz: float = clampf((map_zoom - 3.0) / 50.0, 0.0, 1.0) * 0.30
		var lum: float = vc.r * 0.35 + vc.g * 0.45 + vc.b * 0.20
		var pap := Color(lum + 0.16, lum * 0.92 + 0.11, lum * 0.72 + 0.04)
		vc = vc.lerp(pap, pz)
		vc.a = alpha
		if _vec_cls[i] == 11:
			map_root.draw_colored_polygon(arr, water_col)
		drawn += 1
	# 边界线改用"共享边"数据（每段只出现一次），不再按类别各画一遍
	_draw_ink_lines()
	if _flags.has("--vecdbg"):
		print("[矢量] 画 %d/%d 环 视图 lon %.1f..%.1f lat %.1f..%.1f sc=%.2f" % [
				drawn, cand.size(), lon_min, lon_max, lat_min, lat_max, sx])
		for qi in mini(3, cand.size()):
			var q := cand[qi]
			var o0 := _vec_start[q] * 2
			print("  环%d cls=%d n=%d bbox %.2f,%.2f..%.2f,%.2f 首点 %.2f,%.2f" % [
					q, _vec_cls[q], _vec_len[q], _vec_bbox[q*4], _vec_bbox[q*4+1],
					_vec_bbox[q*4+2], _vec_bbox[q*4+3], _vec_pts[o0], _vec_pts[o0+1]])


## 纸张纤维纹理（一次生成，平铺）
static var _paper_tex_cache: ImageTexture


func _paper_tex() -> ImageTexture:
	if _paper_tex_cache != null:
		return _paper_tex_cache
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261120
	for y in n:
		for x in n:
			var v: float = rng.randf() * 0.5 + 0.5
			# 横向纤维：每 2 行拉长一点
			var fiber: float = rng.randf() * 0.06
			img.set_pixel(x, y, Color(0.88 + v * 0.06 + fiber, 0.84 + v * 0.05, 0.72 + v * 0.04, 1.0))
	_paper_tex_cache = ImageTexture.create_from_image(img)
	return _paper_tex_cache


## ---------------- 共享边界线（TLIN） ----------------
func _load_lines() -> void:
	if _line_loaded:
		return
	_line_loaded = true
	var path := GP.d("generated/map_contour.bin")
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	if f.get_buffer(4).get_string_from_ascii() != "TLIN":
		return
	f.get_32()
	var n := f.get_32()
	var t0 := Time.get_ticks_msec()
	for i in n:
		var cnt := f.get_32()
		var bx0 := f.get_float()
		var by0 := f.get_float()
		var bx1 := f.get_float()
		var by1 := f.get_float()
		var buf := f.get_buffer(cnt * 8)
		_line_start.append(_line_pts.size() / 2)
		_line_len.append(cnt)
		_line_bbox.append_array(PackedFloat32Array([bx0, by0, bx1, by1]))
		_line_pts.append_array(buf.to_float32_array())
		var k := Vector2i(int(floor((bx0 + 180.0) / VEC_BUCKET)), int(floor((90.0 - by1) / VEC_BUCKET)))
		var arr: PackedInt32Array = _line_buckets.get(k, PackedInt32Array())
		arr.append(i)
		_line_buckets[k] = arr
	print("[线稿] %d 条 / %d 点，加载 %d ms" % [n, _line_pts.size() / 2, Time.get_ticks_msec() - t0])


func _draw_ink_lines() -> void:
	if map_zoom < 100.0:
		return    # 缩小看地图不画等高线（省 CPU）
	if not _line_loaded:
		_load_lines()
	if _line_len.is_empty():
		return
	var vs := get_viewport().get_visible_rect().size
	var sx := _vec_ppd
	var sy := _vec_ppy
	var lon_min: float = maxf((0.0 - _vec_org.x) / sx - 180.0, -180.0)
	var lon_max: float = minf((vs.x - _vec_org.x) / sx - 180.0, 180.0)
	var lat_max: float = minf(LAT_LIMIT - (0.0 - _vec_org.y) / sy, LAT_LIMIT)
	var lat_min: float = maxf(LAT_LIMIT - (vs.y - _vec_org.y) / sy, -LAT_LIMIT)
	var alpha: float = clampf((map_zoom - 120.0) / 60.0 + 0.15, 0.0, 1.0)   # 120 倍开始渐显
	var ink := Color(0.32, 0.24, 0.15, 0.55 * alpha)
	var bx0 := int(floor((lon_min + 180.0) / VEC_BUCKET))
	var bx1 := int(floor((lon_max + 180.0) / VEC_BUCKET))
	var by0 := int(floor((90.0 - lat_max) / VEC_BUCKET))
	var by1 := int(floor((90.0 - lat_min) / VEC_BUCKET))
	var drawn := 0
	for by in range(by0, by1 + 1):
		for bx in range(bx0, bx1 + 1):
			for i in _line_buckets.get(Vector2i(bx, by), PackedInt32Array()):
				var lx0: float = _line_bbox[i * 4]
				var ly0: float = _line_bbox[i * 4 + 1]
				var lx1: float = _line_bbox[i * 4 + 2]
				var ly1: float = _line_bbox[i * 4 + 3]
				if lx1 < lon_min or lx0 > lon_max or ly1 < lat_min or ly0 > lat_max:
					continue
				var cnt := _line_len[i]
				var st := _line_start[i]
				var arr := PackedVector2Array()
				arr.resize(cnt)
				for k in cnt:
					var o := (st + k) * 2
					# 手绘感：每个点轻微抖动（按线号+点号确定，稳定不闪）
					var jx: float = sin(float(k) * 12.9898 + float(i) * 78.233) * 1.1
					var jy: float = sin(float(k) * 39.346 + float(i) * 11.135) * 1.1
					arr[k] = _vec_org + Vector2((_line_pts[o] + 180.0) * sx, (LAT_LIMIT - _line_pts[o + 1]) * sy) + Vector2(jx, jy)
				# 笔触感：先粗而淡的一道（墨晕），再细而实的一道（笔心）
				var halo := Color(ink.r, ink.g, ink.b, ink.a * 0.30)
				map_root.draw_polyline(arr, halo, 3.2, true)
				map_root.draw_polyline(arr, ink, 1.25, true)
				# 第二笔错开 0.7px，模拟手绘复描
				var shifted := PackedVector2Array()
				shifted.resize(arr.size())
				for q in arr.size():
					shifted[q] = arr[q] + Vector2(0.7, -0.5)
				var ink2 := Color(ink.r, ink.g, ink.b, ink.a * 0.45)
				map_root.draw_polyline(shifted, ink2, 1.0, true)
				drawn += 1
	if _flags.has("--vecdbg"):
		print("[线稿] 画 %d 条" % drawn)


## ---------------- 等高线（按高程，Marching Squares） ----------------
## 只在放大后画；网格步长按屏幕像素挑，最多 150x110 格，避免高倍时算太多。
func _draw_contours() -> void:
	if true:   # 旧版运行时等高线已废弃（改离线底图），留着代码备查
		return
	if map_zoom < 25.0 or terrain == null:
		return
	var sx := _vec_ppd
	var sy := _vec_ppy
	if sx <= 0.0:
		return
	var vs := get_viewport().get_visible_rect().size
	var lon_min: float = maxf((0.0 - _vec_org.x) / sx - 180.0, -180.0)
	var lon_max: float = minf((vs.x - _vec_org.x) / sx - 180.0, 180.0)
	var lat_max: float = minf(LAT_LIMIT - (0.0 - _vec_org.y) / sy, LAT_LIMIT)
	var lat_min: float = maxf(LAT_LIMIT - (vs.y - _vec_org.y) / sy, -LAT_LIMIT)
	if lon_max - lon_min < 0.01 or lat_max - lat_min < 0.01:
		return
	var step_deg: float = maxf(6.0 / sx, 0.022)   # 不细于高程数据本身（0.022°），否则等高线全是锯齿
	var nx: int = clampi(int((lon_max - lon_min) / step_deg) + 1, 2, 150)
	var ny: int = clampi(int((lat_max - lat_min) / step_deg) + 1, 2, 110)
	var dx: float = (lon_max - lon_min) / float(nx - 1)
	var dy: float = (lat_max - lat_min) / float(ny - 1)
	var hh := PackedFloat32Array()
	hh.resize(nx * ny)
	for j in ny:
		var lat: float = lat_max - dy * float(j)
		for i in nx:
			hh[j * nx + i] = TG.dem_at(lon_min + dx * float(i), lat)
	var interval: float = 500.0 if map_zoom < 90.0 else 250.0
	var to_scr := func(lon: float, lat: float) -> Vector2:
		return _vec_org + Vector2((lon + 180.0) * sx, (LAT_LIMIT - lat) * sy)
	var th: float = interval
	while th < 6000.0:
		var col: Color = Color(0.34, 0.26, 0.16, 0.45) if int(th) % 1000 == 0 else Color(0.34, 0.26, 0.16, 0.22)
		# 收集线段，按端点接成折线，避免画成断片
		var segs: Array = []
		for j in ny - 1:
			for i in nx - 1:
				var a := 0
				if hh[j * nx + i] > th: a |= 1
				if hh[j * nx + i + 1] > th: a |= 2
				if hh[(j + 1) * nx + i + 1] > th: a |= 4
				if hh[(j + 1) * nx + i] > th: a |= 8
				if a == 0 or a == 15:
					continue
				var x0: float = lon_min + dx * float(i)
				var y0: float = lat_max - dy * float(j)
				var x1: float = x0 + dx
				var y1: float = y0 - dy
				var p_t := Vector2(x0 + dx * 0.5, y0)
				var p_r := Vector2(x1, y0 - dy * 0.5)
				var p_b := Vector2(x0 + dx * 0.5, y1)
				var p_l := Vector2(x0, y0 - dy * 0.5)
				match a:
					1, 14: segs.append([p_l, p_b])
					2, 13: segs.append([p_b, p_r])
					3, 12: segs.append([p_l, p_r])
					4, 11: segs.append([p_t, p_r])
					6, 9: segs.append([p_t, p_b])
					7, 8: segs.append([p_l, p_t])
					5: segs.append([p_l, p_t]); segs.append([p_b, p_r])
					10: segs.append([p_t, p_r]); segs.append([p_l, p_b])
		if segs.is_empty():
			th += interval
			continue
		# 每段两端各延长 1.2 px：碎片互相咬合，看起来是连续的线
		for sg in segs:
			var a0: Vector2 = to_scr.call(sg[0].x, sg[0].y)
			var a1: Vector2 = to_scr.call(sg[1].x, sg[1].y)
			var dir: Vector2 = (a1 - a0).normalized()
			map_root.draw_line(a0 - dir * 1.2, a1 + dir * 1.2, col, 1.0, true)
		th += interval




## 读一张图标 PNG（原始文件，不走导入链路）。没有文件返回 null。
func _settle_icon(kind: String) -> Texture2D:
	if _icon_cache.has(kind):
		return _icon_cache[kind]
	var path := ICON_DIR + "/" + kind + ".png"
	if kind.begins_with("settle_images/") or kind == "default":
		path = "res://assets/" + (kind if kind.begins_with("settle_images/") else "settle_images/" + kind) + ".png"
	var tex: Texture2D = null
	if path.begins_with("res://"):
		# 导出后 res:// 里只有导入资源（.ctex），没有源 PNG：必须按资源加载
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			tex = ImageTexture.create_from_image(img)
	_icon_cache[kind] = tex
	return tex


## ---------------- 配置表驱动的聚落层 ----------------
var _settle_rows: Array = []
var _settle_by_name := {}
var _last_panel := ""      # 上一次点开的聚落名（持久化到 user://）
const LAST_PANEL_CFG := "user://last_panel.cfg"
var _settle_mtime: int = -1
var SETTLE_CFG: String = GP.d("generated/settlements.json")


func _load_settlements() -> void:
	var fi := FileAccess.open(SETTLE_CFG, FileAccess.READ)
	if fi == null:
		return
	var t := FileAccess.get_modified_time(SETTLE_CFG)
	fi.close()
	if t == _settle_mtime:
		return
	_settle_mtime = t
	var f := FileAccess.open(SETTLE_CFG, FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	_settle_rows = js.get("settlements", [])
	_settle_by_name.clear()
	for row in _settle_rows:
		_settle_by_name[String(row.get("name", ""))] = row
	# 平行数组：绘制/布局按索引跑，避免每帧 6500 次 Dictionary 查找
	_s_lon = PackedFloat32Array(); _s_lat = PackedFloat32Array()
	_s_type = PackedStringArray(); _s_kind = PackedStringArray(); _s_id = PackedStringArray()
	for row in _settle_rows:
		_s_lon.append(float(row.get("lon", 0.0)))
		_s_lat.append(float(row.get("lat", 0.0)))
		_s_type.append(str(row.get("type", "village")))
		_s_kind.append(str(row.get("kind", "")))
		_s_id.append(str(row.get("id", "")))
	# "大邑"：Pleiades types 里带 fortified-settlement / acropolis / port 的
	_west_major.clear()
	var wf := FileAccess.open(GP.d("raw/places_west.json"), FileAccess.READ)
	if wf != null:
		var wjs: Variant = JSON.parse_string(wf.get_as_text())
		wf.close()
		if typeof(wjs) == TYPE_DICTIONARY:
			for q in (wjs.get("places", []) as Array):
				var types := str(q.get("types", ""))
				if types.contains("fortified-settlement") or types.contains("acropolis") or types.contains("port"):
					_west_major[str(q.get("name", ""))] = true
	print("[聚落] 大邑 %d 个" % _west_major.size())
	# 邑的密度：0.5° 网格里数邻居，>8 个算密集区（密集区分两批出现）
	_west_dense.clear()
	var cellcnt := {}
	for row in _settle_rows:
		if str(row.get("kind", "")) != "邑":
			continue
		var cx := int(floor(float(row.get("lon", 0.0)) * 2.0))
		var cy := int(floor(float(row.get("lat", 0.0)) * 2.0))
		cellcnt[Vector2i(cx, cy)] = int(cellcnt.get(Vector2i(cx, cy), 0)) + 1
	for row in _settle_rows:
		if str(row.get("kind", "")) != "邑":
			continue
		var cx := int(floor(float(row.get("lon", 0.0)) * 2.0))
		var cy := int(floor(float(row.get("lat", 0.0)) * 2.0))
		var n := 0
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				n += int(cellcnt.get(Vector2i(cx + dx, cy + dy), 0))
		if n > 8:
			_west_dense[str(row.get("id", ""))] = true
	# 县治/邑的出现倍数：优先用 data/raw/settle_need.json（按 GeoNames 人口 + 地理分块轮转生成），
	# 没有该文件时退回哈希分位
	_county_need.clear()
	var nf := FileAccess.open(GP.d("raw/settle_need.json"), FileAccess.READ)
	if nf != null:
		var njs: Variant = JSON.parse_string(nf.get_as_text())
		nf.close()
		if typeof(njs) == TYPE_DICTIONARY:
			for k in (njs.get("need", {}) as Dictionary):
				_county_need[str(k)] = float(njs["need"][k])
	print("[聚落] 出现倍数表 %d 条" % _county_need.size())
	_s_pos = PackedVector2Array(); _s_pos.resize(_settle_rows.size())
	_layout_key = ""
	print("[聚落] 配置表 %d 条" % _settle_rows.size())





## kind → 详情图（settle_images/<ascii>.png）。表里 image 有值时以表为准。
func _kind_pic(kind: String) -> String:
	var m := {"都": "settle_images/du", "城": "settle_images/cheng", "县治": "settle_images/xianzhi",
			"港": "settle_images/gang", "关": "settle_images/guan", "渡": "settle_images/dukou",
			"圣所": "settle_images/shengsuo", "陵": "settle_images/ling", "遗迹": "settle_images/yiji",
			"游牧营地": "settle_images/youmu"}
	return str(m.get(kind, "settle_images/du"))

## kind（中文）→ 图标文件名（ASCII；中文文件名在 res:// 下取不到）
func _kind_icon(kind: String) -> String:
	var m := {"都": "k_du", "城": "k_cheng", "县治": "k_xianzhi", "港": "k_gang", "关": "k_guan",
			"渡": "k_dukou", "圣所": "k_shengsuo", "陵": "k_ling", "遗迹": "k_yiji", "游牧营地": "k_youmu"}
	return str(m.get(kind, ""))


## 势力配色：几个主要势力手调，其余按名字哈希取色（同一势力恒定）
func _faction_color(fac: String) -> Color:
	# 古代舆图式的克制配色：不用高饱和彩虹，按文化圈定色系，圈内只做明度差。
	# 墨（中原）· 赭（楚地）· 靛（燕赵多山）· 土（草原/西域）· 铜（地中海）· 暗金（印度）
	var ink := Color(0.20, 0.18, 0.16)      # 秦
	var palette := {
		"秦": ink,
		"楚": Color(0.44, 0.23, 0.16), "项氏": Color(0.38, 0.20, 0.15), "沛": Color(0.42, 0.30, 0.20),
		"齐": Color(0.24, 0.30, 0.26), "赵": Color(0.24, 0.26, 0.32), "魏": Color(0.30, 0.25, 0.18),
		"韩": Color(0.28, 0.28, 0.20), "燕": Color(0.20, 0.24, 0.30), "骊山刑徒军": Color(0.26, 0.22, 0.18),
		"匈奴": Color(0.36, 0.30, 0.20), "月氏": Color(0.40, 0.34, 0.22), "西域诸国": Color(0.42, 0.36, 0.24),
		"南越": Color(0.26, 0.28, 0.22), "箕氏朝鲜": Color(0.30, 0.32, 0.26), "徐福": Color(0.22, 0.26, 0.28),
		"昆仑守者": Color(0.30, 0.30, 0.30),
		"罗马": Color(0.40, 0.18, 0.14), "迦太基": Color(0.34, 0.22, 0.30), "马其顿": Color(0.26, 0.28, 0.38),
		"塞琉古": Color(0.38, 0.28, 0.34), "托勒密埃及": Color(0.42, 0.34, 0.16), "希腊城邦": Color(0.26, 0.34, 0.36),
		"巴克特里亚": Color(0.34, 0.30, 0.26), "帕提亚": Color(0.32, 0.26, 0.24), "库施": Color(0.36, 0.26, 0.14),
		"努米底亚": Color(0.34, 0.28, 0.20), "纳巴泰": Color(0.38, 0.30, 0.22), "凯尔特": Color(0.24, 0.30, 0.22),
		"日耳曼": Color(0.20, 0.26, 0.20), "孔雀": Color(0.40, 0.32, 0.14), "巽伽": Color(0.36, 0.30, 0.16),
		"玛雅": Color(0.30, 0.28, 0.24),
	}
	if palette.has(fac):
		return palette[fac]
	if fac == "" or fac == "<null>":
		return Color(0.32, 0.28, 0.22)
	# 表外势力：落在一个低饱和土色上，只做很小的明度扰动
	var d := float(abs(fac.hash() % 7)) * 0.012 - 0.036
	return Color(0.34 + d, 0.30 + d, 0.24 + d)



## 显示用类型名：数据上同级（kind=县治），但西方（Pleiades 来源，id 以 pw_ 开头）
## 显示为「邑」——"县"是中国的行政制度，套在希腊小城上怪
func _kind_label(row: Dictionary) -> String:
	var k := str(row.get("kind", ""))
	if k == "县治" and str(row.get("id", "")).begins_with("pw_"):
		return "邑"
	return k

## 显示等级 → 图标半径（像素）。借鉴原来"按真实尺寸算"的思路：随缩放变大，
## 但用幂函数压一下，免得放大到 100× 时图标糊满屏。
func _settle_size(t: String) -> float:
	var base := 9.0
	if t == "capital":
		base = 17.0
	elif t == "city":
		base = 13.0
	elif t == "fort" or t == "town":
		base = 10.5
	var k := clampf(pow(maxf(map_zoom, 1.0) / 30.0, 0.35), 0.6, 1.55)
	return base * k


## 缩放分级（三档）：远景全是小点 → 中景城用图标、其余小点 → 30× 起全部图标
## 层级显示（0=不画 1=小点 2=图标）。缩小时只留骨架，别把所有点都摊出来：
##   都   ：任何缩放都显示
##   城   ：3× 起小点、8× 起图标
##   关/港/渡/圣所/陵/遗迹/游牧营地：8× 起小点、30× 起图标
##   县治 ：20× 起小点、30× 起图标
##   邑   ：40× 起小点（Pleiades 5000 个，最后才出）

## ---- 小点批处理：每个 draw_circle 都是一次绘制调用，1500 个点就是 1500 次；
## 攒成 draw_multiline（每色一次）能压到个位数调用 ----
var _dot_batch := {}

func _add_dot(col: Color, p: Vector2, r: float) -> void:
	var arr: PackedVector2Array = _dot_batch.get(col, PackedVector2Array())
	arr.append(p + Vector2(-r, 0.0)); arr.append(p + Vector2(r, 0.0))
	arr.append(p + Vector2(0.0, -r)); arr.append(p + Vector2(0.0, r))
	_dot_batch[col] = arr

func _flush_dots(width: float = 2.8) -> void:
	for col in _dot_batch:
		map_root.draw_multiline(_dot_batch[col], col, width)
	_dot_batch.clear()

func _settle_mode(r: Dictionary) -> int:
	var t := str(r.get("type", "village"))
	var k := str(r.get("kind", ""))
	if t == "capital":
		return 2    # 都城任何缩放都画图标：世界视角只有 18 个，不会卡
	if t == "city":
		if map_zoom >= 8.0:
			return 2
		return 1 if map_zoom >= 3.0 else 0
	if k == "县治":
		# 出现倍数按"离最近都/城多远"连续摊开（20~40×）：
		# 核心区先出、边地后出，中间不会出现"整片一起冒出来"
		var need := float(_county_need.get(str(r.get("id", "")), 32.0))
		return 2 if map_zoom >= need else 0
	# 关/港/渡/圣所/陵/遗迹/游牧营地：特殊点位，早点出现
	if map_zoom >= 30.0:
		return 2
	return 1 if map_zoom >= 8.0 else 0


func _settle_visible(r: Dictionary) -> bool:
	return _settle_mode(r) > 0


## 西半边的密度层（Pleiades 5317 点，只画小点、不参与点选）
var _west_pts: Array = []
var _west_loaded := false

func _load_west() -> void:
	if _west_loaded:
		return
	_west_loaded = true
	var f := FileAccess.open(GP.d("raw/places_west.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	for q in (js.get("places", []) as Array):
		var lon := float(q.get("lon", 0.0))
		var lat := float(q.get("lat", 0.0))
		if lon != 0.0 or lat != 0.0:
			_west_pts.append(Vector2(lon, lat))


func _draw_west_density(cr: Rect2) -> void:
	if map_zoom < 6.0:
		return          # 远景由「都/城」骨架承担，密度层只在别人看不见时才用
	_load_west()
	var n := 0
	for ll in _west_pts:
		var p := _map_point_pub(ll.x, ll.y)
		if cr.has_point(p):
			_add_dot(Color(0.48, 0.42, 0.30, 0.5), p, 1.2)
			n += 1
		if n > 1500:
			break
	_flush_dots()


## 屏幕布局：大的先占位，小的撞上了就按角度挪开 —— 保证每个都点得到
var _settle_pos := {}
var _settle_vis: Array = []      # 当前缩放下要画的（按尺寸降序），绘制/拾取都遍历它
var _settle_order: Array = []    # 加载时按尺寸排一次序，避免每次重建都 sort 6535 行
var _layout_key := ""
var _hover_id := ""
var _last_cr := Rect2()
var _settle_crowded := {}      # id → 是否太挤（挤就不画剪影，改画点）
var _s_lon := PackedFloat32Array()
var _s_lat := PackedFloat32Array()
var _s_type := PackedStringArray()
var _s_kind := PackedStringArray()
var _s_id := PackedStringArray()
var _s_pos := PackedVector2Array()     # 与 _settle_rows 同序的屏幕坐标
var _west_dense := {}                  # 邑 id → 是否在密集区
var _west_major := {}                  # 邑 id → 是否"大邑"（设防聚落/卫城/港口）
var _county_need := {}                 # 县治 id → 出现倍数（按离城距离摊开 20~40×）
var _s_vis := PackedInt32Array()       # 当前可见的下标
var _last_org := Vector2(1e9, 1e9)
var _key_zoom := -1.0
var _key_proj := ""
var _sv_n := 0      # 上一帧的地图画布范围，用来把布局裁到视野内

func _settle_layout() -> void:
	# key 必须包含**投影参数**：位置是 _vec_org + 经纬度*_vec_ppd 算出来的，
	# 只看 zoom/center 会在缩放那一帧沿用上一帧的投影，settle 点短暂偏移。
	var cr := _last_cr
	var key := "%.0f,%.0f,%.0f,%.0f|%.2f|%.2f|%.4f|%.4f|%.2f" % [
			cr.position.x, cr.position.y, cr.size.x, cr.size.y,
			_vec_org.x, _vec_org.y, _vec_ppd, _vec_ppy, map_zoom]
	if key == _layout_key and not _settle_vis.is_empty():
		return
	_layout_key = key
	_settle_pos.clear()
	_settle_vis.clear()
	if _settle_order.is_empty():
		_settle_order = _settle_rows.duplicate()
		_settle_order.sort_custom(func(a, b): return _settle_size(str(a.get("type", ""))) > _settle_size(str(b.get("type", ""))))
	var view := cr.grow(160.0) if cr.size.x > 1.0 else Rect2()
	for r in _settle_order:
		if not _settle_visible(r):
			continue
		var p := _map_point_pub(float(r.get("lon", 0.0)), float(r.get("lat", 0.0)))
		if view.size.x > 1.0 and not view.has_point(p):
			continue    # 视野外：不画也不参与拾取
		# 位置一律用真实经纬度（不再做运行时避让：太近的点已在数据里挪开）
		_settle_pos[str(r.get("id", ""))] = p
		_settle_vis.append(r)
	# 让位：小点若压到大城（都/城）的剪影上，沿轴向推开一点（城不动，城是地标）
	var bigs: Array = []
	for r in _settle_vis:
		var ty := str(r.get("type", ""))
		if ty == "capital" or ty == "city":
			bigs.append(r)
	for r in _settle_vis:
		var ty := str(r.get("type", ""))
		if ty == "capital" or ty == "city":
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos[id]
		for b in bigs:
			var bid := str(b.get("id", ""))
			var bp: Vector2 = _settle_pos[bid]
			var need := _settle_size(str(b.get("type", ""))) * 1.45 + 8.0
			var d := p.distance_to(bp)
			if d < need:
				var dir := (p - bp)
				if dir.length() < 0.5:
					dir = Vector2(1, 0.35).normalized()
				p = bp + dir.normalized() * need
		_settle_pos[id] = p
	# 密度：只有"要画剪影"的点需要算（邑/小点本来画点，不参与）——
	# 拖动时每帧都要重算，把几千个邑算进来会明显卡
	_settle_crowded.clear()
	var grid := {}
	for r in _settle_vis:
		if _settle_mode(r) != 2:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos[id]
		var cell := Vector2i(floori(p.x / 36.0), floori(p.y / 36.0))
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(id)
	for r in _settle_vis:
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos[id]
		var cell := Vector2i(floori(p.x / 36.0), floori(p.y / 36.0))
		# 阈值 = 自己的图标宽度 + 6 px（宽度 ≈ size × 0.58 × 2 × 1.25）
		var ty2 := str(r.get("type", ""))
		if ty2 == "capital" or ty2 == "city":
			_settle_crowded[id] = false
			continue
		var thr := _settle_size(ty2) * 1.45 + 6.0
		var crowded := false
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				for oid in grid.get(cell + Vector2i(dx, dy), []):
					if oid != id and (_settle_pos[oid] as Vector2).distance_to(p) < thr:
						crowded = true
						break
				if crowded: break
			if crowded: break
		_settle_crowded[id] = crowded


## 点开某个聚落（配置表行）
func _open_settle_panel(r: Dictionary) -> void:
	var nm := str(r.get("name", ""))
	var ll := Vector2(float(r.get("lon", 0.0)), float(r.get("lat", 0.0)))
	_open_place_panel(nm, "", ll)
	_settle_fill_panel_row(r)

func _draw_settle_layer(cr: Rect2) -> void:
	if map_zoom < 1.0:
		return
	_load_settlements()
	if _settle_rows.is_empty():
		return
	# cr 是整张地图画布（几万像素见方），不是屏幕视野。用 map_root 的变换
	# 把屏幕矩形反算回画布坐标，否则"视野裁切"等于没裁
	var vp_size := get_viewport().get_visible_rect().size
	var inv := map_root.get_global_transform().affine_inverse()
	_last_cr = inv * Rect2(Vector2.ZERO, vp_size)
	_settle_layout()
	for r in _settle_vis:
		var t := str(r.get("type", "village"))
		var mode := _settle_mode(r)
		if mode <= 0:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos.get(id, Vector2(-9999, -9999))
		if p.x < -9998.0 or not cr.has_point(p):
			continue
		var sz := _settle_size(t)
		var col := _faction_color(str(r.get("faction", "")))
		var hov: bool = _hover_id == id
		if mode == 2 and not hov and _settle_crowded.get(id, false):
			_add_dot(col, p, 2.6)
			continue
		if mode == 1 and not hov:
			var rr := 1.6 if map_zoom < 6.0 else 2.0
			if str(r.get("kind", "")) == "县治":
				rr = 2.2 if map_zoom < 45.0 else 3.0
			_add_dot(col, p, rr)
			continue
		if hov:
			# 高亮 = 图标描边（同形状放大一点的金边），不是套个圆圈
			_settle_mark(str(r.get("kind", "")), p, sz + 2.6, Color(0.98, 0.84, 0.44, 0.95), true)
		# 形状按 kind、颜色按势力。只有配置里显式指定 icon 才走 PNG 贴图
		# （新加的 map_icons/k_*.png 在运行时 Image.load 取不到，会画成空白，所以不当默认）
		# 注意：这里暂不启用 PNG 图标。45× 时 draw_texture_rect 会让整层聚落不显示（原因未查明），
		# 矢量标记稳定。等图标加载问题查清再切回。
		var kind_ico := ""
		var ico: Texture2D = null
		if kind_ico != "":
			ico = _settle_icon(kind_ico)
		var icon_name := str(r.get("icon", "")).strip_edges()
		if ico == null and icon_name != "" and icon_name != "<null>":
			if icon_name.ends_with(".png"):
				icon_name = icon_name.substr(0, icon_name.length() - 4)
			ico = _settle_icon(icon_name)
		if ico != null:
			map_root.draw_texture_rect(ico, Rect2(p - Vector2(sz, sz), Vector2(sz, sz) * 2.0), false, col)
		else:
			_settle_mark(str(r.get("kind", "")), p, sz, col, false)
	_flush_dots()
	


## 聚落标记：没有图标贴图时按 kind 画不同形状（尺寸随 sz）
func _settle_mark(kind: String, p: Vector2, sz: float, col: Color, hollow: bool) -> void:
	var r := maxf(sz * 0.58, 3.0)     # 放大 15%：小尺寸下也看得出是个城
	match kind:
		"县治":
			var w2 := r * 1.25
			var ht2 := p.y - r * 0.15
			var hb2 := p.y + r * 0.72
			if hollow:
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col, false, 1.3)
			elif r >= 4.0:
				# 放得很大：城墙 + 三个垛口 + 门洞（此时屏上只有几十个，画细一点不亏）
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col)
				for i in 3:
					var cx2 := p.x - w2 + (float(i) * 2.0 + 0.5) * (w2 * 2.0 / 6.0)
					map_root.draw_rect(Rect2(cx2 - w2 * 0.22, ht2 - r * 0.26, w2 * 0.44, r * 0.26), col)
				map_root.draw_rect(Rect2(p.x - w2 * 0.2, hb2 - r * 0.34, w2 * 0.4, r * 0.34), Color(0.20, 0.16, 0.12, 0.85))
			else:
				# 小尺寸：两次绘制（墙 + 女墙），1200 个也不拖慢
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col)
				map_root.draw_rect(Rect2(p.x - w2 * 1.12, ht2 - r * 0.26, w2 * 2.24, r * 0.26), col)
		"都", "城":
			# 城池剪影：夯土城墙 + 垛口 + 城楼（都=三门楼，城=一门楼，县治=无楼）+ 门洞
			var k := 1.0
			var w := r * 2.1 * k
			var ht := p.y - r * 0.25 * k      # 墙顶
			var hb := p.y + r * 1.05 * k      # 墙底
			var wall := Rect2(p.x - w, ht, w * 2.0, hb - ht)
			if hollow:
				map_root.draw_rect(wall, col, false, 1.5)
			else:
				map_root.draw_rect(wall, col)
			# 垛口
			var n := 5 if kind == "都" else (4 if kind == "城" else 2)
			var step := (w * 2.0) / float(n * 2 - 1)
			for i in n:
				var cx := wall.position.x + float(i) * step * 2.0
				var cr := Rect2(cx, ht - r * 0.34 * k, step, r * 0.34 * k)
				if hollow:
					map_root.draw_rect(cr, col, false, 1.2)
				else:
					map_root.draw_rect(cr, col)
			# 城楼
			if kind != "县治":
				_tower_glyph(p.x, ht, r * 0.95, r * 0.95, col, hollow)
				if kind == "都":
					_tower_glyph(p.x - w * 0.72, ht, r * 0.7, r * 0.7, col, hollow)
					_tower_glyph(p.x + w * 0.72, ht, r * 0.7, r * 0.7, col, hollow)
			# 门洞（挖空效果：用底图色的近似 —— 这里改用透明缺口不好做，改成描边小门）
			if not hollow:
				map_root.draw_rect(Rect2(p.x - r * 0.24, hb - r * 0.55, r * 0.48, r * 0.55), Color(0.20, 0.16, 0.12, 0.85))
		"关":
			# 城门：两柱 + 横楣
			map_root.draw_rect(Rect2(p.x - r * 1.2, p.y - r * 0.9, r * 0.5, r * 2.0), col)
			map_root.draw_rect(Rect2(p.x + r * 0.7, p.y - r * 0.9, r * 0.5, r * 2.0), col)
			map_root.draw_rect(Rect2(p.x - r * 1.35, p.y - r * 1.15, r * 2.7, r * 0.45), col)
		"港":
			# 锚
			map_root.draw_line(p + Vector2(0, -r * 1.1), p + Vector2(0, r * 1.0), col, maxf(r * 0.28, 1.3))
			map_root.draw_line(p + Vector2(-r * 0.8, -r * 0.7), p + Vector2(r * 0.8, -r * 0.7), col, maxf(r * 0.24, 1.2))
			map_root.draw_arc(p + Vector2(0, r * 0.15), r * 0.9, 0.35, PI - 0.35, 14, col, maxf(r * 0.26, 1.3))
		"渡":
			for dy in [-r * 0.5, r * 0.15]:
				map_root.draw_line(p + Vector2(-r * 1.1, dy), p + Vector2(r * 1.1, dy), col, maxf(r * 0.26, 1.2))
		"圣所":
			# 神庙：山墙 + 柱
			var ped := PackedVector2Array([p + Vector2(0, -r * 1.2), p + Vector2(r * 1.1, -r * 0.2), p + Vector2(-r * 1.1, -r * 0.2)])
			if hollow:
				map_root.draw_polyline(PackedVector2Array([ped[0], ped[1], ped[2], ped[0]]), col, 1.4)
			else:
				map_root.draw_colored_polygon(ped, col)
			for i in 3:
				var cx := p.x + (float(i) - 1.0) * r * 0.62
				map_root.draw_line(Vector2(cx, p.y - r * 0.2), Vector2(cx, p.y + r * 1.0), col, maxf(r * 0.22, 1.1))
		"陵":
			var mt := PackedVector2Array([p + Vector2(0, -r * 1.1), p + Vector2(r * 1.35, r * 0.9), p + Vector2(-r * 1.35, r * 0.9)])
			if hollow:
				map_root.draw_polyline(PackedVector2Array([mt[0], mt[1], mt[2], mt[0]]), col, 1.5)
			else:
				map_root.draw_colored_polygon(mt, col)
		"遗迹":
			for i in 2:
				var cx := p.x + (float(i) - 0.5) * r * 1.2
				var top := p.y - r * (0.8 if i == 0 else 0.45)
				map_root.draw_rect(Rect2(cx - r * 0.22, top, r * 0.44, p.y + r * 0.9 - top), col)
		"游牧营地":
			map_root.draw_polyline(PackedVector2Array([
					p + Vector2(-r * 1.2, r * 0.95), p + Vector2(0, -r * 1.05), p + Vector2(r * 1.2, r * 0.95)]),
					col, maxf(r * 0.24, 1.2))
			map_root.draw_line(p + Vector2(0, -r * 1.05), p + Vector2(0, r * 0.95), col, maxf(r * 0.2, 1.0))
		_:
			if hollow:
				map_root.draw_arc(p, r * 0.95, 0.0, TAU, 16, col, 1.6)
			else:
				map_root.draw_circle(p, r * 0.62, col)


## 城楼：夯土台 + 翘檐屋顶
func _tower_glyph(cx: float, ybase: float, w: float, h: float, col: Color, hollow: bool) -> void:
	var body := Rect2(cx - w * 0.5, ybase - h, w, h)
	if hollow:
		map_root.draw_rect(body, col, false, 1.3)
	else:
		map_root.draw_rect(body, col)
	var roof := PackedVector2Array([
			Vector2(cx - w * 0.72, ybase - h),
			Vector2(cx + w * 0.72, ybase - h),
			Vector2(cx + w * 0.5, ybase - h * 1.42),
			Vector2(cx - w * 0.5, ybase - h * 1.42)])
	if hollow:
		map_root.draw_polyline(PackedVector2Array([roof[0], roof[1], roof[2], roof[3], roof[0]]), col, 1.3)
	else:
		map_root.draw_colored_polygon(roof, col)


func _draw_settle_name(p: Vector2, nm: String, sz: float) -> void:
	if nm == "":
		return
	var font := ThemeDB.fallback_font
	var fs := 13
	var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := Vector2(p.x - w * 0.5, p.y + sz + 14.0)
	# 底衬：深色小条，避免压在纸上看不清
	map_root.draw_rect(Rect2(pos.x - 3, pos.y - 12, w + 6, 16), Color(0.16, 0.12, 0.08, 0.72))
	map_root.draw_string(font, pos, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.94, 0.86, 0.66))


func _map_point_pub(lon: float, lat: float) -> Vector2:
	# 和地图底图同一个变换（_vec_org/_vec_ppd 是画布投影）。
	# 别再换成 _lonlat_to_screen_off：那是屏幕坐标，两者不在一个空间。
	return _vec_org + Vector2((lon + 180.0) * _vec_ppd, (LAT_LIMIT - lat) * _vec_ppy)
