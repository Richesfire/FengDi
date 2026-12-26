extends Node
## 一个主世界只有一套声部。主角、界面、附近士兵分池，齐射不会挤掉玩家的反馈。
const Bank := preload("res://scripts/audio/sound_bank.gd")
const Scape := preload("res://scripts/audio/soundscape.gd")
const Steps := preload("res://scripts/audio/footsteps.gd")
const Events := preload("res://action/scripts/sound_events.gd")
signal played(cue: String, positional: bool)
const EARSHOT := 38.0
var bank := Bank.new()
var ambience := Scape.new()
var _steps := Steps.new()
var _world: Node
var _personal: Array[AudioStreamPlayer] = []
var _interface: Array[AudioStreamPlayer] = []
var _nearby: Array[AudioStreamPlayer3D] = []
var _next := {}
var _due := {}
var _page := ""
var _gold := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_world = get_parent()
	add_to_group(Events.GROUP)
	bank.prepare()
	ambience.build(self)
	for i in 11:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"Effects"
		add_child(voice)
		if i < 3:
			_interface.append(voice)
		else:
			_personal.append(voice)
	for i in 12:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = &"Effects"
		voice.unit_size = 5.0
		voice.max_distance = EARSHOT
		voice.max_db = -4.0
		voice.attenuation_filter_cutoff_hz = 10000.0
		add_child(voice)
		_nearby.append(voice)
	_world.settings_menu.volume_changed.connect(_volume)
	for button in _world.find_children("*","BaseButton",true,false):
		_watch(button)
	get_tree().node_added.connect(_watch)
	get_viewport().gui_focus_changed.connect(_focus)


func listener() -> CharacterBody3D:
	if _world.state == _world.St.GAME:
		return _world.player as CharacterBody3D if is_instance_valid(_world.player) else null
	if is_instance_valid(_world.menu_box):
		var gallery: Control = _world.menu_box._gallery
		if is_instance_valid(gallery) and is_instance_valid(gallery._trial) and is_instance_valid(gallery._trial.hero):
			return gallery._trial.hero
	return null


func covers_hoof(mount: CharacterBody3D) -> bool:
	var hero := listener()
	if not hero or not hero.riding or hero.mount_horse != mount:
		return false
	var gait := Steps.gait_key(mount._last_gait)
	return Steps.HORSE.has(gait) or gait in ["land","land_run"]


func _watch(node: Node) -> void:
	if not (node is BaseButton) or not is_inside_tree() or not _world.is_ancestor_of(node):
		return
	var click := _click.bind(node)
	if not node.pressed.is_connected(click):
		node.pressed.connect(click)
		node.mouse_entered.connect(_focus.bind(node))


func _allow(key: String, ms: int) -> bool:
	var now := Time.get_ticks_msec()
	if int(_due.get(key,0)) > now:
		return false
	_due[key] = now + ms
	return true


func _focus(control: Control) -> void:
	if not is_inside_tree() or not is_instance_valid(control) or not control.is_visible_in_tree() or _world.boot_layer != null:
		return
	if (control is BaseButton and not control.disabled) or control.has_signal("adjusted"):
		if _allow("focus",90):
			local("ui_tick",0.0,true)


