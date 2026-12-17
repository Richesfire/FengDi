extends Control
## 三张原画分开加载。仅在标题或设置可见时移动，进世界后停止更新。
const Ink := preload("res://scripts/core/palace_ui.gd")
const LAYERS := ["dusk", "valley", "gate"]
var _planes: Array[TextureRect] = []
var _time := 0.0
var _pointer := Vector2.ZERO
var _home := Vector2.ZERO
var _target := Vector2.ZERO
var quiet := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	Ink.fill(self)
	clip_contents = true
	for id in LAYERS:
		var plane := TextureRect.new()
		plane.texture = Ink.art(id)
		plane.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plane.mouse_filter = MOUSE_FILTER_IGNORE
		plane.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(plane)
		_planes.append(plane)
	var grain := ColorRect.new()
	grain.mouse_filter = MOUSE_FILTER_IGNORE
	var material_fx := ShaderMaterial.new()
	material_fx.shader = preload("res://shaders/paper_grain.gdshader")
	grain.material = material_fx
	add_child(grain)
	Ink.fill(grain)
	resized.connect(_arrange)
	visibility_changed.connect(_wake)
	_arrange()
	_wake()


func _arrange() -> void:
	var art := Vector2(1920, 1080) * maxf(size.x / 1920.0, size.y / 1080.0) * 1.034
	_home = ((size - art) * Vector2(.58, .47)).round()
	for plane in _planes:
		plane.position = _home
		plane.size = art.ceil()


func _wake() -> void:
	set_process(is_visible_in_tree() and not quiet and not Ink.reduced_motion)
	if not is_processing():
		_pointer = Vector2.ZERO
		_arrange()


func _process(delta: float) -> void:
	if Ink.reduced_motion:
		_wake()
		return
	_time += delta
	var mouse := (get_local_mouse_position() / size.max(Vector2.ONE) - Vector2(.5,.5)).limit_length(.64)
	_target = mouse * -11.0 + Vector2(sin(_time * .135) * 2.7, cos(_time * .17) * 1.9)
	_pointer = _pointer.lerp(_target, 1.0 - exp(-delta * 2.5))
	for i in _planes.size():
		_planes[i].position = _home + _pointer * (.16 + i * .43)

