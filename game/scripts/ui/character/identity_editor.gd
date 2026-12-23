extends Control
## 角色立绘与旗面同屏。所有数据暂存在草稿，退出或取消不碰战役。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Crest := preload("res://scripts/ui/common/army_crest.gd")
const Identity := Crest.Identity
const Keys := preload("res://scripts/input/bindings.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const GROUPS := {"轮廓":["脸宽","颧骨","下颌","下巴长短"],"眉眼":["眉峰","眼距","眼尾"],"鼻口":["鼻梁","鼻尖","嘴宽","嘴角"],"须发":[]}
const SWATCHES := ["d6a079","c58e6a","b88058","a56948","8d5637","75452d"]
const MANE := ["302521","191819","492d1e","72472b","63534b","907f76"]
var draft := {}
var mode := ""
var preview: Preview
var _book
var _page := 0
var _canvas := Control.new()
var _panel := Control.new()
var _options := Control.new()
var _badge: Control
var _actions: Array[Dictionary] = []
var _changed := true
var _timer := 0.0
var _headgear := false
var _tabs: Array[Button] = []
var _samples := []
var _sliders := []
var _undo: Button
var _title: Label
var _hint: Label
var _helm: Button
var _last_drag := {}
var _original := {}


func setup(owner_, which: String) -> void:
	_book = owner_
	mode = which
	name = "IdentityEditor"
	_original = _book._game.identity[mode].duplicate()
	draft = _original.duplicate()
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	add_child(_canvas)
	_canvas.size = Vector2(1440,810)
	_canvas.draw.connect(_decoration)
	preview = Preview.new()
	preview.name = "PlayerPreview"
	preview.closeup = mode=="face"
	preview.large = true
	preview._angle = -.08 if preview.closeup else -.23
	_canvas.add_child(preview)
	if preview.closeup:
		Ink.at(preview,84,53,668,675)
	else:
		Ink.at(preview,2,75,490,668)
	_canvas.add_child(_panel)
	Ink.at(_panel,854,0,529,810)
	_title = _label(_panel,"容 貌" if preview.closeup else "军 旗",5,32,270,62,36,Ink.GOLD)
	_title.add_theme_font_override("font",Ink.font("serif"))
	_hint = _label(_panel,"",215,39,301,51,16,Ink.MUTED,RIGHT)
	_panel.add_child(_options)
	Ink.at(_options,2,104,520,515)
	if mode=="face":
		for i in GROUPS.size():
			var tab := _button(_panel,"FacialGroup"+str(i),GROUPS.keys()[i],i*130,103,126,49,_switch.bind(i),21)
			_tabs.append(tab)
		Ink.at(_options,2,165,520,456)
		_switch(0)
		_helm = _button(_canvas,"ShowHeadwear","试戴头盔",566,726,170,45,_toggle_helm,18)
		var helmet: String = _book._game.gear.hero.equip.get("头","")
		_helm.text = "试戴头盔" if helmet!="" else "查看战装"
		_helm.tooltip_text = "预览当前头盔或另一套行装，不改变已经穿戴的物品"
		_button(_canvas,"Front","正面",90,726,90,45,_rotate.bind(0.),18)
		_button(_canvas,"Profile","侧面",188,726,90,45,_rotate.bind(-1.38),18)
		_button(_canvas,"Back","背面",286,726,90,45,_rotate.bind(PI),18)
	else:
		_make_flag()
		_badge = Control.new()
		_badge.name = "FieldSample"
		_canvas.add_child(_badge)
		Ink.at(_badge,423,630,335,60)
		_badge.draw.connect(func():
			Crest.badge(_badge,draft,Vector2(55,30),21.)
			Ink.text(_badge,"直属部队",Vector2(95,30),18,Ink.PAPER)
			Crest.badge(_badge,Identity.banner("齐"),Vector2(208,30),17.,true)
			Ink.text(_badge,"盟军",Vector2(240,30),17,Ink.MUTED))
		_label(_canvas,"按住人物左右拖动，可转身查看",87,731,500,40,17,Ink.MUTED)
	_undo = _button(_panel,"Undo","撤销",0,648,133,43,_pop,19)
	_button(_panel,"Shuffle","随机",190,648,126,43,_shuffle,19)
	_button(_panel,"Reset","恢复默认",374,648,141,43,_reset,19)
	_button(_panel,"Discard","取消　Esc",0,718,174,54,_book._dismiss,20)
	var apply := _button(_panel,"ApplyIdentity","完  成",219,716,298,56,_apply,24)
	apply.add_theme_color_override("font_color",Ink.PAPER)
	apply.draw.connect(func(): Ink.rule(apply,Vector2(8,53),Vector2(289,53),.85))
	resized.connect(_layout)
	_layout()
	_redraw()
	_fit()
	Ink.show_in(_panel,Vector2(34,0),.2)


func _layout() -> void:
	var k := minf(size.x/1440.,size.y/810.)
	_canvas.scale = Vector2.ONE*k
	_canvas.position = (size-_canvas.size*k)*.5
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("111718f8"))
	var edge := _canvas.position.x+804.*_canvas.scale.x
	draw_rect(Rect2(edge,0,size.x-edge,size.y),Color("101210f5"))
	draw_line(Vector2(edge,0),Vector2(edge,size.y),Ink.BRASS,1.)


