extends Control
## 部队页只读主世界传入的统计与名册。两个列表独立滚动，各复用七行。
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const GOLD := Palace.GOLD
const INK := Palace.PAPER
const MUTED := Palace.MUTED
const RULE := Color("715534")
const ROW_H := 38
const PAGE := 6
const WIDTH := 332
const TIERS := ["", "一阶", "二阶", "三阶", "四阶", "五阶", "六阶"]

var _values: Array[Label] = []
var _lists: Array[Dictionary] = []
var _empty: Control
var _tables: Control
var _title: Label


func refresh(data: Dictionary) -> void:
	if _values.is_empty():
		_build()
	var units: Array = data.get("units", [])
	var members: Array = data.get("members", [])
	_values[0].text = str(int(data.get("soldiers", 0)))
	_values[1].text = str(members.size())
	_values[2].text = String.num(float(data.get("march", 0)), 1).trim_suffix(".0")
	_empty.visible = units.is_empty() and members.is_empty()
	_tables.visible = not _empty.visible
	_title.text = "马车随行" if data.get("carts",0) > 0 else "独自行军"
	_update_list(_lists[0], units)
	_update_list(_lists[1], members)
	queue_redraw()


func _build() -> void:
	_empty = Control.new()
	_tables = Control.new()
	clip_contents = true
	for spec in [[0, 196, "士兵", "人"], [196, 240, "将领与英雄", "人"], [436, 248, "行军", "公里／日"]]:
		var box := HBoxContainer.new()
		box.position = Vector2(spec[0], 0)
		box.size = Vector2(spec[1], 54)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", 10)
		add_child(box)
		_label(box, spec[2], 16, MUTED)
		_values.append(_label(box, "", 23, GOLD))
		_label(box, spec[3], 15, MUTED)
	for layer in [_empty, _tables]:
		add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _cell(_empty, "独自行军", 0, 185, 684, 22, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_cell(_empty, "目前没有同行的士兵、将领或英雄。", 0, 226, 684, 16, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_make_list(0, false, [["兵种", 10, 112], ["阶位", 124, 45], ["在队", 171, 43], ["养伤", 216, 44], ["可升", 262, 48]])
	_make_list(352, true, [["姓名", 12, 105], ["身份", 121, 54], ["年龄", 179, 64], ["状态", 246, 68]])


func _label(parent: Control, caption: String, px: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Palace.font("script" if px >= 22 else "body"))
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _cell(parent: Control, caption: String, x: int, y: int, w: int, px: int, color: Color, align: HorizontalAlignment) -> Label:
	var label := _label(parent, caption, px, color)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = align
	label.position = Vector2(x, y)
	label.size = Vector2(w, ROW_H)
	return label


func _make_list(x: int, people: bool, fields: Array) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Members" if people else "Units"
	scroll.position = Vector2(x, 98)
	scroll.size = Vector2(WIDTH, ROW_H * PAGE)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tables.add_child(scroll)
	var body := Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	var hint := "暂无同行的将领或英雄" if people else "暂无士兵"
	var blank := _cell(_tables, hint, x, 190, WIDTH, 16, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var rows := []
	for i in PAGE + 1:
		var row := ColorRect.new()
		row.size = Vector2(WIDTH - 14, ROW_H)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(row)
		for j in fields.size():
			var field: Array = fields[j]
			var align := HORIZONTAL_ALIGNMENT_LEFT if j == 0 else HORIZONTAL_ALIGNMENT_RIGHT
			if i == 0:
				_cell(_tables, field[0], x + int(field[1]), 59, field[2], 15, MUTED, align)
			var label := _cell(row, "", field[1], 0, field[2], 16, INK, align)
			if j == 0:
				label.mouse_filter = Control.MOUSE_FILTER_PASS
		rows.append(row)
	var list := {"scroll": scroll, "body": body, "blank": blank, "rows": rows,
			"people": people, "items": [], "first": -1}
	_lists.append(list)
	var bar := scroll.get_v_scroll_bar()
	for key in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("302416") if key == "scroll" else (RULE if key == "grabber" else GOLD)
		style.content_margin_left = 3
		style.content_margin_right = 3
		bar.add_theme_stylebox_override(key, style)
	bar.value_changed.connect(func(_value: float): _paint_rows(list))


func _update_list(list: Dictionary, items: Array) -> void:
	list.blank.visible = items.is_empty()
	list.scroll.visible = not items.is_empty()
	if list.items == items:
		return
	list.items = items.duplicate(true)
	list.body.custom_minimum_size = Vector2(0, items.size() * ROW_H)
	list.first = -1
	_paint_rows(list)


func _paint_rows(list: Dictionary) -> void:
	var first := floori(float(list.scroll.scroll_vertical) / ROW_H)
	if list.first == first:
		return
	list.first = first
	for i in range(list.rows.size()):
		var index: int = first + i
		var row: ColorRect = list.rows[i]
		row.visible = index < list.items.size()
		if not row.visible:
			continue
		row.position.y = index * ROW_H
		row.color = Color("ffffff08") if index % 2 == 0 else Color.TRANSPARENT
		var item: Dictionary = list.items[index]
		var title: Label = row.get_child(0)
		title.text = item.get("label", item.name)
		title.tooltip_text = title.text
		if list.people:
			row.get_child(1).text = "将领" if item.role == "general" else "英雄"
			row.get_child(2).text = "%d 岁" % int(item.age)
			var status: Label = row.get_child(3)
			status.text = "患病" if item.ill else "健康"
			status.add_theme_color_override("font_color", Color("e69a79") if item.ill else Color("aec4a5"))
		else:
			row.get_child(1).text = TIERS[clampi(int(item.tier), 0, 6)]
			row.get_child(2).text = str(int(item.count))
			row.get_child(2).add_theme_color_override("font_color", GOLD)
			var wounded := int(item.get("wounded",0))
			var ready := int(item.get("ready",0))
			var need := int(item.get("need",0))
			var eta := int(item.get("eta",0))
			var tooltip := "%s　可出战 %d 人" % [title.text,item.count-wounded]
			if need > 0:
				tooltip += "\n兵种历练 %d，每升一人需 %d。实战、操练可积累。" % [item.xp,need]
			else:
				tooltip += "\n该兵种已无后续分支。"
			if wounded > 0:
				tooltip += "\n最早 %d 时 %02d 分后伤愈，养伤可加快归队。" % [eta/60,eta%60]
			for j in 5:
				var cell: Label = row.get_child(j)
				cell.tooltip_text = tooltip
				cell.mouse_filter = Control.MOUSE_FILTER_PASS
				if j in [3,4]:
					var count := wounded if j==3 else ready
					cell.text = str(count) if count>0 else "–"
					cell.add_theme_color_override("font_color",(Color("e99f81") if j==3 else Color("a8d4b5")) if count>0 else MUTED)


func _draw() -> void:
	if _values.is_empty():
		return
	draw_rect(Rect2(0, 0, 684, 54), Color("392b1caa"))
	for y in [0, 54]:
		draw_line(Vector2(0, y), Vector2(684, y), RULE)
	for x in [196, 436]:
		draw_line(Vector2(x, 13), Vector2(x, 41), RULE)
	if _tables.visible:
		draw_line(Vector2(342, 70), Vector2(342, 326), RULE)
		for x in [0, 352]:
			draw_line(Vector2(x, 96), Vector2(x + WIDTH, 96), RULE)
	else:
		# 无人随行时，用一面小旗替代两张空表。
		draw_line(Vector2(320, 109), Vector2(320, 168), GOLD, 2.0, true)
		draw_circle(Vector2(320, 107), 3.0, GOLD)
		var flag := PackedVector2Array([Vector2(320, 114), Vector2(367, 114), Vector2(357, 130),
				Vector2(367, 146), Vector2(320, 146), Vector2(320, 114)])
		draw_colored_polygon(flag.slice(0, 5), Color("663728"))
		draw_polyline(flag, GOLD, 1.5, true)
		draw_polyline(PackedVector2Array([Vector2(333, 130), Vector2(340, 123), Vector2(347, 130),
				Vector2(340, 137), Vector2(333, 130)]), GOLD, 1.5, true)
		draw_line(Vector2(216, 137), Vector2(294, 137), RULE)
		draw_line(Vector2(390, 137), Vector2(468, 137), RULE)

