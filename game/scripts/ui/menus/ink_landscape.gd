extends Control
## 每卷保留 1920×1080 的构图，向右多画 240 像素供视差取景。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const VIEWS := [
	["关中","渭水之北，关中咸阳","qin"],
	["漠北","朔野长风，穹庐星夜","steppe"],
	["爱琴","爱琴潮生，白石列柱","aegean"],
	["尼罗","大河西岸，沙海金辉","nile"],
]
const LAYERS := ["sky","distance","front"]
var scene_index := 0
var _change: Tween
var _next: Array[Texture2D] = []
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
		plane.texture = _picture(scene_index,id)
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


func _picture(index: int,id: String) -> Texture2D:
	return Ink.read_art("title/%s_%s" % [VIEWS[index][2],id])


func select_scene(index: int) -> void:
	if index==scene_index or index<0 or index>=VIEWS.size():
		return
	_finish_change()
	for layer: String in LAYERS:
		var tex := _picture(index,layer)
		if not tex:
			_next.clear()
			return
		_next.append(tex)
	scene_index = index
	if Ink.reduced_motion or not is_visible_in_tree() or quiet:
		_finish_change()
		return
	for i in _planes.size():
		(_planes[i].material as ShaderMaterial).set_shader_parameter("next_layer",_next[i])
	_change = create_tween()
	_change.tween_method(_dissolve,0.0,1.0,.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_change.tween_callback(_finish_change)


func _dissolve(alpha: float) -> void:
	for plane in _planes:
		(plane.material as ShaderMaterial).set_shader_parameter("dissolve",alpha)


func _finish_change() -> void:
	if _change:
		_change.kill()
		_change = null
	if _next.is_empty():
		return
	for i in _planes.size():
		_planes[i].texture = _next[i]
		(_planes[i].material as ShaderMaterial).set_shader_parameter("next_layer",null)
	_next.clear()
	_dissolve(0.0)


func _arrange() -> void:
	var art := Vector2(1920, 1080) * maxf(size.x / 1920.0, size.y / 1080.0) * 1.034
	_home = ((size - art) * Vector2(.58, .47)).round()
	for plane in _planes:
		plane.position = _home
		plane.size = (art*Vector2(2160.0/1920.0,1.0)).ceil()
	_paint()
	if is_visible_in_tree() and not quiet and not Ink.reduced_motion:
		_aim(get_local_mouse_position())


func _wake() -> void:
	_finish_change()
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
	# 左侧菜单和画面中部为静区。向右越过分界后缓入，镜头向右看时近景先向左掠过，纵向不动。
	_target = smoothstep(STILL, 1.0, mouse.x / maxf(1.0, size.x))
	set_process(_target != _pointer)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and is_visible_in_tree():
		_aim(get_global_transform_with_canvas().affine_inverse() * event.position)


func _paint() -> void:
	for i in _planes.size():
		var px: float = -_pointer * size.x * RANGE * DEPTH[i]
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
