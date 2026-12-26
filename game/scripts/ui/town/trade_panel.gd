extends Panel
## 左边商铺、中央试装、右边行囊共用最右侧的品类。移动物品只更新本次货单。
const Trade := preload("res://scripts/items/market_trade.gd")
const Gear := Trade.Gear
const Profile := Gear.Profile
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const SplitMotion := preload("res://scripts/ui/common/split_motion.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Inventory := preload("res://scripts/ui/character/inventory_view.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const MIN_SIZE := Vector2(1440,810)
const RAIL := 152
const Display := Inventory.Display
const ROW := 54
const EDIT_HEIGHT := 78
var _display: Display
var _expanded_id := ""
var _expanded_side := -1
const GOLD := Ink.GOLD
const PAPER := Ink.PAPER
const FAINT := Ink.MUTED
const GAIN := Color("a6db97")
const COST := Color("ff8975")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const STORE := Trade.STORE
const BAG := Trade.BAG
const CATEGORIES := Inventory.Categories.NAMES
var motion := SplitMotion.new()
var order: Trade
var _book
var _game: Campaign
var _town := ""
var _stock: Array
var _lists: Array[ScrollContainer] = []
var _rows: Array[Control] = []
var _slots := {}
var _slots_layer: Control
var _filters: Array[Button] = []
var _filter := 0
var _keys := []
var _subtype := ""
var _tier := 0
var _type_menu: OptionButton
var _tier_menu: OptionButton
var _matches: Label
var _empty_rows := [null,null]
var _ordered := [[],[]]
var _line_theme := Theme.new()
var _search: LineEdit
var _bag_search: LineEdit
var _sort := ["type","type"]
var _ascending := [true,true]
var _headings := [{},{}]
var _model: Preview
var _name: Label
var _details: Label
var _hint: Label
var _net: Label
var _load: Label
var _funds: Label
var _status: Label
var _count: Label
var _confirm: Button
var _clear: Button
var _use: Button
var _pose: Button
var _tabs: Control
var _horse_view := false
var _row_buttons := [{},{}]
var _index := {}
var _selection := ""
var _source := ""
var _stowed := true
var _bare_horse := false
var _wing := 0
var _mid := 0
var _bottom := 0
var _rail_x := 0
var _row_width := 0


func setup(book, game: Campaign, town: Dictionary, shop: String, vendor := "", negotiated := false) -> void:
	_book = book
	_game = game
	_town = town.name
	order = Trade.new(game,town.id,shop,book._hero.riding,vendor,negotiated)
	_stock = order.catalog()
	for id: String in _stock:
		_index[id] = _category(id)
	for key: String in CATEGORIES:
		_keys.append(key)
	name = "Trade"
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	fit()
	motion.open()


func _category(id: String) -> String:
	return Inventory.Categories.of(order.outfit,id)


func fit() -> void:
	if order == null:
		return
	var view := get_parent_control().size
	var k := maxf(.01, minf(view.x / MIN_SIZE.x, view.y / MIN_SIZE.y))
	scale = Vector2.ONE * k
	position = Vector2.ZERO
	var canvas := (view / k).ceil()
	if size == canvas and is_instance_valid(_model):
		return
	var angle := _model._angle if is_instance_valid(_model) else -.4
	var queries := [_search.text, _bag_search.text] if is_instance_valid(_search) else ["",""]
	var offsets := [_lists[0].scroll_vertical, _lists[1].scroll_vertical] if _lists.size() == 2 else [0,0]
	_book._erase(self)
	_lists.clear()
	_rows.clear()
	_filters.clear()
	_row_buttons = [{},{}]
	_empty_rows = [null,null]
	_ordered = [[],[]]
	_headings = [{},{}]
	size = canvas
	_rail_x = int(size.x) - RAIL
	_mid = _rail_x / 2
	_wing = floori(_rail_x * .312)
	_row_width = _wing - 36
	_bottom = int(size.y) - 82
	_build_lists(queries)
	_build_filters()
	_build_figure(angle)
	_build_bill()
	_display = Display.new()
	_display.setup(_book,self)
	_book.item_display = _display
	motion.arrange(self,get_node("StoreBand"),get_node("SecondaryBand"),get_node("PrimaryBand"),
			get_parent_control(),_model)
	_refresh()
	for side in 2:
		_lists[side].set_deferred("scroll_vertical", offsets[side])
	queue_redraw()


func _draw() -> void:
	if order == null:
		return
	var end := _rail_x - _wing
	var stage := Rect2(_wing,0,end-_wing,size.y)
	draw_rect(stage, Color("141c1dfc"))
	Ink.wash(self, stage, Color("b28c573c"), .5)
	for x in [_wing, end]:
		draw_line(Vector2(x,0), Vector2(x,size.y), Color("b798655e"))
	Ink.rule(self, Vector2(_wing+22,45), Vector2(_mid-106,45), .60)
	Ink.rule(self, Vector2(_mid+106,45), Vector2(end-22,45), .60)
	Ink.rule(self, Vector2(_wing+24,_bottom-107), Vector2(end-24,_bottom-107), .68)
	Ink.rule(self, Vector2(_wing+24,_bottom), Vector2(end-24,_bottom), .68)


func _label(parent: Control, caption: String, x: float, y: float, w: float, h: float, px := 16,
		color := PAPER, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	return _book._label(parent,caption,x,y,w,h,px,color,align)


func _strip(key: String, x: int, w: int, primary := false) -> Control:
	var band := ColorRect.new()
	band.name = key
	band.color = Color("101514f9" if primary else "151916ed")
	band.mouse_filter = MOUSE_FILTER_STOP
	add_child(band)
	Ink.at(band,x,0,w,size.y)
	if primary:
		band.draw.connect(func():
			band.draw_line(Vector2(0,0),Vector2(0,band.size.y),Color("a78b5a80"))
			band.draw_line(Vector2(4,0),Vector2(4,band.size.y),Color("a78b5a29")))
	return band


func _build_lists(queries: Array) -> void:
	# 货架每行只需要透明点击区域。共有一套主题，避免在每次开店时复制数千个样式。
	var blank := StyleBoxEmpty.new()
	for state in ["normal","disabled","focus","pressed","hover","hover_pressed"]:
		_line_theme.set_stylebox(state,"Button",blank)
	_line_theme.set_font("font","Button",Ink.font())
	_line_theme.set_font_size("font_size","Button",29)
	_line_theme.set_color("font_color","Button",FAINT)
	_line_theme.set_color("font_disabled_color","Button",Color("928977"))
	_line_theme.set_color("font_hover_color","Button",GOLD)
	_line_theme.set_color("font_pressed_color","Button",PAPER)
	for side in 2:
		var left := side == 0
		var zone := STORE if left else BAG
		var band := _strip("StoreBand" if left else "SecondaryBand", 0 if left else _rail_x-_wing, _wing)
		_bind(band, zone)
		_book._rect(band,23,28,31,32,Ink.SEAL)
		_label(band,"市" if left else "囊",23,26,31,34,21,PAPER,MID).add_theme_font_override("font",Ink.font("title"))
		var title := _label(band,order.counter_name() if left else "行 囊",66,16,158,55,30,GOLD)
		title.add_theme_font_override("font",Ink.font("serif"))
		if left:
			_label(band,_town if order.discount==0 else "已议价  −%d%%"%order.discount,176,22,_wing-198,43,18,FAINT if order.discount==0 else GAIN,RIGHT)
		else:
			_load = _label(band,"",161,22,_wing-185,43,16,FAINT,RIGHT)
		var search := LineEdit.new()
		search.name = "SearchGear" if left else "SearchBag"
		search.placeholder_text = "查名称、招式或标签，如「架矛 四阶」" if left else "查找行囊物品"
		search.clear_button_enabled = true
		search.add_theme_font_override("font",Ink.font())
		search.add_theme_font_size_override("font_size",16)
		search.add_theme_color_override("font_color",PAPER)
		search.add_theme_color_override("font_placeholder_color",Color("a69e8f"))
		for style in ["normal","focus"]:
			var frame: StyleBoxFlat = _book._box(Color("0c100f8c"), Ink.BRASS if style == "focus" else Color("8e785842"))
			frame.content_margin_left = 13
			frame.content_margin_right = 8
			search.add_theme_stylebox_override(style,frame)
		band.add_child(search)
		Ink.at(search,21,77,_wing-42,38)
		search.text = queries[side]
		search.text_changed.connect(_search_changed.bind(side))
		search.text_submitted.connect(func(_value: String): search.release_focus())
		if left:
			_search = search
		else:
			_bag_search = search
		_headings[side] = Display.headers(_book,band,13,120,_row_width,side,func(key): _sort_by(side,key))
		for button: Button in _headings[side].values():
			_bind(button,zone)
		UI.edge(band,Vector2(21,156),Vector2(_wing-21,156))
		var sc := ScrollContainer.new()
		sc.name = "Store" if left else "Bag"
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		band.add_child(sc)
		Ink.at(sc,13,162,_wing-26,_bottom-171)
		var bar := sc.get_v_scroll_bar()
		for key in ["scroll","grabber","grabber_highlight","grabber_pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("b7986725") if key == "scroll" else Ink.BRASS if key == "grabber" else GOLD
			style.content_margin_left = 3
			style.content_margin_right = 3
			bar.add_theme_stylebox_override(key,style)
		var box := Control.new()
		box.theme = _line_theme
		sc.add_child(box)
		_bind(sc,zone)
		_bind(box,zone)
		_lists.append(sc)
		_rows.append(box)
		bar.value_changed.connect(_visible_rows.bind(side))
		UI.edge(band,Vector2(21,_bottom),Vector2(_wing-21,_bottom))
		if left:
			_status = _label(band,"",24,_bottom+6,_wing-48,67,15,FAINT)
			_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_status.max_lines_visible = 2
		else:
			_funds = _label(band,"",18,_bottom+9,_wing-42,30,17,GOLD,RIGHT)
			_count = _label(band,"",18,_bottom+41,_wing-42,28,15,FAINT,RIGHT)


func _build_filters() -> void:
	var band := _strip("PrimaryBand",_rail_x,RAIL,true)
	_label(band,"物 品",0,13,RAIL,61,34,GOLD,MID).add_theme_font_override("font",Ink.font("title"))
	UI.edge(band,Vector2(19,92),Vector2(RAIL-19,92))
	var step := mini(54,(_bottom-267)/_keys.size())
	for i in _keys.size():
		var b: Button = _book._button(band,"TradeFilter"+str(i),"",6,112+step*i,RAIL-10,step-2,_choose_filter.bind(i))
		b.set_meta("category",_keys[i])
		UI.open_button(b)
		b.draw.connect(func():
			var active: bool = b.get_meta("chosen",false)
			var y := b.size.y*.5
			if active or b.is_hovered():
				Ink.wash(b, Rect2(Vector2.ZERO,b.size),Color("a6704050" if active else "9677472a"),.50)
			if active:
				Ink.diamond(b,Vector2(19,y),3.8,GOLD)
				Ink.diamond(b,Vector2(19,y),7,Color(GOLD,.36),true)
			Ink.text(b,CATEGORIES[b.get_meta("category")],Vector2(5,y),20,GOLD if active else PAPER if b.is_hovered() else FAINT,"script",MID,b.size.x))
		_filters.append(b)
	var y := _bottom-150
	UI.edge(band,Vector2(19,y),Vector2(RAIL-19,y))
	_type_menu = _selector(band,"TradeKind",y+12)
	_tier_menu = _selector(band,"TradeTier",y+58)
	_tier_menu.add_item("全部阶位",0)
	for n in range(1,7):
		_tier_menu.add_item(Profile.TIERS[n],n)
	_type_menu.item_selected.connect(_select_type)
	_tier_menu.item_selected.connect(_select_tier)
	_submenus()
	_matches = _label(band,"",4,y+104,RAIL-8,35,14,FAINT,MID)
	_matches.name = "MarketCount"
	UI.edge(band,Vector2(19,_bottom),Vector2(RAIL-19,_bottom))
	_label(band,"本次结算",0,_bottom+10,RAIL,25,15,FAINT,MID)
	_net = _label(band,"",4,_bottom+33,RAIL-8,37,23,PAPER,MID)
	_net.name = "Net"


func _selector(band: Control, key: String, y: int) -> OptionButton:
	var b := OptionButton.new()
	b.name = key
	b.fit_to_longest_item = false
	b.focus_mode = FOCUS_NONE
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.add_theme_font_override("font",Ink.font())
	b.add_theme_font_size_override("font_size",16)
	b.add_theme_color_override("font_color",PAPER)
	b.add_theme_color_override("font_hover_color",GOLD)
	for state in ["normal","focus","disabled","hover","pressed"]:
		var frame: StyleBoxFlat = _book._box(Color("27261ed8"),Ink.BRASS if state in ["hover","pressed"] else Color("86734e60"))
		frame.content_margin_left = 10.
		frame.content_margin_right = 9.
		b.add_theme_stylebox_override(state,frame)
	band.add_child(b)
	Ink.at(b,12,y,RAIL-24,39)
	var menu := b.get_popup()
	menu.add_theme_font_override("font",Ink.font())
	menu.add_theme_font_size_override("font_size",16)
	menu.add_theme_stylebox_override("panel",_book._box(Color("181c18"),Ink.BRASS))
	menu.add_theme_stylebox_override("hover",_book._box(Color("51402b"),Ink.BRASS))
	menu.add_theme_constant_override("v_separation",9)
	menu.max_size.y = 480
	return b


func _submenus() -> void:
	var category: String = _keys[_filter]
	_type_menu.clear()
	_type_menu.add_item("全部形制")
	_type_menu.set_item_metadata(0,"")
	var types := {}
	if category in ["","weapon"]:
		types.merge(Profile.CLASSES)
	if category in ["","armor"]:
		for slot: String in Inventory.Categories.ARMOR_ORDER:
			types[slot] = Inventory.SLOT_NAMES[slot]
	if category in ["","mount"]:
		types[Gear.Equip.MOUNT_SLOT] = "马甲"
	for key: String in types:
		var index := _type_menu.item_count
		_type_menu.add_item(types[key])
		_type_menu.set_item_metadata(index,key)
		if key == _subtype:
			_type_menu.select(index)
	_type_menu.disabled = types.is_empty()
	_tier_menu.disabled = types.is_empty()
	_tier_menu.select(_tier)


func _select_type(index: int) -> void:
	_type_menu.select(index)
	_subtype = _type_menu.get_item_metadata(index)
	_filter_changed()


func _select_tier(index: int) -> void:
	_tier_menu.select(index)
	_tier = index
	_filter_changed()


func _filter_changed() -> void:
	_selection = ""
	_source = ""
	_refresh(true)


func _build_figure(angle: float) -> void:
	var width := _rail_x - 2*_wing
	_tabs = _book._layer(self,_wing,13,width,48)
	_tabs.name = "OutfitTabs"
	_model = Preview.new()
	_model.name = "TradeFitting"
	_model.large = true
	_model.face = _game.identity.face
	# 横向转马时头尾也要留在两列格位之间。
	_model.mount_frame = 3.72
	_model._angle = angle
	add_child(_model)
	Ink.at(_model,_wing+18,65,width-36,_bottom-224)
	_bind(_model,"model")
	_slots_layer = _book._layer(self,_wing,65,width,_bottom-224)
	_slots_layer.name = "TradeSlots"
	_pose = _book._button(self,"Pose","收挂",_mid-107,_bottom-151,94,34,_toggle_pose)
	UI.open_button(_pose,false,17)
	_pose.tooltip_text = "切换手持与收挂预览，不改变实战状态"
	_hint = _label(self,"拖动转身",_mid+4,_bottom-151,128,34,15,FAINT,MID)
	_name = _label(self,"",_wing+17,_bottom-101,width-34,35,23,GOLD,MID)
	_details = _label(self,"",_wing+13,_bottom-66,width-26,59,15,Ink.TEXT,MID)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 2
	_details.mouse_filter = MOUSE_FILTER_PASS
	_details.mouse_filter = MOUSE_FILTER_PASS


func _build_bill() -> void:
	var back: Button = _book._button(self,"TradeBack","取消",_mid-198,_bottom+18,80,44,_book._dismiss)
	UI.open_button(back,false,19)
	_clear = _book._button(self,"UndoAll","撤销全部",_mid-113,_bottom+18,103,44,reset)
	UI.open_button(_clear,false,18)
	_use = _book._button(self,"TradeWear","穿戴",_mid-6,_bottom+18,87,44,_wear_selected)
	UI.open_button(_use,true,19)
	_confirm = _book._button(self,"Complete","完 成",_mid+91,_bottom+16,114,47,_book._send.bind("checkout"),true)
	_confirm.add_theme_font_override("font",Ink.font("script"))
	_confirm.add_theme_font_size_override("font_size",22)


func _choose_set(which: String) -> void:
	if order.outfit.active_set != which and not get_viewport().gui_is_dragging() and order.show_set(which):
		_selection = ""
		_source = ""
		_refresh()


func _flip_mount() -> void:
	if order.mounted:
		_horse_view = not _horse_view
		_bare_horse = false
		_inspect(_selection,_source)


func _update_tabs() -> void:
	_book._erase(_tabs)
	Inventory.outfit_tabs(_book,_tabs,_tabs.size.x*.5,0,order.outfit,_choose_set,_flip_mount,_horse_view)


func _choose_filter(index: int) -> void:
	if _filter == index and _subtype == "" and _tier == 0:
		return
	_filter = index
	_subtype = ""
	_tier = 0
	_submenus()
	_filter_changed()
	for side in 2:
		Ink.show_in(_lists[side],Vector2(10 if side == 1 else -10,0),.13)


func _search_changed(_value: String, side := 0) -> void:
	if _expanded_side==side:
		_expanded_side = -1
	_listing(side,true)
	if _source == (STORE if side == 0 else BAG) and not _row_buttons[side].has(_selection):
		_inspect("","")


func _sort_by(side: int, key: String) -> void:
	if _expanded_side==side:
		_expanded_side = -1
	_ascending[side] = _sort[side] != key or not _ascending[side]
	_sort[side] = key
	_listing(side,true)


func _match(id: String, side: int) -> bool:
	if _filter > 0 and _keys[_filter] != _index.get(id):
		return false
	var row := order.outfit.table.get_item(id)
	if _tier != 0 and (_index[id] not in ["weapon","armor","mount"] or row.get("tier",0) != _tier):
		return false
	if _subtype != "" and _subtype != row.get("slot","") and _subtype != Profile.style(id):
		return false
	var q := (_search if side == 0 else _bag_search).text.strip_edges()
	if q.is_empty() or order.title(id).findn(q) >= 0:
		return true
	if row.get("kind") == "weapon":
		return Profile.matches(id,q)
	var words := "%s %s %s %s" % [order.title(id),id,CATEGORIES[_index[id]],row.get("description","")]
	if row.get("kind") == "armor":
		words += " %s %s %s T%d %s" % [row.slot,Inventory.SLOT_NAMES[row.slot],_book.TIER[row.tier],row.tier,row.get("origin","通用")]
	for token in q.replace("　"," ").replace("\t"," ").split(" ",false):
		if words.findn(token) < 0:
			return false
	return true


func _value(id: String, side: int) -> Variant:
	match _sort[side]:
		"type": return Inventory.Categories.order_key(order.outfit,id,order.title(id))
		"name": return order.title(id)
		"quantity": return order.stock(id) if side==0 else order.owned(id)
	return order.unit_price(id,STORE if side == 0 else BAG)


func _listing(side: int, reset_scroll := false) -> void:
	var left := side == 0
	var sc := _lists[side]
	var box := _rows[side]
	var was := 0 if reset_scroll else sc.scroll_vertical
	var previous: Dictionary = _row_buttons[side]
	_row_buttons[side] = {}
	for overlay in [_empty_rows[side],box.get_node_or_null("QuantityEditor")]:
		if is_instance_valid(overlay):
			box.remove_child(overlay)
			overlay.queue_free()
	_empty_rows[side] = null
	Display.mark_sort(_headings[side],_sort[side],_ascending[side])
	var ids := []
	var values := {}
	for id: String in _stock:
		if (not order.in_store(id) if left else order.owned(id) <= 0) or not _match(id,side):
			continue
		ids.append(id)
		values[id] = _value(id,side)
	ids.sort_custom(func(a,b):
		if values[a] == values[b]:
			return a < b
		return values[a] < values[b] if _ascending[side] else values[a] > values[b])
	# 改动数量时保留其他行，避免重建数百个可拖放控件。
	for id: String in previous:
		var row: Button = previous[id]
		if not values.has(id) or row.get_meta("state") != _row_state(id,left):
			box.remove_child(row)
			row.queue_free()
			continue
		_row_buttons[side][id] = row
	var y := 0
	for id: String in ids:
		if _row_buttons[side].has(id):
			_row_buttons[side][id].position.y = y
		else:
			_row(box,id,side,y)
		y += ROW
		if side==_expanded_side and id==_expanded_id:
			_editor(box,id,side,y)
			y += EDIT_HEIGHT
	_ordered[side] = ids
	if left:
		_matches.text = "在售  %d 款" % ids.size()
	box.custom_minimum_size = Vector2(_row_width,maxf(sc.size.y,y))
	_visible_rows(clampi(was,0,maxi(0,y-int(sc.size.y))),side)
	if ids.is_empty():
		var filtered := _filter > 0 or _subtype != "" or _tier != 0 or not (_search if left else _bag_search).text.is_empty()
		var caption := "没有相符的商品" if left else "没有相符的散件" if filtered else "行囊中暂无散件"
		var empty_y := sc.size.y*.36
		var empty: Control = _book._layer(box,0,empty_y,_row_width,76)
		_empty_rows[side] = empty
		_label(empty,caption,0,0,_row_width,41,22,PAPER,MID)
		_label(empty,"换个品类或搜索词" if filtered else "可将商品拖入这里，或从人物身上卸下",0,42,_row_width,32,15,FAINT,MID)
	sc.set_deferred("scroll_vertical",was)


func _row_state(id: String, left: bool) -> Array:
	var zone := STORE if left else BAG
	return [order.stock(id) if left else order.owned(id),order.sold(id) if left else order.pending_loose(id),
			order.can_move(id,zone,BAG if left else STORE),order.piece_at(id,zone).left,order.owned_arrows(id) if not left else 0]


func _row(box: Control, id: String, side: int, y: int) -> void:
	var left := side == 0
	var zone := STORE if left else BAG
	var other := BAG if left else STORE
	var state := _row_state(id,left)
	var enabled: bool = state[2]
	var row := Button.new()
	row.name = ("Item_" if left else "Bag_")+id
	row.pressed.connect(_expand.bind(id,side))
	box.add_child(row)
	Ink.at(row,0,y,_row_width,ROW-1)
	_row_buttons[side][id] = row
	row.set_meta("state",state)
	row.focus_mode = FOCUS_NONE
	row.mouse_default_cursor_shape = CURSOR_DRAG if enabled else CURSOR_POINTING_HAND
	_bind(row,zone,id if enabled else "")
	var b := Button.new()
	b.name = ("Add_" if left else "Remove_")+id
	b.disabled = not enabled
	b.focus_mode = FOCUS_NONE
	b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	b.pressed.connect(_transfer.bind(id,zone,other))
	row.add_child(b)
	Ink.at(b,_row_width-35 if left else 0,4,35,45)
	_bind(b,zone,id if enabled else "")


## 保留可滚动定位与拖拽的行，只为视口和前后两行创建缩略图、文字及悬停详情。
func _visible_rows(offset: float, side: int) -> void:
	if _lists.size() <= side or not is_instance_valid(_lists[side]):
		return
	var ids: Array = _ordered[side]
	var start := maxi(0,floori((offset-EDIT_HEIGHT)/ROW)-2)
	var end := mini(ids.size(),ceili((offset+_lists[side].size.y)/ROW)+2)
	for i in range(start,end):
		var id: String = ids[i]
		var row := _row_buttons[side].get(id) as Button
		if row and not row.has_meta("painted"):
			_paint_row(row,id,side==0)


func _paint_row(row: Button, id: String, left: bool) -> void:
	row.set_meta("painted",true)
	var zone := STORE if left else BAG
	var undo := order.sold(id) if left else order.pending_loose(id)
	var b := row.get_child(0) as Button
	var enabled := not b.disabled
	row.draw.connect(func():
		var chosen: bool = row.get_meta("chosen",false)
		if chosen or row.is_hovered():
			Ink.wash(row,Rect2(Vector2.ZERO,row.size),Color("b58b4750" if chosen else "ae93632c"),.4)
		if chosen:
			Ink.diamond(row,Vector2(6 if left else row.size.x-5,ROW*.5),3.1,GOLD)
		row.draw_line(Vector2(12,ROW-1),Vector2(row.size.x-6,ROW-1),Color("b3976a30")))
	var edges := Display.columns(_row_width,0 if left else 1)
	var icon_x: int = edges[0]+7
	var x: int = edges[1]
	_display.watch(row,_data.bind(id,zone),_wing if left else _rail_x-_wing,left)
	row.accessibility_name = order.title(id)
	var data := _game.gear.table.get_item(id)
	var desc := ""
	if not data.is_empty():
		_book._icon(row,id,icon_x,5,44)
		desc = CATEGORIES[_index[id]] if data.kind=="misc" else _book.TIER[data.tier]+" · "+(Inventory.SLOT_NAMES[data.slot] if data.kind == "armor" else Profile.CLASSES[Profile.style(id)])
		if Profile.capacity(id)>0:
			desc = ("%s · 余 %d 支" % [_book.TIER[data.tier],order.piece_at(id,zone).left]
					if left else "%s · 共 %d 支" % [_book.TIER[data.tier],order.owned_arrows(id)])
	else:
		Display.icon(_book,row,id,order.title(id),icon_x,5,44)
		desc = "城外随军" if id == "cart" else "负重上限 +15" if id == "pack" else "军粮"
	if order.animal(id):
		desc = "凭券领马" if left else "待提领的马券"
	if undo > 0:
		desc = ("待售 × %d" if left else "待购 × %d") % undo
		if Profile.capacity(id)>0:
			desc += (" · %d 支" % order.piece_at(id,zone).left if left else " · 共 %d 支" % order.owned_arrows(id))
	var count := order.stock(id) if left else order.owned(id)
	var value := order.unit_price(id,zone)
	var caption := "售罄" if left and count==0 else "已备" if left else "凭券" if order.animal(id) else "不收"
	if not enabled:
		desc = caption+"  ·  "+desc
	var title := order.title(id)
	_label(row,title,x,1,edges[2]-x,29,15 if title.length()>8 else 17,PAPER)
	_label(row,desc,x,28,edges[2]-x,23,13,GOLD if undo > 0 else FAINT)
	_label(row,str(count),edges[2],0,52,ROW,16,Ink.TEXT,MID).name = "Quantity"
	_label(row,str(value),edges[3],0,68,ROW,16,GOLD if enabled else FAINT,MID).name = "Value"
	b.text = "›" if left else "‹"
	if undo > 0:
		b.add_theme_color_override("font_color",PAPER)
	b.tooltip_text = ("本摊不收此物" if not left and not order.accepts(id) else caption) if not enabled else "撤销一件" if undo > 0 else ("买入一件" if left else "卖出一件")
	UI.mark(row,_selection == id and _source == zone)


func _data(id: String, zone: String) -> Dictionary:
	var gear := order.outfit
	var worn := zone not in [STORE,BAG]
	var data := {"gear":gear,"id":id,"title":order.title(id),"left":order.piece_at(id,zone).left,
			"slot":zone if worn else "","origin":"当前装备" if worn else "商铺" if zone==STORE else "行囊","worn":worn,
			"price":gear.price(id) if worn else order.unit_price(id,zone),"note":""}
	if order.animal(id):
		data.note = "在%s马厩凭券领马。成军后，未领的马自行随队。"%_town
	elif id=="cart":
		data.note = "每辆载重 %d，购入后在城外候命。"%Campaign.Train.CAPACITY
	elif id=="pack":
		data.note = "随身负重上限增加 15，限购一副。"
	elif not order.is_loose_item(id):
		data.note = "军粮由随军马车运送，每种可备一份。"
	elif zone==BAG and Profile.capacity(id)>0:
		data.note = "行囊共 %d 袋，合计 %d 支"%[order.owned(id),order.owned_arrows(id)]
	return data


func _expand(id: String, side: int) -> void:
	var previous := _expanded_side
	_expanded_side = -1 if previous==side and _expanded_id==id else side
	_expanded_id = id if _expanded_side>=0 else ""
	_inspect(id,STORE if side==0 else BAG)
	if previous>=0 and previous!=side:
		_listing(previous)
	_listing(side)
	if _expanded_side>=0:
		var sc := _lists[side]
		var row: Button = _row_buttons[side][id]
		var bottom := ceili(row.position.y+ROW+EDIT_HEIGHT-sc.size.y)
		sc.set_deferred("scroll_vertical",clampi(sc.scroll_vertical,maxi(0,bottom),int(row.position.y)))


## 一次只调待购或待售的一边。归零只撤回这批，绝不顺带卖掉原有物品。
func _editor(box: Control, id: String, side: int, y: int) -> void:
	var zone := STORE if side==0 else BAG
	var buying := order.sold(id)==0 and (side==0 or order.pending_loose(id)>0)
	var current := order.pending_loose(id) if buying else order.sold(id)
	var maximum := current
	if buying and order.can_move(id,STORE,BAG):
		maximum += maxi(0,order.limit(id)-order.bought(id))
	elif not buying and order.can_move(id,BAG,STORE):
		maximum = mini(Trade.MAX_LINE,current+order.owned(id))
	var strip := _book._layer(box,0,y,_row_width,EDIT_HEIGHT-3) as Control
	strip.name = "QuantityEditor"
	strip.mouse_filter = MOUSE_FILTER_STOP
	_book._rect(strip,0,0,_row_width,EDIT_HEIGHT-3,Color("342e21"))
	var slider := HSlider.new()
	slider.name = "Amount"
	slider.max_value = maxi(1,maximum)
	slider.step = 1
	slider.value = current
	slider.scrollable = false
	slider.editable = maximum>0
	slider.mouse_default_cursor_shape = CURSOR_HSIZE
	for key in ["grabber","grabber_highlight","grabber_disabled"]:
		var image := Image.new()
		var tone := "#f4ce8a" if key=="grabber" else "#fff1bf" if key=="grabber_highlight" else "#706956"
		image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="18" height="20"><path d="M9 1L17 10 9 19 1 10Z" fill="#282219" stroke="'+tone+'" stroke-width="1.5"/><path d="M9 5L13 10 9 15 5 10Z" fill="'+tone+'"/></svg>')
		slider.add_theme_icon_override(key,ImageTexture.create_from_image(image))
	for key in ["slider","grabber_area","grabber_area_highlight"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("171a16") if key=="slider" else Ink.BRASS if key=="grabber_area" else GOLD
		style.content_margin_top = 3
		style.content_margin_bottom = 3
		slider.add_theme_stylebox_override(key,style)
	strip.add_child(slider)
	Ink.at(slider,14,3,_row_width-28,28)
	var minus: Button = _book._button(strip,"Less","−",12,34,35,34,func(): slider.value-=1)
	var plus: Button = _book._button(strip,"More","+",148,34,35,34,func(): slider.value+=1)
	var amount := _label(strip,"",48,33,99,36,15,PAPER,MID)
	_book._button(strip,"Inspect","查看",_row_width-73,34,64,34,func(): _display.enlarge(_data(id,zone)))
	var dest := order.outfit.destination(id)
	if dest!="" and order.can_move(id,zone,dest):
		_book._button(strip,"TryOn","试装",_row_width-144,34,64,34,_transfer.bind(id,zone,dest))
	var update := func(n: int):
		minus.disabled = n<=0
		plus.disabled = n>=maximum
		amount.text = ("待购 " if buying else "待售 ")+str(n)+" / "+str(maximum) if maximum>0 else "仅可查看"
	update.call(current)
	slider.value_changed.connect(func(value: float):
		var before := order.pending_loose(id) if buying else order.sold(id)
		var delta := int(value)-before
		for i in absi(delta):
			if not order.change(id,signi(delta) if buying else -signi(delta)):
				break
		var actual := order.pending_loose(id) if buying else order.sold(id)
		slider.set_value_no_signal(actual)
		update.call(actual)
		# 拖动期间固定编辑行，更新对面库存与结算，不拆掉鼠标正在操作的滑块。
		var old: Button = _row_buttons[side][id]
		var top := int(old.position.y)
		box.remove_child(old)
		old.queue_free()
		_row(box,id,side,top)
		_paint_row(_row_buttons[side][id],id,side==0)
		_listing(1-side)
		_refresh_bill()
		var unavailable := not order.can_move(id,zone,dest)
		if _selection==id and _source==zone:
			_use.disabled = unavailable
		if strip.has_node("TryOn"):
			strip.get_node("TryOn").disabled = unavailable)


func _comparison(id: String, zone: String) -> String:
	var item := order.outfit.table.get_item(id)
	var dest := order.outfit.destination(id)
	var current: String = order.outfit.hero.equip.get(dest,"")
	var price := order.unit_price(id,zone)
	if item.kind=="misc":
		return "%s　·　每件 %d 钱　负重 %.2f\n%s" % [item.name,price,item.weight,item.description]
	var info := "%s　%s　·　每%s %d 钱" % [order.title(id),_book.TIER[item.tier],"袋" if Profile.capacity(id)>0 else "件",price]
	if item.kind == "armor":
		info += "\n" + Inventory.protection(item)
		if current != "" and current != id:
			var old := order.outfit.table.get_item(current)
			var line := "\n比%s　马首 %+d　马身 %+d　马腿 %+d" if item.slot == Gear.Equip.MOUNT_SLOT else "\n比%s　护头 %+d　护身 %+d　护腿 %+d"
			info += line % [order.title(current),item.head-old.head,item.body-old.body,item.leg-old.leg]
	elif Profile.capacity(id)>0:
		if zone == BAG:
			info += "\n%d 袋共 %d 支　下一袋 %d / %d 支" % [order.owned(id),order.owned_arrows(id),order.piece_at(id,zone).left,Profile.capacity(id)]
		else:
			info += "\n这袋余 %d / %d 支" % [order.piece_at(id,zone).left,Profile.capacity(id)]
	if item.kind == "weapon":
		info += "\n"+order.outfit.effect_text(id)
	if item.get("description","") != "":
		info += "\n" + item.description
	if item.slot == Gear.Equip.MOUNT_SLOT:
		return info + "\n重量 %.2f　·　装备后由坐骑负担" % item.weight
	info += "\n需力量 %d　负重 %.2f" % [item.strength,order.outfit.piece_weight(id,order.piece_at(id,zone).left)]
	if int(item.strength) > int(order.outfit.hero.strength):
		info += "　力量不足，穿戴后步速降低"
	return info


func _build_slots() -> void:
	_book._erase(_slots_layer)
	_slots.clear()
	var width := _slots_layer.size.x
	var h := _slots_layer.size.y
	var slot_scale := minf(.93,minf((h-10)/490.0,width/510.0))
	for cell: Dictionary in Inventory.slot_layout(order.mounted):
		var key: String = cell.key
		var x := 11.0 if cell.body else width-11.0-80.0*slot_scale
		var count := Inventory.ARMOR.size() if cell.body else Gear.SLOTS.size()+int(order.mounted)
		var y: float = h * (cell.index+.5) / count - 39.0*slot_scale
		var item: String = order.outfit.hero.equip.get(key,"")
		var button := Inventory.slot_button(_book,_slots_layer,cell.node,cell.caption,Vector2(x,y).round(),
				cell.glyph,item,_slot_clicked.bind(key))
		button.scale = Vector2.ONE*slot_scale
		button.mouse_default_cursor_shape = CURSOR_DRAG if item != "" else CURSOR_POINTING_HAND
		_slots[key] = button
		_bind(button,key,item)
		if item!="":
			_display.watch(button,_data.bind(item,key),_wing+x+button.size.x*slot_scale if cell.body else _wing+x,cell.body)


func _slot_clicked(key: String) -> void:
	if _expanded_side>=0:
		var side := _expanded_side
		_expanded_side = -1
		_listing(side)
	var item: String = order.outfit.hero.equip.get(key,"")
	if not item.is_empty():
		_inspect(item,key)
	elif key == Gear.Equip.MOUNT_SLOT:
		_choose_filter(_keys.find("mount"))
	elif key not in Gear.SLOTS and "armor" in _keys:
		_choose_filter(_keys.find("armor"))
	else:
		_inspect("","")


func _refresh(reset_scroll := false) -> void:
	_expanded_side = -1
	_expanded_id = ""
	for i in _filters.size():
		UI.mark(_filters[i],i == _filter)
	for side in 2:
		_listing(side,reset_scroll)
	_build_slots()
	_refresh_bill()
	_inspect(_selection,_source)


func _refresh_bill() -> void:
	var q := order.quote()
	var capacity := _game.personal_capacity() + (15 if order.bought("pack") else 0)
	_load.text = "负重  %.1f / %d" % [q.weight,capacity]
	_load.add_theme_color_override("font_color",COST if q.weight > capacity else FAINT)
	_funds.text = "盘缠  %d 钱" % _game.money.gold
	if q.net:
		_funds.text += "   →   %d 钱" % (_game.money.gold+q.net)
	_count.text = "交易 %d 件" % q.count
	if q.equipment_changed:
		_count.text += "　·　换装待确认"
	var net := "%+d 钱" % q.net if q.net else "0 钱"
	if _net.text!="" and _net.text!=net:
		Ink.show_in(_net,Vector2(0,5),.12)
	_net.text = net
	_net.add_theme_font_size_override("font_size",17 if _net.text.length() > 9 else 22)
	_net.add_theme_color_override("font_color",COST if q.net < 0 else GAIN if q.net > 0 else PAPER)
	_confirm.disabled = not q.ok
	_clear.disabled = not order.dirty()
	_status.text = "悬停对比，单击调数量，右键查看。\n箭头移一件，Shift 移五件，拖至格位试装。"
	_status.add_theme_color_override("font_color",FAINT)
	if q.message != "":
		error(q.message)


func reset() -> void:
	order.reset()
	_selection = ""
	_source = ""
	_stowed = true
	_bare_horse = false
	_refresh()


func error(message: String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color",COST)


func _destination(id: String, zone: String) -> String:
	return "" if zone == "model" else zone


func _bind(control: Control, zone: String, id := "") -> void:
	var start := _drag.bind(control,id,zone) if id != "" else Callable()
	control.set_drag_forwarding(start,_accept.bind(zone),_drop.bind(zone))


func _drag(_point: Vector2, source: Control, id: String, zone: String) -> Variant:
	if motion.closing or not source.is_visible_in_tree():
		return null
	var ghost := Control.new()
	ghost.mouse_filter = MOUSE_FILTER_IGNORE
	_book._rect(ghost,-30,-30,60,60,Color("111512e5"))
	if order.is_loose_item(id):
		_book._icon(ghost,id,-28,-28,56)
	else:
		_label(ghost,order.title(id).left(1),-28,-28,56,56,22,GOLD,MID)
	_label(ghost,order.title(id),-115,31,230,32,16,PAPER,MID).add_theme_constant_override("outline_size",4)
	source.set_drag_preview(ghost)
	_inspect(id,zone)
	return {"order":order, "revision":order.revision, "id":id, "zone":zone}


func _accept(_point: Vector2, data: Variant, zone: String) -> bool:
	if motion.closing or not is_visible_in_tree() or not data is Dictionary or data.get("order") != order \
			or data.get("revision") != order.revision or data.get("id") not in _stock or not data.get("zone") is String:
		return false
	return order.can_move(data.id,data.zone,_destination(data.id,zone))


func _drop(pt: Vector2, data: Variant, zone: String) -> void:
	if _accept(pt,data,zone):
		_apply_drop.call_deferred(data,zone,Input.is_key_pressed(KEY_SHIFT))


func _apply_drop(data: Dictionary, zone: String, bulk: bool) -> void:
	if _accept(Vector2.ZERO,data,zone):
		_transfer(data.id,data.zone,_destination(data.id,zone),bulk)


func _notification(what: int) -> void:
	if what not in [NOTIFICATION_DRAG_BEGIN,NOTIFICATION_DRAG_END] or not is_inside_tree() or order == null:
		return
	var active := what == NOTIFICATION_DRAG_BEGIN
	var data: Variant = get_viewport().gui_get_drag_data() if active else null
	for key: String in _slots:
		var button: Button = _slots[key]
		button.set_meta("accepting",active and _accept(Vector2.ZERO,data,key))
		button.queue_redraw()
	if is_instance_valid(_hint):
		_hint.text = "拖动转身" if not active else ("放入亮起格位" if data is Dictionary and data.get("zone") in [STORE,BAG] else "拖回右侧卸下")


func _transfer(id: String, source: String, dest: String, bulk := false) -> void:
	if motion.closing or not is_inside_tree() or not order.can_move(id,source,dest):
		return
	var n := 1
	if (bulk or Input.is_key_pressed(KEY_SHIFT)) and source in [STORE,BAG] and dest in [STORE,BAG]:
		# 撤回一批旧货后停止，不能顺势按新品价买回或卖掉原有库存。
		var cancel := order.sold(id) if source == STORE else order.pending_loose(id)
		n = mini(5,cancel) if cancel > 0 else 5
	for i in n:
		if not order.move(id,source,dest):
			break
	if dest not in [BAG,STORE]:
		_horse_view = dest == Gear.Equip.MOUNT_SLOT
		_bare_horse = false
	elif source == Gear.Equip.MOUNT_SLOT:
		_horse_view = false
	_selection = id
	_source = dest
	if dest == STORE or (dest == BAG and source != STORE):
		_selection = ""
		_source = ""
	_refresh()


func _wear_selected() -> void:
	if _source in [STORE,BAG]:
		_transfer(_selection,_source,order.outfit.destination(_selection))
	elif _source in Gear.Equip.SLOTS:
		_transfer(_selection,_source,BAG)


func _toggle_pose() -> void:
	if _model.shows_mount():
		_bare_horse = not _bare_horse
	else:
		_stowed = not _stowed
	_inspect(_selection,_source)


func _inspect(id: String, source: String) -> void:
	_selection = id
	_source = source
	_book.selected = id
	var gear := order.outfit
	var worn := gear.bag.equipped_by("player")
	var from_list := source in [STORE,BAG]
	var dest := gear.destination(id) if from_list else source
	for side in 2:
		for key: String in _row_buttons[side]:
			var row: Button = _row_buttons[side][key]
			var active := key == id and source == (STORE if side == 0 else BAG)
			if row.get_meta("chosen",false) != active:
				UI.mark(row,active)
	for key: String in _slots:
		UI.mark(_slots[key], key == dest)
	_use.disabled = true
	_use.text = "试装"
	var preview_left := -1
	if id.is_empty():
		_name.text = "随身行装"
		_details.text = "减伤 %.1f%%　　步速 %d%%　　力量 %d" % [(1.0-gear.incoming())*100.0,roundi(gear.movement()*100.0),gear.hero.strength]
	elif order.animal(id):
		_name.text = order.title(id)
		_details.text = "马匹自行出城随队。也可在原马厩牵出，在城内骑乘。" if _game.armies.has_companions() else "马匹暂留%s马厩。凭券可在城内骑乘，成军后未领的马自行归队。" % _town
		if order.pending_tickets(id)>0:
			_details.text += "\n持有 %d 张未提领马券，详情见行囊。" % order.pending_tickets(id)
	elif not order.is_loose_item(id):
		_name.text = order.title(id)
		_details.text = "每辆载重 %d　·　购入后在城外候命" % Campaign.Train.CAPACITY if id == "cart" else "随身负重上限增加 15，限购一副" if id == "pack" else "每种军粮备一份，由随军马车运送"
	elif gear.slot(id)=="杂":
		var parcel := gear.table.get_item(id)
		_name.text = order.title(id)
		_details.text = "%s\n随身杂物　·　负重 %.2f" % [parcel.description,parcel.weight]
		_use.text = "不可穿戴"
	else:
		var data := gear.table.get_item(id)
		var weapon: bool = data.kind == "weapon"
		_name.text = order.title(id)
		var stats := Profile.summary(id) if weapon else Inventory.protection(data)
		if Profile.capacity(id)>0:
			preview_left = order.piece_at(id,source).left
			stats = "余 %d / %d 支　 %s" % [preview_left,Profile.capacity(id),stats.trim_prefix("投掷　")]
			if not from_list and Profile.kind(id)=="throw" and gear.rack().count(id)>1:
				stats = gear.ammo_caption(id,source) + "　·　此袋 %d 支" % preview_left
		var meta := "需力量 %d　·　负重 %.2f" % [data.strength,gear.piece_weight(id,preview_left)]
		if data.slot == Gear.Equip.MOUNT_SLOT:
			meta = "重量 %.2f　·　装备后由坐骑负担" % data.weight
		elif gear.hero.strength < data.strength:
			meta += "　·　力量不足"
		if data.slot == Gear.Equip.MOUNT_SLOT and not order.mounted:
			meta = "步行中，可先购入行囊，骑乘后装备"
		elif from_list and dest.is_empty():
			meta = "四格已满，拖到指定携行格替换"
		elif from_list and gear.hero.equip.has(dest) and gear.hero.equip[dest] != "":
			meta += "　·　现用 " + order.title(gear.hero.equip[dest])
		_details.text = stats + "\n" + meta
		_use.disabled = not order.can_move(id,source,dest if from_list else BAG)
		_use.text = ("试装" if dest!="" else "拖至格位") if from_list else "卸下"
	_details.tooltip_text = _comparison(id,source) if order.is_loose_item(id) else _details.text
	_update_tabs()
	if _horse_view and order.mounted:
		_pose.text = "穿甲预览" if _bare_horse else "裸马对照"
		_pose.tooltip_text = "比较坐骑穿甲前后的外观，不改变货单"
		_model.fit_mount(worn,"" if _bare_horse else worn.get(Gear.Equip.MOUNT_SLOT,""))
		return
	_bare_horse = false
	_pose.tooltip_text = "切换手持与收挂预览，不改变实战状态"
	_pose.text = "手持预览" if _stowed else "收挂预览"
	if _stowed:
		_model.fit(worn,"","",gear.quiver,gear.throw_bags())
	else:
		_book.fit_model(_model,worn,"",gear)
	_model.queue_redraw()
