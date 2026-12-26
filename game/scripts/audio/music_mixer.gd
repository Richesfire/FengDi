extends Node
## 两路非空间声道，只保留播放中和正在切入的压缩音频。总线音量由设置页管理。
const Catalog := preload("res://scripts/audio/music_catalog.gd")
signal started(id: String)
signal ended(id: String)
signal failed(id: String)

var decks: Array[AudioStreamPlayer] = []
var current := ""
var wanted := ""
var unavailable := {}
var dim_db := 0.0
var _dim := 0.0
var _front := -1
var _loading := ""
var _pending: AudioStreamOggVorbis
var _offset := 0.0
var _duration := 1.0
var _fade := 1.0
var _time := 1.0
var _gain := [0.0, 0.0]
var _from := [0.0, 0.0]


func _ready() -> void:
	for i in 2:
		var deck := AudioStreamPlayer.new()
		deck.name = "Music" + str(i+1)
		deck.bus = &"Music"
		deck.finished.connect(_finished.bind(i))
		add_child(deck)
		decks.append(deck)


func _exit_tree() -> void:
	# 换档时回收尚未取出的后台加载，避免下一个场景持有未结请求。
	if _loading != "":
		ResourceLoader.load_threaded_get(Catalog.path(_loading))
		_loading = ""


func position() -> float:
	return decks[_front].get_playback_position() if _front >= 0 else 0.0


func remaining() -> float:
	if _front < 0 or current in Catalog.LOOPS:
		return INF
	return maxf(0.0, decks[_front].stream.get_length() - position())


func play(id: String, seconds: float, offset := 0.0, restart := false) -> void:
	if id == wanted and not restart:
		return
	wanted = id
	_pending = null
	_offset = offset
	_duration = maxf(0.05, seconds)
	if id == "":
		_transition(-1, "")
	elif current == id and restart:
		_pending = decks[_front].stream as AudioStreamOggVorbis
	elif current != id and _loading == "":
		_request()


func _request() -> void:
	var path := Catalog.path(wanted)
	# 未经编辑器导入的工作副本也能直接运行；打包后由 Godot 解析导入资源。
	if not FileAccess.file_exists(path + ".import") and FileAccess.file_exists(path):
		_read_source(path)
	elif not ResourceLoader.exists(path) or ResourceLoader.load_threaded_request(path, "AudioStreamOggVorbis") != OK:
		_read_source(path)
	else:
		_loading = wanted


func _read_source(path: String) -> void:
	if FileAccess.file_exists(path):
		_pending = AudioStreamOggVorbis.load_from_file(path)
	if _pending == null:
		_reject()


func _reject() -> void:
	var id := wanted
	if not unavailable.has(id):
		push_warning("缺少配乐或无法解码 " + Catalog.path(id))
	unavailable[id] = true
	wanted = ""
	_duration = 0.6
	_transition(-1, "")
	failed.emit(id)


func _read() -> void:
	if _loading != "":
		var path := Catalog.path(_loading)
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var id := _loading
		_loading = ""
		var stream: AudioStreamOggVorbis
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			stream = ResourceLoader.load_threaded_get(path) as AudioStreamOggVorbis
		# 快速选曲只兑现最后一次请求。已经发出的异步读取照常收尾。
		if wanted == "" or wanted == current:
			return
		if id != wanted:
			_request()
			return
		if stream == null:
			_read_source(path)
		else:
			_pending = stream
	if _pending == null:
		return
	var slot := 1 - _front if _front >= 0 else int(_gain[1] < _gain[0])
	if _gain[slot] > 0.001:
		# 连续按键或临时遇敌时先收住退出的声部，避免截断波形。
		return
	var next := decks[slot]
	next.stop()
	_pending.loop = wanted in Catalog.LOOPS
	next.stream = _pending
	_pending = null
	next.volume_db = -80.0
	next.play(clampf(_offset, 0.0, maxf(0.0, next.stream.get_length() - 0.1)))
	_transition(slot, wanted)
	started.emit(current)


func _transition(slot: int, id: String) -> void:
	_from = _gain.duplicate()
	_front = slot
	current = id
	_time = 0.0
	_fade = _duration


func _release(index: int) -> void:
	decks[index].stop()
	decks[index].stream = null
	_gain[index] = 0.0
	_from[index] = 0.0


func _finished(index: int) -> void:
	_release(index)
	if index != _front:
		return
	_front = -1
	var old := current
	current = ""
	if old == wanted:
		wanted = ""
		ended.emit(old)


func _process(delta: float) -> void:
	_read()
	var speed := maxf(1.0, _fade / 0.15) if _pending != null else 1.0
	_time = minf(_time + delta * speed, _fade)
	var t := _time / _fade * PI * 0.5
	_dim = move_toward(_dim, dim_db, delta * 10.0)
	for i in 2:
		var deck := decks[i]
		if deck.stream == null:
			continue
		if i != _front and _time >= _fade:
			_release(i)
			continue
		if i == _front:
			_gain[i] = lerpf(_from[i], 1.0, sin(t))
			# 原始野外曲首尾都有音乐，非循环播放时必须提前收音。
			var tail := 0.8 if current in ["victory", "loss"] else 4.5
			_gain[i] *= sin(clampf(remaining() / tail, 0.0, 1.0) * PI * 0.5)
		else:
			_gain[i] = _from[i] * cos(t)
		deck.volume_db = linear_to_db(maxf(_gain[i], 0.0001)) + _dim