func _decoration() -> void:
	var focus := Vector2(403,348)
	for i in range(18,0,-1):
		_canvas.draw_circle(focus,26.*i,Color("a1805310"))
	for radius in [290,297,349]:
		_canvas.draw_arc(focus,radius,-PI,PI,128,Color("cca97622"),1.25,true)
	for i in 64:
		var d := Vector2.from_angle(i*TAU/64.)
		_canvas.draw_line(focus+d*300.,focus+d*(312. if i%4==0 else 305.),Color("ddb57936"))
	for y in [98.,634.,705.]:
		Ink.rule(_canvas,Vector2(856,y),Vector2(1372,y),.55,y==98.)
	_canvas.draw_rect(Rect2(1075,716,294,56),Color("773024"))
	if mode=="flag":
		Crest.hanging(_canvas,draft,Rect2(359,121,342,466))
		Ink.text(_canvas,Identity.MARKS[draft.mark],Vector2(391,711),25,Ink.GOLD,"script",MID,289)
	else:
		Ink.text(_canvas,"按住人物转身",Vector2(375,749),16,Ink.MUTED,"body",MID,191)


func _label(root: Control, title: String, x: int, y: int, w: int, h: int, px: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Ink.label(root,title,px,color,"body",align)
	Ink.at(label,x,y,w,h)
	return label


func _button(root: Control, id: String, title: String, x: int, y: int, w: int, h: int, fn: Callable, px := 18) -> Button:
	var b := Ink.button(root,title,px)
	b.name = id
	b.pressed.connect(fn)
	Ink.at(b,x,y,w,h)
	return b


func _switch(which: int) -> void:
	if which<0 or which>=_tabs.size():
		return
	_page = which
	_samples.clear()
	_sliders.clear()
	_book._erase(_options)
	for i in _tabs.size():
		_tabs[i].add_theme_color_override("font_color",Ink.GOLD if i==which else Ink.MUTED)
	var rows: Array = GROUPS.values()[which]
	if which==3:
		_options_row("发髻","knot",Identity.KNOTS,16)
		_options_row("须髯","beard",Identity.BEARDS,153)
		_label(_options,"须发颜色",6,280,191,38,20,Ink.PAPER)
		_colors("hair",MANE,6,334,6,69,51)
		_label(_options,"戴盔时收起发髻，卸盔后恢复。",8,398,495,44,16,Ink.MUTED)
	else:
		for i in rows.size():
			_slider(rows[i],rows[i],16+i*75,-100,100)
		if which==0:
			_label(_options,"肤色",6,323,191,38,20,Ink.PAPER)
			_colors("skin",SWATCHES,6,375,6,69,51)
		else:
			_label(_options,"沿滑杆左右调整，零点还原原有轮廓。",6,363,505,40,16,Ink.MUTED)
	_redraw()


func _options_row(title: String, key: String, strings: Array, y: int) -> void:
	_label(_options,title,6,y,240,38,20,Ink.PAPER)
	var span := floori(516./strings.size())
	for i in strings.size():
		var b := _button(_options,key+str(i),strings[i],3+i*span,y+50,span-4,47,_choose.bind(key,i),18)
		b.draw.connect(_mark.bind(b,key,i))
		_samples.append(b)


func _mark(b:Button,key:String,index:int) -> void:
	if draft[key]==index:
		b.draw_line(Vector2(10,44),Vector2(b.size.x-10,44),Ink.GOLD,2.)


func _make_flag() -> void:
	for i in Identity.MARKS.size():
		var b := _button(_options,"Mark"+str(i),"",4+(i%6)*86,4+floori(i/6.)*60,77,57,_choose.bind("mark",i))
		b.tooltip_text = Identity.MARKS[i]
		b.accessibility_name = b.tooltip_text
		b.draw.connect(_draw_mark.bind(b,i))
		for sig in [b.mouse_entered,b.mouse_exited,b.focus_entered,b.focus_exited]:
			sig.connect(b.queue_redraw)
		_samples.append(b)
	_slider("纹样大小","scale",253,56,100)
	for i in 2:
		var y := 318+98*i
		_label(_options,"旗底" if i==0 else "纹样",5,y,80,76,20,Ink.PAPER)
		_colors("field" if i==0 else "ink",Identity.INKS,82,y,9,45,35)
	_button(_options,"Swap","互换",0,393,75,33,_swap,16)


func _draw_mark(b: Button, index: int) -> void:
	var chosen: bool = draft.mark==index
	var rect := Rect2(Vector2(4,2),b.size-Vector2(8,4))
	b.draw_rect(rect,Color(Identity.INKS[draft.field]) if chosen else Color("3d37299b") if b.is_hovered() else Color("292b2680"))
	if chosen or b.has_focus():
		b.draw_rect(rect,Ink.GOLD if chosen else Ink.RULE,false,1.5)
	Crest.seal(b,index,b.size*.5,44,Color(Identity.INKS[draft.ink]) if chosen else Ink.PAPER if b.is_hovered() else Ink.MUTED)


func _colors(key: String, colors: Array, x: int, y: int, columns: int, step: int, h: int) -> void:
	for i in colors.size():
		var b := _button(_options,key+str(i),"",x+i%columns*step,y+floori(i/float(columns))*(h+5),step-6,h,_choose.bind(key,i))
		b.accessibility_name = key+str(i)
		b.draw.connect(_swatch.bind(b,key,i,Color(colors[i])))
		for sig in [b.mouse_entered,b.mouse_exited,b.focus_entered,b.focus_exited]:
			sig.connect(b.queue_redraw)
		_samples.append(b)


func _swatch(b:Button,key:String,index:int,tone:Color) -> void:
	var r := Rect2(Vector2(2,2),b.size-Vector2(4,4))
	b.draw_rect(r,tone)
	b.draw_rect(r,Ink.RULE,false)
	if draft[key]==index or b.has_focus() or b.is_hovered():
		b.draw_rect(r.grow(2),Ink.GOLD if draft[key]==index else Ink.MUTED,false,2.)
	if draft[key]==index:
		Ink.diamond(b,b.size*.5,4.,Ink.DARK if tone.get_luminance()>.52 else Ink.PAPER)


func _slider(title:String, key:String,y:int,lo:int,hi:int) -> void:
	_label(_options,title,5,y,139,50,19,Ink.PAPER)
	var value := _label(_options,"",447,y,64,50,16,Ink.GOLD,RIGHT)
	var slider := HSlider.new()
	slider.name = "Adjust"+key
	slider.min_value = lo
	slider.max_value = hi
	slider.step = 1
	slider.value = draft[key]
	slider.scrollable = false
	slider.mouse_default_cursor_shape = CURSOR_HSIZE
	slider.accessibility_name = title
	_options.add_child(slider)
	Ink.at(slider,129,y+7,309,36)
	for state in ["slider","grabber_area","grabber_area_highlight"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Ink.BRASS if state!="slider" else Color("54534a")
		style.content_margin_top = 1.5
		style.content_margin_bottom = 1.5
		slider.add_theme_stylebox_override(state,style)
	slider.drag_started.connect(func(): _last_drag = draft.duplicate())
	slider.drag_ended.connect(func(moved:bool):
		if moved and not _last_drag.is_empty() and _last_drag!=draft:
			_remember(_last_drag)
		_last_drag = {}
		_redraw())
	slider.value_changed.connect(func(v: float):
		if _last_drag.is_empty():
			_remember(draft)
		draft[key] = roundi(v)
		_redraw())
	_sliders.append([key,slider,value])


func _remember(old: Dictionary) -> void:
	if _actions.is_empty() or _actions.back()!=old:
		_actions.append(old.duplicate())
	if _actions.size()>60:
		_actions.pop_front()


func _pop() -> void:
	if _actions.is_empty():
		return
	draft = _actions.pop_back()
	_redraw()


func _choose(key:String,index:int) -> void:
	if draft[key]!=index:
		_remember(draft)
		draft[key] = index
		_redraw()


func _swap() -> void:
	_remember(draft)
	var old: int = draft.field
	draft.field = draft.ink
	draft.ink = old
	_redraw()


func _shuffle() -> void:
	_remember(draft)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if mode=="flag":
		draft.mark = rng.randi_range(0,Identity.MARKS.size()-1)
		draft.field = rng.randi_range(0,Identity.INKS.size()-1)
		draft.ink = 7 if Color(Identity.INKS[draft.field]).get_luminance()<.46 else 0
		draft.scale = rng.randi_range(72,98)
	else:
		for key: String in Identity.SHAPES:
			draft[key] = rng.randi_range(-78,78)
		for key in ["skin","knot","hair","beard"]:
			draft[key] = rng.randi_range(0,Identity._limits(key).y)
	_redraw()


func _reset() -> void:
	_remember(draft)
	draft = Identity.initial()[mode]
	_redraw()


func _redraw() -> void:
	_changed = true
	for button: Button in _samples:
		button.queue_redraw()
	for entry: Array in _sliders:
		var v: int = draft[entry[0]]
		entry[1].set_value_no_signal(v)
		entry[2].text = ("%d%%" if mode=="flag" else "%+d") % v
	if _undo:
		_undo.disabled = _actions.is_empty()
	_hint.text = "尚未保存" if _original!=draft else ("手持与行装不变" if mode=="face" else "直属部队共用")
	if _badge:
		_badge.queue_redraw()
	_canvas.queue_redraw()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer<=0. and _changed and is_instance_valid(preview):
		_fit()
		_timer = .050


func _toggle_helm() -> void:
	_headgear = not _headgear
	_helm.text = "只看容貌" if _headgear else "试戴头盔" if _book._gear.hero.equip.get("头","")!="" else "查看战装"
	_fit()


func _rotate(to: float) -> void:
	preview._angle = to
	preview._show_pose()


func _fit() -> void:
	_changed = false
	if mode=="flag" and not preview.face.is_empty():
		return
	var gear = _book._game.gear
	var wearing: Dictionary = gear.bag.equipped_by("player")
	if mode=="face":
		if not _headgear:
			wearing.erase("头")
		elif not wearing.has("头"):
			wearing = gear.snapshot_for("war").equipped
		preview.face = draft.duplicate()
		preview.fit(wearing)
	else:
		preview.face = _book._game.identity.face
		_book.fit_model(preview,wearing,"")


func _apply() -> void:
	var next: Dictionary = _book._game.identity.duplicate(true)
	next[mode] = draft.duplicate()
	var valid := Identity.checked(next)
	if valid.is_empty():
		_hint.text = "造型参数超出范围"
		return
	_book._send("save_identity",mode)


func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var code := Keys.code(event)
		if code==KEY_ESCAPE or (mode=="flag" and code==KEY_B) or (mode=="face" and code==KEY_V):
			get_viewport().set_input_as_handled()
			_book._dismiss()
		elif event.ctrl_pressed and event.keycode==KEY_Z:
			_pop()
			get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()
		_book._dismiss()
