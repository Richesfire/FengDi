extends CanvasLayer
const Keys := preload("res://scripts/input/bindings.gd")
## 主世界共用行囊、城内事务与修习页。只发操作意图，价格、地区与人数由主场景重新核对。
signal dismissed
signal command(action: String, id: String, arg: String, count: int)
signal journey(destination: String)
signal roster_requested
signal visit_action(action: String)
signal section_changed(section: String)

const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Growth := preload("res://scripts/world/world_growth.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const MasteryChart := preload("res://scripts/ui/character/mastery_chart.gd")
const Celestial := preload("res://scripts/ui/character/celestial_chart.gd")
const InventoryView := preload("res://scripts/ui/character/inventory_view.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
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
const PAGES := {"bag":"行囊", "market":"集市", "forge":"铁匠铺", "official":"会见当地长官", "orders":"攻守军令", "envoy":"使节交涉", "tavern":"酒肆", "inn":"旅店", "post":"驿站", "study":"修习"}
const TradePanel := preload("res://scripts/ui/town/trade_panel.gd")
const FORGE_TABS := {"forge":"个人试装", "smith":"军队打造"}
const LEARNING := {
	"盾防":"用盾牌成功格挡时获得历练。", "铁骨":"遭受有效伤害时获得历练。",
	"武器掌握":"近战与弩有效命中时获得历练。每级使各类兵器熟练度的积累提高 5%。", "骑术":"骑马赶路，每行一公里积累历练。",
	"跑动":"徒步赶路，每行五百米积累历练。", "统御":"带兵操练或犒赏部队。每级增加三名常规编制。",
	"工机":"在铁匠铺为军队打造装备。", "口才":"到酒肆说服已结识的英雄同行。", "识人":"与城中酒肆的来客交谈结识。",
	"交易":"在集市中买卖行装。每级使出售所得提高 3%。", "医术":"等待时选择养伤。每级提高 5% 的脱战恢复速度。",
	"向导":"把驿信送到目的地，在驿站交付。", "后勤":"补充军粮。每级降低每日消耗一种军粮的概率。",
	"烹饪":"备好军粮后，在等待时选择烹饪。每级增加半种有效军粮。", "教练":"在城镇晋升士兵。同行教练的等级可与自身叠加。",
}
const TOWN := ["market", "official", "orders", "envoy", "tavern", "inn", "forge", "smith"]
const Directory := preload("res://scripts/ui/town/venue_visit.gd")
var venues: Directory
var location := {}
var officer := ""
var entry_index := -1
var _council := preload("res://scripts/ui/town/war_orders.gd").new()
const FILTERS := InventoryView.Categories.NAMES
const Forge := preload("res://scripts/ui/town/forge_view.gd")
var _forge := Forge.new()
const TIER := ["","一阶","二阶","三阶","四阶","五阶","六阶"]
var page := "bag"
var section := "items"
var _tab_key := "bag"
var trade: TradePanel
const Dialogue := preload("res://scripts/ui/town/town_dialogue.gd")
var talk: Dialogue
const IdentityEditor := preload("res://scripts/ui/character/identity_editor.gd")
var editor: IdentityEditor
var _skill := ""
var _stars: Celestial
var _arms: MasteryChart
var _weapons_open := false
var _weapon_index := 0
var _sky: TextureRect
var _bearing := 0
var _nav: Control
var city := {}
var selected := ""
var _filter := ""
var _replace := ""
var _slots := {}
var _game: Campaign
var _gear: Gear
var edit_set := Gear.WAR
var show_mount := false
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
var item_display: InventoryView.Display
var _veil := UI.veil()
var _board_style: StyleBoxFlat
var _wide := 1280.0
var _expanded := false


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
	if is_instance_valid(talk):
		talk.fit()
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
		_veil.set_shader_parameter("side_width", UI.STRIPS / width)
		Palace.at(_header.get_node("Close"), width-165, 32, 122, 43)
		if section == "items":
			Palace.at(_status, UI.STRIPS+23, 668, width-UI.STRIPS-46, 34)
		if section == "skills":
			Palace.at(_status, 36, 663, width-72, 40)
			Palace.at(_header.get_node("Close"), width-153, 18, 118, 44)
		if section=="town" and _tab_key in FORGE_TABS:
			Palace.at(_status,36,665,width-72,40)
			Palace.at(_header.get_node("Close"),width-153,25,118,44)
		if changed and visible and _game != null and ((section == "items" and page == "bag") or (section == "skills" and page == "study") or (page=="forge" and section=="town" and _tab_key in FORGE_TABS)):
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


func show_book(game: Campaign, hero: Node3D, place: Dictionary, which: String, vendor := "", negotiated := false) -> void:
	cancel_trade()
	Palace.cancel(_body)
	_game = game
	_gear = game.gear
	edit_set = _gear.active_set
	show_mount = false
	_hero = hero
	city = place
	_disabled = false
	visible = true
	_filter = ""
	selected = ""
	_root.color = Color("0d1111fe") if is_instance_valid(talk) else Color("0a0f11bc")
	_root.material = null
	if is_instance_valid(_sky):
		_sky.hide()
	if is_instance_valid(venues):
		venues.visible = which=="talk"
	elif which in Directory.TYPES:
		section = "town"
		page = which
		_paper.hide()
		venues = Directory.new()
		_root.add_child(venues)
		venues.start(self,location,officer,entry_index)
		return
	if which=="talk":
		section = "conversation"
		page = which
		_paper.hide()
		_root.color = Color.TRANSPARENT
		return
	if which in ["face","flag"]:
		_paper.hide()
		section = "identity"
		page = which
		editor = IdentityEditor.new()
		_root.add_child(editor)
		editor.setup(self,which)
		return
	_paper.visible = which not in TradePanel.Trade.STORES
	if not _paper.visible:
		section = "town"
		_presentation(false)
		_root.color = Color("0f1516ee")
		page = which
		_buttons.clear()
		_erase(_nav)
		trade = TradePanel.new()
		_root.add_child(trade)
		trade.setup(self, game, place, which,vendor,negotiated)
		return
	_enter(which)
	if page=="forge":
		_forge.arrive()
		Palace.show_in(_paper,Vector2.ZERO,.185)
	else:
		var origin := Vector2(-66, 0) if which == "bag" else Vector2(0, -32) if which == "study" else Vector2(-22, 0)
		Palace.show_in(_paper, origin, .21)


func speak(speaker: Node3D, contact: Dictionary, plate: Label3D, receiver: Callable) -> void:
	talk = Dialogue.new()
	talk.chosen.connect(receiver)
	talk.open(self,speaker,contact,plate)


func resume_talk(line := "") -> void:
	show_book(_game,_hero,city,"talk")
	talk.present(line)


func end_visit() -> void:
	if is_instance_valid(venues):
		Palace.cancel(_root)
		_root.remove_child(venues)
		venues.queue_free()
		venues = null
	location = {}
	officer = ""
	entry_index = -1


func end_talk() -> void:
	if is_instance_valid(talk):
		talk.finish()
		_root.remove_child(talk)
		talk.queue_free()
		talk = null


func cancel_trade() -> void:
	if is_instance_valid(editor):
		_root.remove_child(editor)
		editor.queue_free()
		editor = null
	if is_instance_valid(trade):
		trade.motion.reset()
		_root.remove_child(trade)
		trade.queue_free()
		trade = null


func _presentation(full: bool) -> void:
	Palace.cancel(_body)
	_expanded = full
	var celestial := section == "skills"
	var forging := section=="town" and _tab_key in FORGE_TABS and full
	if celestial and _sky == null:
		_sky = TextureRect.new()
		_sky.name = "CelestialSky"
		_sky.texture = Palace.art("celestial_atlas")
		_sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_sky.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_sky)
		_root.move_child(_sky, 0)
		Palace.fill(_sky)
	if _sky != null:
		_sky.visible = celestial
	_root.material = _veil if full and not celestial and not forging else null
	_root.color = Color("101718") if forging else Color("060b11") if celestial else Color.WHITE if full else Color("0a0f11bc")
	_paper.add_theme_stylebox_override("panel", StyleBoxEmpty.new() if full else _board_style)
	_paper.queue_redraw()
	_nav.visible = not full or forging
	_heading.visible = section != "items"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if full else HORIZONTAL_ALIGNMENT_LEFT
	_stamp.visible = not full
	_resources.visible = not full
	var close_button := _header.get_node("Close") as Button
	if full:
		Palace.at(_body, 0, 0, 1280, 720)
		if celestial:
			Palace.at(_heading, 42, 10, 132, 56)
		else:
			Palace.at(_heading, 47, 25, 145, 60)
		_heading.add_theme_font_override("font", Palace.font("title"))
		_heading.add_theme_font_size_override("font_size", 36 if celestial else 43)
		Palace.at(_nav, 211, 32, 341, 42)
		Palace.at(_status, 47, 665, 1000 if celestial else 755, 36)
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
	if what==Node.NOTIFICATION_DRAG_END and visible and page=="forge":
		_forge.drag_end()
	if _expanded and section == "items" and what in [Node.NOTIFICATION_DRAG_BEGIN, Node.NOTIFICATION_DRAG_END]:
		_inventory.drag_changed(what == Node.NOTIFICATION_DRAG_BEGIN)


func _enter(which: String) -> void:
	if which == "study":
		_bearing = 0
		_weapons_open = false
		_weapon_index = maxi(0, Growth.Mastery.KEYS.find(Growth.Mastery.family(Profile.style(_game.gear.primary(), _game.gear.shield_ready()))))
	section = "items" if which == "bag" else "skills" if which == "study" else "town"
	if which == "smith":
		which = "forge"
	_tab_key = which
	if which=="forge":
		_forge.reset()
	_presentation(section in ["items", "skills"] or which=="forge")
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
	section_changed.emit(section)


func _tabs() -> Dictionary:
	return FORGE_TABS if section == "town" and _tab_key in FORGE_TABS else {}


func _dismiss() -> void:
	if not visible: return
	if is_instance_valid(trade):
		trade.motion.dismiss(dismissed.emit)
	else:
		dismissed.emit()


func _input(event: InputEvent) -> void:
	if visible and is_instance_valid(item_display) and item_display.is_visible_in_tree() and item_display.handle(event):
		get_viewport().set_input_as_handled()
		return
	if visible and is_instance_valid(trade) and trade.motion.closing:
		get_viewport().set_input_as_handled()
		return
	if visible and is_instance_valid(talk) and talk.visible:
		talk.handle(event)
		return
	if visible and is_instance_valid(venues) and venues.visible:
		venues.handle(event)
		return
	if visible and is_instance_valid(editor):
		editor.handle(event)
		return
	if visible and section == "skills" and is_instance_valid(_arms) and _arms.route_input(event):
		get_viewport().set_input_as_handled()
		return
	if visible and section == "skills" and is_instance_valid(_stars) and _stars.route_input(event):
		get_viewport().set_input_as_handled()
		return
	if not visible or not event is InputEventKey or event.echo:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and is_ancestor_of(focus):
		if event.pressed and Keys.code(event) == KEY_ESCAPE:
			focus.release_focus()
			get_viewport().set_input_as_handled()
		return
	if get_viewport().gui_is_dragging():
		if event.pressed and Keys.code(event) == KEY_ESCAPE:
			get_viewport().gui_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if Keys.code(event) not in [KEY_ESCAPE, KEY_F, KEY_TAB, KEY_I, KEY_C, KEY_P, KEY_J, KEY_LEFT, KEY_RIGHT]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed:
		return
	if section == "town":
		if Keys.code(event) in [KEY_ESCAPE,KEY_TAB,KEY_F] or (page == "post" and Keys.code(event) == KEY_J):
			_dismiss()
		elif page == "official" and Keys.code(event) == KEY_P:
			roster_requested.emit()
		elif page == "forge" and Keys.code(event) in [KEY_LEFT,KEY_RIGHT]:
			open_page("forge" if _tab_key == "smith" else "smith")
		return
	if Keys.code(event) == KEY_P:
		roster_requested.emit()
		return
	if Keys.code(event) in [KEY_LEFT, KEY_RIGHT]:
		if section == "items":
			var keys := FILTERS.keys()
			var step := 1 if Keys.code(event) == KEY_RIGHT else -1
			_set_filter(keys[posmod(keys.find(_filter) + step, keys.size())])
		return
	var target: String = {KEY_I:"bag", KEY_C:"study", KEY_J:"post"}.get(Keys.code(event),"")
	if target != "" and page != target:
		_enter(target)
	else:
		_dismiss()


func _send(action: String, id := "", arg := "", count := 1) -> void:
	if visible and not _disabled and not (is_instance_valid(trade) and trade.motion.closing):
		_disabled = true
		command.emit(action, id, arg, count)
		_disabled = false


func feedback(result: Dictionary) -> void:
	if not visible:
		return
	if result.ok or page in ["orders","envoy"]:
		_rebuild(true)
	_message(result.message, OK if result.ok else WARN)


func _message(caption: String, color := MUTED) -> void:
	_status.text = caption
	_status.add_theme_color_override("font_color", color)


func open_page(which: String) -> void:
	if which not in PAGES and which not in FORGE_TABS:
		return
	if city.is_empty() and which in TOWN:
		_message("进城后才可办理。")
		return
	if which != _tab_key and not _tabs().has(which):
		return
	_council.confirm = ""
	_council.viewing_map = false
	var switching := _tab_key != which
	_tab_key = which
	page = "study" if section == "skills" else "forge" if which == "smith" else which
	selected = ""
	_skill = ""
	_filter = ""
	_scroll = 0
	_rebuild(false)
	if switching:
		if page=="forge":
			_forge.arrive(true)
		else:
			Palace.show_in(_body, Vector2(0, 8), .14)


func _update_title() -> void:
	var where := str(city.get("name", "野外"))
	_heading.text = "%s　·　%s" % [where, PAGES[page]]
	_stamp.text = "行" if city.is_empty() else "市" if page == "market" else "城"
	_resources.text = "%d 钱　　 随身 %.1f / %d　　 日行 %.1f 公里" % [
			_game.money.gold, _game.gear.weight(), int(_game.personal_capacity()), _game.speed(_hero.get("riding"))]
	if section == "items":
		_heading.text = "物 品"
		_stamp.text = "囊"
	elif page=="forge":
		_heading.text = "铁匠铺"
	elif section == "skills":
		_heading.text = "武 艺" if _weapons_open else "天 赋"
		_stamp.text = "修"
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
	_gear = _game.gear.view_outfit(edit_set) if page=="bag" else _game.gear
	_update_title()
	if keep and is_instance_valid(_list):
		_scroll = _list.scroll_vertical
	if is_instance_valid(_preview):
		_body.remove_child(_preview)
	_erase(_body)
	_stars = null
	_arms = null
	_items.clear()
	_slots.clear()
	_list = null
	_detail = null
	if page not in ["bag","forge"] and is_instance_valid(_preview):
		_preview.queue_free()
		_preview = null
	_message("按 Esc 返回街道")
	match page:
		"bag":
			_inventory.build(self, _wide)
		"forge":
			_forge.build(self,_wide,_tab_key=="smith")
		"official":
			_registration()
		"orders":
			_council.orders(self)
		"envoy":
			_council.envoy(self)
		"post":
			_post()
		"study":
			_study()
	if is_instance_valid(_list):
		_list.set_deferred("scroll_vertical", _scroll)


func _scroll_body(x: int, y: int, w: int, h: int, height: int, parent: Control = null) -> Control:
	_list = ScrollContainer.new()
	_list.name = "Rows"
	_list.position = Vector2(x, y)
	_list.size = Vector2(w, h)
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	(parent if parent else _body).add_child(_list)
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
	if switching and section == "items":
		Palace.show_in(_list, Vector2(-13, 0), .15)
		Palace.show_in(_detail, Vector2(-8, 0), .14)
	elif switching:
		Palace.show_in(_body, Vector2(0, 8), .14)


func _icon(parent: Control, id: String, x: int, y: int, side: int) -> void:
	if id.begins_with("misc_") and not Art.Goods.has_animation(id):
		var bale := _layer(parent,x,y,side,side)
		bale.draw.connect(func():
			bale.draw_set_transform(Vector2.ONE*side*.5,-.56,Vector2.ONE*float(side)/40.0)
			bale.draw_rect(Rect2(-14,-8,28,16),Color("c4ae83"))
			bale.draw_rect(Rect2(-14,2,28,6),Color("9e8157"))
			for dx in [-9.0,7.0]:
				bale.draw_rect(Rect2(dx,-9,2.5,18),Color("745135"))
			bale.draw_set_transform(Vector2.ONE*side*.5+Vector2(.29,-.18)*side,-.56,Vector2(.54,1)*float(side)/40.0)
			bale.draw_circle(Vector2.ZERO,8,Color("dfcda5"),true,-1,true)
			bale.draw_circle(Vector2.ZERO,4,Color("866a46"),false,1.8,true))
		return
	var texture := Art.texture(id)
	if texture == null:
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
	icon.texture = texture
	icon.position = Vector2(x,y)
	icon.size = Vector2.ONE * side
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 狭长武器的原缩略图留白很多，沿对角线摆放，仅放大图标的短边。
	var kind := Profile.kind(id)
	if not (Art.QinWeapons.has_animation(Profile.model(id)) or Art.LegacyWeapons.has_animation(Profile.model(id))) \
			and kind in ["throw", "arrows", "side", "back", "bow"]:
		icon.pivot_offset = Vector2.ONE * side * .5
		icon.rotation_degrees = -40.0 if kind == "bow" else 40.0
		icon.scale = Vector2(1.38, 2.1) if kind == "bow" else Vector2(3.6 if kind == "throw" else 1.8, 1.22)
		icon.self_modulate = Color(1.24, 1.20, 1.14)
	parent.add_child(icon)


func _pick_slot(key: String) -> void:
	if page!="bag":
		return
	if key in Gear.SLOTS and selected!="" and _gear.slot(selected) in Gear.SLOTS and not _gear.worn(selected):
		_replace = key
		_inventory.select(selected,true)
		return
	var id: String = _gear.hero.equip.get(key,"")
	if id=="":
		if key not in Gear.SLOTS:
			_set_filter("mount" if key==Gear.Equip.MOUNT_SLOT else "armor")
		else:
			_message("选中行囊中的武器，再点此格指定位置。")
		return
	if _filter!="" and _filter!=InventoryView.Categories.of(_gear,id):
		_filter = ""
		_scroll = 0
		selected = id
		_rebuild(false)
	_inventory.select(id,false,false,key)


func fit_model(model: Preview, garments: Dictionary, id: String, draft: Gear = null, preview_slot := "", preview_left := -1) -> void:
	var gear := draft if draft != null else _gear
	if gear.slot(id) == Gear.Equip.MOUNT_SLOT:
		model.fit_mount(garments,id)
		return
	var primary := gear.primary() if gear.drawn != "empty" else ""
	var off := gear.shield_id() if gear.shield_ready() else ""
	if Profile.primary(id):
		primary = id
		off = gear.shield_id() if Profile.accepts_shield(id) else ""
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
	model.fit(garments, primary, off, gear.quiver, gear.throw_bags(garments,preview_slot,preview_left))


func _ledger(title: String, desc: String) -> void:
	_rect(_body, 32, 12, 314, 419, Color("2e261c"))
	_label(_body, title, 53, 27, 274, 46, 23, GOLD)
	_rect(_body, 53, 84, 271, 1, LINE)
	_note(_body, desc, 53, 101, 265, 224, 16, INK).name = "LedgerDescription"
	_rect(_body, 53, 334, 271, 1, LINE)


func _registration() -> void:
	var rows := _game.armies.roster()
	var side := _game.war.allegiance
	var home: String = city.get("country", "")
	var authority: String = city.name+"　·　军籍"
	if is_instance_valid(talk):
		authority = talk.subject.title+"　"+talk.subject.name
	_ledger(authority,"所属　%s\n声望　%d\n\n随行士兵　%d / %d 人\n将领与伙伴　%d 人\n统御　%d 级"%[
			side if side!="" else "自由身", _game.war.renown,rows.soldiers,_game.rules.limit(),rows.members.size(),_game.rules.command])
	_button(_body,"Roster","查看名册　"+Keys.caption("troops"),52,359,273,44,func(): roster_requested.emit())
	_label(_body,"投效"+home if side=="" else "解下军籍",394,49,642,53,29,GOLD)
	_rect(_body,394,115,637,1,LINE)
	var note := "投效后，你将成为"+home+"的部属。与之交战的各国也将视你为敌。" if side=="" else "你已在"+side+"军中。解下军籍后将不再受领该国的攻守军令。"
	_note(_body,note,394,140,623,92,20,INK)
	var enemies := _game.war.enemies(home if side=="" else side)
	_note(_body,"交战中　"+("、".join(enemies) if not enemies.is_empty() else "暂无敌国"),394,242,637,65,17,MUTED)
	if side=="":
		var allowed := home!="" and _game.war.states.has(home) and _game.war.attitude(home)!="敌对"
		_button(_body,"Enlist","投效"+home if allowed else "此地不受理军籍",394,336,248,49,_send.bind("serve"),true,not allowed)
	else:
		_button(_body,"Resign","解下军籍",394,336,248,49,_send.bind("leave"))
	_message("军务与犒赏可在「信息 · 队伍」中办理。")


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
			_note(_body, "可自行前往，也可按当前行军速度快速前往。到达后按 %s 交信。"%Keys.caption("post"), 391, 181, 625, 105, 19, INK)
			_button(_body, "Journey", "快速前往%s" % dest.name, 391, 307, 302, 52, func(): journey.emit(dest.id), true, _game.speed(_hero.get("riding")) <= 0)
	_message("%s 随时查看书信。行程消耗时间，士气、军粮与超编开销照常结算。"%Keys.caption("post"))

func _mastery_page(opened: bool) -> void:
	if section != "skills" or _weapons_open == opened:
		return
	_weapons_open = opened
	_rebuild(false)
	Palace.show_in(_body, Vector2(0, 12 if opened else -12), .18)


func _study() -> void:
	if _weapons_open:
		_arms = MasteryChart.new()
		_body.add_child(_arms)
		_arms.build(self, _wide)
		return
	_stars = Celestial.new()
	_body.add_child(_stars)
	_stars.build(self, _wide)


func _inspect_skill(key: String) -> void:
	if section == "skills" and is_instance_valid(_stars):
		_skill = key
		_stars.inspect(key)
