extends RefCounted
## 行囊的两侧分别处理筛选与实物。试穿只更新预览，提交前再次核对来源与格位。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Profile := Gear.Profile
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const ROW := 54
const ARMOR := {"头":"SlotHead", "肩":"SlotShoulders", "身":"SlotBody", "内衬":"SlotLining", "手":"SlotArms", "腿":"SlotFeet"}
const SLOT_NAMES := {"头":"头盔", "肩":"披膊", "身":"身甲", "内衬":"内衬", "手":"护臂", "腿":"足部"}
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
	var counts := {"":0}
	for id: String in gear.carried():
		var piece := gear.slot(id)
		var count := gear.bag.count(id) + int(gear.worn(id))
		counts[piece] = int(counts.get(piece, 0)) + count
		counts[""] += count
		if book._filter != "" and book._filter != piece:
			continue
		ids.append(id)
		if gear.worn(id):
			rows.append([id, true])
		if gear.bag.count(id) > 0:
			rows.append([id, false])
	UI.bands(panel)
	_categories(counts)
	var title: Label = book._label(panel, "行 囊" if book._filter == "" else book.FILTERS[book._filter],
			209, 23, 192, 53, 27, Ink.PAPER)
	title.add_theme_font_override("font", Ink.font("serif"))
	book._label(panel, "%d 件" % counts.get(book._filter, 0), 394, 28, 109, 44, 16, Ink.MUTED, RIGHT)
	UI.edge(panel, Vector2(205,92), Vector2(505,92))
	var list: Control = book._scroll_body(194, 105, 325, 327, maxi(325, rows.size() * ROW))
	_bind(book._list, "bag")
	for i in rows.size():
		_entry(list, i, rows[i][0], rows[i][1])
	if rows.is_empty():
		book._label(list, "尚无此类物品" if book._filter != "" else "行囊空空", 0, 115, 307, 39, 21, Ink.PAPER, MID)
		book._label(list, "可在城中市集添置行装", 0, 154, 307, 34, 15, Ink.MUTED, MID)
	UI.edge(panel, Vector2(205,447), Vector2(505,447))
	_setup_figure()
	book._detail = book._layer(panel, 207, 459, 298, 247)
	book._detail.name = "ItemDetails"
	var first: String = book.selected if book.selected in ids else ("" if ids.is_empty() else ids[0])
	select(first, false, _loose and first == book.selected and _extra.has(first))
	book._message("拖到人物或格位穿戴　　拖回行囊卸下　　拖到右侧空白处丢弃")


func _categories(counts: Dictionary) -> void:
	var title: Label = book._label(panel, "物 品", 17, 20, 148, 60, 36, Ink.GOLD, MID)
	title.add_theme_font_override("font", Ink.font("title"))
	UI.edge(panel, Vector2(22,92), Vector2(161,92))
	var backing: Control = panel.get_node("PrimaryBand")
	backing.mouse_filter = Control.MOUSE_FILTER_STOP
	_bind(backing, "bag")
	var band: Control = panel.get_node("SecondaryBand")
	band.mouse_filter = Control.MOUSE_FILTER_STOP
	_bind(band, "bag")
	for i in book.FILTERS.size():
		var key: String = book.FILTERS.keys()[i]
		var b: Button = book._button(panel, "Filter" + str(i), "", 7, 113 + 48 * i, 168, 46, book._set_filter.bind(key))
		var active: bool = book._filter == key
		UI.open_button(b, active, 23)
		b.draw.connect(func():
			if active or b.is_hovered():
				Ink.wash(b, Rect2(0,0,b.size.x,b.size.y), Color("a6704050" if active else "9677472a"), .42)
			if active:
				Ink.diamond(b, Vector2(18,23), 4.0, Ink.GOLD)
				Ink.diamond(b, Vector2(18,23), 7.0, Color(Ink.GOLD,.38), true)
			var tint := Ink.GOLD if active else Ink.PAPER if b.is_hovered() else Ink.MUTED
			Ink.text(b, book.FILTERS[key], Vector2(39,23), 23, tint, "script")
			var n := int(counts.get(key,0))
			if n > 0:
				Ink.text(b, str(n), Vector2(104,23), 14, Color(tint,.76), "body", RIGHT, 39))
		_bind(b, "bag")
	UI.edge(panel, Vector2(22,565), Vector2(161,565))
	var capacity: int = book._game.personal_capacity()
	var weight := gear.weight()
	book._label(panel, "负重", 25, 583, 136, 25, 15, Ink.MUTED)
	book._label(panel, "%.1f / %d" % [weight, capacity], 25, 606, 143, 34, 20, Ink.PAPER if weight <= capacity else book.WARN)
	book._rect(panel, 26, 647, 130, 2, Color("73644d5e"))
	book._rect(panel, 26, 647, 130 * clampf(weight/maxf(1.0,capacity),0,1), 2, Ink.BRASS if weight <= capacity else book.WARN)
	book._label(panel, "%d 钱" % book._game.money.gold, 25, 659, 148, 41, 19, Ink.GOLD)


