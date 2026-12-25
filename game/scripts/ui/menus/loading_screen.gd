extends CanvasLayer
## 共享现有风物图。只显示主场景报告的阶段与进度，不模拟倒计时。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Scape := preload("res://scripts/ui/menus/ink_landscape.gd")
var boot_label: Label
var boot_bar: Control
var _page: Control
var _veil: Control
var _boot_progress := 0.0
var _phase := 0.0
var _travel := false
var _k := 1.0


func _init(logo_only := false) -> void:
	layer = 200
	if logo_only:
		# 引擎启动图和启动后的首帧共用同一 PNG，按原比例居中。
		var background := ColorRect.new()
		background.color = ProjectSettings.get_setting("application/boot_splash/bg_color")
		_page = background
		add_child(_page)
		Ink.fill(_page)
		var image := Image.new()
		var file: String = ProjectSettings.get_setting("application/boot_splash/image")
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(file)) == OK:
			var logo := TextureRect.new()
			logo.texture = ImageTexture.create_from_image(image)
			logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_page.add_child(logo)
			Ink.fill(logo)
		return
	_page = Control.new()
	add_child(_page)
	Ink.fill(_page)
	_page.mouse_filter = Control.MOUSE_FILTER_STOP
	var land := Scape.new()
	land.quiet = true
	_page.add_child(land)
	_veil = Control.new()
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(_veil)
	Ink.fill(_veil)
	_veil.draw.connect(_paint.bind(_veil))
	boot_bar = Control.new()
	boot_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(boot_bar)
	boot_bar.draw.connect(_progress)
	boot_label = Ink.label(_page,"",18,Ink.TEXT,"serif")
	boot_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_page.resized.connect(_layout)


func take_logo() -> Control:
	# 仅交接初次启动的画面，行旅和存档的进度页仍由本层管理。
	assert(boot_bar == null)
	remove_child(_page)
	return _page


func _ready() -> void:
	if boot_bar == null:
		set_process(false)
		return
	_layout()
	set_process(not Ink.reduced_motion)


func _layout() -> void:
	var vs := _page.size
	_k = clampf(minf(vs.x/1340.0,vs.y/820.0),.54,2.6)
	var left := vs.x*.073
	var span := vs.x-2.0*left
	Ink.at(boot_bar,left,vs.y-94*_k,span,30*_k)
	Field.size_text(boot_label,20*_k,14)
	Ink.at(boot_label,left,vs.y-163*_k,span-90*_k,63*_k)
	boot_bar.queue_redraw()


func _paint(c: Control) -> void:
	var s := c.size
	var k := _k
	var x := s.x*.073
	var y := s.y*.385
	Field.fade(c,Rect2(0,0,s.x*.7,s.y),Color("0a1514c9"),Color("09131000"))
	Field.fade(c,Rect2(0,s.y*.52,s.x,s.y*.48),Color("0f161500"),Color("080e0efa"),true)
	var title := "行旅" if _travel else "锋镝"
	Ink.text(c,title,Vector2(x-3*k,y),116*k,Color("f6e4c3"),"title")
	Field.seal(c,Vector2(x+244*k,y-29*k),"在途" if _travel else "秦末",k)
	Ink.rule(c,Vector2(x,y+80*k),Vector2(x+270*k,y+80*k))
	Ink.text(c,"山河舆图" if not _travel else "山川驿路",Vector2(x,y+112*k),22*k,Ink.GOLD,"script")


func _process(delta: float) -> void:
	if Ink.reduced_motion:
		set_process(false)
		return
	_phase = fmod(_phase + delta * 2.3,TAU)
	boot_bar.queue_redraw()


func _progress() -> void:
	var w := boot_bar.size.x
	var y := boot_bar.size.y*.5
	var pointer := Vector2(w*_boot_progress,y)
	boot_bar.draw_line(Vector2(0,y),Vector2(w,y),Color("b599704d"),2)
	boot_bar.draw_line(Vector2(0,y),pointer,Ink.GOLD,2)
	for i in 5:
		var pt := Vector2(w*i/4.0,y)
		Ink.diamond(boot_bar,pt,3*_k,Ink.GOLD if pt.x<=pointer.x else Ink.BRASS)
	Ink.diamond(boot_bar,pointer,(8+sin(_phase))*_k,Ink.GOLD,true)
	Ink.diamond(boot_bar,pointer,4*_k,Ink.PAPER)
	var status := "%d%%" % roundi(100*_boot_progress) if _boot_progress > 0 else ""
	Ink.text(boot_bar,status,Vector2(0,-34*_k),22*_k,Ink.GOLD,"serif",HORIZONTAL_ALIGNMENT_RIGHT,w)


func set_message(text: String) -> void:
	if boot_label == null: return
	if text.begins_with("正在前往") and not _travel:
		_travel = true
		_veil.queue_redraw()
	boot_label.text = text.replace("正在烘焙世界地图……","正在绘制舆图……").replace("正在生成地形……","正在铺展山河……")


func set_progress(value: float) -> void:
	if boot_bar == null: return
	_boot_progress = clampf(value,0,1)
	boot_bar.queue_redraw()
