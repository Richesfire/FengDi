extends Control
## 主菜单独立的小世界。切景时留住上一帧，下一景绘制完成才揭开。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const VIEWS := [
	["逐鹿中原", "central_plains"],
	["秦地城阙", "qin_gate"],
	["坊市人家", "market_lane"],
	["漠北骑射", "steppe"],
	["爱琴潮生", "aegean"],
	["尼罗夕照", "nile"],
]
const FOLDER := "res://scenes/showcase/"
const WIPE := preload("res://scenes/showcase/silk_fade.gdshader")
signal glance(amount: float)
var scene_index := 0
var shown := -1
var _pointer := 0.0
var _target := 0.0
var _stage: Node3D
var _screen: TextureRect
var _previous: TextureRect
var _change: Tween
var _queued := false
var _serial := 0
var _revealing := false
var _still := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	Ink.fill(self)
	clip_contents = true
	resized.connect(_arrange)
	visibility_changed.connect(_wake)
	_wake()


func _arrange() -> void:
	if _screen:
		# 高分屏只限制三维渲染分辨率，标题文字仍按屏幕像素绘制。
		var k := minf(1., minf(2048. / maxf(1.,size.x),1152. / maxf(1.,size.y)))
		_viewport(_screen).size = Vector2i((size*k).round()).maxi(2)
		_pose()


func _viewport(surface: TextureRect) -> SubViewport:
	return surface.get_child(0) as SubViewport


func _wake() -> void:
	var awake := is_visible_in_tree() and not _still
	set_process_input(awake)
	if not awake:
		_pointer = 0.
		_target = 0.
		glance.emit(0.)
		if not is_visible_in_tree():
			_release()
		elif _screen:
			_freeze(_screen, true)
		set_process(false)
		return
	if _screen:
		_freeze(_screen, false)
	_aim(get_local_mouse_position())
	_request()


func hold(value: bool) -> void:
	_still = value
	_wake()


func _release() -> void:
	_serial += 1
	if _change:
		_change.kill()
	_change = null
	_revealing = false
	for surface in [_screen, _previous]:
		if is_instance_valid(surface):
			surface.queue_free()
	_screen = null
	_previous = null
	_stage = null
	shown = -1
	_queued = false


func _freeze(surface: TextureRect, stop: bool) -> void:
	var vp := _viewport(surface)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED if stop else SubViewport.UPDATE_ALWAYS
	vp.process_mode = Node.PROCESS_MODE_DISABLED if stop else Node.PROCESS_MODE_INHERIT


func select_scene(index: int) -> void:
	if index < 0 or index >= VIEWS.size():
		return
	scene_index = index
	_request()


func _request() -> void:
	if _still or not is_visible_in_tree() or _revealing or _queued:
		return
	if shown == scene_index:
		_pose()
		return
	_queued = true
	_open.call_deferred(_serial)


func _open(ticket:int) -> void:
	if ticket != _serial:
		return
	_queued = false
	if _still or not is_visible_in_tree() or shown == scene_index:
		return
	var path := FOLDER + str(VIEWS[scene_index][1]) + ".tscn"
	var scene := load(path) as PackedScene
	if not scene:
		push_error("无法读取主页风景 " + path)
		return
	_mount(scene)


func _mount(scene: PackedScene) -> void:
	_revealing = true
	_serial += 1
	var ticket := _serial
	_previous = _screen
	if _previous:
		_freeze(_previous, true)
	_screen = TextureRect.new()
	_screen.name = "Vista" + str(scene_index)
	_screen.mouse_filter = MOUSE_FILTER_IGNORE
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	add_child(_screen)
	Ink.fill(_screen)
	if _previous:
		move_child(_screen,0)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.gui_disable_input = true
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_screen.add_child(vp)
	_screen.texture = vp.get_texture()
	_stage = scene.instantiate()
	_stage.set("drift",false)
	vp.add_child(_stage)
	_arrange()
	shown = scene_index
	if DisplayServer.get_name()=="headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
	if ticket != _serial or not is_inside_tree():
		return
	if not _previous or Ink.reduced_motion:
		_done()
		return
	var veil := ShaderMaterial.new()
	veil.shader = WIPE
	_previous.material = veil
	_change = create_tween()
	_change.tween_method(func(p: float): veil.set_shader_parameter("progress",p),0.,1.,.86)
	_change.tween_callback(_done)


func _done() -> void:
	if _previous:
		_previous.queue_free()
	_previous = null
	_change = null
	_revealing = false
	_request()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_aim(get_global_transform_with_canvas().affine_inverse()*event.position)


func _aim(where: Vector2) -> void:
	_target = smoothstep(.61,1.,where.x/maxf(1.,size.x))
	if Ink.reduced_motion:
		_pointer = 0.
		_pose()
		glance.emit(_target)
	else:
		set_process(true)


func _pose() -> void:
	if _stage:
		_stage.pan(_pointer, size.aspect() if size.y>0 else 1.78)


func _process(delta: float) -> void:
	var goal := 0. if Ink.reduced_motion else _target
	if _pointer != goal:
		_pointer = lerpf(_pointer,goal,1.-exp(-delta*7.8))
		if absf(_pointer-goal) < .0006:
			_pointer = goal
		_pose()
		glance.emit(_pointer)
	set_process(_pointer != goal)
