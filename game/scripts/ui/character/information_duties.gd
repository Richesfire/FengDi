extends RefCounted
## 军务属于随行部队。任职、辞官和发令仍在官署办理。
const Crest := preload("res://scripts/ui/common/army_crest.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const MID := HORIZONTAL_ALIGNMENT_CENTER
var _host
var _ledger: Control
var _fold: Control
var _titles := {}
var _rewards := {}
var _stamp := []
var _list: Label


func build(sheet) -> void:
	_host = sheet
	_ledger = sheet._panes.affairs
	_fold = sheet._folds.affairs
	var flag := Control.new()
	_ledger.add_child(flag)
	Ink.at(flag,22,95,52,52)
	flag.draw.connect(func():
		if _host._game!=null:
			Crest.badge(flag,_host._game.identity.flag,Vector2(26,26),23.))
	_titles.crest = flag
	sheet._text(_ledger,"随行军务",89,91,255,60,34,Ink.PAPER)
	_titles.wallet = sheet._text(_ledger,"",342,97,307,53,20,Ink.GOLD,RIGHT)
	UI.edge(_ledger,Vector2(24,159),Vector2(650,159))
	for i in 3:
		var x := 23+211*i
		sheet._text(_ledger,["在籍士兵","同行将领与伙伴","全军士气"][i],x,176,205,37,17,Ink.MUTED,MID)
		_titles[i] = sheet._text(_ledger,"",x,214,205,56,30,Ink.PAPER,MID)
		if i>0:
			UI.edge(_ledger,Vector2(x,181),Vector2(x,267))
	_titles.rate = sheet._text(_ledger,"",18,275,642,45,16,Ink.MUTED,MID)
	UI.edge(_ledger,Vector2(24,325),Vector2(650,325))
	sheet._text(_ledger,"犒赏部下",25,338,250,50,23,Ink.GOLD)
	_titles.cost = sheet._text(_ledger,"",259,343,390,42,16,Ink.MUTED,RIGHT)
	for i in 2:
		var b: Button = sheet._button("Gift" if i==0 else "Banquet","",25+318*i,398,306,50)
		b.reparent(_ledger,false)
		b.pressed.connect(_give.bind(1 if i==0 else 5))
		_rewards[i] = b
	_titles.note = sheet._text(_ledger,"",25,457,630,46,17,Ink.GOLD)
	UI.edge(_ledger,Vector2(24,511),Vector2(650,511))
	_titles.service = sheet._text(_ledger,"",25,521,625,46,20,Ink.PAPER)
	_titles.order = sheet._text(_ledger,"",25,574,626,64,16,Ink.MUTED)
	_titles.order.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheet._text(_fold,"军中编制",22,119,300,53,23,Ink.GOLD)
	UI.edge(_fold,Vector2(23,180),Vector2(322,180))
	_list = sheet._text(_fold,"",25,201,293,341,17,Ink.PAPER)
	_list.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_list.add_theme_constant_override("line_spacing",11)
	var roster: Button = sheet._button("Roster","查看队伍",22,568,300,45)
	roster.reparent(_fold,false)
	roster.pressed.connect(sheet.select.bind("troops"))
	var back: Button = sheet._button("DutyReturn","返回军队",22,621,300,43)
	back.reparent(_fold,false)
	back.pressed.connect(sheet.select.bind("forces"))


func _give(amount: int) -> void:
	if _host.page!="affairs" or not _host.visible:
		return
	var game: Campaign = _host._game
	var result := game.execute("","gift","","",mini(100-game.morale,amount))
	if result.ok:
		_host._world._save_game()
		_host._world._update_hud()
	refresh(true)
	_titles.note.text = result.message
	_titles.note.add_theme_color_override("font_color",Ink.GOLD if result.ok else Color("f3a17f"))


func refresh(force := false) -> void:
	var g: Campaign = _host._game
	var version := [g.revision,g.money.gold,g.armies.revision,g.morale,g.war.revision,g.active_battle]
	if not force and version==_stamp:
		return
	_stamp = version
	_titles.crest.queue_redraw()
	var roster := g.armies.roster()
	var men: int = roster.soldiers+roster.members.size()
	var cost := g.money.morale_gift_cost(1,men) if men>0 else 0
	_titles.wallet.text = "盘缠　%d 钱" % g.money.gold
	_titles[0].text = "%d / %d" % [roster.soldiers,g.rules.limit()]
	_titles[1].text = "%d 人" % roster.members.size()
	_titles[2].text = "%d / 100" % g.morale
	_titles.rate.text = "统御 %d 级　　　每日士气 %+d　　　超编开销 %d 钱 / 日" % [g.rules.command,g.daily_morale(),g.rules.over()*g.rules.COST_PER_DAY]
	_titles.cost.text = "共 %d 人　·　士气每点 %d 钱" % [men,cost]
	for i in 2:
		var pts := mini(1 if i==0 else 5,100-g.morale)
		_rewards[i].disabled = g.active_battle or men==0 or pts==0 or g.money.gold < cost*pts or (i==1 and pts<=1)
		_rewards[i].text = "士气 +%d　　 %d 钱" % [pts,cost*pts] if pts>0 else "士气已满"
	_titles.note.text = "战斗中无法犒赏" if g.active_battle else "可在民坊招募士兵，也可在酒肆结识伙伴。" if men==0 else "盘缠不足" if g.money.gold<cost and g.morale<100 else ""
	var nation := g.war.allegiance
	_titles.service.text = "军籍　%s　　　声望 %d" % ["自由身" if nation=="" else nation,g.war.renown]
	_titles.order.text = "可前往官署投效势力，在铁匠铺打造和配发军装。" if nation=="" else "交战中　"+("、".join(g.war.enemies(nation)) if not g.war.enemies(nation).is_empty() else "暂无敌国")
	var groups := g.armies.division_counts()
	var lines := PackedStringArray()
	for id in groups:
		lines.append("%s　　%d 人" % [g.armies.division_name(id),groups[id]])
	_list.text = "暂无在编士兵" if lines.is_empty() else "\n".join(lines)
	_host._hint.text = "%s 查看名册　　 %s 关闭" % [Keys.caption("troops"),Keys.caption("wheel")]
