extends Control
## 两处清单共用列宽、物品浮签和放大查看。浮签不接收鼠标，也不改变选中项。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Profile := Gear.Profile
const Categories := preload("res://scripts/items/item_categories.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const HEADERS := {"type":"类型","name":"名称","quantity":"数量","price":"价值"}
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const GREEN := Color("a8da98")
const RED := Color("ff9884")
const WIDTH := 238
var book
var _anchor: Control
var _modal: Control


## 按实际字体测宽，避免窄列里把相同前缀的兵器截成同一个名字。
static func fitted_size(text: String, width: int, preferred: int, face := "body") -> int:
	if text.length() * preferred <= width - 3:
		return preferred
	var font := Ink.font(face)
	var px := preferred
	while px > 11 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width - 2:
		px -= 1
	return px


## 箭头留在清单内侧，表头和内容使用同一组边界。
static func columns(width: int, side := -1) -> Array:
	var first := 36 if side == 1 else 0
	var end := width - (36 if side == 0 else 0)
	return [first,first+58,end-124,end-70,end]


static func headers(owner, parent: Control, x: int, y: int, width: int, side: int, sort_by: Callable) -> Dictionary:
	var edges := columns(width,side)
	var result := {}
	for i in HEADERS.size():
		var key: String = HEADERS.keys()[i]
		var b: Button = owner._button(parent,"Sort"+str(side)+key,HEADERS[key],x+edges[i],y,edges[i+1]-edges[i]-2,34,sort_by.bind(key))
		UI.open_button(b,false,16)
		b.tooltip_text = "按%s排序，再点反向" % HEADERS[key]
		b.draw.connect(func():
			var active: bool = b.get_meta("chosen",false)
			var tint := Ink.GOLD if active else Ink.BRASS
			b.draw_rect(Rect2(0,2,b.size.x,30),Color(tint,.18 if b.is_hovered() else .12 if active else .045))
			b.draw_rect(Rect2(0,2,b.size.x,30),Color(tint,.42 if active else .17),false)
			if active:
				var p := Vector2(b.size.x-7,17)
				var sign_ := 1 if b.get_meta("asc",true) else -1
				b.draw_colored_polygon(PackedVector2Array([p+Vector2(-3,2*sign_),p+Vector2(3,2*sign_),p+Vector2(0,-3*sign_)]),Ink.GOLD))
		result[key] = b
	return result


static func mark_sort(headings: Dictionary, key: String, asc: bool) -> void:
	for k: String in headings:
		var b: Button = headings[k]
		b.set_meta("asc",asc)
		UI.mark(b,k==key)
		b.accessibility_name = HEADERS[k]+("升序" if asc else "降序") if k==key else HEADERS[k]


func setup(owner, host: Control) -> void:
	book = owner
	name = "ItemDisplay"
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 12
	host.add_child(self)
	Ink.fill(self)


func watch(row: Control, data: Callable, edge: float, left := true) -> void:
	row.tooltip_text = ""
	row.mouse_entered.connect(_show_card.bind(row,data,edge,left))
	row.mouse_exited.connect(_leave.bind(row))
	row.tree_exiting.connect(_leave.bind(row))
	row.gui_input.connect(_row_input.bind(row,data,edge,left))


func _row_input(event: InputEvent, row: Control, data: Callable, edge: float, left: bool) -> void:
	# 重排后指针可能仍在原位，新行挂接信号之前已经进入悬停。
	if event is InputEventMouseMotion and _anchor!=row and not event.button_mask:
		_show_card(row,data,edge,left)
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		row.accept_event()
		enlarge(data.call())


func _leave(row: Control) -> void:
	if row==_anchor:
		clear()


func clear() -> void:
	_anchor = null
	if has_node("Hover"):
		var card := get_node("Hover")
		remove_child(card)
		card.queue_free()


func _notification(what: int) -> void:
	if what==NOTIFICATION_DRAG_BEGIN:
		clear()


func _show_card(row: Control, data: Callable, edge: float, left: bool) -> void:
	if get_viewport().gui_is_dragging() or is_instance_valid(_modal) or not row.is_visible_in_tree():
		return
	clear()
	_anchor = row
	var item: Dictionary = data.call()
	var hover: Control = book._layer(self,0,0,0,0)
	hover.name = "Hover"
	var other := _equipped(item)
	var main := _card(hover,item,other)
	var w := main.size.x
	var h := main.size.y
	if not other.is_empty():
		var second := _card(hover,other,item)
		second.position.x = WIDTH+6 if left else 0
		main.position.x = 0 if left else WIDTH+6
		w += WIDTH+6
		h = maxf(h,second.size.y)
	var center := get_global_transform().affine_inverse() * row.get_global_rect().get_center()
	hover.size = Vector2(w,h)
	hover.position = Vector2(clampf(edge+6 if left else edge-w-6,6,size.x-w-6),clampf(center.y-h*.45,8,size.y-h-92)).round()


static func icon(owner, parent: Control, id: String, title: String, x: int, y: int, side: int) -> void:
	if owner._gear.table.has_item(id):
		# 原图按物件构图，不再把所有货物都画成一个布卷。
		if id.begins_with("misc_"):
			var texture := Art.texture(id)
			if texture:
				var image := TextureRect.new()
				image.texture = texture
				image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				image.mouse_filter = Control.MOUSE_FILTER_IGNORE
				parent.add_child(image)
				Ink.at(image,x,y,side,side)
				return
		owner._icon(parent,id,x,y,side)
		return
	var seal: Control = owner._layer(parent,x,y,side,side)
	seal.draw.connect(func():
		var s := float(side)/64.0
		seal.draw_set_transform(Vector2.ZERO,0,Vector2.ONE*s)
		if id.begins_with("horse_"):
			seal.draw_texture_rect_region(Ink.art("kit_silhouettes"),Rect2(0,0,64,64),Rect2(448,0,64,64),Ink.GOLD)
		elif id=="cart":
			for dx in [17,45]:
				seal.draw_circle(Vector2(dx,46),10,Ink.BRASS,false,3,true)
				seal.draw_circle(Vector2(dx,46),3,Ink.GOLD)
			seal.draw_polyline(PackedVector2Array([Vector2(4,12),Vector2(10,33),Vector2(52,33),Vector2(60,12),Vector2(4,12)]),Ink.GOLD,3,true)
			seal.draw_line(Vector2(8,22),Vector2(56,22),Ink.BRASS,2,true)
		else:
			seal.draw_rect(Rect2(9,9,46,46),Color("553a26"))
			seal.draw_rect(Rect2(9,9,46,46),Ink.BRASS,false,1.5)
			Ink.text(seal,title.left(1),Vector2(9,32),31,Ink.GOLD,"serif",MID,46))


func _equipped(item: Dictionary) -> Dictionary:
	var gear: Gear = item.gear
	if item.get("worn",false) or not gear.table.has_item(item.id) or gear.slot(item.id)=="杂":
		return {}
	var slot := gear.destination(item.id)
	if gear.slot(item.id) in Gear.SLOTS:
		slot = ""
		for key: String in Gear.SLOTS:
			var held: String = gear.hero.equip.get(key,"")
			if held!="" and Profile.style(held)==Profile.style(item.id):
				slot = key
				break
	var old: String = gear.hero.equip.get(slot,"")
	if old.is_empty() or (old==item.id and Profile.capacity(old)==0):
		return {}
	return {"gear":gear,"id":old,"title":gear.display_name(old),"left":gear.slot_count(slot),"worn":true,
			"price":gear.price(old),"origin":"当前装备","note":"","slot":slot}


func _stats(item: Dictionary) -> Dictionary:
	var gear: Gear = item.gear
	var id: String = item.id
	var row := gear.table.get_item(id)
	var values := {}
	if row.is_empty():
		return values
	if row.kind=="armor":
		var horse: bool = row.slot==Gear.Equip.MOUNT_SLOT
		values["马首" if horse else "护头"] = row.head
		values["马身" if horse else "护身"] = row.body
		values["马腿" if horse else "护腿"] = row.leg
	elif row.kind=="weapon":
		if Profile.primary(id):
			values["伤害倍率"] = roundi(Profile.power(id)*100)
			values["速度倍率"] = roundi(Profile.rate(id)*100)
		var kind := Profile.style(id)
		if kind == "arrows":
			values["箭伤倍率"] = roundi(Profile.power(id)*100)
		if kind in ["bow","crossbow","throw","arrows"]:
			values["初速倍率"] = roundi(Profile.velocity(id)*100)
		if Profile.capacity(id)>0:
			values["余量"] = item.left if item.left >= 0 else Profile.capacity(id)
	if row.kind!="misc" and row.slot!=Gear.Equip.MOUNT_SLOT:
		values["力量需求"] = row.strength
	values["重量" if row.slot==Gear.Equip.MOUNT_SLOT else "负重"] = gear.piece_weight(id,item.left)
	return values


## 数值单列着色，文字保留招式、操作、材质与配置表中的独立说明。
static func _note_text(item: Dictionary, row: Dictionary) -> String:
	var notes := PackedStringArray()
	var id := str(item.id)
	if row.get("kind", "") == "weapon":
		var actions := PackedStringArray()
		for part: String in Profile.description(id).split("　", false):
			if part.ends_with("%") and part.get_slice(" ",0) in ["速度","伤害","初速","箭伤"]:
				continue
			if part.begins_with("每袋 ") and Profile.capacity(id)>0:
				continue
			actions.append(part)
		if not actions.is_empty():
			notes.append("　".join(actions))
	var description := str(row.get("description", ""))
	if description != "":
		notes.append(description)
	if row.get("slot", "") == Gear.Equip.MOUNT_SLOT:
		notes.append("穿上后由坐骑负担。")
	var extra := str(item.get("note", ""))
	if extra != "" and not notes.has(extra):
		notes.append(extra)
	return "\n".join(notes)


func _card(parent: Control, item: Dictionary, other: Dictionary) -> Panel:
	var gear: Gear = item.gear
	var id: String = item.id
	var row := gear.table.get_item(id)
	var card := Panel.new()
	card.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(card)
	var frame: StyleBoxFlat = book._box(Color("171b19fc"),Ink.BRASS)
	frame.shadow_size = 7
	frame.shadow_color = Color("07070588")
	card.add_theme_stylebox_override("panel",frame)
	var line := str(item.origin)
	if not row.is_empty():
		if row.kind == "misc":
			line += "  ·  " + Categories.NAMES[Categories.of(gear,id)]
		else:
			var kind := str(Profile.CLASSES.get(Profile.style(id),"")) if row.kind == "weapon" else str(Gear.LABELS[row.slot])
			line += "  ·  " + kind + "  ·  " + book.TIER[row.tier]
	book._label(card,line,9,8,WIDTH-18,22,fitted_size(line,WIDTH-18,14),Ink.MUTED,MID)
	var title: Label = book._label(card,item.title,5,31,WIDTH-10,32,fitted_size(item.title,WIDTH-10,23,"script"),Ink.GOLD,MID)
	title.add_theme_font_override("font",Ink.font("script"))
	book._rect(card,15,69,WIDTH-30,73,Color("0c100f"))
	icon(book,card,id,item.title,(WIDTH-66)/2,72,66)
	book._label(card,("市价" if item.get("worn",false) else "价值")+"　%d 钱"%item.price,10,145,WIDTH-20,28,16,Ink.GOLD,MID)
	UI.edge(card,Vector2(17,178),Vector2(WIDTH-17,178))
	var y := 184
	var stats := _stats(item)
	var compare := _stats(other) if not other.is_empty() else {}
	for key: String in stats:
		var value: float = stats[key]
		var change := value-float(compare.get(key,value))
		if key in ["负重","重量","力量需求"]:
			change = -change
		var tone := Ink.PAPER if is_zero_approx(change) else GREEN if change>0 else RED
		var text := "%.2f"%value if key in ["负重","重量"] else str(int(value))
		if key.ends_with("倍率"):
			text += "%"
		if key=="余量":
			text += " / %d 支"%Profile.capacity(id)
		if key=="力量需求" and value>gear.hero.strength:
			tone = RED
			text += "  不足"
		book._label(card,key,19,y,86,25,15,Ink.MUTED)
		book._label(card,text,102,y,WIDTH-121,25,16,tone,RIGHT)
		y += 25
	var note := _note_text(item,row)
	if note!="":
		var info: Label = book._note(card,note,17,y+8,WIDTH-34,24,14,Ink.TEXT)
		info.add_theme_constant_override("line_spacing",2)
		# 自动换行的 Label 开启裁切时，minimum_size 只返回 1 像素。
		var font := Ink.font()
		var bounds := font.get_multiline_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,WIDTH-36,14,-1,
				TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)
		var lines := ceili(bounds.y/font.get_height(14))
		lines = maxi(lines, info.get_line_count())
		info.size.y = ceili(maxf(bounds.y,lines*font.get_height(14)))+2*lines+4
		y += int(info.size.y)+10
	card.size = Vector2(WIDTH,y+15)
	return card


