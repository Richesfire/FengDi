extends RefCounted
## 铁匠只接受两类操作。个人试装对装备副本生效，打造和配发均由战役重新核价。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const Inventory := preload("res://scripts/ui/character/inventory_view.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Kit := preload("res://scripts/army/unit_kit.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const PANEL := Color("161d1e")
const TINT := Color("a9c2b1")
const KEY := Color("cba779")
const SYMBOLS := {"":"全部","weapon":"兵器","armor":"甲胄","mount":"马甲"}
var _book
var _game
var _panel: Control
var _detail_x := 884.
var _trial: Gear
var _base: Gear
var _sample := ""
var _slot := ""
var _branch := ""
var _craft := 1
var _issue := 1
var _basket := {}
var _counts := {}
var _source: Dictionary = {}
var _right: Control
var _left: Control
var _hint: Label
var _bill: Control


func reset() -> void:
	_trial = null
	_base = null
	_sample = ""
	_slot = ""
	_branch = ""
	_craft = 1
	_issue = 1
	_basket.clear()
	_counts.clear()
	_source = {}


func build(book, width: float, orders: bool) -> void:
	_book = book
	_game = book._game
	_panel = book._body
	_detail_x = width-405.
	var where: String = book.city.name
	book._label(_panel,where+"　 ·　 "+str(_game.money.gold)+" 钱",width-640,27,452,44,19,Ink.GOLD,RIGHT)
	UI.edge(_panel,Vector2(35,91),Vector2(width-35,91))
	UI.edge(_panel,Vector2(35,657),Vector2(width-35,657))
	var area: Control = book._layer(_panel,0,99,width,552)
	area.draw.connect(func():
		Ink.wash(area,Rect2(350,0,width-689,552),Color("89714933"),.5)
		for x in [379.,_detail_x+15.]:
			Ink.rule(area,Vector2(x,14),Vector2(x,534),.47))
	_left = book._layer(_panel,0,0,377,651)
	_left.name = "ForgeStock"
	_right = book._layer(_panel,_detail_x+40,105,330,540)
	_right.name = "ForgeDetails"
	_basket.clear()
	_counts.clear()
	if not is_instance_valid(_book._preview):
		_book._preview = Preview.new()
		_book._preview.name = "Fitting"
	var model: Preview = _book._preview
	model.show()
	model.face = {} if orders else _game.identity.face
	model.large = true
	_panel.add_child(model)
	Ink.at(model,(_detail_x+397)*.5-182.,147,364,457)
	model.queue_redraw()
	if orders:
		_orders()
	else:
		_personal()


func arrive(switching := false) -> void:
	# 仅在进铺和切换个人、军队时移动两侧。更改数量、筛选或试穿保持人物和栏位稳定。
	var distance := 31. if switching else 146.
	var duration := .155 if switching else .26
	Ink.show_in(_left,Vector2(-distance,0),duration)
	Ink.show_in(_right,Vector2(distance,0),duration)


