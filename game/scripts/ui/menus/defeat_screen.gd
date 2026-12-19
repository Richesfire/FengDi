extends CanvasLayer
## 只暂停当前世界，保留原来的苏醒流程。
signal wake_requested
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
var _date: Label
var _wake: Button
var _page: Control
var _panel: Control


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_page = Control.new()
	add_child(_page)
	Ink.fill(_page)
	_page.draw.connect(_veil)
	_panel = Control.new()
	_page.add_child(_panel)
	_panel.size = Vector2(600,360)
	_panel.draw.connect(_rule)
	_date = Ink.label(_panel,"",18,Ink.MUTED,"serif",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_date,0,0,600,40)
	var heading := Ink.label(_panel,"战　败",70,Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(heading,0,43,600,100)
	var line := Ink.label(_panel,"你在战斗中失去了意识。",21,Ink.TEXT,"serif",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(line,0,178,600,42)
	_wake = Field.action(_panel,"苏　醒")
	_wake.name = "Wake"
	Ink.at(_wake,180,247,240,55)
	_wake.pressed.connect(_request)
	var help := Ink.label(_panel,"回车　苏醒",15,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(help,0,315,600,37)
	_page.resized.connect(_arrange)
	_arrange()


func _arrange() -> void:
	var k := minf(_page.size.x/900.0,_page.size.y/760.0)
	_panel.scale = Vector2.ONE*k
	_panel.position = ((_page.size-_panel.size*k)*.5).round()
	_page.queue_redraw()


func _veil() -> void:
	var vs := _page.size
	_page.draw_rect(Rect2(Vector2.ZERO,vs),Color("100f0ee0"))
	Ink.wash(_page,Rect2(Vector2.ZERO,vs),Color("471d1977"),.5)
	Field.fade(_page,Rect2(0,vs.y*.44,vs.x,vs.y*.56),Color("10141400"),Color("080a09ea"),true)


func _rule() -> void:
	Field.divider(_panel,Vector2(300,156),211,1)


func _request() -> void:
	if visible:
		wake_requested.emit()


func open(date: String) -> void:
	if visible:
		return
	_date.text = date
	show()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_wake.grab_focus()
	Ink.show_in(_panel,Vector2(0,10),.24)


func close() -> void:
	if not visible:
		return
	Ink.cancel(_panel)
	hide()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		_request()
