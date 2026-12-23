extends "res://scripts/ui/town/town_dialogue.gd"
## 说话者和招募名单分开。即使减去第一行，交谈镜头也始终跟着最先选中的人。
const TIERS := ["","一阶","二阶","三阶","四阶","五阶","六阶"]
const WARN := Color("ffa280")
var offers: Array
var lines := []
var _total: Label
var _note: Label
var _accept: Button
var _row := 0
var _gold := 0
var _auto := false


func start(book, speaker: Node3D, plate: Label3D, rows: Array, town: String) -> void:
	_book = book
	offers = rows
	var first: Dictionary = offers[0]
	var ticket: Dictionary = first.ticket
	_gold = first.gold
	subject = {"role":"recruit","player":speaker.get_parent()._hero,"seed":posmod(hash([ticket.town,ticket.slot,ticket.gen]),2_000_000_000),
			"outfit":Outfit.uniform(ticket.tier) if ticket.tier>1 and first.faction=="秦" else {"身":"qin_body_t1","腿":"qin_boot_t1"}}
	actor = speaker
	_nameplate = plate
	_plate_y = plate.position.y
	plate.position.y = 1.965
	name = "RecruitCompany"
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	fit()
	_focus_actor()
	# 同伴不抢镜，只暂时让开镜头至说话者之间会遮脸的人。退出时恢复。
	for peer in actor.get_parent().people.values():
		var other: Node3D = peer.actor
		if other==actor or not other.visible:
			continue
		var v := _camera.to_local(other.global_position+Vector3.UP*1.4)
		if absf(v.x+.18)<.52 and v.z<.1 and v.z>_camera.to_local(actor.global_position).z+.24:
			_hidden.append(other)
			other.hide()
	var indexes := {}
	for o: Dictionary in offers:
		if not indexes.has(o.unit):
			indexes[o.unit] = lines.size()
			lines.append({"offer":o,"members":[],"picked":0})
		lines[indexes[o.unit]].members.append(o.ticket)
	var h := 292.+lines.size()*59.
	_topics = _book._layer(self,800,clampf(372.-h*.5,57.,263.),580,h)
	_book._rect(_topics,0,0,580,h,Color("0d1415d9"))
	_book._rect(_topics,0,0,3,h,Ink.BRASS)
	_text("坊 间 应 募",25,10,212,45,29,Ink.GOLD)
	_text(town+"  ·  "+ticket.ward,244,12,308,42,19,Ink.TEXT,HORIZONTAL_ALIGNMENT_RIGHT)
	_text("随身 %d 钱"%_gold,26,55,230,31,18,Ink.MUTED)
	_text("编制 %d / %d 人"%[first.soldiers,first.limit],259,55,293,31,18,Ink.MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	_book._rect(_topics,26,94,526,1,Ink.RULE)
	for i in lines.size():
		var line: Dictionary = lines[i]
		var o: Dictionary = line.offer
		var y := 103.+i*59.
		var b: Button = _button_at("RecruitPick%d"%i,"",21,y,351,53,_toggle.bind(i))
		UI.open_button(b)
		b.mouse_entered.connect(_highlight.bind(i))
		var title := str(o.name)
		line["title"] = _text(title,31,y+1,284,29,21,Ink.PAPER)
		if i==0:
			_text("交谈中",287,y+1,72,29,16,Ink.GOLD,MID)
		_text("%s   ·   每人 %d 钱"%[TIERS[o.tier],o.cost],31,y+28,325,23,15,Ink.MUTED)
		line["minus"] = _button_at("RecruitMinus%d"%i,"−",374,y+5,42,41,_change.bind(i,-1))
		line["number"] = _text("",419,y+4,85,42,20,Ink.GOLD,MID)
		line["plus"] = _button_at("RecruitPlus%d"%i,"＋",508,y+5,42,41,_change.bind(i,1))
		_book._rect(_topics,26,y+54,526,1,Ink.RULE)
	var bottom := h-178.
	_button_at("HireSpeaker","只招此人",27,bottom,112,36,_speaker_only)
	_button_at("HireAll","全选",148,bottom,78,36,_all)
	_button_at("HireClear","清空",235,bottom,78,36,_clear)
	_text("共 %d 人应募"%offers.size(),323,bottom,225,36,17,Ink.MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	_total = _text("",27,bottom+45,527,34,22,Ink.GOLD)
	_note = _text("",27,bottom+80,527,28,16,Ink.MUTED)
	_button_at("Back","告 辞",27,bottom+118,126,42,_select.bind("leave"))
	_accept = _button_at("Hire","招募入队",327,bottom+118,224,42,_submit_group,true)
	_subtitle = _book._label(self,"",115,667,1210,75,26,Ink.PAPER,MID)
	_subtitle.text = "我们几个都想投军。只等您一句话，这就出城候命。" if offers.size()>1 else "若肯收下我，我这就去城外候命。"
	_subtitle.add_theme_font_override("font",Ink.font("serif"))
	_outline(_subtitle,7)
	var tip: Label = _book._label(self,"↑ ↓  兵种      ← →  人数      回车  招募      Esc  告辞",692,754,692,35,16,Ink.MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	_outline(tip,4)
	# 盘缠够时整团默认全选。钱少时先列出能支付的最多人数，玩家仍可手动换人。
	var ordered := lines.duplicate()
	ordered.sort_custom(func(a,b):return a.offer.cost<b.offer.cost)
	var purse := _gold
	for line: Dictionary in ordered:
		line.picked = mini(line.members.size(),purse/maxi(1,line.offer.cost))
		purse -= int(line.picked)*int(line.offer.cost)
	_auto = tickets().size()<offers.size()
	_update_total()
	_highlight(0)
	Ink.show_in(_topics,Vector2(25,0),.18)


func fit() -> void:
	size = VIEW
	var area: Vector2 = get_parent().size
	var ratio := maxf(.01,minf(area.x/VIEW.x,area.y/VIEW.y))
	scale = Vector2.ONE*ratio
	position = ((area-VIEW*ratio)*.5).round()


func _button_at(id: String, title: String, x: float, y: float, w: float, h: float,
		call: Callable, accent := false) -> Button:
	var b: Button = _book._button(_topics,id,title,x,y,w,h,call,accent)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _text(value: String,x: float,y: float,w: float,h: float,px: int,tint: Color,align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l: Label = _book._label(_topics,value,x,y,w,h,px,tint,align)
	l.add_theme_font_override("font",Ink.font("serif" if px>=20 else "body"))
	return l


func tickets() -> Array:
	var selected := []
	for line: Dictionary in lines:
		selected.append_array(line.members.slice(0,line.picked))
	return selected


func _update_total() -> void:
	var n := 0
	var price := 0
	for line: Dictionary in lines:
		n += int(line.picked)
		price += int(line.picked)*int(line.offer.cost)
		line.minus.disabled = line.picked<=0
		line.plus.disabled = line.picked>=line.members.size()
		line.number.text = "%d / %d"%[line.picked,line.members.size()]
	var over := maxi(0,int(offers[0].soldiers)+n-int(offers[0].limit))
	_total.text = "招募 %d 人　·　合计 %d 钱　·　%s"%[n,price,"尚缺 %d 钱"%(price-_gold) if price>_gold else "余 %d 钱"%(_gold-price)]
	_total.add_theme_color_override("font_color",WARN if price>_gold else Ink.GOLD)
	_note.text = "二阶起按逐阶升级总价的两倍直招"
	if _auto:
		_note.text = "盘缠不足，已按能支付的最多人数选取"
	if over>0:
		_note.text = "入队后超编 %d 人，每日额外支付 %d 钱"%[over,over]
	_note.add_theme_color_override("font_color",WARN if over>0 or _auto else Ink.MUTED)
	_accept.disabled = price>_gold or n==0
	_accept.text = "招募入队  ·  %d 人"%n


func _highlight(i: int) -> void:
	_row = posmod(i,lines.size())
	for j in lines.size():
		lines[j].title.add_theme_color_override("font_color",Ink.GOLD if j==_row else Ink.PAPER)


func _toggle(i: int) -> void:
	var line: Dictionary = lines[i]
	_change(i,-line.picked if line.picked>0 else line.members.size())


func _change(i: int, amount: int) -> void:
	_highlight(i)
	var line: Dictionary = lines[i]
	line.picked = clampi(int(line.picked)+amount,0,line.members.size())
	_auto = false
	_update_total()


func _speaker_only() -> void:
	_clear()
	_change(0,1)


func _all() -> void:
	for line: Dictionary in lines:
		line.picked = line.members.size()
	_auto = false
	_update_total()


func _clear() -> void:
	for line: Dictionary in lines:
		line.picked = 0
	_auto = false
	_update_total()


func _submit_group() -> void:
	if not _accept.disabled:
		_select("hire")


func handle(e: InputEvent) -> void:
	if not visible or _busy:
		return
	var view := get_viewport()
	if e is InputEventKey and e.pressed and not e.echo:
		match Keys.code(e):
			KEY_UP,KEY_W: _highlight(_row-1)
			KEY_DOWN,KEY_S: _highlight(_row+1)
			KEY_LEFT,KEY_A: _change(_row,-1)
			KEY_RIGHT,KEY_D: _change(_row,1)
			KEY_ENTER,KEY_KP_ENTER: _submit_group()
			KEY_TAB,KEY_ESCAPE: _select("leave")
			_: return
	elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_RIGHT:
		_select("leave")
	else:
		return
	view.set_input_as_handled()