func _entry(list: Control, i: int, id: String, worn: bool) -> void:
	var extra := gear.worn(id) and not worn
	var row := gear.table.get_item(id)
	var b: Button = book._button(list, ("Loose_" if extra else "Item_") + id, "", 0, ROW*i, 307, ROW-1, select.bind(id, false, extra))
	if extra:
		_extra[id] = b
	else:
		book._items[id] = b
	UI.open_button(b)
	var dur := gear.condition(id,worn)
	b.draw.connect(func():
		var active: bool = b.get_meta("chosen", false)
		if b.is_hovered() or active:
			Ink.wash(b, Rect2(Vector2.ZERO,b.size), Color("bb874a50") if active else Color("9c916731"), .28)
			if active:
				Ink.diamond(b, Vector2(7,26), 3.25, Ink.GOLD)
		b.draw_line(Vector2(16,53), Vector2(304,53), Color("a39c8731"), 1.0)
		if dur < 100:
			b.draw_line(Vector2(16,50), Vector2(53,50), Color("7c6a5090"), 1.5)
			b.draw_line(Vector2(16,50), Vector2(16+37.0*dur/100.0,50), book.WARN if dur < 80 else Ink.BRASS, 1.5))
	book._icon(b, id, 14, 4, 43)
	if row.kind == "weapon":
		b.tooltip_text = gear.effect_text(id)
	var title: String = "箭袋" if Profile.kind(id) == "arrows" else row.name
	var state := "已穿戴" if worn else "× %d" % gear.bag.count(id)
	if worn and row.kind == "weapon":
		state = "携行 " + gear.equipped_slot(id).right(1)
		if (gear.drawn != "empty" and gear.primary() == id) or (gear.shield_ready() and gear.shield_id() == id):
			state = "手持"
	if Profile.kind(id) == "arrows":
		state = ("%d 支" % gear.arrow_count(id, worn)) + ("" if worn else " ×%d" % gear.bag.count(id))
	book._label(b, title, 64, 0, 139, 53, 17, Ink.PAPER)
	book._label(b, state, 203, 0, 98, 53, 15, Ink.GOLD if worn else Ink.MUTED, RIGHT)
	b.tooltip_text = "%s　耐久 %d%%" % [title, dur]
	_bind(b, "bag", id, worn)


func _setup_figure() -> void:
	var x := roundf(UI.STRIPS + (_w - UI.STRIPS) * .4375)
	if not is_instance_valid(book._preview):
		book._preview = Preview.new()
		book._preview.name = "Fitting"
	var model: Preview = book._preview
	model.large = true
	panel.add_child(model)
	Ink.at(model, x-208, 20, 416, 602)
	model.queue_redraw()
	_bind(model, "model")
	_hint = book._label(panel, "按住人物左右拖动转身", x-206, 621, 412, 29, 15, Ink.MUTED, MID)
	for i in ARMOR.size():
		var key: String = ARMOR.keys()[i]
		_slot(key, ARMOR[key], SLOT_NAMES[key], Vector2(x-259, 64+i*92), i)
	for i in Gear.SLOTS.size():
		_slot(Gear.SLOTS[i], "Carry"+str(i+1), "携行 " + str(i+1), Vector2(x+179, 118+i*118), 6)
	_target = book._layer(panel, x+265, 88, _w-x-269, 548)
	_target.name = "DropSpace"
	_target.mouse_filter = Control.MOUSE_FILTER_STOP
	_target.draw.connect(_drop_art)
	_bind(_target, "ground")
	UI.edge(panel, Vector2(561,660), Vector2(_w-32,660))