func enlarge(item: Dictionary) -> void:
	if is_instance_valid(_modal) or get_viewport().gui_is_dragging():
		return
	clear()
	var veil := ColorRect.new()
	_modal = veil
	veil.name = "InspectItem"
	veil.color = Color("060908d9")
	add_child(veil)
	Ink.fill(veil)
	var board := Panel.new()
	veil.add_child(board)
	Ink.at(board,(size.x-822)/2,(size.y-624)/2,822,624)
	board.add_theme_stylebox_override("panel",book._box(Color("171d1b"),Ink.BRASS))
	board.draw.connect(func():
		Ink.wash(board,Rect2(2,2,538,620),Color("8d70402d"),.5)
		Ink.rule(board,Vector2(60,64),Vector2(483,64),.50)
		Ink.rule(board,Vector2(60,562),Vector2(483,562),.50))
	var close: Button = book._button(board,"CloseInspect","关闭  Esc",705,14,106,38,close_preview)
	UI.open_button(close,false,18)
	var card := _card(board,item,{})
	card.position = Vector2(552,clampf((624-card.size.y)*.5,56,612-card.size.y))
	var id: String = item.id
	var gear: Gear = item.gear
	var slot := gear.slot(id)
	var animal := id.begins_with("horse_")
	book._label(board,item.title,20,15,505,46,27,Ink.GOLD,MID)
	if animal or slot not in ["","杂"]:
		var model := Preview.new()
		model.large = true
		model.face = book._game.identity.face
		board.add_child(model)
		Ink.at(model,12,66,522,495)
		var kit := gear.bag.equipped_by("player").duplicate()
		if animal or slot==Gear.Equip.MOUNT_SLOT:
			model.fit_mount(kit,"" if animal else id)
		else:
			var dest := gear.destination(id)
			if item.get("worn",false) and gear.worn(id):
				dest = str(item.get("slot", ""))
				if gear.hero.equip.get(dest,"") != id:
					dest = gear.equipped_slot(id)
			if dest.is_empty():
				dest = Gear.SLOTS[0]
			kit[dest] = id
			book.fit_model(model,kit,id,gear,dest,item.left)
		book._label(board,"按住左键拖动旋转",20,569,505,36,16,Ink.MUTED,MID)
	elif gear.table.has_item(id):
		icon(book,board,id,item.title,110,143,320)
	else:
		icon(book,board,id,item.title,142,175,248)
	veil.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			veil.accept_event()
			close_preview())
	close.grab_focus()


func close_preview() -> void:
	if is_instance_valid(_modal):
		remove_child(_modal)
		_modal.queue_free()
		_modal = null


func handle(event: InputEvent) -> bool:
	if not is_instance_valid(_modal):
		return false
	if event is InputEventKey:
		if event.pressed and event.keycode==KEY_ESCAPE:
			close_preview()
		return true
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT:
		if event.pressed:
			close_preview()
		return true
	return false