func _click(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled or not _allow("click",38):
		return
	_due["focus"] = Time.get_ticks_msec() + 110
	var label: String = button.text if button is Button else ""
	var back := "返回" in label or "关闭" in label or "取消" in label or "离开" in label
	local("ui_back" if back else "ui_accept",0.0,true)


func _volume(key: String) -> void:
	if key in ["master_volume","effects_volume"] and _allow("test",155):
		local("step_stone",0.0,true)


func _pages(hero: Node3D) -> void:
	if _world.state != _world.St.GAME or not hero or _world._traveling or _world.boot_layer != null:
		_gold = -1
		_page = ""
		return
	var page := "map" if _world.map_open else ("sheet" if _world.sheet_open else "")
	if is_instance_valid(_world.journey) and is_instance_valid(_world.journey.book) and _world.journey.book.visible:
		page = "book"
	if page != _page:
		_page = page
		local("page",0.0,true)
	var gold: int = _world.campaign.money.gold
	if _gold >= 0 and _gold != gold and _allow("payment",85):
		local("coin",0.0,true)
	_gold = gold


func _process(delta: float) -> void:
	var hero := listener()
	ambience.advance(_world, hero, delta)
	_pages(hero)


func _physics_process(delta: float) -> void:
	var hero := listener()
	if not hero or not hero.is_inside_tree() or _world.boot_layer != null or _world._traveling \
			or _world._soul or not hero.can_process() or hero.is_defeated():
		_steps.reset()
		return
	_steps.advance(self,hero,ambience.ground,delta)


func local(cue: String, trim := 0.0, ui := false) -> void:
	# 读档按钮的业务回调可能已在同一个 pressed 信号内切走整个场景。
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var clip := bank.pick(cue)
	if not clip:
		return
	var pool := _interface if ui else _personal
	var id := "ui" if ui else "hero"
	var index := int(_next.get(id,0)) % pool.size()
	var voice: AudioStreamPlayer = pool[index]
	_next[id] = index+1
	voice.stream = clip
	voice.volume_db = Bank.level(cue) + trim + bank.rng.randf_range(-1.1,0.0)
	# 落脚的变化主要来自不同录音，避免在长途奔跑时产生明显的忽高忽低。
	var spread := 0.015 if ui or Bank.contact(cue) else 0.045
	voice.pitch_scale = bank.rng.randf_range(1.0-spread,1.0+spread)
	voice.play()
	played.emit(cue, false)


## 行伍比兵刃传声近得多。一个方向的脚步不会占满全部空间声部。
func march(actor: Node3D, mounted: bool) -> void:
	var hero := listener()
	if not hero or not actor.is_inside_tree() or not hero.is_inside_tree():
		return
	var radius := 16.0 if mounted else 10.0
	if actor.global_position.distance_squared_to(hero.global_position) > radius * radius:
		return
	if not _allow("cavalry" if mounted else "infantry",90 if mounted else 135):
		return
	var surface := ambience.ground
	var cue := ("hoof_" if mounted else ("step_" if surface == "water" else "run_")) + surface
	effect(actor, cue, -7.0 if mounted else -9.0, actor.global_position)


func effect(actor: Node3D, cue: String, trim := 0.0, point := Vector3.INF) -> void:
	if _world.boot_layer != null or _world._traveling or not actor.is_inside_tree():
		return
	var hero := listener()
	if not hero or not hero.is_inside_tree() or hero.get_viewport() != actor.get_viewport():
		return
	if hero == actor:
		local(cue,trim)
		return
	if not point.is_finite():
		point = actor.global_position + Vector3.UP
	var range_sq := point.distance_squared_to(hero.global_position + Vector3.UP)
	if range_sq > EARSHOT*EARSHOT:
		return
	var far := range_sq > 100.0
	if not _allow(("far_" if far else "near_")+cue, 100 if far else 34):
		return
	# 校场独立渲染到子视口，主世界的 3D 监听器听不到它。
	if hero.get_viewport() != get_viewport():
		local(cue, trim - 3.0 - linear_to_db(maxf(1.0,sqrt(range_sq)/5.0)))
		return
	var index := -1
	var start := 4 if far else 0
	for i in range(start, _nearby.size()):
		if not _nearby[i].playing:
			index = i
			break
	if index < 0:
		if far:
			return
		index = int(_next.get("near",0)) % 4
		_next["near"] = index+1
	var clip := bank.pick(cue)
	if not clip:
		return
	var voice := _nearby[index]
	voice.global_position = point
	voice.stream = clip
	voice.max_db = Bank.level(cue) + trim - 1.0
	voice.volume_db = voice.max_db + bank.rng.randf_range(-1.2,0.0)
	var spread := 0.022 if Bank.contact(cue) else 0.05
	voice.pitch_scale = bank.rng.randf_range(1.0-spread,1.0+spread)
	voice.play()
	played.emit(cue, true)
