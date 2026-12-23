extends CanvasLayer
const Keys := preload("res://scripts/input/bindings.gd")
## 只暂停当前世界，保留原来的苏醒流程。
signal wake_requested
signal retreat_requested
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
var _date: Label
var _wake: Button
var _retreat: Button
var _status: Label
var _help: Label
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
	_panel.size = Vector2(690,396)
	_panel.draw.connect(_rule)
	_date = Ink.label(_panel,"",18,Ink.MUTED,"serif",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_date,0,0,690,40)
	var heading := Ink.label(_panel,"战　败",70,Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(heading,0,43,690,100)
	_status = Ink.label(_panel,"",21,Ink.TEXT,"serif",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_status,0,176,690,42)
	_wake = Field.action(_panel,"苏　醒")
	_wake.name = "Wake"
	Ink.at(_wake,180,247,240,55)
	_wake.pressed.connect(_request)
	_retreat = Field.action(_panel,"",false)
	_retreat.name = "WithdrawToTown"
	_retreat.clip_text = true
	_retreat.pressed.connect(func(): retreat_requested.emit())
	Ink.at(_retreat,306,245,355,55)
	_help = Ink.label(_panel,"",16,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_help,0,311,690,66)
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
	Field.divider(_panel,Vector2(345,156),211,1)


func _request() -> void:
	if visible:
		wake_requested.emit()


func open(date: String, destination := "", losses := "") -> void:
	if visible:
		return
	_date.text = date
	_status.text = losses if losses!="" else "你在战斗中失去了意识。"
	_retreat.visible = destination != ""
	_retreat.text = destination
	_wake.text = "就地苏醒"
	Ink.at(_wake,30 if _retreat.visible else 225,245,250 if _retreat.visible else 240,55)
	_help.text = "回车就地苏醒，恢复 1 点生命。"
	if _retreat.visible:
		_help.text += "\n撤回不另收费，途中照常消耗粮饷。进城按 %s 可接驿书。"%Keys.caption("post")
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
		if _retreat.is_visible_in_tree() and _retreat.has_focus():
			retreat_requested.emit()
		else:
			_request()