func _personal() -> void:
	if _trial==null or _base.active_set!=_book.edit_set:
		_base = _game.gear.view_outfit(_book.edit_set)
		_reset_trial()
	var cx := (_detail_x+397)*.5
	Inventory.outfit_tabs(_book,_panel,cx,100,_base,_choose,_mount,_book.show_mount)
	var ids := Inventory.Categories.sorted_ids(_base,_base.carried())
	var visible := []
	for id: String in ids:
		var kind := Inventory.Categories.of(_base,id)
		if kind not in SYMBOLS or (_book._filter!="" and _book._filter!=kind):
			continue
		if kind=="mount" and not _book._hero.riding:
			continue
		visible.append(id)
	var filters: Array = SYMBOLS.keys()
	if not _book._hero.riding:
		filters.erase("mount")
	var step := 334./filters.size()
	for i in filters.size():
		var category: String = filters[i]
		var b: Button = _book._button(_left,"Filter"+str(i),SYMBOLS[category],29.+i*step,105.,step-3.,42.,_book._set_filter.bind(category))
		UI.open_button(b,true,19)
		UI.accent(b)
		UI.mark(b,_book._filter==category)
	var rows: Control = _book._scroll_body(30,166,341,467,visible.size()*66,_left)
	for i in visible.size():
		var id: String = visible[i]
		var b: Button = _book._button(rows,"Item_"+id,"",0,66*i,318,61,_inspect.bind(id))
		_book._items[id] = b
		_book._icon(b,id,8,5,49)
		_book._label(b,_base.display_name(id),68,0,232,32,18,Ink.PAPER)
		var state := "已装备" if _base.worn(id) else "行囊 × %d"%_base.bag.count(id)
		var row := _base.table.get_item(id)
		_book._label(b,"%s　·　%s"%[_book.TIER[row.tier],Gear.LABELS[_base.slot(id)]],68,28,135,29,14,Ink.MUTED)
		_book._label(b,state,180,28,122,29,14,TINT if _base.worn(id) else Ink.MUTED,RIGHT)
		b.set_drag_forwarding(_drag.bind(id,b),Callable(),Callable())
	if visible.is_empty():
		_book._label(rows,"行囊中暂无此类装备",5,164,308,56,18,Ink.MUTED,MID)
	_redress()
	_inspect(_book.selected if _book.selected in visible else "" if visible.is_empty() else visible[0])
	_book._message("点击查看详情　　·　　拖到人物旁的对应栏位试装　　·　　左右拖动人物转身")


func _reset_trial() -> void:
	_trial = Gear.new()
	_trial.table = _base.table
	_trial.ids = _base.ids
	_trial.hero.strength = _base.hero.strength
	_trial.restore(_base.snapshot())
	_sample = ""
	_slot = ""


func _choose(outfit: String) -> void:
	if _book.get_viewport().gui_is_dragging() or outfit==_book.edit_set:
		return
	_book.edit_set = outfit
	_book.selected = ""
	_book._rebuild(false)


func _mount() -> void:
	if not _book._hero.riding:
		return
	_book.show_mount = not _book.show_mount
	_book._rebuild(true)


func _reset_fit() -> void:
	_reset_trial()
	_book._rebuild(true)


func _redress() -> void:
	var equip := _trial.bag.equipped_by("player")
	if _book.show_mount and _book._hero.riding:
		_book._preview.fit_mount(equip,equip.get(Gear.Equip.MOUNT_SLOT,""))
	else:
		_book.fit_model(_book._preview,equip,_sample if _slot in Gear.SLOTS else "",_trial)
	for cell: Dictionary in Inventory.slot_layout(_book._hero.riding):
		var location := Vector2(398,148+cell.index*83) if cell.body else Vector2(_detail_x-80,162+cell.index*95)
		var occupied: String = equip.get(cell.key,"")
		var b := Inventory.slot_button(_book,_panel,cell.node,cell.caption,location,cell.glyph,occupied,_inspect.bind(occupied))
		_book._slots[cell.key] = b
		b.set_meta("chosen",occupied!=_base.hero.equip.get(cell.key,""))
		b.set_drag_forwarding(Callable(),_accept.bind(cell.key),_receive.bind(cell.key))
	var restore: Button = _book._button(_panel,"ResetFit","撤销试装",(_detail_x+397.)*.5-74,602,148,37,_reset_fit,false,_sample=="")
	UI.open_button(restore,false,17)


func _drag(_point: Vector2, id: String, button: Button) -> Variant:
	if not button.is_visible_in_tree() or _trial.bag.count(id)<1:
		_book._message("这件衣装已在身上。请拖动行囊里的备用实物。")
		return null
	var ghost := Control.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_book._rect(ghost,-32,-32,64,64,Color("151a19dc"))
	_book._icon(ghost,id,-29,-29,58)
	button.set_drag_preview(ghost)
	for slot: String in _book._slots:
		var b: Button = _book._slots[slot]
		b.set_meta("accepting",_trial.can_wear(id,slot))
		b.queue_redraw()
	return {"trial":_trial,"piece":id,"revision":_trial.revision}


func drag_end() -> void:
	for b: Button in _book._slots.values():
		if is_instance_valid(b):
			b.set_meta("accepting",false)
			b.queue_redraw()


