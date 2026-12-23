extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 行囊的两侧分别处理筛选与实物。试穿只更新预览，提交前再次核对来源与格位。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Profile := Gear.Profile
const Categories := preload("res://scripts/items/item_categories.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const ROW := 54
const ARMOR := {"头":"SlotHead", "肩":"SlotShoulders", "身":"SlotBody", "内衬":"SlotLining", "手":"SlotArms", "腿":"SlotFeet"}
const SLOT_NAMES := {"头":"头盔", "肩":"披膊", "身":"身甲", "内衬":"内衬", "手":"护臂", "腿":"足部", "马甲":"马甲"}
var book
var gear: Gear
var panel: Control
var _target: Control
var _loose := false
var _hint: Label
var _w := 1280.0


func build(owner, width: float) -> void:
	book = owner
	panel = book._body
	gear = book._gear
	_w = width
	var rows := []
	var counts := {"":0}
	for id: String in gear.bag.stock:
		var piece := Categories.of(gear,id)
		var count := gear.bag.count(id)
		counts[piece] = int(counts.get(piece, 0)) + count
		counts[""] += count
		if book._filter == "" or book._filter == piece:
			rows.append(id)
	for ref: String in book._game.stables.pending():
		counts.mount = int(counts.get("mount",0))+1
		counts[""] += 1
		if book._filter in ["","mount"]:
			rows.append("horse_ticket_"+ref)
	rows = Categories.sorted_ids(gear,rows)
	# 随队物资只在对应分类列出摘要，不作为可穿戴、丢弃或远程装卸的行囊散件。
	var stores := {}
	counts.mount = int(counts.get("mount",0)) + book._game.carts + int(book._game.pack)
	counts.food = book._game.food.size()
	if book._filter == "mount":
		if book._game.carts > 0:
			stores.cart = book._game.carts
		if book._game.pack:
			stores.pack = 1
	elif book._filter == "food":
		for food: String in book._game.food:
			stores[food] = int(stores.get(food,0)) + 1
	UI.bands(panel)
	_categories(counts)
	var title: Label = book._label(panel, "行 囊" if book._filter == "" else book.FILTERS[book._filter],
			209, 23, 192, 53, 27, Ink.PAPER)
	title.add_theme_font_override("font", Ink.font("serif"))
	book._label(panel, "%d 件" % counts.get(book._filter, 0), 394, 28, 109, 44, 16, Ink.MUTED, RIGHT)
	UI.edge(panel, Vector2(205,92), Vector2(505,92))
	var list: Control = book._scroll_body(194, 105, 325, 327, maxi(325, (rows.size()+stores.size()) * ROW))
	_bind(book._list, "bag")
	for i in rows.size():
		_entry(list, i, rows[i])
	for i in stores.size():
		var id: String = stores.keys()[i]
		var title_: String = book._game.money.vehicle(id).name if id in ["cart","pack"] else book._game.money.food_name(id)
		var y := (rows.size()+i)*ROW
		var entry: Label = book._label(list,title_,16,y,180,ROW,18,Ink.PAPER)
		entry.name = "Train_"+id
		book._label(list,"随队　× %d" % stores[id],193,y,106,ROW,15,Ink.GOLD,RIGHT)
		UI.edge(list,Vector2(9,y+ROW-1),Vector2(301,y+ROW-1))
	if rows.is_empty() and stores.is_empty():
		book._label(list, _empty_hint(), 0, 115, 307, 39, 21, Ink.PAPER, MID)
		book._label(list, "点人物两侧格位查看穿戴件", 0, 154, 307, 34, 15, Ink.MUTED, MID)
	UI.edge(panel, Vector2(205,447), Vector2(505,447))
	_setup_figure()
	book._detail = book._layer(panel, 207, 459, 298, 247)
	book._detail.name = "ItemDetails"
	var first: String = book.selected
	if first not in rows and not gear.worn(first):
		first = "" if rows.is_empty() else rows[0]
	select(first, false, first in rows and gear.worn(first) and (_loose or first != book.selected))
	if not stores.is_empty():
		book._message("随队物资仅供查阅　　装卸辎重请靠近马车按 %s"%Keys.caption("interact"))
		return
	book._message("朱印为身上实装　　拖到模型或格位穿戴　　拖回行囊卸下　　拖到右侧空白处丢弃")


func _empty_hint() -> String:
	if book._filter == "mount":
		return "暂无车马鞍具"
	if book._filter == "food":
		return "车队暂无此类物资" if book._game.carts > 0 else "暂无马车，可在集市购置"
	return "尚无此类物品" if book._filter != "" else "行囊空空"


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
		var b: Button = book._button(panel, "Filter" + str(i), "", 7, 111 + 44 * i, 168, 43, book._set_filter.bind(key))
		var active: bool = book._filter == key
		UI.open_button(b, active, 23)
		b.draw.connect(func():
			if active or b.is_hovered():
				Ink.wash(b, Rect2(0,0,b.size.x,b.size.y), Color("a6704050" if active else "9677472a"), .42)
			if active:
				Ink.diamond(b, Vector2(18,23), 4.0, Ink.GOLD)
				Ink.diamond(b, Vector2(18,23), 7.0, Color(Ink.GOLD,.38), true)
			var tint := Ink.GOLD if active else Ink.PAPER if b.is_hovered() else Ink.MUTED
			Ink.text(b, book.FILTERS[key], Vector2(30,23), 19, tint, "script")
			var n := int(counts.get(key,0))
			if n > 0:
				Ink.text(b, str(n), Vector2(116,23), 14, Color(tint,.76), "body", RIGHT, 39))
		_bind(b, "bag")
	UI.edge(panel, Vector2(22,565), Vector2(161,565))
	var capacity: int = book._game.personal_capacity()
	var weight := gear.weight()
	book._label(panel, "负重", 25, 583, 136, 25, 15, Ink.MUTED)
	book._label(panel, "%.1f / %d" % [weight, capacity], 25, 606, 143, 34, 20, Ink.PAPER if weight <= capacity else book.WARN)
	book._rect(panel, 26, 647, 130, 2, Color("73644d5e"))
	book._rect(panel, 26, 647, 130 * clampf(weight/maxf(1.0,capacity),0,1), 2, Ink.BRASS if weight <= capacity else book.WARN)
	book._label(panel, "%d 钱" % book._game.money.gold, 25, 659, 148, 41, 19, Ink.GOLD)


func _entry(list: Control, i: int, id: String) -> void:
	var row := gear.table.get_item(id)
	var b: Button = book._button(list, "Item_" + id, "", 0, ROW*i, 307, ROW-1, select.bind(id, false, gear.worn(id)))
	book._items[id] = b
	UI.open_button(b)
	b.draw.connect(func():
		var active: bool = b.get_meta("chosen", false)
		if b.is_hovered() or active:
			Ink.wash(b, Rect2(Vector2.ZERO,b.size), Color("bb874a50") if active else Color("9c916731"), .28)
			if active:
				Ink.diamond(b, Vector2(7,26), 3.25, Ink.GOLD)
		b.draw_line(Vector2(16,53), Vector2(304,53), Color("a39c8731"), 1.0))
	if id.begins_with("horse_ticket_"):
		var ref := id.trim_prefix("horse_ticket_")
		var ticket: Dictionary = book._game.stables.records[ref]
		book._rect(b,18,10,34,34,Ink.SEAL)
		book._label(b,"券",18,9,34,36,21,Ink.PAPER,MID)
		book._label(b,book._game.market.animals[ticket.item].name+"券",64,0,143,53,17,Ink.PAPER)
		book._label(b,book._game.region.place(ticket.city).name,185,0,115,53,15,Ink.GOLD,RIGHT)
		b.tooltip_text = "到原马厩凭券提领"
		return
	book._icon(b, id, 14, 4, 43)
	var state := "× %d" % gear.bag.count(id)
	if Profile.capacity(id)>0:
		state = "%d 袋\n共 %d 支" % [gear.bag.count(id), gear.loose_arrows(id)]
	book._label(b, gear.display_name(id), 64, 0, 143, 53, 17, Ink.PAPER)
	book._label(b, state, 207, 0, 94, 53, 15, Ink.MUTED, RIGHT)
	b.tooltip_text = gear.effect_text(id) if row.kind == "weapon" else row.name
	_bind(b, "bag", id)


func _setup_figure() -> void:
	var x := roundf(UI.STRIPS + (_w - UI.STRIPS) * .4375)
	if not is_instance_valid(book._preview):
		book._preview = Preview.new()
		book._preview.name = "Fitting"
	var model: Preview = book._preview
	model.large = true
	model.face = book._game.identity.face
	panel.add_child(model)
	Ink.at(model, x-208, 56, 416, 565)
	outfit_tabs(book,panel,x,9,gear,_choose_set,_flip_mount,book.show_mount)
	model.queue_redraw()
	_bind(model, "model")
	_hint = book._label(panel, "按住人物左右拖动转身", x-206, 621, 412, 29, 15, Ink.MUTED, MID)
	for cell: Dictionary in slot_layout(book._hero.riding):
		var pos := Vector2(x-259, 64+cell.index*92) if cell.body else Vector2(x+179, 78+cell.index*108)
		_slot(cell.key, cell.node, cell.caption, pos, cell.glyph)
	_target = book._layer(panel, x+265, 88, _w-x-269, 548)
	_target.name = "DropSpace"
	_target.mouse_filter = Control.MOUSE_FILTER_STOP
	_target.draw.connect(_drop_art)
	_bind(_target, "ground")
	UI.edge(panel, Vector2(561,660), Vector2(_w-32,660))


## 人物六格在左，四个携行位和独立的马甲位在右。商店沿用同样顺序。

## 共用试装页签。金色下划线为当前查看页，朱印标识门外实际穿戴的一套。
static func outfit_tabs(book_, parent: Control, cx: float, top: float, gear_: Gear, show_set: Callable, flip: Callable, horse: bool) -> void:
	var mounted: bool = book_._hero.riding
	var middle := cx - (43 if mounted else 0)
	for i in Gear.OUTFITS.size():
		var which: String = Gear.OUTFITS.keys()[i]
		var chosen := which == gear_.active_set
		var current: bool = which == book_._game.gear.active_set
		var b: Button = book_._button(parent,"Outfit_"+which,"",middle+(i-1)*102,top,100,43,show_set.bind(which))
		UI.open_button(b,chosen,21)
		b.accessibility_name = Gear.OUTFITS[which]
		b.tooltip_text = ("正在穿戴" if current else "备用装束，不计随身重量")+"　·　各用独立实物"
		b.draw.connect(func():
			var ink := Ink.GOLD if chosen else Ink.PAPER if b.is_hovered() else Ink.MUTED
			Ink.text(b,Gear.OUTFITS[which],Vector2(0,19),23,ink,"script",MID,100)
			if current:
				Ink.diamond(b,Vector2(13,20),4,Ink.SEAL)
			b.draw_line(Vector2(8,42),Vector2(92,42),ink if chosen else Ink.RULE,2. if chosen else 1.))
	if mounted:
		var swap: Button = book_._button(parent,"TurnMount","⇄  人物" if horse else "⇄  坐骑",middle+112,top+3,100,38,flip)
		UI.open_button(swap,horse,17)
		swap.tooltip_text = "切换人物与当前坐骑预览"


func _choose_set(which: String) -> void:
	if gear.active_set==which or book.get_viewport().gui_is_dragging():
		return
	book.edit_set = which
	book.selected = ""
	book._replace = ""
	book._rebuild(true)


func _flip_mount() -> void:
	book.show_mount = book._hero.riding and not book.show_mount
	book._rebuild(true)


func _show_outfit(preview: Dictionary) -> void:
	if book.show_mount and book._hero.riding:
		book._preview.fit_mount(preview,preview.get(Gear.Equip.MOUNT_SLOT,""))
	else:
		book.fit_model(book._preview,preview,"")
	_hint.text = _turn_hint()


static func slot_layout(riding := false) -> Array:
	var slots := []
	for i in ARMOR.size():
		var key: String = ARMOR.keys()[i]
		slots.append({"key":key,"node":ARMOR[key],"caption":SLOT_NAMES[key],"glyph":i,"body":true,"index":i})
	for i in Gear.SLOTS.size():
		slots.append({"key":Gear.SLOTS[i],"node":"Carry"+str(i+1),"caption":"携行 "+str(i+1),"glyph":6,"body":false,"index":i})
	if riding:
		slots.append({"key":Gear.Equip.MOUNT_SLOT,"node":"SlotBarding","caption":"马甲","glyph":7,"body":false,"index":Gear.SLOTS.size()})
	return slots


static func protection(row: Dictionary) -> String:
	if row.slot == Gear.Equip.MOUNT_SLOT:
		return "马首 %d　马身 %d　马腿 %d" % [row.head,row.body,row.leg]
	return "护头 %d　护身 %d　护腿 %d" % [row.head,row.body,row.leg]


func _slot(key: String, node_name: String, caption: String, pos: Vector2, glyph: int) -> void:
	var id: String = gear.hero.equip.get(key, "")
	var b := slot_button(book, panel, node_name, caption, pos, glyph, id, book._pick_slot.bind(key))
	book._slots[key] = b
	_bind(b, key, id, not id.is_empty())


## 商铺与行囊共用图形、名称与亮起规则，拖放由各自的库存或货单处理。
static func slot_button(owner, parent: Control, node_name: String, caption: String, pos: Vector2,
		glyph: int, id: String, callback: Callable) -> Button:
	var b: Button = owner._button(parent, node_name, "", pos.x, pos.y, 80, 78, callback)
	UI.open_button(b)
	b.tooltip_text = "%s　%s" % [caption, "空" if id.is_empty() else owner._gear.display_name(id)]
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
		owner._icon(b, id, 15, 2, 50)
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	return b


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
	Ink.text(_target, "靠近后按 %s 捡回"%Keys.caption("interact"), Vector2(0,at.y+37), 15, ink, "body", MID, _target.size.x)


func _bind(control: Control, zone: String, id := "", worn := false) -> void:
	var source := _drag.bind(control, id, worn, zone) if id != "" else Callable()
	control.set_drag_forwarding(source, _accepts.bind(zone), _receive.bind(zone))
	if zone == "ground":
		control.mouse_entered.connect(control.queue_redraw)
		control.mouse_exited.connect(control.queue_redraw)
		control.gui_input.connect(_drag_over)


func _drag_over(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _target.get_viewport().gui_is_dragging():
		_target.queue_redraw()


func _drag(_pos: Vector2, source: Control, id: String, worn: bool, zone: String) -> Variant:
	if book.section != "items" or not book.visible or not source.is_visible_in_tree():
		return null
	var ghost := Control.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	book._rect(ghost, -31, -31, 62, 62, Color("101411df"))
	book._icon(ghost, id, -29, -29, 58)
	var title := gear.display_name(id)
	if Profile.capacity(id)>0:
		title += " · 余 %d 支" % (gear.slot_count(zone) if worn else gear.arrow_count(id, false))
	book._label(ghost, title, -120, 32, 240, 32, 16, Ink.PAPER, MID).add_theme_constant_override("outline_size", 4)
	source.set_drag_preview(ghost)
	return {"source": book, "outfit": gear.active_set, "revision": gear.revision, "id": id, "worn": worn, "slot":zone if worn else ""}


func _turn_hint() -> String:
	return "按住坐骑左右拖动转身" if book._preview.shows_mount() else "按住人物左右拖动转身"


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
		_hint.text = _turn_hint()
	elif data.get("worn", false):
		_hint.text = "拖回左栏卸下　·　拖至右侧放在脚边"
	elif gear.slot(data.id)=="杂":
		_hint.text = "随身杂物　·　拖至右侧放在脚边"
	elif Profile.kind(data.id)=="throw":
		_hint.text = "每格携带一袋　·　各袋余量分别保留"
	elif gear.can_swap_quiver(data.id, gear.equipped_slot(data.id)):
		_hint.text = "拖到原携行格换袋　·　两袋余箭分别保留"
	elif gear.worn(data.id):
		_hint.text = "备用物品　·　拖至右侧放在脚边"
	elif gear.destination(data.id).is_empty():
		_hint.text = "携行已满　·　拖到指定格位替换"
	else:
		_hint.text = "松开放入亮起的格位"


func _accepts(_point: Vector2, data: Variant, zone: String) -> bool:
	if not data is Dictionary or data.get("source") != book or data.get("revision") != gear.revision or data.get("outfit",gear.active_set)!=gear.active_set \
			or not book.visible or book.section != "items" or not data.get("worn") is bool:
		return false
	var id: String = data.get("id","")
	if not gear.table.has_item(id) or (gear.hero.equip.get(data.get("slot",""))!=id if data.worn else gear.bag.count(id) < 1):
		return false
	if zone == "ground":
		return true
	if zone == "bag":
		return data.worn
	if data.worn:
		return false
	var dest := _destination(id) if zone == "model" else zone
	return book._slots.has(dest) and gear.can_wear(id,dest)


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
		book._send("drop", id, data.slot if data.worn else "loose")
	elif zone == "bag":
		book._send("take_off", id, data.slot)
	else:
		book.selected = id
		book.show_mount = zone==Gear.Equip.MOUNT_SLOT
		_loose = false
		book._send("wear", id, zone)


func select(id: String, keep_slot := false, extra := false, selected_slot := "") -> void:
	if not keep_slot:
		book._replace = ""
	_loose = extra
	book.selected = id
	_hint.text = _turn_hint()
	for k in book._items:
		UI.mark(book._items[k], id == k and (not gear.worn(k) or extra))
	var preview := gear.bag.equipped_by("player")
	var detail: Control = book._detail
	book._erase(detail)
	var wearing := gear.worn(id) and not extra
	var dest := _destination(id)
	if wearing:
		dest = selected_slot if gear.hero.equip.get(selected_slot)==id else gear.equipped_slot(id)
	for key in book._slots:
		UI.mark(book._slots[key], key == dest and not extra)
	if id.is_empty():
		_show_outfit(preview)
		book._label(detail, "随身行装", 0, 4, 292, 38, 23, Ink.GOLD)
		book._note(detail, "点选人物身边的格位，查看装备或筛选对应部件。", 0, 57, 294, 67, 16, Ink.MUTED)
		_current_stats(detail)
		return
	if id.begins_with("horse_ticket_"):
		_show_outfit(preview)
		var ref := id.trim_prefix("horse_ticket_")
		var ticket: Dictionary = book._game.stables.records[ref]
		var title: String = book._game.market.animals[ticket.item].name+"券"
		var location: String = book._game.region.place(ticket.city).name
		book._label(detail,title,0,4,205,38,23,Ink.GOLD)
		book._label(detail,"马籍  "+ref.substr(1),184,5,112,36,15,Ink.MUTED,RIGHT)
		book._label(detail,location+"  ·  马厩",0,51,292,29,17,Ink.PAPER)
		book._note(detail,"到原马厩出示此券，可直接在城里骑走。若未提领，成军后马匹会自行随队，马券随即核销。",0,92,294,110,16,Ink.TEXT)
		return
	var item := gear.table.get_item(id)
	var slot := gear.slot(id)
	if item.kind=="misc":
		_show_outfit(preview)
		book._label(detail, gear.display_name(id), 0, 0, 205, 38, 24, Ink.GOLD)
		book._label(detail, "随身杂物", 196, 2, 101, 37, 15, Ink.MUTED, RIGHT)
		book._label(detail, "数量  %d　　 负重  %.2f" % [gear.bag.count(id),item.weight], 0, 43, 295, 27, 16, Ink.TEXT)
		book._note(detail,item.description,0,83,294,66,16,Ink.TEXT)
		book._label(detail,"市价  %d 钱" % gear.price(id),0,157,295,33,17,Ink.GOLD)
		_current_stats(detail)
		return
	var weapon: bool = item.kind == "weapon"
	var worn_name: String = preview.get(dest, "")
	var full := dest.is_empty() and weapon
	var left := gear.slot_count(dest) if wearing else gear.arrow_count(id,false)
	_show_outfit(preview)
	var req: int = item.strength
	var act := "卸下" if wearing else ("替换" if worn_name != "" else "穿戴")
	if not wearing and weapon:
		act = "先选携行格" if full else ("替换第%s格" if worn_name != "" else "携带至第%s格") % dest.right(1)
	var swap := extra and gear.can_swap_quiver(id, dest)
	if swap:
		act = "换用这袋箭" if Profile.kind(id)=="arrows" else "换用这袋标枪"
	var power := int(gear.hero.strength)
	var title: Label = book._label(detail, gear.display_name(id), 0, 0, 191, 38, 24, Ink.GOLD)
	title.add_theme_font_override("font", Ink.font("serif"))
	book._label(detail, "%s · %s" % [Gear.LABELS[slot], book.TIER[item.tier]], 187, 2, 110, 37, 15, Ink.MUTED, RIGHT)
	var cap := "备用  %d 件" % gear.bag.count(id) if wearing else "数量  %d 件" % gear.bag.count(id)
	if Profile.capacity(id)>0:
		cap = gear.ammo_caption(id,dest) if wearing else "下一袋  %d / %d 支" % [left,Profile.capacity(id)]
	book._label(detail, cap, 0, 43, 187, 27, 15, Ink.TEXT).name = "PieceQuantity"
	book._label(detail, "负重  %.2f" % gear.piece_weight(id,left), 183, 43, 114, 27, 15, Ink.TEXT, RIGHT)
	var stats := gear.effect_text(id) if weapon else protection(item)
	var lines: Label = book._note(detail, stats, 0, 78, 298, 48, 15, Ink.TEXT)
	lines.name = "PieceStats"
	lines.max_lines_visible = 2
	lines.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lines.mouse_filter = Control.MOUSE_FILTER_PASS
	lines.tooltip_text = stats
	lines.add_theme_constant_override("line_spacing", 2)
	var sub := "装备中" if wearing else "行囊备用"
	if slot == Gear.Equip.MOUNT_SLOT:
		sub = "坐骑已装备" if wearing else "骑乘后可装备" if not book._hero.riding else "行囊备用"
	if weapon:
		sub = "携行 " + dest.right(1) if wearing else ("四格已满" if full else "可携带")
	if wearing and Profile.kind(id)=="throw":
		sub += "　此袋 %d 支" % left
	if not wearing and worn_name != "":
		sub = "现用 " + gear.display_name(worn_name)
	if extra:
		sub = ("身上余 %d 支" % gear.arrow_count(id)) if Profile.kind(id) == "arrows" else ("可分格携带" if Profile.kind(id)=="throw" else "行囊备用")
	book._label(detail, sub, 0, 122, 164, 29, 15, Ink.MUTED)
	if slot == Gear.Equip.MOUNT_SLOT:
		book._label(detail, "由坐骑负担" if wearing else "穿上后由马负担", 155, 122, 142, 29, 15, Ink.MUTED, RIGHT)
	else:
		book._label(detail, "力量 %d / 需求 %d" % [power,req], 155, 122, 142, 29, 15, book.WARN if power < req else Ink.TEXT, RIGHT)
	var use: Button = book._button(detail, "Wear", act, 0, 159, 296, 42,
			book._send.bind("take_off" if wearing else "wear", id, dest), true, full or (extra and not gear.can_wear(id,dest)))
	use.visible = (slot != Gear.Equip.MOUNT_SLOT or book._hero.riding) and (not extra or swap or Profile.kind(id)=="throw")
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
