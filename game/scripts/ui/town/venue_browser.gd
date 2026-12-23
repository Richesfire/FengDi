extends Control
## 城务的第二层只有一组浮动卡片。人物的悬停、点选和快速拜访都按当日同一个人解析。
signal chosen(kind: String, reference: String, speaker: String, index: int)
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const Visits := preload("res://scripts/settlements/town_visits.gd")
const Speech := preload("res://scripts/ui/town/town_dialogue.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const COLORS := [Ink.PAPER,Color("f8cf77"),Color("f7a58c"),Color("83d2bb"),Color("edbc80"),Ink.MUTED]
const SYMBOL := {"inn":0,"tavern":0,"guest":1,"merc":2,"worker":3}
const TEXT := Ink.PAPER
const SOFT := Ink.MUTED
const ACCENT := Ink.GOLD
const M := HORIZONTAL_ALIGNMENT_CENTER
const SIDE := 198.
const PORTRAIT := 236.
const GAP := 18.
const START := Vector2(294.,80.)
var kind := ""
var day := -1
var _game
var _book
var _menu
var _options: Array[Button] = []
var _figures := []
var _selection := 0
var _across := 1
var _hint: Panel
var _title: Label
var _detail: Label
var _lit := -1
var _image: Texture2D
var _cursor := -1
var _pressed := -1
var _badge: ColorRect
var _styles: Array[StyleBoxFlat] = []
var _flow: Tween


func _card_style(fill: Color, edge: Color, width: int, shadow: int) -> StyleBoxFlat:
	var skin := StyleBoxFlat.new()
	skin.bg_color = fill
	skin.border_color = edge
	skin.set_border_width_all(width)
	skin.set_corner_radius_all(3)
	skin.shadow_color = Color("060a0b8c")
	skin.shadow_offset = Vector2(1,2)
	skin.shadow_size = shadow
	return skin


func unfold(menu, book, game, sites: Array, page: String, index: int) -> void:
	_menu = menu
	_game = game
	_book = book
	kind = page
	day = game.market.day()
	name = "VenueFlyout"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image = Ink.art("town_profiles")
	_styles = [_card_style(Color("141b1cf5"),Color("756448"),1,4),
			_card_style(Color("382f23f8"),Ink.GOLD,1,5),
			_card_style(Color("5b3022"),Ink.GOLD,1,2),
			_card_style(Color("171b1bf1"),Color("5e594e"),1,2)]
	var shops := sites.filter(func(it): return it.role==kind and it.ref.get_slice("/",0)==menu.place_id)
	if kind=="official" and not shops.is_empty():
		for person: Dictionary in _game.visits.officials(_game,shops[0]):
			_officer(shops[0],person)
	else:
		for shop: Dictionary in shops:
			_lodge(shop)
	_make_hint()
	_mark(clampi(index,0,maxi(0,_options.size()-1)))
	adjust(true)


func adjust(animate := false) -> void:
	if _flow and _flow.is_valid():
		_flow.kill()
	_preview(-1)
	var span: Vector2 = (get_viewport_rect().size-_menu.position)/_menu.scale
	var side := PORTRAIT if kind=="official" else SIDE
	var count := maxi(1,_options.size())
	var fit := clampi(floori((span.x-START.x-3.+GAP)/(side+GAP)),1,6)
	# 六家店优先一行六张。窄屏均分两行，避免最后一张单独占一行。
	var rows := ceili(float(count)/fit)
	_across = ceili(float(count)/rows)
	size = Vector2(_across*(side+GAP)-GAP,rows*(side+GAP)-GAP)
	position = Vector2(START.x,clampf(START.y,8.,maxf(8.,span.y-size.y-18.)))
	var moving := animate and not Ink.reduced_motion
	if moving:
		_flow = create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	for i in _options.size():
		var card := _options[i]
		var col := i%_across
		var row := floori(float(i)/_across)
		var at := Vector2(col*(side+GAP),row*(side+GAP))
		card.position = at
		card.modulate.a = 1.
		if moving:
			var delay := .033*col+.057*row
			card.position = at+Vector2(-76.-col*13.,8.+row*4.)
			card.modulate.a = 0.
			_flow.tween_property(card,"position",at,.245).set_delay(delay)
			_flow.tween_property(card,"modulate:a",1.,.157).set_delay(delay)


func retire() -> void:
	# 切换同级业务时，旧卡片只留下退场画面，不再响应悬停和点击。
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	name = "ClosingVenues"
	if _flow and _flow.is_valid():
		_flow.kill()
	_preview(-1)
	if Ink.reduced_motion or not is_visible_in_tree():
		hide()
		queue_free()
		return
	_flow = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel()
	_flow.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for i in _options.size():
		var card := _options[i]
		var delay := .012*(_across-1-i%_across)
		_flow.tween_property(card,"position:x",card.position.x-72.,.125).set_delay(delay)
		_flow.tween_property(card,"modulate:a",0.,.105).set_delay(delay)
	_flow.chain().tween_callback(queue_free)


func contains_card(at: Vector2) -> bool:
	for card in _options:
		if card.get_global_rect().has_point(at): return true
	return false


func _make_hint() -> void:
	_hint = Panel.new()
	_hint.name = "PersonSummary"
	add_child(_hint)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.size = Vector2(296,118)
	var style: StyleBoxFlat = _book._box(Color("101719fc"),Ink.BRASS)
	style.set_corner_radius_all(3)
	style.shadow_color = Color("0403029d")
	style.shadow_size = 8
	_hint.add_theme_stylebox_override("panel",style)
	_badge = ColorRect.new()
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.position = Vector2(0,1)
	_badge.size = Vector2(4,116)
	_hint.add_child(_badge)
	_title = _book._label(_hint,"",18,8,263,35,20,Ink.GOLD)
	_detail = _book._note(_hint,"",18,48,263,65,15,Ink.PAPER)
	_detail.add_theme_constant_override("line_spacing",3)
	_hint.hide()


func _preview(ix: int) -> void:
	if not _hint or _lit==ix:
		return
	var last := _lit
	_lit = ix
	if last>=0:
		_figures[last].icon.queue_redraw()
	if ix<0:
		_hint.hide()
		return
	var data: Dictionary = _figures[ix]
	var icon := data.icon as Control
	icon.queue_redraw()
	_title.text = data.title
	_title.add_theme_color_override("font_color",COLORS[data.glyph] if data.glyph!=5 else Ink.MUTED)
	_badge.color = COLORS[data.glyph]
	_detail.text = data.description
	var at: Vector2 = icon.get_parent().position+icon.position
	# 介绍紧贴卡片外沿。首排留出罗盘，次排放在下方，避免遮住店名和同排住客。
	var span: Vector2 = (get_viewport_rect().size-_menu.position)/_menu.scale-position
	var top: float = -_menu.position.y/_menu.scale.y-position.y
	var x := at.x+icon.size.x*.5-_hint.size.x*.5
	var y := -_hint.size.y-7.
	if icon.get_parent().position.y>1. or y<top+4.:
		y = size.y+8.
	_hint.position = Vector2(clampf(x,-12.,span.x-_hint.size.x-9.),clampf(y,top+4.,span.y-_hint.size.y-9.)).round()
	if not _hint.visible:
		Ink.show_in(_hint,Vector2.ZERO,.095)
	_hint.show()


func _panel(key: String, side: float, caption: String, shop: Dictionary, visitor := "", absence := "") -> Button:
	var ix := _options.size()
	var b: Button = _book._button(self,key,"",0,0,side,side,_caption_pressed.bind(ix),false,absence!="")
	b.focus_mode = Control.FOCUS_NONE
	b.accessibility_name = caption
	b.set_meta("address",shop.ref)
	b.set_meta("person",visitor)
	b.set_meta("people",[])
	b.mouse_entered.connect(_mark.bind(ix))
	b.mouse_exited.connect(_preview.bind(-1))
	b.gui_input.connect(_motion.bind(ix))
	b.add_theme_stylebox_override("hover",_styles[1])
	b.add_theme_stylebox_override("pressed",_styles[2])
	b.add_theme_stylebox_override("disabled",_styles[3])
	b.draw.connect(func():
		var split := 157. if kind=="official" else 80.
		Ink.rule(b,Vector2(20.,split),Vector2(side-20.,split),.83)
		if _selection==ix and not b.disabled:
			Ink.wash(b,Rect2(3,3,side-6,split-5),Color(Ink.SEAL,.22),.5)
			for corner in [Vector2(6,6),Vector2(side-6,side-6)]:
				var sign_ := 1. if corner.x<8. else -1.
				b.draw_line(corner,corner+Vector2.RIGHT*14.*sign_,Ink.GOLD,1.5,true)
				b.draw_line(corner,corner+Vector2.DOWN*14.*sign_,Ink.GOLD,1.5,true))
	_options.append(b)
	return b


func _caption_pressed(index: int) -> void:
	var ix := _pressed
	_pressed = -1
	_pick(index,ix)


func _pick(index: int, figure := -1) -> void:
	if index<0 or index>=_options.size() or not is_visible_in_tree():
		return
	var b := _options[index]
	if b.disabled:
		return
	var speaker: String = b.get_meta("person")
	if figure>=0 and figure in b.get_meta("people") and _figures[figure].icon.visible:
		speaker = _figures[figure].person
	chosen.emit(kind,b.get_meta("address"),speaker,index)


func _motion(event: InputEvent, ix: int) -> void:
	if event is InputEventMouseMotion:
		_cursor = -1
		_preview(_under(ix,event.position))
	elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		# 用按下时的位置判定。上一次悬停或键盘选中过图案也能点空白入店。
		_pressed = _under(ix,event.position)


func _under(ix: int, local: Vector2) -> int:
	for i: int in _options[ix].get_meta("people"):
		var icon: Control = _figures[i].icon
		var margin := 2. if icon.size.y<20. else 0.
		if icon.visible and icon.get_rect().grow_individual(0.,margin,0.,margin).has_point(local):
			return i
	return -1


func _figure(card: Button, glyph: int, x: float, y: float, side: float, person: String, title: String, description: String) -> void:
	var icon: Control = _book._layer(card,x,y,side,side)
	var ix := _figures.size()
	icon.name = "Silhouette"+str(ix)
	_figures.append({"icon":icon,"glyph":glyph,"person":person,"title":title,"description":description})
	card.get_meta("people").append(ix)
	icon.draw.connect(func():
		var hover := _lit==ix
		var variant: int = _figures[ix].glyph
		var rect := Rect2(Vector2.ZERO,icon.size)
		if hover:
			icon.draw_circle(Vector2.ONE*side*.5,side*.54,Color(Ink.GOLD,.24),true,-1.,true)
			icon.draw_arc(Vector2.ONE*side*.5,side*.53,0.,TAU,28,Ink.GOLD,1.,true)
			rect = rect.grow(side*.058)
		icon.draw_texture_rect_region(_image,rect,Rect2(80*variant,0,80,80),COLORS[variant]))


func _lodge(shop: Dictionary) -> void:
	var inn: bool = kind=="inn"
	var address := str(shop.get("ward",""))
	var card := _panel("Venue_"+kind+str(shop.number),SIDE,shop.name,shop)
	var title := _book._label(card,shop.name,9,13,180,38,25,TEXT,M) as Label
	title.add_theme_font_override("font",Ink.font("script"))
	var q: Dictionary = _game.visits.lodging(_game,shop) if inn else {}
	_book._label(card,address,11,50,111 if inn and q.beds>16 else 176,24,16,SOFT,M)
	if inn:
		var stay := "尚余 %d 铺　·　%s\n歇息 %d 小时　%d 钱"%[q.beds-q.occupied,q.quality,q.hours,q.fee]
		if q.occupied==q.beds: stay = "此处客满，仍可进店打听消息。"
		_figure(card,0,10,99,39,shop.ref,shop.owner+"　·　店主",stay)
		var markers := mini(16,q.beds)
		var bands := ceili(float(markers)/8.)
		for n in markers:
			var beds: int = mini(8,markers-floori(n/8.)*8)
			var x0 := 120.-beds*8.75+17.5*(n%8)
			_figure(card,5,x0,117.-bands*11.+22.*floori(n/8.),17.5,"","","")
		if q.beds>16:
			var page: Button = _book._button(card,"BedPage","",123,48,61,27,func():
				_sleepers(card,shop,q,(int(card.get_meta("offset"))+16)%int(ceilf(float(q.beds)/16.)*16.)))
			page.focus_mode = Control.FOCUS_NONE
			page.add_theme_font_size_override("font_size",13)
			page.mouse_entered.connect(_preview.bind(-1))
		_sleepers(card,shop,q,0)
		_book._label(card,"已住 %d / %d　·　%s"%[q.occupied,q.beds,q.quality],4,145,190,24,16,ACCENT,M)
		_book._label(card,"歇息 %d 小时　 %d 钱"%[q.hours,q.fee],7,168,184,21,14,SOFT,M)
		return
	var guests: Array = _game.visits.list(_game,shop)
	var step := minf(45.,174./maxf(1.,guests.size()))
	for i in guests.size():
		var row: Dictionary = guests[i]
		var intro := "本店掌柜，常驻此处。\n可以打听堂中来客和本地消息。"
		match row.role:
			"guest":
				intro = "%s　·　%s\n邀请同行需 %d 钱。"%[row.skill,"已相识" if row.known else "初次见面",row.fee]
			"merc":
				intro = "%s　·　雇价 %d 钱\n入伍后前往城外与部队会合。"%[row.skill,row.fee]
			"worker":
				intro = "营中照护　·　工钱 %d 钱\n伤兵康复加快四小时。"%row.fee
		_figure(card,SYMBOL[row.role],SIDE*.5-step*guests.size()*.5+step*i,124.-step*.5,step,row.id,row.name+"　·　"+row.title,intro)
	_book._label(card,"入　店",10,154,178,32,18,ACCENT,M)


func _sleepers(card: Button, shop: Dictionary, rate: Dictionary, offset: int) -> void:
	_preview(-1)
	_cursor = -1
	card.set_meta("offset",offset)
	var page := card.get_node_or_null("BedPage") as Button
	if page:
		page.text = "%d/%d ›"%[floori(offset/16.)+1,ceili(float(rate.beds)/16.)]
		page.accessibility_name = "下一页住客"
	var people: Array = card.get_meta("people")
	for i in range(1,people.size()):
		var slot: Dictionary = _figures[people[i]]
		var bed := offset+i-1
		slot.icon.visible = bed<rate.beds
		slot.person = ""
		if not slot.icon.visible:
			continue
		var row := Visits.lodger(shop,rate,bed)
		if not row.is_empty():
			slot.glyph = 3 if row.lobby else 4
			slot.person = row.id
			slot.title = row.name+"　·　"+row.title
			slot.description = "第 %d 铺　·　%s\n%s。"%[bed+1,"正在前堂" if row.lobby else "已回房歇息",row.errand]
		else:
			slot.glyph = 5
			slot.title = "第 %d 铺　·　空铺"%[bed+1]
			slot.description = "%s　·　歇息 %d 小时　%d 钱\n预计恢复 %d 点生命。"%[rate.quality,rate.hours,rate.fee,roundi(rate.heal)]
		slot.icon.queue_redraw()


func _officer(shop: Dictionary,row: Dictionary) -> void:
	var i := _options.size()
	var title: String = row.title+"　"+row.name
	var b := _panel("Official"+str(i),PORTRAIT,title,shop,row.id,row.absence)
	_portrait(b,row)
	var known: bool = row.nation!="" and _game.war.states.has(row.nation)
	var station: String = row.nation+"　·　"+_game.war.attitude(row.nation) if known else "暂无任命"
	_book._label(b,row.name,120,19,105,39,25,TEXT,M)
	_book._label(b,row.title,120,57,105,28,18,ACCENT,M)
	_book._label(b,station,114,91,117,24,15,SOFT,M)
	_book._label(b,row.room,120,117,105,24,15,SOFT,M)
	var duty := {"official":"投效 · 解籍","orders":"城防 · 出征","envoy":"停战 · 结盟"}
	_book._label(b,duty[row.post],12,165,212,28,17,TEXT,M)
	var news: String = row.absence
	if news=="" and known:
		match row.post:
			"official":
				var side: String = _game.war.allegiance
				news = "你尚未投效诸国" if side=="" else "你已投效"+side
			"orders":
				var post: String = shop.ref.get_slice("/",0)
				news = "此处未设常备军"
				if _game.war.garrisons.has(post):
					news = "城中驻守 %d 人"%_game.parties._available_guards(post)
			"envoy":
				var foes: int = _game.war.enemies(row.nation).size()
				news = "目前未与他国交战" if foes==0 else "正与 %d 国交战"%foes
	_book._label(b,news,9,194,218,27,16,ACCENT if row.absence!="" else SOFT,M)


func _portrait(parent: Control, row: Dictionary) -> void:
	var backdrop := Panel.new()
	parent.add_child(backdrop)
	Ink.at(backdrop,16,17,100,128)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ink: StyleBoxFlat = _book._box(Color("1c231f"),Ink.BRASS)
	ink.set_corner_radius_all(2)
	backdrop.add_theme_stylebox_override("panel",ink)
	var holder := SubViewportContainer.new()
	parent.add_child(holder)
	Ink.at(holder,17,18,98,124)
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.gui_disable_input = true
	view.msaa_3d = Viewport.MSAA_2X
	holder.add_child(view)
	var actor := Actor.new()
	view.add_child(actor)
	actor.setup(1,row.seed)
	actor.face_toward(Vector3(-.14,0,1))
	Speech.dress(actor,row)
	actor._animation.advance(.04)
	var eye := Camera3D.new()
	eye.fov = 35.
	view.add_child(eye)
	var aim := Vector3(0,1.578*actor.scale.y,0)
	eye.position = aim+Vector3(.14,.038,1.42)
	eye.look_at(aim)
	eye.make_current()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-26,-34,0)
	sun.light_color = Color("ffe1bf")
	sun.light_energy = 1.62
	view.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-14,126,0)
	rim.light_color = Color("b5d6ee")
	rim.light_energy = 2.15
	view.add_child(rim)
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	view.render_target_update_mode = SubViewport.UPDATE_ONCE