func _accept(_position: Vector2, data: Variant, key: String) -> bool:
	if not data is Dictionary or data.get("trial")!=_trial or data.get("revision")!=_trial.revision:
		return false
	return _trial.can_wear(data.get("piece",""),key)


func _receive(pos: Vector2,data: Variant,key: String) -> void:
	if not _accept(pos,data,key) or not _trial.put_on(data.piece,key):
		return
	_slot = key
	_sample = data.piece
	_book.selected = _sample
	_book.show_mount = key==Gear.Equip.MOUNT_SLOT
	_book._rebuild(true)
	_book._message("预览中　 · 　只在此处查看，离开不改变实装。",Ink.GOLD)



func _inspect(id: String) -> void:
	if id=="": return
	_book.selected = id
	for item: String in _book._items:
		var b: Button = _book._items[item]
		var active := item==id
		b.add_theme_stylebox_override("normal",_book._box(Color("463826") if active else PANEL,Ink.GOLD if active else Color("544c39")))
	_book._erase(_right)
	var row := _base.table.get_item(id)
	if row.is_empty():
		return
	var slot := _base.slot(id)
	var dest: String = _slot if _sample==id else (_base.equipped_slot(id) if _base.worn(id) else _base.destination(id))
	var current: String = _base.hero.equip.get(dest,"")
	var weapon := slot in Gear.SLOTS
	var qty := _base.arrow_count(id,false) if not _base.worn(id) else _base.slot_count(dest)
	var weight := _base.piece_weight(id,qty)
	var force := int(_base.hero.strength)
	var head: Label = _book._label(_right,_base.display_name(id),0,6,325,48,25,Ink.PAPER)
	head.add_theme_font_override("font",Ink.font("serif"))
	_book._label(_right,"%s　·　%s"%[Gear.LABELS[slot],_book.TIER[row.tier]],1,61,180,35,17,Ink.GOLD)
	_book._label(_right,"市价  %d 钱"%_base.price(id),150,61,176,35,17,KEY,RIGHT)
	UI.edge(_right,Vector2(0,110),Vector2(327,110))
	var description := Gear.Profile.summary(id) if weapon else Inventory.protection(row)
	var stats: Label = _book._note(_right,description,1,131,324,64,17,Ink.PAPER)
	stats.name = "FittingStats"
	stats.mouse_filter = Control.MOUSE_FILTER_PASS
	stats.tooltip_text = _base.detail_text(id)
	_book._label(_right,"负重　%.2f"%weight,1,194,149,34,17,Ink.TEXT)
	var need := "坐骑负担" if slot==Gear.Equip.MOUNT_SLOT else "力量  %d / %d"%[force,row.strength]
	_book._label(_right,need,157,194,169,34,17,_book.WARN if slot!=Gear.Equip.MOUNT_SLOT and force<row.strength else Ink.TEXT,RIGHT)
	UI.edge(_right,Vector2(0,246),Vector2(327,246))
	var text := "现用　"+(_base.display_name(current) if current!="" else "空")
	if weapon and dest=="":
		text = "四格已满，可拖到指定携行位试装"
	_book._label(_right,text,1,261,325,38,17,Ink.GOLD)
	if weapon:
		var desc := "尚未配备" if current=="" else Gear.Profile.summary(current)
		if Gear.Profile.capacity(id)>0:
			desc = _base.ammo_caption(id,dest) if _base.worn(id) else "行囊余量　%d 支"%_base.loose_arrows(id)
		_book._note(_right,desc,1,312,325,84,16,Ink.TEXT)
	else:
		var prior := _base.table.get_item(current) if current!="" else {}
		for i in 3:
			var metric: String = ["head","body","leg"][i]
			var diff := int(row[metric])-int(prior.get(metric,0))
			var tone: Color = TINT if diff>0 else _book.WARN if diff<0 else Ink.MUTED
			_book._label(_right,["头部","躯干","腿部"][i],i*110,312,100,28,15,Ink.MUTED)
			_book._label(_right,"%+d"%diff,i*110,343,100,36,21,tone)
	_book._note(_right,"试装不会消耗钱或改变穿戴。要更换实物，请回到行囊或集市。",1,399,321,62,16,Ink.MUTED)
	_book._button(_right,"GoSmith","前往军队打造",1,479,323,46,_book.open_page.bind("smith"))


