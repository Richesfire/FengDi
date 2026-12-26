extends Node
## 每个世界持有一个调度器，读档换场时随旧世界释放。不改世界时钟、存档或战斗随机序列。
const Catalog := preload("res://scripts/audio/music_catalog.gd")
const Context := preload("res://scripts/audio/music_context.gd")
const Mixer := preload("res://scripts/audio/music_mixer.gd")
const BATTLE := ["skirmish", "host"]
const CODA := ["victory", "loss"]
const BACKUP := {"title":"morning", "host":"skirmish", "skirmish":"host", "alert":"march"}
var mixer := Mixer.new()
var mode := ""
var _context := Context.new()
var _world: Node
var _settings: Control
var _rng := RandomNumberGenerator.new()
var _recent: Array[String] = []
var _candidate := ""
var _stable := 0.0
var _age := 0.0
var _gap := 0.0
var _spacing := 1
var _tick := 0.0
var _down := false
var _last_alert := ""
var _preview := ""
var _resume := ""
var _offset := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_world = get_parent()
	_settings = _world.settings_menu
	_settings.preview_requested.connect(preview)
	_spacing = _settings.music_spacing
	_rng.randomize()
	add_child(mixer)
	mixer.started.connect(_started)
	mixer.ended.connect(_ended)
	mixer.failed.connect(_failed)


func _process(delta: float) -> void:
	if _preview != "" or _world.boot_layer != null or _world._traveling:
		return
	_tick += delta
	if _tick < 0.2 and mode != "":
		return
	if _world.state == _world.St.GAME and not is_instance_valid(_world.player):
		return
	var dt := _tick
	_tick = 0.0
	mixer.dim_db = 0.0
	if not _settings.visible and _world.state == _world.St.GAME:
		if Context.talking(_world):
			mixer.dim_db = -7.0
		elif _world.pause_menu.visible or _world.wait_menu.visible:
			mixer.dim_db = -4.0
	if _spacing != _settings.music_spacing:
		_spacing = _settings.music_spacing
		if _gap > 0.0:
			_gap = Catalog.gap_seconds(_spacing, _rng)
	advance(_context.sample(_world, dt), _context.result(_world), dt)


func advance(place: String, result: String, dt: float) -> void:
	_age += dt
	_gap = maxf(0.0, _gap - dt)
	if _candidate != place:
		_candidate = place
		_stable = 0.0
	_stable += dt
	if place == "down":
		if not _down:
			_enter("loss", 0.65)
		elif mode == "loss" and mixer.wanted == "":
			_enter("lament", 3.0)
		_down = true
		return
	_down = false
	if place == "title" or place in BATTLE:
		if mode != place:
			_enter(place, 1.5 if place == "title" else 0.75)
		return
	if result in ["victory", "retreat", "defeat", "rout"]:
		_enter("victory" if result == "victory" else "loss", 0.6)
		return
	if place == "alert":
		if mode != "alert" and _stable >= 0.6:
			_enter("alert", 1.7)
		elif mode == "alert" and mixer.wanted == "" and _gap <= 0:
			_play("march" if _last_alert == "alert" else "alert", 3.0)
		return
	if mode in CODA and mixer.wanted != "":
		return
	if mode == "alert" and _stable < 5.0:
		return
	if not Catalog.POOLS.has(mode):
		# 刚收兵先让环境声出来，首次进入世界则直接起奏。
		if mode in CODA and _gap > 0.0:
			return
		_enter(place, 3.5)
		return
	if mixer.wanted == "":
		if _gap <= 0.0:
			var changed := mode != place
			mode = place
			_next(changed, 3.8)
		return
	if _spacing == 0 and mixer.current == mixer.wanted and mixer.remaining() <= 4.5:
		var changed := mode != place
		mode = place
		_next(changed, 4.5)
		return
	if place == mode:
		return
	# 林地、河岸和山地交替时让当前乐句走完。进出城或时段切换须稳定数秒。
	var natural := ["forest", "river", "plain", "mountain"]
	if mode in natural and place in natural:
		return
	if _stable >= 5.0 and _age >= 18.0:
		_enter(place, 4.0)


func _enter(next: String, fade: float) -> void:
	mode = next
	_gap = 0.0
	_age = 0.0
	if Catalog.POOLS.has(mode):
		_next(true, fade)
	else:
		_play(mode, fade)


func _next(prefer_first: bool, fade: float) -> void:
	var id := Catalog.choose(mode, _recent, mixer.unavailable, _rng, prefer_first)
	if id == "":
		_gap = 30.0
		mixer.play("", 1.0)
		return
	_play(id, fade)


func _play(id: String, fade: float) -> void:
	if mixer.unavailable.has(id):
		id = BACKUP.get(id, "")
		if id == "" or mixer.unavailable.has(id):
			mixer.play("", 1.0)
			_gap = 30.0
			return
	mixer.play(id, fade)


func _started(id: String) -> void:
	_settings.show_music(id)
	if mode == "alert" and _preview == "":
		_last_alert = id
	if _preview != "" or not Catalog.POOLS.has(mode):
		return
	_recent.erase(id)
	_recent.append(id)
	if _recent.size() > 2:
		_recent.pop_front()
	_age = 0.0


func _ended(_id: String) -> void:
	_settings.show_music("")
	if _preview != "":
		_settings.clear_preview()
	elif mode in CODA:
		_gap = 6.0 if _spacing != 0 else 0.0
	elif mode == "alert":
		_gap = 8.0
	elif Catalog.POOLS.has(mode):
		_gap = Catalog.gap_seconds(_spacing, _rng)
	elif mode == "title" or mode in BATTLE:
		_play(mode, 1.0)


func _failed(id: String) -> void:
	_settings.show_music("")
	if _preview != "":
		_settings.clear_preview()
	elif BACKUP.has(id) and not mixer.unavailable.has(BACKUP[id]):
		mixer.play(BACKUP[id], 1.5)
	elif Catalog.POOLS.has(mode):
		_gap = 0.0


# 试听不写存档、不推进调度器。退出后从原乐句继续，原本在留白则继续留白。
func preview(id: String) -> void:
	if id == _preview:
		return
	if _preview == "":
		_resume = mixer.wanted
		_offset = mixer.position() if mixer.current == _resume else 0.0
	_preview = id
	if id == "":
		mixer.play(_resume, 0.65, _offset, _resume != "")
		if _resume == "":
			_settings.show_music("")
		_tick = 0.2
	else:
		mixer.dim_db = 0.0
		mixer.play(id, 0.4, 0.0, true)
