extends Node
## 朱印硬件指针。箭尖始终落在 (2,2)，只有尾印参与悬停和按压动效。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const TIP := Vector2(2,2)
const STEPS := 8
const HOVER_TIME := 0.15
const PRESS_TIME := 0.18
const HEAD := """
<path d="M2 2L24 14.5 14.5 15.5 10 25Z" fill="#17201f" stroke="#151918" stroke-width="2.8"/>
<path d="M2 2L24 14.5 14.5 15.5 10 25Z" fill="#182120" stroke="#faf1d9" stroke-width="1.35"/>
"""
const SEAL := """<g transform="translate(%.3f %.3f) rotate(%.3f 20 21)"><path d="M16.8 17.8H23.2V24.2H16.8Z" fill="#f27455" stroke="#151918" stroke-width="1.1"/></g>"""
const TEXT := """<path d="M13 5H23M18 5V31M13 31H23" stroke="#151918" stroke-width="4"/><path d="M13 5H23M18 5V31M13 31H23" stroke="#faf1d9" stroke-width="1.8"/>"""
const RESIZE := """<path d="M2 18L10 12V17H26V12L34 18 26 24V19H10V24Z" fill="#faf1d9" stroke="#151918" stroke-width="1.3"/>"""

var _frames: Array[Texture2D] = []
var _shown := {}
var _hover := 0.0
var _press := 0.0


static func glyph(step: int) -> String:
	var progress := float(step)/STEPS
	var shift := 1.3*minf(progress,1.0)
	return HEAD + SEAL % [shift,shift,45.0*progress]


static func render(body: String) -> Image:
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="36" height="36" viewBox="0 0 36 36"><g stroke-linejoin="round" stroke-linecap="round" fill="none">'+body+'</g></svg>'
	if image.load_svg_from_string(svg,5.0)!=OK:
		return null
	image.resize(36,36,Image.INTERPOLATE_LANCZOS)
	return image


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name()=="headless":
		set_process(false)
		set_process_input(false)
		return
	# 只在进场时生成贴图。静止时不重复向系统提交相同的指针。
	for step in range(2*STEPS+1):
		_frames.append(ImageTexture.create_from_image(render(glyph(step))))
	for shape in [Input.CURSOR_ARROW,Input.CURSOR_POINTING_HAND,Input.CURSOR_DRAG]:
		_set_frame(shape,0)
	# 两种拖放结果共用朱印，由目标格位高亮提示能否放下。
	for shape in [Input.CURSOR_CAN_DROP,Input.CURSOR_FORBIDDEN]:
		_set_frame(shape,STEPS)
	for pair in [[Input.CURSOR_IBEAM,TEXT],[Input.CURSOR_HSIZE,RESIZE]]:
		Input.set_custom_mouse_cursor(ImageTexture.create_from_image(render(pair[1])),pair[0],Vector2(18,18))


func _set_frame(shape: Input.CursorShape, step: int) -> void:
	if _shown.get(shape,-1)!=step:
		Input.set_custom_mouse_cursor(_frames[step],shape,TIP)
		_shown[shape] = step


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT \
			and Input.mouse_mode in [Input.MOUSE_MODE_VISIBLE,Input.MOUSE_MODE_CONFINED] and not Ink.reduced_motion:
		_press = 1.0


func _advance(delta: float, active: bool) -> int:
	var target := 1.0 if active else 0.0
	if Ink.reduced_motion:
		_hover = target
		_press = 0.0
	else:
		_hover = move_toward(_hover,target,delta/HOVER_TIME)
		_press = move_toward(_press,0.0,delta/PRESS_TIME)
	return roundi(STEPS*(smoothstep(0.0,1.0,_hover)+_press*_press))


func _process(delta: float) -> void:
	if Input.mouse_mode not in [Input.MOUSE_MODE_VISIBLE,Input.MOUSE_MODE_CONFINED]:
		_hover = 0.0
		_press = 0.0
		return
	var shape := Input.get_current_cursor_shape()
	if shape not in [Input.CURSOR_ARROW,Input.CURSOR_POINTING_HAND,Input.CURSOR_DRAG]:
		_press = 0.0
		return
	var active := shape!=Input.CURSOR_ARROW
	if not active:
		var control := get_viewport().gui_get_hovered_control()
		active = control is BaseButton and not control.disabled
	_set_frame(shape,_advance(delta,active))