func _orders() -> void:
	var army = _game.armies
	var roster: Dictionary = army.roster()
	var options := []
	for from: Dictionary in roster.units:
		for dest: String in army.branches(from.id):
			var key: String = from.id+"_"+dest
			var to: Dictionary = army.template(dest)
			var owned := int(_game.uniforms.get(dest,0))
			var live: int = army.available(from.id)
			var missing := maxi(0,live-owned)
			var price: int = _game.upgrade_price(dest)
			var ready := mini(owned,int(from.ready))
			var order := mini(missing,floori(float(_game.money.gold)/maxi(price,1)))
			_basket[key] = {"source":from,"target":to,"to":dest,"price":price,
				"ready":ready,"stock":owned,"missing":missing,"live":live,"max_order":order}
			options.append(key)
	_book._label(_left,"晋升路线",34,105,153,41,22,Ink.PAPER)
	_book._label(_left,"可升 %d　·　养伤 %d"%[army.promotion_count(),army.wounded()],145,107,210,39,15,Ink.MUTED,RIGHT)
	if options.is_empty():
		var empty: String = "在民坊找成群的应募者，按 %s 与一人交谈即可招募同伴。"%Keys.caption("interact") if roster.soldiers==0 else "现有兵种都已升到最高阶。"
		_book._note(_left,empty,36,205,293,149,19,Ink.TEXT)
		_book._label(_right,"已备军装",0,12,311,50,24,Ink.GOLD)
		var count := 0
		for amount: int in _game.uniforms.values():
			count += amount
		_book._note(_right,"现有 %d 套未配发。军装会随队保留，可在补兵后继续使用。"%count,1,97,309,185,18)
		_book._preview.hide()
		_book._message("军装按目标兵种打造，配发时只消耗已备好的军装。")
		return
	if _branch not in options:
		_branch = options[0]
		_craft = 1
		_issue = 1
	var holder: Control = _book._scroll_body(30,157,341,487,options.size()*98,_left)
	for i in options.size():
		var key: String = options[i]
		var spec: Dictionary = _basket[key]
		var item: Button = _book._button(holder,"ForgeRoute_"+key,"",0,98*i,319,92,_switch_branch.bind(key))
		_book._items[key] = item
		_book._label(item,spec.source.label+"　→　"+spec.target.name,13,5,291,34,18,Ink.PAPER)
		_book._label(item,"可升 %d 人　·　已备 %d 套　·　缺 %d 套"%[spec.source.ready,spec.stock,spec.missing],14,42,290,26,15,Ink.MUTED)
		_book._rect(item,16,78,288,3,Color("625440"))
		_book._rect(item,16,78,288.*clampf(float(spec.source.xp)/maxi(1,spec.source.need),0.,1.),3,Ink.GOLD)
	_switch_branch(_branch)
	_book._message("打造时付清，配发不再扣钱。不同晋升路线共用本兵种历练。")


