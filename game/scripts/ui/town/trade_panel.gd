extends Panel
## 交易时只改货单，拖回原侧冲销，完成由主场景核对地点并提交。
const Profile := preload("res://action/scripts/carry_profile.gd")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Trade := preload("res://scripts/items/market_trade.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const SIZE := Vector2(1376,762)
const GOLD := Palace.GOLD
const INK := Palace.PAPER
const FAINT := Palace.MUTED
const RULE := Color("765b3c")
const GAIN := Color("9fda92")
const COST := Color("ff8875")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const ROW := 64
var order: Trade
var _book
var _game: Campaign
var _lists: Array[ScrollContainer] = []
var _rows: Array[Control] = []
var _model: Preview
var _name: Label
var _details: Label
var _net: Label
var _load: Label
var _funds: Label
var _status: Label
var _count: Label
var _confirm: Button
var _clear: Button
var _filters: Array[Button] = []
var _filter := 0
var _search: LineEdit
var _stock: Array


func setup(book, game: Campaign, town: Dictionary, shop: String) -> void:
	_book = book
	_game = game
	order = Trade.new(game,town.id,shop)
	_stock = order.goods().duplicate()
	if shop == "market":
		_stock.sort_custom(func(a,b): return order.price(a) < order.price(b))
	else:
		# 其他摊位也显示随身散件。只有反悔原单时，左侧才出现这些物品。
		for id: String in game.gear.ids:
			if game.gear.bag.count(id) > 0:
				_stock.append(id)
	size = SIZE
	name = "Trade"
	add_theme_stylebox_override("panel",book._box(Color("181a18fb"),Color("ba9159")))
	_book._rect(self,23,20,1330,2,RULE)
	_book._rect(self,23,81,1330,1,RULE)
	_book._rect(self,23,674,1330,1,RULE)
	_book._rect(self,32,33,36,36,Color("933e2b"))
	_text(self,"市",32,31,36,38,21,INK,MID)
	_text(self,town.name+"　·　"+Trade.STORES[shop],85,24,438,53,26,GOLD)
	_text(self,"交　易",512,24,352,53,25,INK,MID)
	_funds = _text(self,"",864,24,475,53,19,GOLD,RIGHT)
	for side in 2:
		var x := 26 if side == 0 else 872
		var tag := "商店" if side == 0 else "行囊"
		_book._rect(self,x,98,478,557,Color("22231f"))
		_book._rect(self,x,98,478,3,RULE)
		_text(self,tag,x+17,105,121,44,23,GOLD)
		if side == 1:
			_load = _text(self,"",x+128,105,332,44,17,FAINT,RIGHT)
		else:
			if shop == "market":
				_search = LineEdit.new()
				_search.name = "SearchGear"
				_search.placeholder_text = "按品名、动作或标签查找"
				_search.clear_button_enabled = true
				_search.add_theme_font_size_override("font_size", 16)
				_search.add_theme_color_override("font_color", INK)
				_search.add_theme_color_override("font_placeholder_color", FAINT)
				_search.add_theme_stylebox_override("normal", book._box(Color("191c18"), RULE))
				_search.add_theme_stylebox_override("focus", book._box(Color("201f18"), GOLD))
				_search.position = Vector2(x + 149, 109)
				_search.size = Vector2(311, 36)
				add_child(_search)
				_search.text_changed.connect(_search_changed)
				_search.text_submitted.connect(func(_value: String): _search.release_focus())
			else:
				_text(self,Trade.STORES[shop],x+146,105,313,44,17,FAINT,RIGHT)
		var sc := ScrollContainer.new()
		add_child(sc)
		sc.name = "Store" if side == 0 else "Bag"
		sc.position = Vector2(x+8,shop_top(side))
		sc.size = Vector2(462,646-sc.position.y)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var box := Control.new()
		sc.add_child(box)
		box.mouse_filter = MOUSE_FILTER_STOP
		_drop_zone(sc,side)
		_drop_zone(box,side)
		_lists.append(sc)
		_rows.append(box)
	if shop == "market":
		for i in 4:
			var b: Button = _book._button(self,"TradeFilter"+str(i),["全部","衣甲","主手","副手"][i],35+116*i,155,112,36,_choose_filter.bind(i))
			_filters.append(b)
	_text(self,"品名",887,151,105,40,16,FAINT)
	_text(self,"数量",1120,151,56,40,16,FAINT,RIGHT)
	_text(self,"单价",1176,151,87,40,16,FAINT,RIGHT)
	_book._rect(self,885,192,448,1,RULE)
	_model = Preview.new()
	add_child(_model)
	_model.position = Vector2(521,105)
	_model.size = Vector2(334,410)
	_name = _text(self,"",510,518,356,42,23,GOLD,MID)
	_details = _text(self,"",505,558,366,105,16,INK,MID)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.max_lines_visible = 4
	_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_book._rect(self,546,514,284,1,RULE)
	_status = _text(self,"",33,688,650,47,17,FAINT)
	_count = _text(self,"",675,688,145,47,17,FAINT,RIGHT)
	_net = _text(self,"",825,682,151,58,26,INK,RIGHT)
	_net.name = "Net"
	_clear = _book._button(self,"UndoAll","清空",996,688,96,47,reset)
	_book._button(self,"TradeBack","取消",1101,688,96,47,book._dismiss)
	_confirm = _book._button(self,"Complete","完 成",1207,686,141,51,book._send.bind("checkout"),true)
	_confirm.add_theme_font_size_override("font_size",20)
	_refresh()
	_inspect(_stock[0])
	fit()
	# 商店和行囊始终在实处，拖放热区在开页首帧即可用。
	Palace.show_in(self, Vector2.ZERO, .16)


func shop_top(side: int) -> int:
	return 153 if side == 0 and order.shop != "market" else 201


func fit() -> void:
	Palace.cancel(self)
	var viewport := get_parent_control().size
	var k := minf(viewport.x / (SIZE.x+30.0),viewport.y / (SIZE.y+24.0))
	scale = Vector2.ONE*k
	position = ((viewport-SIZE*k)*0.5).round()


func _text(parent: Control, caption: String, x:int,y:int,w:int,h:int,px:int,tint:Color,align:=HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	return _book._label(parent,caption,x,y,w,h,px,tint,align)


func _choose_filter(index:int) -> void:
	_filter = index
	_lists[0].scroll_vertical = 0
	_refresh()


func _search_changed(_value: String) -> void:
	_lists[0].scroll_vertical = 0
	_refresh()


func _match(id:String) -> bool:
	if _search and not _search.text.strip_edges().is_empty():
		var q := _search.text.strip_edges()
		if order.title(id).findn(q) < 0 and not Profile.matches(id, q):
			return false
	if _filter == 0:
		return true
	var slot := _game.gear.slot(id)
	return slot not in ["武1","武2"] if _filter == 1 else slot == ("武1" if _filter == 2 else "武2")


func reset() -> void:
	order.lines.clear()
	_refresh()


func _refresh() -> void:
	for i in _filters.size():
		_filters[i].add_theme_stylebox_override("normal",_book._box(Color("713a29") if i == _filter else Color("352b20"),GOLD if i == _filter else RULE))
	for side in 2:
		var sc := _lists[side]
		var was := sc.scroll_vertical
		var box := _rows[side]
		_book._erase(box)
		var pos := 0
		for id: String in _stock:
			var delta := int(order.lines.get(id,0))
			var owned := order.original(id) + delta
			if side == 0 and delta >= 0 and (not _match(id) or (order.shop != "market" and order.is_loose_item(id))):
				continue
			if side == 1 and owned <= 0:
				continue
			_row(box,id,side,pos*ROW,delta,owned)
			pos += 1
		box.custom_minimum_size = Vector2(444,maxf(sc.size.y,pos*ROW))
		if pos == 0 and side == 0 and _search and not _search.text.strip_edges().is_empty():
			_text(box,"没有相符的行装",0,144,444,40,19,GOLD,MID)
		elif pos == 0:
			_text(box,"暂无散件" if order.shop == "market" else "尚未采办",0,137,444,48,22,GOLD,MID)
			_text(box,"从左侧拖入商品，或点击箭头",0,189,444,40,17,FAINT,MID)
		sc.set_deferred("scroll_vertical",was)
	var q := order.quote()
	_funds.text = "盘缠　%d 钱" % _game.money.gold
	if not order.lines.is_empty():
		_funds.text += "　→　%d 钱" % (_game.money.gold+q.net)
	_load.text = "负重　%.1f / %d" % [q.weight,_game.personal_capacity() + (15 if order.lines.has("pack") else 0)]
	_count.text = "共 %d 件" % q.count
	_net.text = "%+d 钱" % q.net if q.net != 0 else "0 钱"
	_net.add_theme_color_override("font_color",COST if q.net < 0 else GAIN if q.net > 0 else INK)
	_confirm.disabled = not q.ok
	_clear.disabled = order.lines.is_empty()
	_status.text = "左右拖动或点箭头交易，拖回撤销。穿戴中的物品须先卸下。" if order.shop == "market" else ("马车在城外随队候命，靠近车身短按 F 装卸。" if order.shop == "horses" else "军粮送往城外车队，每种备一份。")
	_status.add_theme_color_override("font_color",FAINT)
	if q.message != "":
		error(q.message)


func error(message:String) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color",COST)


func _row(box:Control,id:String,side:int,y:int,qty:int,owned:int) -> void:
	var left := side == 0
	var undo := (left and qty < 0) or (not left and qty > 0)
	var enabled := qty < order.limit(id) if left else (qty > 0 or order.is_loose_item(id))
	var row: Button = _book._button(box,("Item_" if left else "Bag_")+id,"",0,y,444,60,_inspect.bind(id))
	row.mouse_default_cursor_shape = CURSOR_DRAG if enabled else CURSOR_POINTING_HAND
	row.focus_mode = FOCUS_NONE
	_drop_zone(row,side,id if enabled else "")
	if order.is_loose_item(id):
		_book._icon(row,id,6,5,49)
	else:
		_book._rect(row,9,9,42,42,Color("59442e"))
		_text(row,order.title(id).left(1),9,7,42,46,22,GOLD,MID)
	_text(row,order.title(id),64,2,197,34,18,INK)
	var desc := ""
	if order.is_loose_item(id):
		var item := _game.gear.table.get_item(id)
		desc = "%s　%.2f 负重" % [_book.TIER[item.tier],item.weight]
		if not left and order.original(id) > 0:
			desc = "耐久 %d%%　%.2f 负重" % [_game.gear.loose_condition(id,maxi(0,-qty)),item.weight]
		if Profile.kind(id) == "arrows":
			var left_in_bag: int = 30 if left else _game.gear.arrow_count(id, false, maxi(0, -qty))
			desc = "余箭 %d / 30　%.2f 负重" % [left_in_bag, item.weight]
	else:
		desc = "城外随军" if id == "cart" else "随身负重 +15" if id == "pack" else "军粮"
	if undo:
		desc = ("待售 ×%d" % -qty) if left else ("待购 ×%d" % qty)
	_text(row,desc,64,31,206,26,14,GOLD if undo else FAINT)
	if not left:
		_text(row,"×%d" % owned,240,0,56,60,16,INK,RIGHT)
	var price := order.price(id, left != undo, maxi(0, -qty - int(undo))) if enabled else 0
	_text(row,"%d 钱" % price if enabled else "已备",296,0,87,60,16,GOLD if enabled else FAINT,RIGHT)
	var button: Button = _book._button(row,("Add_" if left else "Remove_")+id,"›" if left else "‹",392,7,44,46,_move.bind(id,side),undo,not enabled)
	button.add_theme_font_size_override("font_size",27)
	button.tooltip_text = "已备" if not enabled else "撤销一件" if undo else ("买入一件" if left else "卖出一件")
	_drop_zone(button,side,id if enabled else "")


func _drop_zone(c:Control,side:int,id:="") -> void:
	c.set_drag_forwarding(_drag.bind(side,id,c) if id != "" else Callable(),_accept.bind(side),_drop.bind(side))


func _drag(_point:Vector2,side:int,id:String,source:Control) -> Variant:
	var label := Label.new()
	label.text = "　"+order.title(id)+"　"
	label.add_theme_font_size_override("font_size",21)
	label.add_theme_stylebox_override("normal",_book._box(Color("483424"),GOLD))
	source.set_drag_preview(label)
	_inspect(id)
	return {"order":order,"id":id,"side":side}


func _accept(_point:Vector2,data:Variant,side:int) -> bool:
	return data is Dictionary and data.get("order") == order and data.get("side") == 1-side and data.get("id") in _stock


func _drop(point:Vector2,data:Variant,side:int) -> void:
	if _accept(point,data,side):
		_move.call_deferred(data.id,data.side)


func _move(id:String,side:int) -> void:
	if order.change(id,1 if side==0 else -1):
		_refresh()
		_inspect(id)


func _inspect(id:String) -> void:
	_book.selected = id
	_name.text = order.title(id)
	var gear := _game.gear
	var worn := gear.bag.equipped_by("player")
	if order.is_loose_item(id):
		var row := gear.table.get_item(id)
		var dest := gear.destination(id)
		if dest == "":
			dest = "武1"
		worn[dest] = id
		_details.text = ("护头 %d　护身 %d　护腿 %d" % [row.head,row.body,row.leg] if row.kind == "armor" else gear.effect_text(id)) + "\n需要力量 %d　·　负重 %.2f" % [row.strength,row.weight]
	else:
		_details.text = "载重 %d　·　日行 22 公里\n购入后在城外候命" % Campaign.Train.CAPACITY if id == "cart" else "随身负重上限增加 15\n限购一副" if id == "pack" else "补充军粮种类\n由随军马车运送"
	_details.tooltip_text = _details.text
	_details.mouse_filter = MOUSE_FILTER_PASS
	_book.fit_model(_model,worn,id)