func _slot(key: String, node_name: String, caption: String, pos: Vector2, glyph: int) -> void:
	var id: String = gear.hero.equip.get(key, "")
	var b: Button = book._button(panel, node_name, "", pos.x, pos.y, 80, 78, book._pick_slot.bind(key))
	UI.open_button(b)
	b.tooltip_text = "%s　%s" % [caption, "空" if id.is_empty() else gear.table.get_item(id).name]
	book._slots[key] = b
	var glyphs := Ink.art("kit_silhouettes")
	b.draw.connect(func():
		var accepting := bool(b.get_meta("accepting", false))
		var dragging := b.get_viewport().gui_is_dragging()
		var active: bool = accepting if dragging else b.get_meta("chosen", false) or b.is_hovered()
		var over := b.get_global_rect().has_point(b.get_global_mouse_position())
		var tone := Ink.GOLD if active else Color("ad9d82b4")
		if accepting and over:
			tone = Color("ffefbb")
		var fill := Color("151713ad") if id != "" else Color("0d11126f")
		if active:
			fill = Color("94653f96") if over else Color("71492494")
		b.draw_rect(Rect2(1,1,78,76),fill)
		b.draw_rect(Rect2(1,1,78,76),Color(tone,.28),false)
		for v: Vector2 in [Vector2(1,1),Vector2(1,-1),Vector2(-1,1),Vector2(-1,-1)]:
			var corner := Vector2(40,39) + v * Vector2(39,38)
			b.draw_line(corner, corner-Vector2(v.x*12,0), tone, 1.3)
			b.draw_line(corner, corner-Vector2(0,v.y*12), tone, 1.3)
		if active:
			Ink.diamond(b,Vector2(40,1),3.6,tone)
		if id == "":
			b.draw_texture_rect_region(glyphs, Rect2(19,6,42,42), Rect2(64*glyph,0,64,64), Color(tone,.80 if active else .49))
		Ink.text(b,caption,Vector2(0,63),14, tone if active else Ink.TEXT, "body", MID, 80))
	if not id.is_empty():
		book._icon(b, id, 15, 2, 50)
	_bind(b, key, id, not id.is_empty())
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)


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
	var data: Variant = _target.get_viewport().gui_get_drag_data() if active else null
	for key in book._slots:
		var b: Button = book._slots[key]
		b.set_meta("accepting", active and _accepts(Vector2.ZERO, data, key))
		b.queue_redraw()
	if not active or not data is Dictionary:
		_hint.text = "按住人物左右拖动转身"
	elif data.get("worn", false):
		_hint.text = "拖回左栏卸下　·　拖至右侧放在脚边"
	elif gear.worn(data.id):
		_hint.text = "同款已穿戴　·　可将这件放在脚边"
	elif gear.destination(data.id).is_empty():
		_hint.text = "携行已满　·　拖到指定格位替换"
	else:
		_hint.text = "松开放入亮起的格位"


func _accepts(_point: Vector2, data: Variant, zone: String) -> bool:
	if not data is Dictionary or data.get("source") != book or data.get("revision") != gear.revision \
			or not book.visible or book.section != "items" or not data.get("worn") is bool:
		return false
	var id: String = data.get("id","")
	if not gear.table.has_item(id) or (not gear.worn(id) if data.worn else gear.bag.count(id) < 1):
		return false
	if zone == "ground":
		return true
	if zone == "bag":
		return data.worn
	if data.worn or gear.worn(id):
		return false
	var dest := _destination(id) if zone == "model" else zone
	return book._slots.has(dest) and gear.bag.can_equip("player", dest, id)


func _destination(id: String) -> String:
	if id == book.selected and book._replace in Gear.SLOTS and gear.slot(id) in Gear.SLOTS:
		return book._replace
	return gear.destination(id)


func _receive(at: Vector2, data: Variant, zone: String) -> void:
	if _accepts(at, data, zone):
		var dest := _destination(data.id) if zone == "model" else zone
		_commit.call_deferred(data, dest)


