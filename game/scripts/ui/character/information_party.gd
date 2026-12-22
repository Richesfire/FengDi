extends RefCounted
## 队伍技能只读战役结算结果。详情列出已同行者，未相识的来客不会出现在此处。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Growth := preload("res://scripts/world/world_growth.gd")
const Learning := preload("res://scripts/ui/town/campaign_book.gd").LEARNING
const SKILLS := Growth.PARTY + Growth.MIXED
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT

signal rest_requested(activity: String)
var panel := Control.new()
var list := Control.new()
var selected := "医术"
var buttons := {}
var labels := {}
var _values := {}
var _game: Campaign
var _hero: CharacterBody3D
var _go: Button
var _action := ""
var _stamp := []
var _progress := ColorRect.new()


func build(parent: Control, side: Control) -> void:
	parent.add_child(panel)
	panel.name = "PartyEffect"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Ink.at(panel,59,105,566,497)
	side.add_child(list)
	list.name = "PartySkills"
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Ink.at(list,17,251,310,405)
	_label(list,"队伍技能",15,0,132,32,15,Ink.MUTED)
	_label(list,"自身",149,0,66,32,15,Ink.MUTED,RIGHT)
	_label(list,"生效",224,0,69,32,15,Ink.GOLD,RIGHT)
	for i in SKILLS.size():
		var key: String = SKILLS[i]
		var mixed := key in Growth.MIXED
		var y := 32 + i*28 + (31 if mixed else 0)
		var b := Ink.button(list,"")
		b.name = "PartySkill_"+key
		b.accessibility_name = key
		b.focus_mode = Control.FOCUS_NONE
		Ink.at(b,0,y,310,28)
		b.pressed.connect(inspect.bind(key))
		b.draw.connect(_draw_row.bind(b))
		buttons[key] = b
		var caption := _label(b,key,15,0,145,28,16,Ink.PAPER)
		var own := _label(b,"",155,0,60,28,16,Ink.MUTED,RIGHT)
		var active := _label(b,"",221,0,72,28,17,Ink.GOLD,RIGHT)
		_values[key] = [caption,own,active]
	_label(list,"兼修技能",15,312,132,31,15,Ink.MUTED)
	UI.edge(list,Vector2(103,328),Vector2(293,328))
	labels.title = _label(panel,"",0,2,339,68,42,Ink.GOLD)
	labels.kind = _label(panel,"",323,12,243,44,17,Ink.MUTED,RIGHT)
	UI.edge(panel,Vector2(0,84),Vector2(566,84))
	for i in 3:
		_label(panel,["自身","同行","队伍生效"][i],i*189,101,188,34,16,Ink.MUTED,MID)
		labels[["own","other","effective"][i]] = _label(panel,"",i*189,134,188,53,32,Ink.GOLD if i==2 else Ink.PAPER,MID)
		if i<2:
			UI.edge(panel,Vector2(188+i*189,115),Vector2(188+i*189,167))
	UI.edge(panel,Vector2(0,202),Vector2(566,202))
	labels.rule = _label(panel,"",0,216,565,34,16,Ink.MUTED)
	labels.source = _paragraph(252,55,17,Ink.PAPER)
	labels.source.name = "PartySources"
	labels.effect = _paragraph(307,48,18,Ink.GOLD)
	labels.effect.name = "PartyBenefit"
	labels.practice = _label(panel,"",0,350,566,32,16,Ink.MUTED)
	labels.practice.name = "PartyPractice"
	var bar := ColorRect.new()
	panel.add_child(bar)
	Ink.at(bar,0,385,566,2)
	bar.color = Ink.RULE
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_progress)
	_progress.color = Ink.GOLD
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.study = _paragraph(397,55,16,Ink.TEXT)
	_go = Ink.button(panel,"",19,"script")
	_go.name = "PartyRest"
	_go.focus_mode = Control.FOCUS_NONE
	Ink.at(_go,381,457,185,42)
	UI.open_button(_go,true)
	UI.accent(_go)
	UI.mark(_go,true)
	_go.pressed.connect(func(): rest_requested.emit(_action))
	labels.condition = _label(panel,"",0,459,373,37,16,Ink.MUTED)
	set_open(false)


