extends Control
const SplitMotion := preload("res://scripts/ui/common/split_motion.gd")
const Categories := preload("res://scripts/items/item_categories.gd")
## 左侧为全队共享辎重，右侧为随身散件。车号仅用作交互距离和遮挡校验。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Train := preload("res://scripts/army/wagon_train.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const GOLD := Palace.GOLD
const INK := Palace.PAPER
const MUTED := Palace.MUTED
const RULE := Color("705737")
const GOOD := Color("b7ce98")
const WARN := Color("f3a17f")
const ROW := 57
signal back
signal transfer(number: int, id: String, put: bool)
var number := 0
var _game: Campaign
var _title: Label
var _stores: Label
var _morale: Label
var _loads: Array[Label] = []
var _rows: Array[VBoxContainer] = []
var _lists: Array[ScrollContainer] = []
var _fills: Array[ColorRect] = []
var _revision := -1
var _gear_revision := -1
var _gold := -1
var _count := 0


const UI := preload("res://scripts/ui/common/journey_ui.gd")
const PANE := 564
const SIDE := 784
var motion := SplitMotion.new()
var wings: Array[Control] = []
var _filters := {}
var _filter := ""
var _stamp := 0


func _ready() -> void:
	size = Vector2(1348,623)
	mouse_filter = Control.MOUSE_FILTER_STOP
	for i in 2:
		var pane := Control.new()
		pane.name = "CargoBand" if i==0 else "BagBand"
		pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(pane)
		wings.append(pane)
		Palace.at(pane,i*SIDE,0,PANE,557)
		pane.draw.connect(_draw_pane.bind(pane,i))
		if i==0:
			_title = _label(pane,"",0,0,486,41,18,MUTED)
		else:
			_morale = _label(pane,"",91,0,473,41,17,MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
		_bar(pane,14,71,33,35,Palace.SEAL)
		_label(pane,"载" if i==0 else "囊",14,70,33,36,22,INK,HORIZONTAL_ALIGNMENT_CENTER)
		_label(pane,"随 军 辎 重" if i==0 else "随 身 行 囊",62,62,235,52,26,GOLD)
		_loads.append(_label(pane,"",232,66,310,45,17,INK,HORIZONTAL_ALIGNMENT_RIGHT))
		_bar(pane,16,122,PANE-32,3,Color("564f3e"))
		_fills.append(_bar(pane,16,122,0,3,GOLD))
		var list := ScrollContainer.new()
		pane.add_child(list)
		list.name = "Cargo" if i==0 else "Bag"
		list.position = Vector2(10,134)
		list.size = Vector2(PANE-20,406)
		list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_lists.append(list)
		_bind(list,i)
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("separation",3)
		list.add_child(rows)
		_bind(rows,i)
		_rows.append(rows)
	_label(self,"分 类",PANE+12,61,SIDE-PANE-24,57,25,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	var n := 0
	for key: String in Categories.NAMES:
		var b := _button(self,"StockFilter_"+key,Categories.NAMES[key],Vector2(PANE+12,135+n*54),Vector2(SIDE-PANE-24,45),_choose.bind(key))
		UI.open_button(b,false,18)
		UI.accent(b)
		_filters[key] = b
		n += 1
	_label(self,"⇄",PANE+22,515,SIDE-PANE-44,39,27,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	_stores = _label(self,"",0,568,1348,48,17,INK)
	hide()


func _draw() -> void:
	Palace.rule(self,Vector2(PANE+33,119),Vector2(SIDE-33,119))


func _draw_pane(pane: Control, side: int) -> void:
	var body := Rect2(0,54,PANE,503)
	pane.draw_rect(body,Color("0a0d0dd4"))
	Palace.rule(pane,Vector2(0,52),Vector2(PANE,52))
	pane.draw_line(Vector2(0,557),Vector2(PANE,557),RULE)
	if is_inside_tree() and get_viewport().gui_is_dragging() and _can_drop(Vector2.ZERO,get_viewport().gui_get_drag_data(),side):
		pane.draw_rect(body,Color("c1935323"))


func _notification(what: int) -> void:
	if what in [NOTIFICATION_DRAG_BEGIN,NOTIFICATION_DRAG_END]:
		for pane in wings:
			pane.queue_redraw()


func _choose(key: String) -> void:
	_filter = key
	refresh(true)


func _bar(parent: Control,x: int,y: int,w: int,h: int,color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = Vector2(x,y)
	r.size = Vector2(w,h)
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	return r


func _label(parent: Control,caption: String,x: int,y: int,w: int,h: int,px: int,tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	parent.add_child(l)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font",Palace.font("script" if px >= 22 else "body"))
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",tint)
	l.position = Vector2(x,y)
	l.size = Vector2(w,h)
	l.text = caption
	return l


func _button(parent: Control, id: String, caption: String, pos: Vector2, extent: Vector2, tap: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = caption
	b.position = pos
	b.size = extent
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font",Palace.font())
	b.add_theme_font_size_override("font_size",16)
	b.add_theme_color_override("font_color",INK)
	b.add_theme_color_override("font_disabled_color",Color("8c806d"))
	for state in ["normal","hover","pressed","disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal":Color("503926"),"hover":Color("77412c"),"pressed":Color("914b32"),"disabled":Color("2d281f")}[state]
		box.border_color = GOLD if state == "hover" else RULE
		box.set_border_width_all(1)
		box.set_corner_radius_all(2)
		b.add_theme_stylebox_override(state,box)
	b.pressed.connect(tap)
	parent.add_child(b)
	return b


func inspect(game: Campaign, index: int) -> bool:
	if not game.train.has_cart(index) or game.active_battle:
		return false
	_game = game
	number = index
	_filter = ""
	_revision = -1
	show()
	refresh(true)
	return true


func refresh(reset := false) -> void:
	if not visible or not _game:
		return
	if not _game.train.has_cart(number) or _game.active_battle:
		back.emit()
		return
	if not reset and _revision == _game.revision and _gear_revision == _game.gear.revision and _gold == _game.money.gold and _count == _game.carts:
		return
	_revision = _game.revision
	_gear_revision = _game.gear.revision
	_gold = _game.money.gold
	_count = _game.carts
	_stamp += 1
	for key: String in _filters:
		UI.mark(_filters[key],key==_filter)
	_title.text = "共用货单　·　随军马车 %d 辆" % _count
	_morale.text = "队伍士气  %d　　 每日  %+d" % [_game.morale,_game.daily_morale()]
	var foods := PackedStringArray()
	for id: String in _game.food:
		foods.append(_game.money.food_name(id))
	_stores.text = "军 粮　　" + ("尚未储备" if foods.is_empty() else "、".join(foods)) + "　　　多样性 %.1f" % _game.diversity()
	var ids := Categories.sorted_ids(_game.gear,_game.gear.ids)
	for i in 2:
		var used := _game.gear.weight() if i==1 else _game.train.weight()
		var cap := _game.personal_capacity() if i==1 else _game.train.capacity()
		var total := 0
		var before := 0 if reset else _lists[i].scroll_vertical
		for child in _rows[i].get_children():
			_rows[i].remove_child(child)
			child.queue_free()
		for id: String in ids:
			var n := _game.gear.bag.count(id) if i==1 else _game.train.quantity(number,id)
			if n>0 and (_filter=="" or Categories.of(_game.gear,id)==_filter):
				_add_row(i,id,n)
				total += n
		if i==0 and _filter=="food":
			for label in foods:
				var line := _label(_rows[i],label+"　　　　随军口粮　·　全队共用",0,0,501,50,17,INK)
				line.custom_minimum_size.y = 50
				total += 1
		if total==0:
			var empty := Control.new()
			empty.custom_minimum_size = Vector2(510,366)
			empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_rows[i].add_child(empty)
			var hint := "暂无可装车的散件" if i==1 else "车队尚未装货"
			_label(empty,"该分类下暂无物品" if _filter!="" else hint,0,105,519,49,21,INK,HORIZONTAL_ALIGNMENT_CENTER)
			var help := "只可装卸行囊散件" if i==1 else "从右栏拖到这里装车"
			_label(empty,"军粮由全队统一使用" if _filter=="food" else help,0,154,519,37,16,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		_loads[i].text = "%d 件　　 负重  %.2f / %d" % [total,used,int(cap)]
		_loads[i].add_theme_color_override("font_color",WARN if used>cap else INK)
		_fills[i].size.x = (PANE-32)*clampf(used/cap,0,1)
		_fills[i].color = WARN if used>cap else GOOD if i==1 else GOLD
		_lists[i].set_deferred("scroll_vertical",before)


func _add_row(side: int,id: String,n: int) -> void:
	var put := side==1
	var row := Control.new()
	row.name = ("Pack_" if put else "Cargo_")+id
	row.custom_minimum_size = Vector2(511,ROW-1)
	row.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_rows[side].add_child(row)
	_bind(row,side,id)
	row.draw.connect(func():
		if row.get_global_rect().has_point(get_global_mouse_position()):
			Palace.wash(row,Rect2(Vector2.ZERO,row.size),Color("b992513d"))
		row.draw_line(Vector2(8,ROW-2),Vector2(row.size.x-11,ROW-2),Color("65553e95")))
	row.mouse_entered.connect(row.queue_redraw)
	row.mouse_exited.connect(row.queue_redraw)
	var item := _game.gear.table.get_item(id)
	var texture := Art.texture(id)
	if texture:
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = texture
		icon.position = Vector2(7,4)
		icon.size = Vector2(48,48)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
	else:
		_label(row,item.name.left(1),6,4,45,45,22,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	_label(row,_game.gear.display_name(id),68,1,239,28,18,INK)
	var details := "%s　·　每件 %.2f" % [Categories.NAMES[Categories.of(_game.gear,id)],item.weight]
	if Profile.capacity(id)>0:
		var left := _game.gear.arrow_count(id,false) if put else _game.train.arrow_count(number,id)
		details = "下一袋 %d / %d 支　·　重 %.2f" % [left,Profile.capacity(id),_game.gear.piece_weight(id,left)]
	_label(row,details,68,28,248,24,14,MUTED)
	_label(row,"× %d" % n,301,0,86,52,17,GOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	var b := _button(row,("Load_" if put else "Unload_")+id,"‹  装车" if put else "取回  ›",
			Vector2(402,5),Vector2(106,43),_move.bind(number,id,put))
	UI.open_button(b,false,17)
	_bind(b,side,id)
	b.tooltip_text = "点击或拖动转移一件"


func _bind(c: Control, side: int, id := "") -> void:
	c.set_drag_forwarding(_drag.bind(side,id),_can_drop.bind(side),_drop.bind(side))


func _drag(_at: Vector2, side: int, id: String) -> Variant:
	if motion.closing or id=="" or not is_visible_in_tree():
		return null
	var label := Label.new()
	label.text = "  "+_game.gear.display_name(id)+"  × 1  "
	label.add_theme_color_override("font_color",GOLD)
	label.add_theme_color_override("font_outline_color",Color.BLACK)
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_font_size_override("font_size",21)
	set_drag_preview(label)
	return {"cargo":number,"stamp":_stamp,"side":side,"id":id}


func _can_drop(_at: Vector2, data: Variant, side: int) -> bool:
	return not motion.closing and is_visible_in_tree() and data is Dictionary and data.get("cargo")==number and data.get("stamp")==_stamp \
			and data.get("side")==1-side and data.get("id") is String


func _drop(at: Vector2, data: Variant, side: int) -> void:
	if _can_drop(at,data,side):
		_commit.call_deferred(data,side)


func _commit(data: Dictionary, side: int) -> void:
	if _can_drop(Vector2.ZERO,data,side):
		_move(number,data.id,side==0)


func _move(index: int,id: String,put: bool) -> void:
	if visible and not motion.closing and index == number:
		transfer.emit(index,id,put)