func _commit(data: Dictionary, zone: String) -> void:
	if not _accepts(Vector2.ZERO, data, zone):
		return
	var id: String = data.id
	if zone == "ground":
		book._send("drop", id, "worn" if data.worn else "loose")
	elif zone == "bag":
		book._send("take_off", id)
	else:
		book.selected = id
		_loose = false
		book._send("wear", id, zone)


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
	var dest := _destination(id)
	for key in book._slots:
		UI.mark(book._slots[key], key == dest and not extra)
	if id.is_empty():
		book.fit_model(book._preview, preview, "")
		book._label(detail, "随身行装", 0, 4, 292, 38, 23, Ink.GOLD)
		book._note(detail, "点选人物身边的格位，查看装备或筛选对应部件。", 0, 57, 294, 67, 16, Ink.MUTED)
		_current_stats(detail)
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
	var act := "卸下" if wearing else ("替换" if worn_name != "" else "穿戴")
	if not wearing and weapon:
		act = "先选携行格" if full else ("替换第%s格" if worn_name != "" else "携带至第%s格") % dest.right(1)
	if extra:
		act = "同款已穿戴"
	var power := int(gear.hero.strength)
	var title: Label = book._label(detail, "箭袋" if Profile.kind(id)=="arrows" else item.name, 0, 0, 191, 38, 24, Ink.GOLD)
	title.add_theme_font_override("font", Ink.font("serif"))
	book._label(detail, "%s · %s" % [Gear.LABELS[slot], book.TIER[item.tier]], 187, 2, 110, 37, 15, Ink.MUTED, RIGHT)
	var cap := "耐久  %d%%" % dur
	if Profile.kind(id) == "arrows":
		cap += "　余箭 %d" % gear.arrow_count(id, wearing)
	book._label(detail, cap, 0, 43, 196, 27, 15, book.WARN if dur < 80 else Ink.TEXT)
	book._label(detail, "负重  %.2f" % item.weight, 183, 43, 114, 27, 15, Ink.TEXT, RIGHT)
	var stats := gear.effect_text(id) if weapon else "护头 %d　　 护身 %d　　 护腿 %d" % [item.head, item.body, item.leg]
	var lines: Label = book._note(detail, stats, 0, 78, 298, 48, 15, Ink.TEXT)
	lines.name = "PieceStats"
	lines.max_lines_visible = 2
	lines.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lines.mouse_filter = Control.MOUSE_FILTER_PASS
	lines.tooltip_text = stats
	lines.add_theme_constant_override("line_spacing", 2)
	var sub := "穿戴中" if wearing else "试穿中"
	if weapon:
		sub = "携行 " + dest.right(1) if wearing else ("四格已满" if full else "携行预览")
	if not wearing and worn_name != "":
		sub = "现用 " + str(gear.table.get_item(worn_name).name)
	book._label(detail, sub, 0, 122, 164, 29, 15, Ink.MUTED)
	book._label(detail, "力量 %d / 需求 %d" % [power,req], 155, 122, 142, 29, 15, book.WARN if power < req else Ink.TEXT, RIGHT)
	var use: Button = book._button(detail, "Wear", act, 0, 159, 296, 42,
			book._send.bind("take_off" if wearing else "wear", id, dest), true, full or extra)
	UI.open_button(use, true, 20)
	use.draw.connect(func():
		var line := Ink.BRASS if use.disabled else Ink.GOLD
		Ink.wash(use, Rect2(0, 0, 296, 42), Color("ab673564" if use.is_hovered() and not use.disabled else "ab673533"), .5)
		Ink.rule(use, Vector2(7,42), Vector2(289,42), .63, false)
		for x in [51,245]:
			Ink.diamond(use, Vector2(x,21), 3.0, line))
	_current_stats(detail)


func _current_stats(detail: Control) -> void:
	book._label(detail, "当前减伤 %.1f%%" % ((1.0-gear.incoming())*100.0), 0, 215, 155, 30, 15, Ink.MUTED)
	book._label(detail, "步速 %d%%" % roundi(gear.movement()*100), 156, 215, 141, 30, 15, Ink.MUTED, RIGHT)
