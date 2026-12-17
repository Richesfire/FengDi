extends CanvasLayer
## 主世界共用行囊、城内事务与修习页。只发操作意图，价格、地区与人数由主场景重新核对。
signal dismissed
signal command(action: String, id: String, arg: String, count: int)
signal journey(destination: String)
signal roster_requested

const Palace := preload("res://scripts/core/palace_ui.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Growth := preload("res://scripts/world/world_growth.gd")
const UI := preload("res://scripts/core/journey_ui.gd")
const InventoryView := preload("res://scripts/core/inventory_view.gd")
const Preview := preload("res://scripts/core/attire_preview.gd")
const Icons := preload("res://assets/carry/icons.res")
const ArmorIcons := preload("res://assets/actors/armor_icons.res")
const Profile := preload("res://action/scripts/carry_profile.gd")
const SIZE := Vector2(1104, 654)
const PAPER := Color("181a18fa")
const RAISED := Color("292820")
const INK := Palace.PAPER
const GOLD := Palace.GOLD
const MUTED := Palace.MUTED
const RED := Color("793825")
const LINE := Color("7f6746")
const OK := Color("b7ce98")
const WARN := Color("f3a17f")
const PAGES := {"bag":"行囊", "market":"市集", "forge":"铁匠铺", "army":"军务", "inn":"客舍", "post":"驿站", "study":"修习"}
const ITEM_TABS := {"bag":"行囊", "worn":"身上装备"}
const STUDY_TABS := {"study":"技能总览", "personal":"个人技能", "party":"队伍技能", "mixed":"兼修技能"}
const TradePanel := preload("res://scripts/core/trade_panel.gd")
const FORGE_TABS := {"forge":"个人整修", "smith":"军队打造"}
const LEARNING := {
	"盾防":"用盾牌成功格挡时获得历练。", "铁骨":"遭受有效伤害时获得历练。",
	"武器掌握":"近战有效命中时获得历练。", "骑术":"骑马赶路，每行一公里积累历练。",
	"跑动":"徒步赶路，每行五百米积累历练。", "统御":"带兵操练或犒赏部队。每级增加三名常规编制。",
	"工机":"前往铁匠铺整修受损的装备。", "口才":"到客舍说服已结识的英雄同行。", "识人":"与城中客舍的来客交谈结识。",
	"交易":"在市集中买卖行装。每级使出售所得提高 3%。", "医术":"等待时选择养伤。每级提高 5% 的脱战恢复速度。",
	"向导":"把驿信送到目的地，在驿站交付。", "后勤":"补充军粮。每级降低每日消耗一种军粮的概率。",
	"烹饪":"备好军粮后，在等待时选择烹饪。每级增加半种有效军粮。", "教练":"在城镇晋升士兵。同行教练的等级可与自身叠加。",
}
const TOWN := ["market", "horses", "produce", "forge", "smith", "inn"]
const FILTERS := {"":"全部", "头":"头部", "身":"身甲", "肩":"肩甲", "腿":"足部", "手":"护臂", "内衬":"内衬", "武1":"主手", "武2":"副手"}
const TIER := ["","一阶","二阶","三阶","四阶","五阶","六阶"]
var page := "bag"
var section := "items"
var _tab_key := "bag"
var trade: TradePanel
var _skill := ""
var _nav: Control
var city := {}
var selected := ""
var _filter := ""
var _replace := ""
var _slots := {}
var _game: Campaign
var _gear: Gear
var _hero: Node3D
var _root: ColorRect
var _paper: Panel
var _header: Control
var _body: Control
var _status: Label
var _preview: Preview
var _list: ScrollContainer
var _detail: Control
var _items := {}
var _buttons := {}
var _disabled := false
var _scroll := 0
var _stamp: Label
var _heading: Label
var _resources: Label
var _inventory := InventoryView.new()
var _veil := UI.veil()
var _board_style: StyleBoxFlat
var _wide := 1280.0
var _expanded := false
var _selected_color := Color("584127")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	layer = 60
	_root = ColorRect.new()
	_root.color = Color("0a0f11bc")
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_paper = Panel.new()
	_paper.size = SIZE
	var style := _box(PAPER, Color("ba9253"))
	style.shadow_color = Color("0908058e")
	style.shadow_size = 16
	_board_style = style
	_paper.add_theme_stylebox_override("panel", style)
	_root.add_child(_paper)
	_paper.draw.connect(_trim)
	_root.resized.connect(_layout)
	_header = _layer(_paper, 0, 0, SIZE.x, 133)
	_body = _layer(_paper, 0, 135, SIZE.x, 455)
	_stamp = _label(_header, "行", 33, 23, 42, 42, 24, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_heading = _label(_header, "", 92, 17, 340, 51, 26, GOLD)
	_resources = _label(_header, "", 408, 19, 537, 48, 17, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	_button(_header, "Close", "返回  Esc", 965, 24, 108, 38, _dismiss)
	_nav = _layer(_header,32,83,1040,39)
	_status = _label(_paper, "", 34, 596, 1036, 40, 16, MUTED)
	_layout()


func _layout() -> void:
	Palace.cancel(_paper)
	if is_instance_valid(trade):
		trade.fit()
	if _expanded:
		var k := maxf(.01, minf(_root.size.x / UI.SIZE.x, _root.size.y / UI.SIZE.y))
		var width := maxf(UI.SIZE.x, _root.size.x / k)
		var changed := not is_equal_approx(_wide, width) and _paper.size.x == _wide
		_wide = width
		_paper.size = Vector2(width, UI.SIZE.y)
		_paper.scale = Vector2.ONE * k
		_paper.position = Vector2(0.0, (_root.size.y - UI.SIZE.y * k) * .5).round()
		_header.size = Vector2(width, 100)
		_body.size = _paper.size
		_veil.set_shader_parameter("side_width", 540.0 / width)
		Palace.at(_header.get_node("Close"), width-165, 32, 122, 43)
		if changed and visible and _game != null and page == "bag":
			_rebuild(true)
		return
	var k := minf(1.12, minf(_root.size.x / (SIZE.x + 36.0), _root.size.y / (SIZE.y + 36.0)))
	_paper.scale = Vector2.ONE * k
	_paper.position = ((_root.size - SIZE * k) * 0.5).round()


func _trim() -> void:
	if _expanded:
		return
	_paper.draw_rect(Rect2(6, 6, SIZE.x - 12, SIZE.y - 12), Color("75552f"), false)
	for x in [12.0, SIZE.x - 12]:
		for y in [12.0, SIZE.y - 12]:
			var p := Vector2(x, y)
			_paper.draw_line(p, p + Vector2(22 if x < 20 else -22, 0), GOLD)
			_paper.draw_line(p, p + Vector2(0, 22 if y < 20 else -22), GOLD)
	_paper.draw_rect(Rect2(33, 23, 42, 42), RED)
	_paper.draw_rect(Rect2(36, 26, 36, 36), Color("e79970"), false)
	Palace.rule(_paper, Vector2(33, 588), Vector2(1071, 588))
	Palace.rule(_paper, Vector2(33, 74), Vector2(1071, 74))


static func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(2)
	return box


func _layer(parent: Control, x: float, y: float, w: float, h: float) -> Control:
	var c := Control.new()
	parent.add_child(c)
	c.position = Vector2(x, y)
	c.size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _rect(parent: Control, x: float, y: float, w: float, h: float, tint: Color) -> void:
	var r := ColorRect.new()
	parent.add_child(r)
	r.position = Vector2(x, y)
	r.size = Vector2(w, h)
	r.color = tint
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _label(parent: Control, caption: String, x: float, y: float, w: float, h: float,
		px := 17, tint := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = caption
	label.position = Vector2(x, y)
	label.size = Vector2(w, h)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", Palace.font("script" if px >= 22 else "body"))
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _note(parent: Control, caption: String, x: float, y: float, w: float, h: float,
		px := 17, tint := MUTED) -> Label:
	var l := _label(parent, caption, x, y, w, h, px, tint)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.add_theme_constant_override("line_spacing", 5)
	l.size = Vector2(w,h)
	return l


func _button(parent: Control, key: String, caption: String, x: float, y: float, w: float, h: float,
		callback: Callable, accent := false, disabled := false) -> Button:
	var b := Button.new()
	b.name = key
	b.text = caption
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	b.clip_text = true
	b.add_theme_font_override("font", Palace.font())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", Color("ffe2a8"))
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_disabled_color", Color("958775"))
	b.add_theme_stylebox_override("normal", _box(RED if accent else RAISED, LINE if accent else Color("544b39")))
	b.add_theme_stylebox_override("hover", _box(Color("71472c") if accent else Color("493a28"), GOLD))
	b.add_theme_stylebox_override("pressed", _box(Color("693222"), GOLD))
	b.add_theme_stylebox_override("disabled", _box(Color("28231c"), Color("45382b")))
	var focus := _box(Color.TRANSPARENT, GOLD)
	focus.draw_center = false
	b.add_theme_stylebox_override("focus", focus)
	b.disabled = disabled
	if callback.is_valid():
		b.pressed.connect(callback)
	parent.add_child(b)
	return b


func _erase(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func show_book(game: Campaign, hero: Node3D, place: Dictionary, which: String) -> void:
	cancel_trade()
	Palace.cancel(_body)
	_game = game
	_gear = game.gear
	_hero = hero
	city = place
	_disabled = false
	visible = true
	_filter = ""
	selected = ""
	_paper.visible = which not in TradePanel.Trade.STORES
	if not _paper.visible:
		section = "town"
		_presentation(false)
		page = which
		_buttons.clear()
		_erase(_nav)
		trade = TradePanel.new()
		_root.add_child(trade)
		trade.setup(self, game, place, which)
		return
	_enter(which)
	var origin := Vector2(-36, 0) if which == "bag" else Vector2(0, -32) if which == "study" else Vector2(-22, 0)
	Palace.show_in(_paper, origin, .21)


func cancel_trade() -> void:
	if is_instance_valid(trade):
		_root.remove_child(trade)
		trade.queue_free()
		trade = null


func _presentation(full: bool) -> void:
	Palace.cancel(_body)
	_expanded = full
	_root.material = _veil if full else null
	_root.color = Color.WHITE if full else Color("0a0f11bc")
	_paper.add_theme_stylebox_override("panel", StyleBoxEmpty.new() if full else _board_style)
	_paper.queue_redraw()
	_stamp.visible = not full
	_resources.visible = not full
	var close_button := _header.get_node("Close") as Button
	if full:
		Palace.at(_body, 0, 0, 1280, 720)
		Palace.at(_heading, 47, 25, 145, 60)
		_heading.add_theme_font_override("font", Palace.font("title"))
		_heading.add_theme_font_size_override("font_size", 43)
		Palace.at(_nav, 199, 37, 341, 42)
		Palace.at(_status, 47, 665, 755, 36)
		UI.open_button(close_button, false, 18)
	else:
		_paper.size = SIZE
		_header.size = Vector2(SIZE.x, 133)
		Palace.at(_body, 0, 135, SIZE.x, 455)
		Palace.at(_heading, 92, 17, 340, 51)
		_heading.add_theme_font_override("font", Palace.font("script"))
		_heading.add_theme_font_size_override("font_size", 26)
		Palace.at(_nav, 32, 83, 1040, 39)
		Palace.at(_status, 34, 596, 1036, 40)
		Palace.at(close_button, 965, 24, 108, 38)
		close_button.add_theme_stylebox_override("normal", _box(RAISED, LINE))
		close_button.add_theme_stylebox_override("hover", _box(Color("493a28"), GOLD))
	_layout()


func _notification(what: int) -> void:
	if _expanded and section == "items" and what in [Node.NOTIFICATION_DRAG_BEGIN, Node.NOTIFICATION_DRAG_END]:
		_inventory.drag_changed(what == Node.NOTIFICATION_DRAG_BEGIN)


func _enter(which: String) -> void:
	section = "items" if which == "bag" else "skills" if which == "study" else "town"
	if which == "smith":
		which = "forge"
	_tab_key = which
	_presentation(section == "items")
	var tabs := _tabs()
	_erase(_nav)
	_buttons.clear()
	var step := (_nav.size.x if _expanded else 1048.0) / float(maxi(1,tabs.size()))
	for i in tabs.size():
		var id: String = tabs.keys()[i]
		_buttons[id] = _button(_nav, "Tab_" + id, tabs[id], roundf(i*step), 0, floorf(step)-8, 39, open_page.bind(id))
		_buttons[id].add_theme_font_override("font", Palace.font("script"))
		_buttons[id].add_theme_font_size_override("font_size", 21)
		if _expanded:
			UI.open_button(_buttons[id], false, 23)
			UI.accent(_buttons[id])
	open_page(which)


func _tabs() -> Dictionary:
	return ITEM_TABS if section == "items" else STUDY_TABS if section == "skills" else FORGE_TABS if _tab_key in FORGE_TABS else {}


func _dismiss() -> void:
	if visible:
		dismissed.emit()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or event.echo:
		return
	if get_viewport().gui_is_dragging():
		if event.pressed and event.keycode == KEY_ESCAPE:
			get_viewport().gui_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if event.keycode not in [KEY_ESCAPE, KEY_F, KEY_TAB, KEY_I, KEY_C, KEY_P, KEY_J, KEY_B, KEY_LEFT, KEY_RIGHT]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed:
		return
	if section == "town":
		if event.keycode in [KEY_ESCAPE,KEY_TAB,KEY_F] or (page == "army" and event.keycode == KEY_B) or (page == "post" and event.keycode == KEY_J):
			_dismiss()
		elif page == "army" and event.keycode == KEY_P:
			roster_requested.emit()
		elif page == "forge" and event.keycode in [KEY_LEFT,KEY_RIGHT]:
			open_page("forge" if _tab_key == "smith" else "smith")
		return
	if event.keycode == KEY_P:
		roster_requested.emit()
		return
	if event.keycode in [KEY_LEFT, KEY_RIGHT]:
		var keys := _tabs().keys()
		var current := keys.find(_tab_key)
		var step := 1 if event.keycode == KEY_RIGHT else -1
		for i in keys.size():
			current = posmod(current + step,keys.size())
			if not _buttons[keys[current]].disabled:
				open_page(keys[current])
				break
		return
	var target: String = {KEY_I:"bag", KEY_C:"study", KEY_J:"post", KEY_B:"army"}.get(event.keycode,"")
	if target != "" and page != target:
		_enter(target)
	else:
		_dismiss()


func _send(action: String, id := "", arg := "", count := 1) -> void:
	if visible and not _disabled:
		_disabled = true
		command.emit(action, id, arg, count)
		_disabled = false


func feedback(result: Dictionary) -> void:
	if not visible:
		return
	if result.ok:
		_rebuild(true)
	_message(result.message, OK if result.ok else WARN)


func _message(caption: String, color := MUTED) -> void:
	_status.text = caption
	_status.add_theme_color_override("font_color", color)


func open_page(which: String) -> void:
	if which not in PAGES and which not in ITEM_TABS and which not in STUDY_TABS and which not in FORGE_TABS:
		return
	if city.is_empty() and which in TOWN:
		_message("进城后才可办理。")
		return
	if which != _tab_key and not _tabs().has(which):
		return
	var switching := _tab_key != which
	_tab_key = which
	page = "study" if section == "skills" else "bag" if which == "worn" else "forge" if which == "smith" else which
	selected = ""
	_skill = ""
	_filter = ""
	_scroll = 0
	_rebuild(false)
	if switching:
		Palace.show_in(_body, Vector2(0, 8), .14)


func _update_title() -> void:
	var where := str(city.get("name", "野外"))
	_heading.text = "%s　·　%s" % [where, PAGES[page]]
	_stamp.text = "行" if city.is_empty() else "市" if page == "market" else "城"
	_resources.text = "%d 钱　　 随身 %.1f / %d　　 日行 %.1f 公里" % [
			_game.money.gold, _gear.weight(), int(_game.personal_capacity()), _game.speed(_hero.get("riding"))]
	if section == "items":
		_heading.text = "物 品"
		_stamp.text = "囊"
	elif section == "skills":
		_heading.text = "技 能"
		_stamp.text = "修"
		_resources.text = "%s出身　　 %s　　 技能上限 %d 级" % [_game.rules.origin_name(), _game.growth.roots().name, _game.growth.skill_limit()]
	for key in _buttons:
		var b: Button = _buttons[key]
		b.disabled = city.is_empty() and key in TOWN
		b.tooltip_text = "进城后可用" if b.disabled else ""
		if _expanded:
			UI.mark(b, key == _tab_key)
			continue
		b.add_theme_stylebox_override("normal", _box(RED if key == _tab_key else RAISED, GOLD if key == _tab_key else Color("544b39")))
		b.add_theme_color_override("font_color", Color("fff1cc") if key == _tab_key else MUTED)


func _rebuild(keep: bool) -> void:
	_update_title()
	if keep and is_instance_valid(_list):
		_scroll = _list.scroll_vertical
	if is_instance_valid(_preview):
		_body.remove_child(_preview)
	_erase(_body)
	_items.clear()
	_slots.clear()
	_list = null
	_detail = null
	if (page not in ["bag", "forge"] or _tab_key == "smith") and is_instance_valid(_preview):
		_preview.queue_free()
		_preview = null
	_message("按 Esc 返回街道")
	match page:
		"bag":
			_inventory.build(self, _wide)
		"forge":
			if _tab_key == "smith":
				_smith()
			else:
				_equipment()
		"army":
			_army()
		"inn":
			_inn()
		"post":
			_post()
		"study":
			_study()
	if is_instance_valid(_list):
		_list.set_deferred("scroll_vertical", _scroll)


func _scroll_body(x: int, y: int, w: int, h: int, height: int) -> Control:
	_list = ScrollContainer.new()
	_list.name = "Rows"
	_list.position = Vector2(x, y)
	_list.size = Vector2(w, h)
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(_list)
	var c := Control.new()
	c.custom_minimum_size = Vector2(w - 18, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(c)
	var bar := _list.get_v_scroll_bar()
	for key in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("34291e") if key == "scroll" else (LINE if key == "grabber" else GOLD)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		bar.add_theme_stylebox_override(key, sb)
	return c


func _set_filter(key: String) -> void:
	var switching := key != _filter
	_filter = key
	selected = ""
	_scroll = 0
	_rebuild(false)
	if switching:
		Palace.show_in(_body, Vector2(0, 8), .14)


func _equipment() -> void:
	var source := _gear.carried()
	var ids := []
	for id in source:
		if _tab_key == "worn" and not _gear.worn(id):
			continue
		if _filter == "" or _gear.slot(id) == _filter:
			ids.append(id)
	if page == "forge":
		ids.sort_custom(func(a, b): return _gear.condition(a) < _gear.condition(b))
	for i in FILTERS.size():
		var key: String = FILTERS.keys()[i]
		var x := 32 + 44 * i
		var b := _button(_body, "Filter" + str(i), FILTERS[key], x, 10, 42, 33, _set_filter.bind(key), _filter == key)
		b.add_theme_font_size_override("font_size", 14)
	_rect(_body, 438, 9, 1, 424, Color("59452d"))
	_rect(_body, 736, 9, 1, 424, Color("59452d"))
	var box := _scroll_body(32, 54, 394, 380, ids.size() * 48)
	for i in ids.size():
		var id: String = ids[i]
		var entry := _gear.table.get_item(id)
		var y := 48 * i
		var btn := _button(box, "Item_" + id, "", 0, y, 376, 45, _select_item.bind(id))
		_items[id] = btn
		_icon(btn, id, 5, 3, 39)
		_label(btn, entry.name, 55, 0, 166, 45, 17, INK)
		var qty := _gear.bag.count(id)
		var state := "穿戴中" if _gear.worn(id) else "× %d" % qty
		if _gear.worn(id) and entry.kind == "weapon":
			state = "携行 " + _gear.equipped_slot(id).right(1)
			if (_gear.drawn != "empty" and _gear.primary() == id) or (_gear.shield_ready() and _gear.shield_id() == id):
				state = "手持中"
		var tag := "%s　%d%%" % [state, _gear.condition(id)]
		var color := OK if _gear.worn(id) else MUTED
		if _gear.condition(id) < 80:
			color = WARN
		_label(btn, tag, 233, 0, 130, 45, 15, color, HORIZONTAL_ALIGNMENT_RIGHT)
	if not is_instance_valid(_preview):
		_preview = Preview.new()
		_preview.name = "Fitting"
	_preview.large = false
	_preview.queue_redraw()
	_body.add_child(_preview)
	_preview.position = Vector2(449, 3)
	_preview.size = Vector2(277, 337)
	_label(_body, "拖动转身　·　随身四格", 446, 334, 282, 30, 14, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	for i in Gear.SLOTS.size():
		var slot: String = Gear.SLOTS[i]
		var id: String = _gear.hero.equip.get(slot, "")
		var box_ := _button(_body, "Carry" + str(i+1), "", 457 + i * 67, 370, 60, 59, _pick_slot.bind(slot))
		box_.tooltip_text = "%d　%s" % [i+1, "空位" if id == "" else _gear.table.get_item(id).name]
		_slots[slot] = box_
		_label(box_, str(i+1), 5, 1, 14, 19, 12, GOLD)
		if id != "":
			_icon(box_, id, 13, 7, 46)
		else:
			_label(box_, "空", 8, 7, 45, 44, 15, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_detail = _layer(_body, 757, 8, 317, 430)
	if ids.is_empty():
		var prompt := "这个部位还没有物品" if _filter != "" else "行囊里还没有装备"
		_label(box, prompt, 0, 103, 370, 40, 19, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		_label(box, "进城后按 Tab 前往市集", 0, 154, 370, 32, 16, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		_select_item("")
	else:
		_select_item(selected if selected in ids else ids[0])
	_message("铁匠铺可整修个人装备，或按目标兵种打造军装。" if page == "forge" else "滚轮向上换主手，向下切换盾牌。X 收起或拔出，R 切换箭袋位置。出售散件请到市集。")


func _icon(parent: Control, id: String, x: int, y: int, side: int) -> void:
	var pole := Profile.pole_style(id)
	var album := ArmorIcons if ArmorIcons.has_animation(id) else Icons
	if pole == "" and not album.has_animation(id):
		# 原有双手剑没有配套图标，用同一材质的细线徽记补齐。
		var seal := _layer(parent, x, y, side, side)
		seal.draw.connect(func():
			var scale_ := float(side) / 40.0
			seal.draw_set_transform(Vector2(0,0), 0.0, Vector2.ONE * scale_)
			seal.draw_colored_polygon(PackedVector2Array([Vector2(10,28),Vector2(32,5),Vector2(36,4),Vector2(35,9),Vector2(13,31)]), Color("c7c8bf"))
			seal.draw_line(Vector2(12,29),Vector2(35,5),Color("8e9899"),1.0,true)
			seal.draw_line(Vector2(5,35),Vector2(13,27),Color("825031"),3.3,true)
			seal.draw_line(Vector2(6,22),Vector2(19,35),GOLD,2.7,true)
			seal.draw_circle(Vector2(5,35),2.3,GOLD))
		return
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.texture = Palace.art("weapon_" + pole) if pole != "" else album.get_frame_texture(id, 0)
	icon.position = Vector2(x,y)
	icon.size = Vector2.ONE * side
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)


func _pick_slot(key: String) -> void:
	if selected != "" and _gear.slot(selected) in Gear.SLOTS and not _gear.worn(selected) and page != "forge":
		_replace = key
		_select_item(selected, true)
		return
	var id: String = _gear.hero.equip.get(key, "")
	if id == "":
		_message("选中行囊中的武器，再点此格指定位置。")
		return
	if not _items.has(id):
		_filter = ""
		selected = id
		_rebuild(false)
	else:
		_select_item(id)
	if _items.has(id):
		_list.ensure_control_visible(_items[id])


func fit_model(model: Preview, garments: Dictionary, id: String) -> void:
	var primary := _gear.primary() if _gear.drawn != "empty" else ""
	var off := _gear.shield_id() if _gear.shield_ready() else ""
	if Profile.primary(id):
		primary = id
		off = _gear.shield_id() if Profile.accepts_shield(id) else ""
	elif Profile.kind(id) == "shield":
		off = id
		if primary not in garments.values() or not Profile.accepts_shield(primary):
			primary = ""
			for slot in Gear.SLOTS:
				var item: String = garments.get(slot, "")
				if Profile.accepts_shield(item):
					primary = item
					break
	if primary not in garments.values():
		primary = ""
	if off not in garments.values():
		off = ""
	model.fit(garments, primary, off, _gear.quiver)


func _show_rack(garments: Dictionary, id: String, dest: String) -> void:
	fit_model(_preview,garments,id)
	for key in _slots:
		var b: Button = _slots[key]
		b.add_theme_stylebox_override("normal", _box(Color("574025") if key == dest else Color("252621"), GOLD if key == dest else LINE))


func _select_item(id: String, keep_slot := false) -> void:
	if page == "bag":
		_inventory.select(id, keep_slot)
		return
	if not keep_slot:
		_replace = ""
	selected = id
	for item in _items:
		var b: Button = _items[item]
		b.add_theme_stylebox_override("normal", _box(_selected_color if id == item else Color("252621"), GOLD if id == item else Color("564a39")))
	var on_body := _gear.bag.equipped_by("player")
	var preview := on_body.duplicate()
	_erase(_detail)
	if id == "":
		_show_rack(on_body, "", "")
		_label(_detail, "身上行装", 0, 0, 312, 44, 23, GOLD)
		_wearing(62, on_body)
		return
	var slot := _gear.slot(id)
	var row := _gear.table.get_item(id)
	var wearing := _gear.worn(id)
	var owned := _gear.bag.count(id)
	var dest := _gear.destination(id) if _replace == "" else _replace
	var weapon: bool = row.kind == "weapon"
	var full := dest == "" and weapon
	var current: String = on_body.get(dest, "")
	var item_name := str(_gear.table.get_item(current).get("name", "空")) if current != "" else "空"
	var show_slot := dest
	if full:
		show_slot = _gear.equipped_slot(_gear.primary()) if _gear.primary() != "" else "武1"
	if not wearing:
		preview[show_slot] = id
	_show_rack(preview, id, dest)
	var wear_label := "携带到第%s格" % dest.right(1) if weapon else "穿戴"
	if weapon and not wearing and current != "":
		wear_label = "替换第%s格 · %s" % [dest.right(1), item_name]
	if full:
		wear_label = "先点选要替换的携行格"
	_label(_detail, row.name, 0, 0, 305, 42, 24, GOLD)
	_label(_detail, "%s　·　%s　　负重 %.2f" % [Gear.LABELS[slot], TIER[row.tier], row.weight], 1, 44, 312, 32, 16, MUTED)
	_rect(_detail, 0, 85, 313, 1, LINE)
	var y := 99
	if row.kind == "armor":
		_label(_detail, "护头 %d　　 护身 %d　　 护腿 %d" % [row.head, row.body, row.leg], 0, y, 313, 32, 16)
	else:
		_label(_detail, _gear.effect_text(id), 0, y, 313, 32, 16)
	var power := int(_gear.hero.strength)
	_label(_detail, "力量 %d　 /　需求 %d%s" % [power, row.strength, "　不足" if power < row.strength else ""],
			0, y + 37, 313, 32, 16, WARN if power < row.strength else MUTED)
	var detail := "现用　%s" % item_name
	if weapon:
		detail = "四格已满，点击下方格位替换" if full else "携行 %s　·　%s" % [dest.right(1), item_name]
	_label(_detail, detail, 0, y + 82, 313, 32, 17, OK if wearing else INK)
	var dur := _gear.condition(id)
	var status := "耐久 %d / 100　　 余件 %d" % [dur, owned]
	if Gear.Profile.kind(id) == "arrows":
		status = "余箭 %d / 30　耐久 %d%%　备用 %d" % [_gear.arrow_count(id, wearing), dur, owned]
	_label(_detail, status, 0, y + 122, 313, 30, 16, WARN if dur < 80 else MUTED)
	if page == "forge":
		var bill := _gear.repair_price(id)
		_note(_detail, "铁匠铺可修至八成。已穿戴同款时，优先整修身上的一件。", 0, 261, 312, 59, 15)
		_button(_detail, "Repair", "整修　%d 钱" % bill if bill > 0 else "无需整修", 0, 322, 313, 43, _send.bind("repair", id), true, bill <= 0 or bill > _game.money.gold)
		_button(_detail, "GoSmith", "军队打造", 0, 375, 313, 43, open_page.bind("smith"))
	else:
		_label(_detail, "现有减伤 %.1f%%　　步速 %d%%" % [(1.0 - _gear.incoming()) * 100.0, roundi(_gear.movement() * 100)], 0, 263, 313, 34, 16, GOLD)
		_button(_detail, "Wear", "卸下" if wearing else wear_label, 0, 315, 313, 46, _send.bind("take_off" if wearing else "wear", id, dest), true, full)
		_label(_detail, "在市集可出售未穿戴的物品", 0, 372, 313, 40, 15, MUTED)


func _wearing(y: int, worn: Dictionary) -> void:
	for slot in Gear.LABELS:
		var name_ := "空"
		if worn.has(slot):
			name_ = _gear.table.get_item(worn[slot]).name
		_label(_detail, Gear.LABELS[slot], 0, y, 68, 33, 16, MUTED)
		_label(_detail, name_, 77, y, 230, 33, 17, INK)
		y += 40

func _ledger(title: String, desc: String) -> void:
	_rect(_body, 32, 12, 314, 419, Color("2e261c"))
	_label(_body, title, 53, 27, 274, 46, 23, GOLD)
	_rect(_body, 53, 84, 271, 1, LINE)
	_note(_body, desc, 53, 101, 265, 224, 16, INK).name = "LedgerDescription"
	_rect(_body, 53, 334, 271, 1, LINE)


func _army() -> void:
	var rows := _game.armies.roster()
	var men: int = rows.soldiers + rows.members.size()
	var extra := _game.rules.over()
	var gift := _game.money.morale_gift_cost(1, men) if men > 0 else 0
	var disabled := men == 0 or _game.morale >= 100
	_ledger("随行军务", "士兵　%d / %d 人\n将领与英雄　%d 人\n统御　%d 级\n士气　%d / 100\n每日士气　%+d\n超编开销　%d 钱 / 日" % [
			rows.soldiers, _game.rules.limit(), rows.members.size(), _game.rules.command, _game.morale, _game.daily_morale(), extra * _game.rules.COST_PER_DAY])
	_button(_body, "Roster", "查看名册　P", 52, 359, 273, 44, func(): roster_requested.emit())
	_label(_body, "犒赏全队", 380, 15, 245, 39, 20, GOLD)
	_button(_body, "Gift", "士气 +1　%d 钱" % gift, 582, 14, 230, 44, _send.bind("gift"), false, disabled or _game.money.gold < gift)
	var boost := mini(5, 100 - _game.morale)
	_button(_body, "Banquet", "士气 +%d　%d 钱" % [boost, gift * boost], 826, 14, 242, 44,
			_send.bind("gift", "", "", boost), false, disabled or _game.money.gold < gift * boost)
	_rect(_body, 380, 79, 688, 1, LINE)
	_label(_body, "军中编制", 380, 96, 347, 40, 20, GOLD)
	var groups := _game.armies.division_counts()
	var y := 145
	for group in groups:
		_label(_body,"%s　　%d 人" % [_game.armies.division_name(group), groups[group]],390+int((y-145)/180)*323,145+(y-145)%180,308,34,17,INK)
		y += 36
	if groups.is_empty():
		_note(_body,"在民坊附近走近士兵按 F 招募。入伍后他们会到城外集合。",385,157,630,110,18)
	_note(_body,"士兵升阶需要相应军装。请到城镇的铁匠铺打造和换装。",385,356,653,68,17,GOLD)
	_message("P 打开部队名册，可调整编组。")


func _smith() -> void:
	var rows := _game.armies.roster()
	_ledger("军队打造","在军中选定升阶方向。\n\n先按目标兵种打造军装，再配发给可调士兵。每人一套，换装后升一阶。\n\n打造时收取全款，配发不再收费。")
	_label(_body,"军装订单",380,22,300,42,22,GOLD)
	_label(_body,"可调士兵　%d 人" % rows.soldiers,698,22,365,42,17,MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	_rect(_body,380,77,688,1,LINE)
	var branches := []
	for row in rows.units:
		for dest in _game.armies.branches(row.id):
			branches.append([row, dest])
	if branches.is_empty():
		_note(_body, "在民坊附近找到愿意从军的人，走近按 F 交谈。\n招募后，士兵会先到城外候命。" if rows.soldiers == 0 else "暂无可晋升的兵种。", 387, 193, 634, 130, 19)
	else:
		var box := _scroll_body(379,92,693,341,branches.size()*98)
		for i in branches.size():
			var from: Dictionary = branches[i][0]
			var to: String = branches[i][1]
			var target := _game.armies.template(to)
			var price := _game.upgrade_price(to)
			var available := _game.armies.available(from.id)
			var ready := int(_game.uniforms.get(to,0))
			var possible := mini(maxi(0,available-ready),floori(float(_game.money.gold)/maxi(1,price)))
			var y := i*98
			var pair: String = from.id+"_"+to
			_rect(box,0,y,670,92,Color("30281f"))
			_label(box,"%s → %s" % [from.name,target.name],12,y+2,409,37,17)
			_label(box,"%s　可调 %d 人　军装 %d 套　每套 %d 钱" % [TIER[target.tier],available,ready,price],12,y+44,404,35,15,MUTED)
			_button(box,"Craft_"+pair,"打造 1 套",421,y+6,113,37,_send.bind("craft",from.id,to),true,possible<1)
			_button(box,"CraftBatch_"+pair,"打造 %d 套" % possible if possible >= 2 else "批量打造",541,y+6,120,37,_send.bind("craft",from.id,to,possible),false,possible<2)
			_button(box,"Promote_"+pair,"换装 1 人",421,y+49,113,37,_send.bind("upgrade",from.id,to),true,mini(ready,available)<1)
			_button(box,"Batch_"+pair,"换装 %d 人" % mini(ready,available) if mini(ready,available) >= 2 else "批量换装",541,y+49,120,37,_send.bind("upgrade",from.id,to,mini(ready,available)),false,mini(ready,available)<2)
	_message("军装按目标兵种保留。换装只改变兵种，部队总人数不变。")


func _inn() -> void:
	var members: Array = _game.armies.roster().members
	var names := PackedStringArray()
	for p in members:
		if p.role == "hero":
			names.append("%s　%s" % [p.name, "患病" if p.ill else "%d 岁" % p.age])
	_ledger("同行英雄　%d / %d" % [names.size(), Campaign.HERO_MAX], "尚未结伴" if names.is_empty() else "\n".join(names))
	_button(_body, "Roster", "查看名册　P", 52, 359, 273, 44, func(): roster_requested.emit())
	var guest := _game.visitor(city.id)
	if guest.is_empty() or not guest.alive:
		_label(_body, "客舍清静，今日无人投宿。", 393, 120, 650, 65, 22, MUTED)
		return
	_label(_body, guest.name, 393, 41, 300, 55, 30, GOLD)
	_label(_body, "%d 岁　　 %s %d 级" % [guest.age, guest.skill, guest.level], 394, 101, 630, 36, 18, OK)
	_rect(_body, 394, 159, 643, 1, LINE)
	_note(_body, "“%s”" % guest.line, 394, 190, 637, 102, 21, INK)
	if guest.joined:
		_label(_body, "正在与你同行", 393, 330, 631, 54, 19, OK)
	elif not guest.known:
		_button(_body, "Meet", "上前交谈", 393, 330, 235, 49, _send.bind("meet"), true)
	else:
		var short := int(guest.cost - _game.money.gold)
		_button(_body, "Invite", "邀请同行　%d 钱" % guest.cost, 393, 330, 274, 49, _send.bind("hero"), true, short > 0 or names.size() >= Campaign.HERO_MAX)
		var hint := "还差 %d 钱" % short if short > 0 else ("英雄已满" if names.size() >= Campaign.HERO_MAX else "已相识")
		_label(_body, hint, 692, 330, 331, 49, 17, MUTED)
	_message("结识后，即便相隔万里，对方也会继续变老。同行英雄患病时，暂时无法贡献队伍技能。")


func _post() -> void:
	var job := _game.job
	_ledger("驿传", "已送达　%d 封\n\n%s" % [_game.deliveries, "择一封书信送往邻城。\n抵达后到驿站交信，领取酬金。" if job.is_empty() else _game.order_text()])
	_label(_body, "一次携带一封书信", 51, 359, 274, 44, 16, MUTED)
	if job.is_empty():
		if city.is_empty():
			_note(_body, "你没有待送的书信。进城后到驿站看看。", 391, 121, 638, 120, 21, GOLD)
			return
		_label(_body, "待送书信", 379, 21, 415, 47, 23, GOLD)
		var routes := _game.routes(city.id)
		if routes.is_empty():
			_label(_body, "今日没有待送的书信。", 380, 138, 562, 37, 18, MUTED)
		for i in routes.size():
			var dest: Dictionary = routes[i]
			var y := 87 + i * 110
			_rect(_body, 379, y, 689, 97, Color("32291f"))
			_label(_body, "%s　→　%s" % [city.name, dest.name], 400, y + 11, 490, 36, 20)
			var speed := _game.speed(_hero.get("riding"))
			var days := "超载" if speed <= 0.0 else "约 %.1f 日" % maxf(0.5, dest.km / speed)
			_label(_body, "%.1f 公里　　%s　　酬金 %d 钱" % [dest.km, days, dest.pay], 400, y + 49, 485, 35, 16, GOLD)
			_button(_body, "Accept_" + dest.id, "接下书信", 895, y + 25, 150, 48, _send.bind("accept", dest.id), true)
	else:
		var dest := _game.region.place(job.to)
		var source := _game.region.place(job.from)
		_label(_body, "%s　→　%s" % [source.name, dest.name], 390, 60, 633, 58, 28, GOLD)
		_rect(_body, 391, 142, 637, 1, LINE)
		if city.get("id") == job.to:
			_note(_body, "已到%s。交出书信，领取约定的酬金。" % dest.name, 391, 183, 640, 84, 20, INK)
			_button(_body, "Deliver", "交信　领 %d 钱" % job.pay, 391, 307, 291, 52, _send.bind("deliver"), true)
		else:
			_note(_body, "可自行前往，也可按当前行军速度快速前往。到达后按 J 交信。", 391, 181, 625, 105, 19, INK)
			_button(_body, "Journey", "快速前往%s" % dest.name, 391, 307, 302, 52, func(): journey.emit(dest.id), true, _game.speed(_hero.get("riding")) <= 0)
	_message("J 随时查看书信。行程消耗时间，士气、军粮与超编开销照常结算。")

func _study() -> void:
	var growth := _game.growth
	var gift := growth.roots()
	var root_name: String = gift.name if growth.root != "" else "尚未选择根骨"
	if _skill == "":
		_ledger(root_name, "所长　%s\n学习速度　×%.1f\n擅长　%s\n\n智力每满十点，技能上限提升一级。等待时读书可以增长智力。" % [
				gift.focus, gift.speed, "、".join(gift.skills)])
		_label(_body, "选择右侧技能查看历练", 50, 355, 278, 50, 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		var own := growth.level(_skill)
		var cap := growth.skill_limit()
		var bound := "达到当前上限" if own >= cap else "下一级还需 %.1f" % maxf(0.0,(own+1)*10.0-float(growth.xp.get(_skill,0.0)))
		var kind := "个人" if _skill in Growth.PERSONAL else "队伍" if _skill in Growth.PARTY else "兼修"
		var speed: float = gift.speed * (1.25 if _skill in gift.skills else 1.0)
		_ledger(_skill, "%s技能　·　%s\n自身 %d 级　生效 %d 级\n历练 %.1f　%s\n学习速度　×%.2f\n\n%s" % [
				kind, Growth.ASPECT.get(_skill,"智"), own, _game.effective(_skill), float(growth.xp.get(_skill,0.0)),
				bound, speed, LEARNING.get(_skill,"尚无专门的修习途径。")])
		_button(_body, "SkillBack", "查看根骨与所长", 52, 359, 273, 44, _inspect_skill.bind(""))
	var aspects := ["青龙", "玄武", "白虎", "朱雀"]
	for i in 4:
		var key: String = Growth.BASE.keys()[i]
		var value := int(growth.attributes[key])
		var x := 375 + 175 * i
		_rect(_body, x, 12, 164, 80, Color("31281e"))
		_label(_body, "%s · %s" % [aspects[i], key], x + 13, 17, 102, 38, 16, MUTED)
		_label(_body, str(value), x + 99, 16, 51, 39, 22, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		var practice := float(growth.effort.get(key, 0))
		var progress := 1.0 if value >= 100 else clampf(practice / (20.0 if value < 20 else 100.0), 0.0, 1.0)
		_rect(_body, x + 13, 67, 138, 4, Color("59432d"))
		_rect(_body, x + 13, 67, 138 * progress, 4, GOLD)
	var skills := Growth.PERSONAL + Growth.PARTY + Growth.MIXED
	if _tab_key != "study":
		skills = {"personal":Growth.PERSONAL,"party":Growth.PARTY,"mixed":Growth.MIXED}[_tab_key]
	for i in skills.size():
		var key: String = skills[i]
		var x := 375 + (i % 4) * 175
		var y := 110 + floori(i / 4.0) * 46
		var ink := (OK if key in Growth.PARTY else Color("aacde2")) if key not in Growth.PERSONAL else INK
		var pick := _button(_body, "Skill_" + key, "", x, y, 164, 42, _inspect_skill.bind(key))
		pick.add_theme_stylebox_override("normal", _box(Color("533923") if _skill == key else Color("2a241c"), GOLD if _skill == key else Color("372f25")))
		_label(_body, key, x + 8, y, 97, 35, 16, ink)
		var own := growth.level(key)
		var effective := _game.effective(key)
		_label(_body, str(own) if own == effective else "%d→%d" % [own, effective], x + 96, y, 59, 35, 16, ink, HORIZONTAL_ALIGNMENT_RIGHT)
		_rect(_body, x + 8, y + 38, 147, 2, Color("493b2a"))
		var part := float(growth.xp.get(key, 0)) / float((own + 1) * 10)
		_rect(_body, x + 8, y + 38, 147 * clampf(part, 0.0, 1.0), 2, ink)
	_message("米色为个人技能，绿色取队伍最高值，蓝色为兼修技能。箭头后为同行加成后的等级。")


func _inspect_skill(key: String) -> void:
	_skill = key
	_rebuild(false)
