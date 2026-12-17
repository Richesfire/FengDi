extends RefCounted
## 个人行囊。试穿不入账。拖放只发物品编号、来源和去向，主世界复核实物。
const Ink := preload("res://scripts/core/palace_ui.gd")
const UI := preload("res://scripts/core/journey_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Preview := preload("res://scripts/core/attire_preview.gd")
const Profile := Gear.Profile
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const ROW := 50
var book
var gear: Gear
var panel: Control
var _target: Control
var _extra := {}
var _loose := false
var _hint: Label
var _w := 1280.0


func build(owner, width: float) -> void:
	book = owner
	panel = book._body
	gear = book._gear
	_w = width
	_extra.clear()
	var ids := []
	var rows := []
	for id: String in gear.carried():
		if (book._tab_key == "worn" and not gear.worn(id)) or (book._filter != "" and book._filter != gear.slot(id)):
			continue
		ids.append(id)
		if gear.worn(id):
			rows.append([id, true])
		if gear.bag.count(id) > 0 and book._tab_key != "worn":
			rows.append([id, false])
	UI.edge(panel, Vector2(46, 100), Vector2(535, 100))
	UI.edge(panel, Vector2(46, 482), Vector2(535, 482))
	UI.edge(panel, Vector2(46, 652), Vector2(width-46, 652))
	book._rect(panel, 137, 120, 1, 344, Color("998c6d49"))
	for i in book.FILTERS.size():
		var key: String = book.FILTERS.keys()[i]
		var y: int = 117 + 39 * i
		var b: Button = book._button(panel, "Filter" + str(i), book.FILTERS[key], 38, y, 86, 35, book._set_filter.bind(key))
		UI.open_button(b, book._filter == key, 20)
		if book._filter == key:
			b.add_theme_color_override("font_color", Ink.GOLD)
			b.draw.connect(func(): Ink.diamond(b, Vector2(9, 17), 3.6, Ink.GOLD))
	var list: Control = book._scroll_body(151, 116, 389, 351, maxi(349, rows.size()*ROW))
	_bind(book._list, "bag")
	for i in rows.size():
		_entry(list, i, rows[i][0], rows[i][1])
	if rows.is_empty():
		var caption := "这个部位还没有物品" if book._filter != "" else "尚无穿戴" if book._tab_key == "worn" else "行囊空空"
		book._label(list, caption, 0, 130, 366, 43, 22, Ink.GOLD, MID)
		book._label(list, "入城后短按 Tab 可前往市集", 0, 174, 366, 36, 15, Ink.MUTED, MID)
	_setup_figure()
	book._detail = book._layer(panel, 47, 491, 492, 153)
	var first: String = book.selected if book.selected in ids else ("" if ids.is_empty() else ids[0])
	select(first, false, _loose and first == book.selected and _extra.has(first))
	book._message("拖至人物穿戴　　拖回行囊卸下　　拖至右侧空白放在脚边")


func _entry(list: Control, i: int, id: String, worn: bool) -> void:
	var extra := gear.worn(id) and not worn
	var row := gear.table.get_item(id)
	var b: Button = book._button(list, ("Loose_" if extra else "Item_") + id, "", 0, ROW*i, 368, 49, select.bind(id, false, extra))
	if extra:
		_extra[id] = b
	else:
		book._items[id] = b
	UI.open_button(b)
	b.draw.connect(func():
		var active: bool = b.get_meta("chosen", false)
		if b.is_hovered() or active:
			Ink.wash(b, Rect2(0, 0, b.size.x, b.size.y), Color("bb874a46") if active else Color("9c916731"), .28)
			if active:
				Ink.diamond(b, Vector2(6, 25), 3.2, Ink.GOLD)
		b.draw_line(Vector2(18, 49), Vector2(361, 49), Color("a39c8730"), 1.0))
	book._icon(b, id, 17, 4, 43)
	book._label(b, "箭袋" if Profile.kind(id) == "arrows" else row.name, 71, 0, 158, 49, 18, Ink.PAPER)
	var state := "已穿戴" if worn else "× %d" % gear.bag.count(id)
	if worn and row.kind == "weapon":
		state = "携行 " + gear.equipped_slot(id).right(1)
		if (gear.drawn != "empty" and gear.primary() == id) or (gear.shield_ready() and gear.shield_id() == id):
			state = "手持"
	if Profile.kind(id) == "arrows":
		state = ("%d 支" % gear.arrow_count(id, worn)) + ("" if worn else " ×%d" % gear.bag.count(id))
	var dur := gear.condition(id,worn)
	book._label(b, state, 195, 0, 96, 50, 15, Ink.GOLD if worn else Ink.MUTED, RIGHT)
	book._label(b, "%d%%" % dur, 294, 0, 63, 50, 14, Color("c8bfaa") if dur>=80 else book.WARN, RIGHT)
	_bind(b, "bag", id, worn)


func _setup_figure() -> void:
	var x := 552.0 + (_w - 552.0) * .354
	if not is_instance_valid(book._preview):
		book._preview = Preview.new()
		book._preview.name = "Fitting"
	var model: Preview = book._preview
	model.large = true
	model.queue_redraw()
	panel.add_child(model)
	Ink.at(model, x - 217, 18, 434, 541)
	_bind(model, "model")
	_hint = book._label(panel, "按住人物左右拖动转身", x - 201, 531, 402, 32, 14, Ink.MUTED, MID)
	for i in Gear.SLOTS.size():
		var slot: String = Gear.SLOTS[i]
		var id: String = gear.hero.equip.get(slot, "")
		var b: Button = book._button(panel, "Carry" + str(i+1), "", x-158+i*81, 572, 73, 62, book._pick_slot.bind(slot))
		UI.open_button(b)
		b.tooltip_text = "携行格 %d　%s" % [i+1, "空" if id=="" else gear.table.get_item(id).name]
		book._slots[slot] = b
		b.draw.connect(func():
			var active: bool = b.get_meta("chosen", false) or b.is_hovered()
			var line := Ink.GOLD if active else Color("aa9267a4")
			b.draw_rect(Rect2(0, 0, 73, 62), Color("a17c4940") if active else Color("0b0d0d66"))
			for v in [Vector2(1,1),Vector2(1,-1),Vector2(-1,1),Vector2(-1,-1)]:
				var at: Vector2 = Vector2(36.5,31) + v*Vector2(36,30)
				b.draw_line(at, at - Vector2(v.x * 14, 0), line, 1.25)
				b.draw_line(at, at - Vector2(0, v.y * 14), line, 1.25))
		book._label(b, str(i+1), 5, 0, 14, 21, 12, Ink.MUTED)
		if not id.is_empty():
			book._icon(b, id, 14, 6, 51)
		else:
			book._label(b, "空", 10, 7, 56, 47, 15, Ink.MUTED, MID)
		_bind(b, slot, id, not id.is_empty())
	_target = book._layer(panel, x + 220, 104, _w - x - 246, 530)
	_target.name = "DropSpace"
	_target.mouse_filter = Control.MOUSE_FILTER_STOP
	_target.draw.connect(_drop_art)
	_bind(_target, "ground")
	_bind(book._buttons.bag, "bag")
	book._label(panel, "随身  %.1f / %d　　　%d 钱" % [gear.weight(), book._game.personal_capacity(), book._game.money.gold],
			_w - 460, 665, 412, 36, 17, Ink.PAPER, RIGHT)


func _drop_art() -> void:
	var at := _target.size * Vector2(.5, .25)
	var dragging := _target.get_viewport().gui_is_dragging()
	if not dragging:
		return
	var over := _target.get_global_rect().has_point(_target.get_global_mouse_position())
	if _target.get_local_mouse_position().y < _target.size.y * .45:
		at.y = _target.size.y * .73
	var ink := Color("ffd3a3") if over else Ink.MUTED
	Ink.wash(_target, Rect2(Vector2.ZERO, _target.size), Color("a3532b44" if over else "614c311e"), .5)
	Ink.diamond(_target, at + Vector2(0,-36), 8, ink, true)
	Ink.text(_target, "放在脚边", Vector2(0,at.y), 25, ink, "script", MID, _target.size.x)
	Ink.text(_target, "靠近后按 F 捡回", Vector2(0,at.y+37), 15, ink, "body", MID, _target.size.x)


func _bind(control: Control, zone: String, id := "", worn := false) -> void:
	var source := _drag.bind(control, id, worn) if id != "" else Callable()
	control.set_drag_forwarding(source, _accepts.bind(zone), _receive.bind(zone))
	if zone == "ground":
		control.mouse_entered.connect(control.queue_redraw)
		control.mouse_exited.connect(control.queue_redraw)
		control.gui_input.connect(_drag_over)


func _drag_over(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _target.get_viewport().gui_is_dragging():
		_target.queue_redraw()


func _drag(_pos: Vector2, source: Control, id: String, worn: bool) -> Variant:
	if book.section != "items" or not book.visible or not source.is_visible_in_tree():
		return null
	var ghost := Control.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	book._rect(ghost, -31, -31, 62, 62, Color("101411df"))
	book._icon(ghost, id, -29, -29, 58)
	var title: String = gear.table.get_item(id).name if Profile.kind(id) != "arrows" else "箭袋 · 余 %d 支" % gear.arrow_count(id, worn)
	book._label(ghost, title, -120, 32, 240, 32, 16, Ink.PAPER, MID).add_theme_constant_override("outline_size", 4)
	source.set_drag_preview(ghost)
	return {"source": book, "revision": gear.revision, "id": id, "worn": worn}


func drag_changed(active: bool) -> void:
	if not is_instance_valid(_target) or not is_instance_valid(_hint):
		return
	_target.queue_redraw()
	_hint.text = "拖到人物穿戴　·　拖到携行格替换" if active else "按住人物左右拖动转身"


func _accepts(_point: Vector2, data: Variant, zone: String) -> bool:
	if not data is Dictionary or data.get("source") != book or data.get("revision") != gear.revision \
			or not book.visible or book.section != "items":
		return false
	if zone == "ground":
		return true
	if zone == "bag":
		return data.worn
	if data.worn or gear.worn(data.id):
		return false
	if zone == "model":
		return gear.destination(data.id) != "" or (book.selected == data.id and book._replace != "")
	return zone in Gear.SLOTS and gear.slot(data.id) in Gear.SLOTS


func _receive(at: Vector2, data: Variant, zone: String) -> void:
	if _accepts(at, data, zone):
		_commit.call_deferred(data, zone)


func _commit(data: Dictionary, zone: String) -> void:
	if not _accepts(Vector2.ZERO, data, zone):
		return
	var id: String = data.id
	if zone == "ground":
		book._send("drop", id, "worn" if data.worn else "loose")
	elif zone == "bag":
		book._send("take_off", id)
	else:
		var slot := zone if zone != "model" else (str(book._replace) if book.selected == id else "")
		book.selected = id
		book._send("wear", id, slot)


func select(id: String, keep_slot := false, extra := false) -> void:
	if not keep_slot:
		book._replace = ""
	_loose = extra
	book.selected = id
	for k in book._items:
		UI.mark(book._items[k], id == k and not extra)
	for k in _extra:
		UI.mark(_extra[k], id == k and extra)
	var preview := gear.bag.equipped_by("player")
	var detail: Control = book._detail
	book._erase(detail)
	var wearing := gear.worn(id) and not extra
	var dest: String = gear.destination(id) if book._replace == "" else book._replace
	for key in book._slots:
		UI.mark(book._slots[key], key == dest)
	if id.is_empty():
		book.fit_model(book._preview, preview, "")
		book._label(detail, "随身行装", 0, 5, 290, 39, 25, Ink.GOLD)
		book._label(detail, "可按部位筛选，也可查看已穿戴的装备。", 0, 55, 480, 35, 16, Ink.MUTED)
		return
	var item := gear.table.get_item(id)
	var slot := gear.slot(id)
	var weapon: bool = item.kind == "weapon"
	var worn_name: String = preview.get(dest, "")
	var full := dest.is_empty() and weapon
	var show := dest if not full else (gear.equipped_slot(gear.primary()) if gear.primary() != "" else "武1")
	if not wearing:
		preview[show] = id
	book.fit_model(book._preview, preview, id)
	var req: int = item.strength
	var dur := gear.condition(id, wearing)
	var piece := "%s　·　%s" % [Gear.LABELS[slot], book.TIER[item.tier]]
	var act := "卸下" if wearing else "穿戴"
	if not wearing and weapon:
		act = "先选携行格" if full else ("替换第%s格" if worn_name != "" else "携带至第%s格") % dest.right(1)
	if extra:
		act = "同款已穿戴"
	var power := int(gear.hero.strength)
	var title: Label = book._label(detail, "箭袋" if Profile.kind(id)=="arrows" else item.name, 0, 1, 224, 43, 27, Ink.GOLD)
	title.add_theme_font_override("font", Ink.font("serif"))
	book._label(detail, piece, 230, 6, 123, 36, 15, Ink.MUTED)
	var use: Button = book._button(detail, "Wear", act, 350, 3, 138, 39,
			book._send.bind("take_off" if wearing else "wear", id, dest), true, full or extra)
	UI.open_button(use, true, 19)
	use.draw.connect(func():
		var line := Ink.BRASS if use.disabled else Ink.GOLD
		Ink.wash(use, Rect2(0, 0, 138, 39), Color("b55a3650"), .5)
		Ink.rule(use, Vector2(7,39), Vector2(131,39), .65, false)
		for x in [7,131]: Ink.diamond(use, Vector2(x,20), 3.3, line))
	var cap := "耐久  %d%%" % dur
	if Profile.kind(id) == "arrows":
		cap += "　余箭 %d" % gear.arrow_count(id, wearing)
	book._label(detail, cap, 0, 47, 199, 30, 16, book.WARN if dur<80 else Ink.TEXT)
	book._label(detail, "负重  %.2f" % item.weight, 202, 47, 123, 30, 16, Ink.TEXT)
	book._label(detail, "力量  %d / 需求 %d" % [power, req], 319, 47, 165, 30, 16, book.WARN if power<req else Ink.TEXT, RIGHT)
	var stats := gear.effect_text(id) if weapon else "护头 %d　　　护身 %d　　　护腿 %d" % [item.head, item.body, item.leg]
	book._label(detail, stats, 0, 78, 489, 30, 16, Ink.TEXT)
	var sub := "穿戴中" if wearing else "试穿中"
	if weapon:
		sub = "手持预览" if wearing else ("选择要替换的携行格" if full else "携行预览")
	if not wearing and worn_name != "":
		sub += "　·　现用 " + str(gear.table.get_item(worn_name).name)
	book._label(detail, sub, 0, 111, 258, 30, 15, Ink.MUTED)
	book._label(detail, "减伤 %.1f%%　　步速 %d%%" % [(1.0-gear.incoming())*100.0, roundi(gear.movement()*100)],
			240, 111, 244, 30, 15, Ink.MUTED, RIGHT)