func _label(parent: Control, value: String, x: int, y: int, w: int, h: int, px: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Ink.label(parent,value,px,color,"script" if px>=22 else "body",align)
	Ink.at(l,x,y,w,h)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _paragraph(y:int,h:int,px:int,ink:Color) -> Label:
	var l := _label(panel,"",0,y,566,h,px,ink)
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("line_spacing",4)
	return l


func _draw_row(b:Button) -> void:
	var on := bool(b.get_meta("chosen",false))
	if not on and not b.is_hovered():
		return
	Ink.wash(b,Rect2(Vector2.ZERO,b.size),Color("b9904953" if on else "a8896032"),.38)
	if on:
		Ink.diamond(b,Vector2(4,14),3.4,Ink.GOLD)


func set_open(enabled:bool) -> void:
	panel.visible = enabled
	list.visible = enabled
	if enabled:
		_stamp.clear()


func inspect(key:String) -> void:
	if key not in SKILLS or not list.is_visible_in_tree() or _game==null:
		return
	if selected!=key:
		Ink.show_in(panel,Vector2(11,0),.14)
	selected = key
	refresh(_game,_hero)


func refresh(game:Campaign,hero:CharacterBody3D) -> void:
	if not panel.visible:
		return
	_game = game
	_hero = hero
	var xp := float(game.growth.xp.get(selected,0.0))
	var stamp := [selected,xp,game.armies.revision,game.growth.revision,game.revision,hero.health,hero.max_health,game.active_battle]
	if stamp==_stamp:
		return
	_stamp = stamp
	for key: String in SKILLS:
		UI.mark(buttons[key],key==selected)
		var row: Array = _values[key]
		row[0].add_theme_color_override("font_color",Ink.GOLD if key==selected else Ink.PAPER)
		row[1].text = str(game.growth.level(key))
		row[2].text = str(game.effective(key))
	var rank := game.effective(selected)
	var total := 0
	var names := PackedStringArray()
	for city: String in Campaign.GUESTS:
		var guest: Array = Campaign.GUESTS[city]
		if guest[1]!=selected:
			continue
		var profile := game.armies.profile("guest."+city)
		if profile.get("army")!="player" or not profile.get("alive",false):
			continue
		var level := int(guest[2])
		var ill := bool(profile.ill)
		names.append("%s  %d 级%s" % [profile.name,level,"（患病，暂不生效）" if ill else ""])
		if not ill:
			total = total+level if selected=="教练" else maxi(total,level)
	labels.title.text = selected
	labels.kind.text = "兼修技能" if selected in Growth.MIXED else "队伍技能"
	var own := game.growth.level(selected)
	var goal := (own+1)*10.0
	var cap := game.growth.skill_limit()
	var gift := game.growth.roots()
	var speed := float(gift.speed)*(1.25 if selected in gift.skills else 1.0)
	var progress := "已达当前上限 %d 级" % cap if own>=cap else "历练 %.1f / %.1f" % [xp,goal]
	labels.practice.text = "%s　　%s　　修习速度 ×%.2f" % [progress,Growth.ASPECT.get(selected,"智"),speed]
	_progress.size = Vector2(566.0*(1.0 if own>=cap else clampf(xp/goal,0.0,1.0)),2.0)
	labels.own.text = "%d 级" % own
	labels.other.text = "%d 级" % total
	labels.effective.text = "%d 级" % rank
	labels.source.text = "同行者中暂无人掌握这项技能。" if names.is_empty() else "　 · 　".join(names)
	labels.rule.text = "同行来源　　自身与健康同行者的等级相加" if selected=="教练" else "同行来源　　自身与健康同行者取最高等级"
	labels.study.text = Learning.get(selected,"尚无专门的修习途径。")
	labels.effect.text = _effect(rank)
	_action = {"医术":"养伤","烹饪":"烹饪","教练":"操练"}.get(selected,"")
	_go.visible = _action!=""
	_go.text = "安排"+_action
	_go.disabled = game.active_battle
	labels.condition.text = ""
	match _action:
		"养伤":
			var patients := game.armies.wounded()
			_go.disabled = _go.disabled or (hero.health>=hero.max_health and patients==0)
			labels.condition.text = "生命已满" if hero.health>=hero.max_health else "当前生命　%.1f / %.0f" % [hero.health,hero.max_health]
			if patients > 0:
				labels.condition.text = "伤兵 %d 人 · 最早再养伤 %d 时" % [patients,ceili(game.armies.recovery_eta()/120.0)]
		"烹饪":
			_go.disabled = _go.disabled or game.food.is_empty()
			labels.condition.text = "还没有军粮" if game.food.is_empty() else "军粮　%d 种" % game.food.size()
		"操练":
			_go.disabled = _go.disabled or not game.armies.has_companions()
			labels.condition.text = "需有人同行" if not game.armies.has_companions() else "同行士兵　%d 人" % game.armies.soldier_count()
	if game.active_battle and _go.visible:
		labels.condition.text = "战斗中无法等待"


func _effect(level: int) -> String:
	match selected:
		"医术": return "每日恢复 %.1f 生命，养伤时 %.1f，伤兵加倍恢复。" % [_game.recovery_rate(),_game.recovery_rate()*1.5]
		"后勤": return "有队伍和存粮时，每日消耗一种军粮的概率为 %d%%。" % maxi(10,35-2*level)
		"烹饪": return "眼下军粮折合 %.1f 种，预计每日士气变化 %+d。" % [_game.diversity(),_game.daily_morale()]
		"交易": return "出售完好行装时，回收价比基础售价提高 %d%%。" % (3*mini(level,10))
		"教练": return "操练每时每人获得 %d 历练，每日额外获得 %.1f 统御历练。" % [2+mini(level,10),.1*level]
		"向导": return "已送达 %d 封驿信。" % _game.deliveries
	return "这项技能尚无额外的队伍效果。"
