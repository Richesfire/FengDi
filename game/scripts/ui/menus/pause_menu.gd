extends Control
## 游戏内暂停。保持原来的世界暂停和鼠标收放顺序。
signal resume_requested
signal save_requested
signal load_requested
signal settings_requested
signal menu_requested
signal quit_requested
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Choices := preload("res://scripts/ui/common/ink_choices.gd")
var _panel: Control
var nav: Choices
var _heading: Label
var _hint: Label
var _k := 1.0


func _ready() -> void:
	Ink.fill(self)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	_panel=Control.new()
	add_child(_panel)
	_panel.draw.connect(_adorn)
	_heading=Ink.label(_panel, "暂　停", 51, Ink.PAPER, "script", HORIZONTAL_ALIGNMENT_CENTER)
	nav=Choices.new()
	_panel.add_child(nav)
	nav.populate(["继续游戏", "保存游戏", "载入游戏", "设　　置", "返回主菜单", "退出游戏"],
			[resume_requested.emit, save_requested.emit, load_requested.emit, settings_requested.emit, menu_requested.emit, quit_requested.emit])
	_hint=Ink.label(_panel, "Esc　返回游戏", 16, Ink.MUTED, "body", HORIZONTAL_ALIGNMENT_CENTER)
	resized.connect(_arrange)
	visibility_changed.connect(_wake)
	_arrange()


func _arrange() -> void:
	Ink.cancel(_panel)
	_k = clampf(minf(size.x/780.0, size.y/830.0), .55, 2.1)
	var w := minf(452*_k, size.x*.94)
	var h := 593*_k
	Ink.at(_panel,(size.x-w)*.5,(size.y-h)*.5,w,h)
	_heading.add_theme_font_size_override("font_size",roundi(51*_k))
	_hint.add_theme_font_size_override("font_size",maxi(13,roundi(16*_k)))
	Ink.at(_heading,0,12*_k,w,77*_k)
	Ink.at(nav,0,130*_k,w,261*_k)
	nav.layout(56*_k,roundi(29*_k))
	Ink.at(_hint,0,517*_k,w,39*_k)
	_panel.queue_redraw()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("101514ac"))
	Ink.wash(self,Rect2(size.x*.12,0,size.x*.76,size.y),Color("080d0dde"),.5)


func _adorn() -> void:
	var w:=_panel.size.x
	for y in [103.,492.]:
		var pos:=Vector2(w*.5,y*_k)
		var reach:=Vector2(w*.405,0)
		for sg in [-1,1]:
			Ink.rule(_panel,pos+Vector2(sg*18*_k,0),pos+reach*sg,.78)
		Ink.diamond(_panel,pos,7*_k,Ink.GOLD,true)
		Ink.diamond(_panel,pos,2.8*_k,Ink.GOLD)


func _wake() -> void:
	if visible:
		nav.restore_focus.call_deferred()
		Ink.show_in(_panel,Vector2(0,15*_k),.2)
	else:
		Ink.cancel(_panel)


func open() -> void:
	nav.choose(0)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()


func close() -> void:
	hide()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume_requested.emit()