func _mark(index: int) -> void:
	if _options.is_empty(): return
	_selection = posmod(index,_options.size())
	_cursor = -1
	_preview(-1)
	for i in _options.size():
		var b := _options[i]
		var hot := _selection==i
		b.add_theme_stylebox_override("normal",_styles[1 if hot else 0])
		b.queue_redraw()


func navigate(key: int) -> bool:
	if key==KEY_ESCAPE:
		return false
	if _options.is_empty():
		return key!=KEY_LEFT
	match key:
		KEY_LEFT,KEY_A:
			if _selection%_across==0:
				return false
			_mark(_selection-1)
		KEY_RIGHT,KEY_D: _mark(_selection+1)
		KEY_UP,KEY_W:
			_mark(_selection-_across if _options.size()>_across else _selection-1)
		KEY_DOWN,KEY_S:
			_mark(_selection+_across if _options.size()>_across else _selection+1)
		KEY_ENTER,KEY_KP_ENTER,KEY_F:
			_pick(_selection,_lit if _cursor>=0 else -1)
		KEY_SPACE:
			var card := _options[_selection]
			var figures: Array = card.get_meta("people").filter(func(ix):return _figures[ix].icon.visible)
			if not figures.is_empty():
				var page := card.get_node_or_null("BedPage") as Button
				if page and _cursor+1>=figures.size():
					page.pressed.emit()
					# 每一页首位都是同一位掌柜。轮回第一页时才重新介绍掌柜。
					_cursor = 0 if card.get_meta("offset")==0 else 1
				else:
					_cursor = posmod(_cursor+1,figures.size())
				_preview(figures[_cursor])
	return true
