extends Control
## 设置内的改键页。相同按键需要连续确认，交换时不会产生无按键的动作。
const Keys := preload("res://scripts/input/bindings.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
var group := 0
var pending := ""
var collision := 0
var entries := {}
var tabs: Array[Button] = []
var note: Label
var _k := 1.0
var _fixed: Label
var _rows := Control.new()


func _ready() -> void:
	for i in Keys.GROUPS.size():
		var tab := Ink.button(self,Keys.GROUPS[i],20)
		tab.name = "KeysGroup"+str(i)
		tab.pressed.connect(show_group.bind(i))
		tabs.append(tab)
	add_child(_rows)
	note = Ink.label(self,"",17,Ink.GOLD)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixed = Ink.label(self,"",16,Ink.MUTED)
	_fixed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resized.connect(_arrange)
	visibility_changed.connect(cancel)
	draw.connect(_guides)
	show_group(0)


func show_group(i: int) -> void:
	cancel()
	group = i
	for n in tabs.size():
		tabs[n].add_theme_color_override("font_color",Ink.GOLD if n==i else Ink.MUTED)
	for row: Button in entries.values():
		_rows.remove_child(row)
		row.queue_free()
	entries.clear()
	for id: String in Keys.ACTIONS:
		if Keys.ACTIONS[id][2]!=i:
			continue
		var b := Ink.button(_rows,"",18)
		b.name = "Key_"+id
		b.pressed.connect(listen.bind(id))
		entries[id] = b
		b.draw.connect(_draw_row.bind(b,id))
		for sig in [b.mouse_entered,b.mouse_exited,b.focus_entered,b.focus_exited]:
			sig.connect(b.queue_redraw)
		b.tooltip_text = str(Keys.ACTIONS[id][1])+"　·　点击后按下新键"
	_fixed.text = ["移动也适用于骑乘。按住姓名键查看城内可见人物。","左键攻击　　右键防御　　滚轮上换主手、下换盾　　0–9 编组，F1–F9 下令","Esc 退出　　方向键选择　　回车确认　　退格键切换观察模式"][i]
	_arrange()
	queue_redraw()


func first() -> Button:
	return tabs[group]


func listen(id: String) -> void:
	cancel()
	pending = id
	note.text = "正在设置「%s」　按下新键，Esc 取消" % Keys.ACTIONS[id][1]
	_refresh()


func _refresh() -> void:
	for b: Button in entries.values():
		b.queue_redraw()


func cancel() -> void:
	pending = ""
	collision = 0
	if is_instance_valid(note):
		note.text = "点选一项，再按新键。数字行与功能键保留给指挥系统。"
	_refresh()


func capture(e: InputEvent) -> bool:
	if pending == "":
		return false
	if e is InputEventMouseButton and e.pressed:
		cancel()
		return true
	if not e is InputEventKey:
		return false
	if not e.pressed or e.echo:
		return true
	var key := Keys.raw(e)
	if key == KEY_ESCAPE:
		cancel()
	elif not Keys.valid(key):
		collision = 0
		note.text = "此键已保留。请使用字母、标点、空格、Tab 或单个修饰键，Esc 取消。"
	else:
		var id := pending
		var other := Keys.owner(key)
		if other != "" and other != id and collision != key:
			collision = key
			note.text = "「%s」已用于%s。再按一次交换两项，Esc 取消。" % [Keys.name_of(key),Keys.ACTIONS[other][1]]
		elif Keys.bind(id,key,true):
			cancel()
			note.text = "已更改　%s　·　%s" % [Keys.ACTIONS[id][1],Keys.caption(id)]
	return true


func layout(k: float) -> void:
	_k = k
	_arrange()


func _arrange() -> void:
	if not is_node_ready() or size.x<1.0:
		return
	var k:=_k
	var gap:=23.0*k
	for n in tabs.size():
		tabs[n].add_theme_font_size_override("font_size",maxi(13,roundi(21*k)))
		Ink.at(tabs[n],size.x/3.0*n,0,size.x/3.0,46*k)
	var w:=(size.x-gap)*.5
	var h:=minf(62*k,(size.y-171*k)/5.)
	Ink.at(_rows,0,59*k,size.x,h*5)
	for n in entries.size():
		var b: Button = entries.values()[n]
		Ink.at(b,n%2*(w+gap),floori(n/2.)*h,w,h-1)
		b.queue_redraw()
	for l: Label in [note,_fixed]:
		l.add_theme_font_size_override("font_size",maxi(12,roundi((17 if l==note else 16)*k)))
	Ink.at(note,0,size.y-103*k,size.x,53*k)
	Ink.at(_fixed,0,size.y-52*k,size.x,50*k)
	queue_redraw()


func _guides() -> void:
	var p := size.x / 3.
	draw_line(Vector2(0,47*_k),Vector2(size.x,47*_k),Ink.RULE)
	draw_line(Vector2(group*p,47*_k),Vector2((group+1)*p,47*_k),Ink.GOLD,2.0)


func _draw_row(b: Button, id: String) -> void:
	var active := pending==id
	var hover := b.is_hovered() or b.has_focus()
	var k := _k
	var w := b.size.x
	var cy := b.size.y *.5
	if active or hover:
		Ink.wash(b,Rect2(Vector2.ZERO,b.size),Color("a8473090") if active else Color("b593522f"),.57)
	var ink:= Ink.GOLD if active or hover else Ink.PAPER
	Ink.text(b,Keys.ACTIONS[id][1],Vector2(12*k,cy),maxi(12,roundi(18*k)),ink)
	var box:=Rect2(w-98*k,cy-18*k,82*k,36*k)
	b.draw_rect(box,Color("151811ae"))
	b.draw_rect(box,Ink.GOLD if active else Ink.RULE,false)
	Ink.text(b,"…" if active else Keys.caption(id),Vector2(box.position.x,cy),maxi(13,roundi(19*k)),Ink.GOLD,"body",HORIZONTAL_ALIGNMENT_CENTER,box.size.x)
	b.draw_line(Vector2(0,b.size.y),b.size,Ink.RULE)
