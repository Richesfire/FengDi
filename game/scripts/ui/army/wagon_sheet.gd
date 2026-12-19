extends Control
## 实体马车货单，只操作当前交互的车。要换车必须离开面板并走到另一辆车旁。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Train := preload("res://scripts/army/wagon_train.gd")
const Icons := preload("res://assets/carry/icons.res")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const GOLD := Palace.GOLD
const INK := Palace.PAPER
const MUTED := Palace.MUTED
const RULE := Color("705737")
const GOOD := Color("b7ce98")
const WARN := Color("f3a17f")
const ROW := 51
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


func _ready() -> void:
	size = Vector2(932,376)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_title = _label(self,"",0,0,410,40,21,GOLD)
	_morale = _label(self,"",645,0,286,40,15,MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in 2:
		var x := i * 478
		_bar(x,53,454,266,Color("2c251c"))
		_label(self,"随身行囊" if i==0 else "车上辎重",x+14,56,137,37,18,GOLD)
		_loads.append(_label(self,"",x+154,56,283,37,15,INK,HORIZONTAL_ALIGNMENT_RIGHT))
		_bar(x+14,96,426,3,Color("56452e"))
		_fills.append(_bar(x+14,96,0,3,GOLD))
		var list := ScrollContainer.new()
		add_child(list)
		list.position = Vector2(x+9,108)
		list.size = Vector2(438,204)
		list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_lists.append(list)
		var rows := VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("separation",3)
		list.add_child(rows)
		_rows.append(rows)
	_bar(0,330,932,1,RULE)
	_stores = _label(self,"",5,334,923,39,16,INK)
	hide()


func _bar(x: int,y: int,w: int,h: int,color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = Vector2(x,y)
	r.size = Vector2(w,h)
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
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
	_title.text = "第 %d 辆马车　·　全队 %d 辆" % [number,_count]
	_morale.text = "士气 %d　·　每日 %+d" % [_game.morale,_game.daily_morale()]
	var foods := PackedStringArray()
	for id: String in _game.food:
		foods.append(_game.money.food_name(id))
	_stores.text = "全队军粮　" + ("尚未储备" if foods.is_empty() else "、".join(foods)) + "　　　多样性 %.1f" % _game.diversity()
	for i in 2:
		var used := _game.gear.weight() if i == 0 else _game.train.load_of(number)
		var cap := _game.personal_capacity() if i == 0 else Train.CAPACITY
		var total := 0
		var before := 0 if reset else _lists[i].scroll_vertical
		for child in _rows[i].get_children():
			_rows[i].remove_child(child)
			child.queue_free()
		for id: String in _game.gear.ids:
			var n := _game.gear.bag.count(id) if i == 0 else _game.train.quantity(number,id)
			if n > 0:
				var dur := _game.gear.condition(id,false) if i == 0 else _game.train.condition(number,id)
				_add_row(i,id,n,dur)
				total += n
		if total == 0:
			var empty := Control.new()
			empty.custom_minimum_size = Vector2(410,188)
			_rows[i].add_child(empty)
			_label(empty,"暂无可装车的散件" if i == 0 else "这辆马车还没有装货",0,48,420,44,18,INK,HORIZONTAL_ALIGNMENT_CENTER)
			_label(empty,"身上的行装需先卸下" if i == 0 else "从左栏选择物品装车",0,91,420,34,15,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		_loads[i].text = "%d 件　　负重 %.2f / %d" % [total,used,int(cap)]
		_loads[i].add_theme_color_override("font_color",WARN if used>cap else INK)
		_fills[i].size.x = 426.0 * clampf(used/cap,0,1)
		_fills[i].color = WARN if used>cap else GOOD if i==1 else GOLD
		_lists[i].set_deferred("scroll_vertical",before)


func _add_row(side: int,id: String,n: int,dur: int) -> void:
	var put := side == 0
	var row := Control.new()
	row.custom_minimum_size = Vector2(415,ROW-3)
	_rows[side].add_child(row)
	var item := _game.gear.table.get_item(id)
	var pole := Profile.pole_style(id)
	if pole != "" or Icons.has_animation(id):
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = Palace.art("weapon_" + pole) if pole != "" else Icons.get_frame_texture(id,0)
		icon.position = Vector2(4,3)
		icon.size = Vector2(42,42)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
	else:
		_label(row,"剑",3,3,42,42,21,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	_label(row,item.name,54,0,191,25,16,INK)
	var details := "负重 %.2f　耐久 %d%%" % [item.weight,dur]
	if id.begins_with("w_arrow_"):
		var left := _game.gear.arrow_count(id, false) if put else _game.train.arrow_count(number, id)
		details = "余箭 %d / 30　耐久 %d%%" % [left, dur]
	_label(row,details,54,24,207,23,13,MUTED if dur>=80 else WARN)
	_label(row,"× %d" % n,248,0,65,47,16,GOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	var action := _button(row,("Load_" if put else "Unload_") + id,"装车 →" if put else "← 取回",
			Vector2(323,4),Vector2(89,39),_move.bind(number,id,put))
	action.tooltip_text = "每次转移一件，优先取耐久较低的物品"


func _move(index: int,id: String,put: bool) -> void:
	if visible and index == number:
		transfer.emit(index,id,put)