func _switch_branch(key: String) -> void:
	if _branch!=key:
		_craft = 1
		_issue = 1
		_branch = key
	for item: String in _book._items:
		var b: Button = _book._items[item]
		b.add_theme_stylebox_override("normal",_book._box(Color("473626") if item==key else PANEL,Ink.GOLD if item==key else Color("564c3b")))
	_source = _basket[key]
	var from: Dictionary = _source.source
	var to: Dictionary = _source.target
	_book._erase(_right)
	if is_instance_valid(_hint):
		_hint.hide()
		_hint.queue_free()
	_hint = _book._label(_panel,_book.TIER[to.tier]+"　·　"+to.name,397,100,_detail_x-389,49,24,Ink.GOLD,MID)
	var kit := Kit.issue(to,false,0)
	var gear: Dictionary = kit.wear.duplicate()
	var weapon: String = kit.ranged if kit.ranged!="" else kit.main
	var shield: String = kit.shield if Gear.Profile.accepts_shield(weapon) else ""
	gear["武1"] = weapon
	if shield!="": gear["武2"] = shield
	if kit.quiver!="": gear["武3"] = kit.quiver
	if kit.ranged!="": gear["武4"] = kit.main
	var bags := [{"id":weapon,"left":kit.ammo,"slot":"武1"}] if Gear.Profile.kind(weapon)=="throw" else []
	_book._preview.show()
	_book._preview.fit(gear,weapon,shield,"rear",bags)
	_book._label(_right,to.name+"军装",0,4,328,49,25,Ink.GOLD)
	_book._label(_right,"现役 %d 人　·　养伤 %d 人"%[_source.live,from.wounded],0,55,328,35,17,Ink.TEXT)
	_book._label(_right,"历练 %d　 /　每人需 %d"%[from.xp,from.need],0,95,328,32,17,Ink.TEXT)
	_book._label(_right,"可升 %d 人　·　备妥 %d 套　·　缺 %d 套"%[from.ready,_source.stock,_source.missing],0,133,328,34,16,TINT)
	UI.edge(_right,Vector2(0,178),Vector2(328,178))
	_bill = _book._layer(_right,0,184,329,349)
	_book._label(_bill,"打造",0,3,100,36,20,Ink.PAPER)
	_book._label(_bill,"每套 %d 钱"%_source.price,100,3,224,36,16,KEY,RIGHT)
	UI.edge(_bill,Vector2(0,165),Vector2(328,165))
	_book._label(_bill,"配发",0,173,109,36,20,Ink.PAPER)
	_book._label(_bill,"消耗军装　不再付钱",96,173,228,36,16,Ink.MUTED,RIGHT)
	_counts.clear()
	_quantity("craft",46,_source.max_order)
	_quantity("issue",217,_source.ready)
	_calculate()



func _quantity(which: String, y: float, limit: int) -> void:
	var craft := which=="craft"
	var less: Button = _book._button(_bill,which+"Less","−",0,y,44,38,_step.bind(which,-1))
	var count: Label = _book._label(_bill,"",45,y,119,38,17,Ink.PAPER,MID)
	count.name = which+"Count"
	var more: Button = _book._button(_bill,which+"More","＋",164,y,44,38,_step.bind(which,1))
	var max_: Button = _book._button(_bill,which+"Max","最多 "+str(limit),216,y,109,38,_step.bind(which,limit))
	var accept: Button = _book._button(_bill,("Craft_" if craft else "Promote_")+_branch,"",0,y+51,325,49,_commit.bind(which),true)
	_counts[which] = {"less":less,"more":more,"maximum":max_,"count":count,"accept":accept,"limit":limit}


func _calculate() -> void:
	_craft = clampi(_craft,1,maxi(1,_source.max_order)) if _source.max_order>0 else 0
	_issue = clampi(_issue,1,maxi(1,_source.ready)) if _source.ready>0 else 0
	for which: String in _counts:
		var c: Dictionary = _counts[which]
		var craft := which=="craft"
		var n := _craft if craft else _issue
		c.count.text = "%d 套"%n if craft else "%d 人"%n
		c.less.disabled = n<=1
		c.maximum.disabled = n>=c.limit
		c.more.disabled = n>=c.limit
		c.accept.disabled = n<1
		if craft:
			c.accept.text = "打造 %d 套　 −%d 钱"%[n,n*_source.price] if n else ("军装已备齐" if _source.missing==0 else "盘缠不足")
		elif n:
			c.accept.text = "配发 %d 套　·　晋升 %d 人"%[n,n]
		else:
			c.accept.text = "尚无军装" if _source.stock==0 else "历练不足或仍在养伤"


func _step(which: String, delta: int) -> void:
	if which=="craft":
		_craft += delta
	else:
		_issue += delta
	_calculate()


func _commit(which: String) -> void:
	var craft := which=="craft"
	var count := _craft if craft else _issue
	if count<1 or _book._tab_key!="smith":
		return
	_book._send("craft" if craft else "upgrade",_source.source.id,_source.to,count)
