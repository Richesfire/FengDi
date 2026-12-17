extends Control
## 三张原画分开加载。仅在标题或设置可见时移动，进世界后停止更新。
const Ink := preload("res://scripts/core/palace_ui.gd")
const LAYERS := ["dusk", "valley", "gate"]
var _planes: Array[TextureRect] = []
const DEPTH := [.115, .46, 1.0]
const STILL := .615
const RANGE := .094
var _pointer := 0.0
var _home := Vector2.ZERO
var _target := 0.0
var quiet := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	Ink.fill(self)
	clip_contents = true
	for id in LAYERS:
		var plane := TextureRect.new()
		plane.texture = Ink.art(id)
		var pan := ShaderMaterial.new()
		pan.shader = preload("res://shaders/landscape_pan.gdshader")
		plane.material = pan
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
	_paint()
	if is_visible_in_tree() and not quiet and not Ink.reduced_motion:
		_aim(get_local_mouse_position())


func _wake() -> void:
	var active := is_visible_in_tree() and not quiet and not Ink.reduced_motion
	set_process_input(active)
	set_process(false)
	if active:
		_aim(get_local_mouse_position())
	else:
		_pointer = 0.0
		_target = 0.0
		_paint()


func _aim(mouse: Vector2) -> void:
	# 左侧菜单和画面中部为静区。向右越过分界后缓入，纵向移动不牵动城阙。
	_target = smoothstep(STILL, 1.0, mouse.x / maxf(1.0, size.x))
	set_process(_target != _pointer)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and is_visible_in_tree():
		_aim(get_global_transform_with_canvas().affine_inverse() * event.position)


func _paint() -> void:
	for i in _planes.size():
		var px: float = _pointer * size.x * RANGE * DEPTH[i]
		(_planes[i].material as ShaderMaterial).set_shader_parameter("slide", px / maxf(1.0, _planes[i].size.x))


func _process(delta: float) -> void:
	if Ink.reduced_motion or quiet:
		_wake()
		return
	_pointer = lerpf(_pointer, _target, 1.0 - exp(-delta * 10.0))
	if absf(_pointer - _target) < .00025:
		_pointer = _target
		set_process(false)
	_paint()
