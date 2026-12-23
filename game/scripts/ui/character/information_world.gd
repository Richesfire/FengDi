extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 右侧二级名录、左侧详情。按选中记录的稳定编号刷新，不重排鼠标下的行。
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Parties := preload("res://scripts/world/field_parties.gd")
const PAGE := {"town":"城镇名录","states":"天下势力","field":"野外军情","reports":"战报与日志"}
const GOLD := Palace.GOLD
const INK := Palace.PAPER
const MUTED := Palace.MUTED
const RED := Color("ed9672")
const JADE := Color("a8cbbb")
var _sheet: Control
var _world: Node
var _game: Campaign
var _views := {}
var _record := {}
var _selected := {}
var _tab := ""
var _lists := {}
var _rows := {}
var _buttons := {}
var _tabs := {}
var _filters := {"town":0,"field":0,"states":0,"reports":0}
var _scrolls := {}
var _last_site := ""
var _report_id := 0
var _report_steps: Array[Button] = []


func build(sheet: Control) -> void:
	_sheet = sheet
	for id: String in PAGE:
		var pane: Control = sheet._panes[id]
		var fold: Control = sheet._folds[id]
		var data := {}
		var top := _label(pane,"",21,113,645,32,17,GOLD)
		data["top"] = top
		var heading := _label(pane,"",19,148,648,61,37,INK)
		heading.add_theme_font_override("font",Palace.font("title"))
		data["heading"] = heading
		data["sub"] = _label(pane,"",22,210,642,34,18,MUTED)
		UI.edge(pane,Vector2(22,262),Vector2(657,262))
		var stats := []
		for k in 3:
			var x := 22+216*k
			stats.append([_label(pane,"",x,277,205,32,16,MUTED),_label(pane,"",x,310,205,46,26,GOLD)])
		data["stats"] = stats
		UI.edge(pane,Vector2(22,374),Vector2(657,374))
		var body := _label(pane,"",22,394,635,139,19,INK)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		body.add_theme_constant_override("line_spacing",6)
		data["body"] = body
		if id == "reports":
			# 战报正文可能同时包含数位英雄和多城援军的伤亡。
			var scroll := ScrollContainer.new()
			scroll.name = "ReportText"
			pane.add_child(scroll)
			Palace.at(scroll,22,394,635,139)
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			body.reparent(scroll, false)
			body.clip_text = false
			body.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			data["scroll"] = scroll
			for i in 2:
				var step: Button = sheet._button("ReportPrev" if i == 0 else "ReportNext",
						"上一则" if i == 0 else "下一则",19+i*166,552,149,47)
				step.reparent(pane,false)
				step.pressed.connect(_step_report.bind(-1 if i == 0 else 1))
				UI.open_button(step,false,19)
				UI.accent(step)
				step.hide()
				_report_steps.append(step)
		var action: Button = sheet._button("Track_"+id,"",19,552,290,47)
		action.reparent(pane,false)
		action.pressed.connect(_activate)
		UI.open_button(action,false,21)
		UI.accent(action)
		data["action"] = action
		data["note"] = _label(pane,"",24,606,640,40,16,MUTED)
		data["count"] = _label(fold,"",18,655,306,39,16,MUTED)
		_views[id] = data
		var filters: Array = {"town":["应募","商户"],"states":["诸国","战区"],"field":["全部","敌对"],"reports":["战报","日志"]}[id]
		_tabs[id] = []
		for k in 2:
			var tab: Button = sheet._button("Filter_%s_%d" % [id,k],filters[k],15+154*k,101,151,44)
			tab.reparent(fold,false)
			tab.pressed.connect(_filter.bind(id,k))
			UI.open_button(tab,k==0,19)
			UI.accent(tab)
			_tabs[id].append(tab)
		var sc := ScrollContainer.new()
		sc.name = "Directory_" + id
		fold.add_child(sc)
		Palace.at(sc,12,154,320,490)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation",1)
		sc.add_child(list)
		_scrolls[id] = sc
		_lists[id] = list
		_rows[id] = {}
		_buttons[id] = {}


func _label(parent: Control, value: String, x: int, y: int, w: int, h: int, px: int, color: Color) -> Label:
	return _sheet._text(parent,value,x,y,w,h,px,color)


func open_reports(game: Campaign) -> void:
	var events := game.war.dispatches()
	if events.is_empty():
		_selected.erase("reports")
		return
	var latest: Dictionary = events[0]
	# 亲历事件刚刚发生时直接显示它，手动换页后保持读者选中的条目。
	_filters.reports = 1 if latest.personal else 0
	_selected.reports = _report_key(latest)
	_report_id = latest.id
	_scrolls.reports.scroll_vertical = 0


func _filter(id: String, index: int) -> void:
	if _filters[id] == index:
		return
	_filters[id] = index
	_selected.erase(id)
	_scrolls[id].scroll_vertical = 0
	refresh(id)


func _choose(id: String, key: String) -> void:
	_selected[id] = key
	refresh(id)
	Palace.show_in(_sheet._panes[id],Vector2(-9,0),0.12)


func _draw(b: Button) -> void:
	var active: bool = b.get_meta("chosen",false)
	if active or b.is_hovered():
		Palace.wash(b,Rect2(Vector2.ZERO,b.size),Color("bc914638") if active else Color("ad925024"),0.45)
	if active:
		Palace.diamond(b,Vector2(10,b.size.y/2),4.3,GOLD)
		Palace.rule(b,Vector2(24,b.size.y-1),Vector2(b.size.x-8,b.size.y-1),0.46,false)


func _fill(id: String, rows: Array) -> void:
	var buttons: Dictionary = _buttons[id]
	var current := {}
	for entry: Dictionary in rows:
		current[entry.key] = entry
	_rows[id] = current
	for key: String in buttons.keys():
		if not current.has(key):
			buttons[key].button.hide()
			buttons[key].button.queue_free()
			buttons.erase(key)
	if not current.has(_selected.get(id,"")):
		_selected[id] = "" if rows.is_empty() else rows[0].key
	# 距离变动只更新文案，除非列表成员变化，不移动鼠标下的按钮。
	var reorder := buttons.size() != current.size()
	var i := 0
	for row: Dictionary in rows:
		var key: String = row.key
		if not buttons.has(key):
			var b := Button.new()
			b.name = "Entry_%s_%d" % [id,i]
			b.custom_minimum_size = Vector2(284,58)
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			_lists[id].add_child(b)
			UI.open_button(b)
			b.draw.connect(_draw.bind(b))
			b.pressed.connect(_choose.bind(id,key))
			buttons[key] = {"button":b,"a":_label(b,"",24,2,266,31,19,INK),"b":_label(b,"",25,31,270,24,15,MUTED)}
		var view: Dictionary = buttons[key]
		if reorder and view.button.get_index() != i:
			_lists[id].move_child(view.button,i)
		i += 1
		view.button.accessibility_name = row.title
		view.button.tooltip_text = row.title + "　" + row.sub
		view.a.text = row.title
		view.b.text = row.sub
		view.a.add_theme_color_override("font_color", GOLD if key == _selected[id] else row.get("ink",INK))
		UI.mark(view.button,key == _selected[id])
	_record = current.get(_selected[id],{})


func _detail(top: String, title: String, sub: String, stats: Array, body: String, hint: String,
		action := "", note := "") -> void:
	var v: Dictionary = _views[_tab]
	v.top.text = top
	v.heading.text = title
	v.sub.text = sub
	v.body.text = body
	v.note.text = note
	v.action.visible = not action.is_empty()
	v.action.text = action
	_sheet._hint.text = hint
	for i in 3:
		v.stats[i][0].text = stats[i][0] if i < stats.size() else ""
		v.stats[i][1].text = str(stats[i][1]) if i < stats.size() else ""


func refresh(id: String) -> void:
	_tab = id
	_world = _sheet._world
	_game = _sheet._game
	var rows := []
	if _world.recruit_street != null:
		var site: String = _world.recruit_street.place.get("id","")
		if site != _last_site:
			_selected.erase("town")
			_last_site = site
	for i in 2:
		UI.mark(_tabs[id][i],_filters[id] == i)
	var alternate: bool = _filters[id] == 1
	match id:
		"town":
			if _world.recruit_street != null:
				for spot: Dictionary in _world.recruit_street.directory():
					if spot.has("page") == alternate:
						rows.append({"key":spot.key, "title":spot.title, "sub":spot.ward+"　·　"+spot.bearing,"data":spot})
		"states":
			var war := _game.war
			var active := _game._clock.active_countries()
			var names := war.states.keys()
			names.sort()
			for first in [war.allegiance, _game._clock.country]:
				if first in names:
					names.erase(first)
					names.push_front(first)
			for key: String in names:
				if alternate and key not in active:
					continue
				var side := war.attitude(key)
				var n := war.enemies(key).size()
				rows.append({"key":key,"title":key,"ink":RED if side == "敌对" else INK,
						"sub":side + "　·　" + ("%d 国交战" % n if n else "休兵") + ("　·　所在国" if key==_game._clock.country else "")})
		"field":
			if _world.wilds != null:
				for group: Dictionary in _world.wilds.directory():
					if alternate and group.status != "敌对":
						continue
					rows.append({"key":group.id,"title":"%s　%d 人" % [group.name,group.men],"data":group,
							"ink":RED if group.status=="敌对" else INK,
							"sub":"%s · %s　%s %d 米" % [group.status,group.mode,group.direction,roundi(group.distance)]})
		"reports":
			rows = _report_rows(alternate)
	_fill(id,rows)
	var v: Dictionary = _views[id]
	v.count.text = "共 %d 条" % rows.size()
	match id:
		"town": _town(alternate)
		"states": _state()
		"field": _forces()
		"reports":
			var total := 0
			for entry: Dictionary in rows:
				total += entry.events.size()
			v.count.text = "共 %d 则" % total if alternate else "共 %d 日　·　%d 则" % [rows.size(),total]
			_report(alternate)


func _town(shops: bool) -> void:
	var street = _world.recruit_street
	if street == null or street.place.is_empty():
		_detail("城 镇","身在野外","未进入城镇范围",[],"靠近城池或县镇后，可查看各坊的应募者、商户与驻军。","右侧选择野外可查看附近队伍")
		return
	var place: Dictionary = street.place
	var count: int = street._tickets.size()
	var owner: String = _game.region.place(place.id).get("country","")
	var guard: Dictionary = _game.war.garrisons.get(place.id,{})
	var eta := _game.rules.next_refill(place.id)
	var region: String = place.name+"　·　"+(owner if owner != "" else "无属地")
	var caption := "商户" if shops else "应募者"
	var rotation := _game.rules.next_rotation(place.id)
	var clock := "暂无应募" if rotation < 0 else "轮换还需 %d 时 %02d 分" % [rotation/60,rotation%60]
	if eta >= 0 and (rotation < 0 or eta <= rotation):
		clock = "补员还需 %d 时 %02d 分" % [eta/60,eta%60]
	_views.town.count.text = "应募 %d / %d　 ·　%s" % [count,6 if place.kind=="县治" else 12,clock]
	var guard_text := "无驻防" if guard.is_empty() else "%d / %d 人" % [guard.men,guard.cap]
	if _record.is_empty():
		_detail(region,"暂无" + caption,clock,[["应募",count],["驻军",guard_text]],"离开后仍按当地时间补员。","短按 %s 进入城镇事务"%Keys.caption("wheel"))
		return
	var data: Dictionary = _record.data
	var charge := "商户" if shops else "%d 钱" % _game.rules.cost(data.tier)
	var details: String = data.detail if shops else "与其中一人交谈即可招募同伴。谈妥后，他们会去城外集合。"
	if shops:
		details += "。可到店前交谈，也可在城镇内短按 %s 直接办理。"%Keys.caption("wheel")
	else:
		var left := int(data.get("remaining",0))
		details += "\n本轮还留 %d 时 %02d 分，招走后隔一日补员。" % [left/60,left%60]
	var prompt := "停马或步行靠近，按 %s 交谈" if data.get("role","")=="stable" else "下马走近按 %s 交谈"
	var action: String = "取消指引" if street.tracking == data.key else "指引至" + data.ward
	_detail(region,data.title,"%s　·　%s" % [data.ward,data.bearing],
			[["所在街坊",data.ward],["所在城镇驻军",guard_text],["所需盘缠" if not shops else "类别",charge]],
			details,prompt%Keys.caption("interact"),action,("身上 %d 钱　 ·　%s" % [_game.money.gold,clock]) if shops else data.detail + "　　　现有 %d 钱" % _game.money.gold)


func _state() -> void:
	var war := _game.war
	if _record.is_empty():
		_detail("天 下","暂无可见战区","所在地区未记载归属",[],"选择诸国可查看各势力与所辖驻地。","方向键翻页")
		return
	var id: String = _record.key
	var state: Dictionary = war.states[id]
	var opponents := war.enemies(id)
	var home: Dictionary = _game.region.place(state.home)
	var guard := 0
	for seat: String in state.seats:
		guard += int(war.garrisons[seat].men)
	var lines := "交战　" + ("、".join(opponents) if not opponents.is_empty() else "休兵")
	lines += "\n相邻　" + ("、".join(_game._clock.neighbors(id)) if not _game._clock.neighbors(id).is_empty() else "尚无边界记录")
	lines += "\n所辖聚落 %d　·　军镇 %d　·　对你态度 %+d" % [state.towns, state.seats.size(),war.relation.get(id,0)]
	var current: bool = id in _game._clock.active_countries()
	_detail("天下势力　 /　"+war.attitude(id),id,"治所　" + (home.name if not state.seats.is_empty() else "暂无据点"),
			[["可调兵力",str(state.army)+" 人"],["驻防合计",str(guard)+" 人"],["军心",str(state.morale)]],
			lines,"城内短按 %s → 会见当地长官，可投效、调兵或交涉"%Keys.caption("wheel"),"",
			"军籍　%s　 ·　声望 %d　 ·　%s" % [war.allegiance if war.allegiance != "" else "自由身",war.renown,"本地战区" if current else "远方旧报"])


func _forces() -> void:
	if _record.is_empty():
		_detail("野外军情","四野暂静","附近暂无符合条件的队伍",[],"可在城外道路寻找巡军、山贼、溃卒与游掠骑队。","走出城镇可参与遭遇")
		return
	var item: Dictionary = _record.data
	var group: Dictionary = item.row
	var troop := PackedStringArray()
	var lost: Dictionary = _game.battle.current.get("lost",{}).get(group.id,{})
	for unit: String in group.units:
		var active := int(group.units[unit]) - int(lost.get(unit,0))
		if active > 0:
			troop.append("%s × %d" % [_game.armies.template(unit).name, active])
	var label := "敌对部队会追击弱敌，兵力不足时可能逃跑。" if item.status == "敌对" else "双方没有敌意。遇到共同的敌人时，附近巡军可能赶来增援。"
	var post := _game.parties.patrol_post(group)
	if post != "" and _game.war.owner(post) == group.country:
		var guard: Dictionary = _game.war.garrisons[post]
		label = "隶属%s驻军，城防共 %d / %d 人，已含本队。" % [_game.region.place(post).name,guard.men,guard.cap]
	elif group.kind == "vanguard" and group.get("post","") != "":
		label = "来自%s的机动部队，正在%s一带游弋。" % [group.country,_game.region.place(group.post).get("name","附近")]
	var track := "取消追踪" if _game.parties.tracking == group.id else "追踪这支队伍"
	var hint := "敌军会主动攻击　 ·　0 选全军，F1 下令" if item.status == "敌对" else "靠近按 %s 交谈"%Keys.caption("interact")
	var task: String = _game.war.council.objective(_game.war,group)
	if task!="":
		hint = "围城 · " + ("击败巡军可削弱城防 25 点" if task=="破防" else "截断敌军粮道可迫退至多 8 名围军")
	if item.status == "敌对" and not _game.active_battle:
		var departing: Dictionary = _world.recruit_street.departing() if _world.recruit_street != null else {}
		var ours := _game.parties.player_power(_game.morale,departing)
		var theirs := _game.parties.power(group.units,group.morale)
		var risk := "我军占优" if ours > theirs*1.35 else ("敌众势强" if theirs > ours*1.35 else "势均力敌")
		var pay := _game.battle.estimate(group.units,_game.effective("掠夺"))
		var origin := label+"\n" if post != "" or group.kind == "vanguard" else ""
		label = "%s%s　·　击败本队约得 %d 钱，另计缴获。\n战力按兵阶和士气估算，未计附近增援。" % [origin,risk,pay]
		if not departing.is_empty():
			hint = "新兵 %d 人还在出城，抵达后增援　·　0 选全军，F1 下令" % Parties.count(departing)
		if item.mode == "整队":
			var remaining := ceili(group.resume - _game.parties.local_time(group.local))
			label += "　整队还需 %d 分。" % maxi(0,remaining)
	if _game.active_battle:
		hint = "交战中　 ·　0 选全军，F1 下令"
		if item.men == 0:
			track = ""
	_detail("野外势力　 /　"+item.status,item.name,"%s　·　%s %d 米" % [item.mode,item.direction,roundi(item.distance)],
			[["兵力","%d 人"%item.men],["士气",group.morale],["基础速度","%.1f 米/秒"%Parties.TYPES[group.kind][3]]],
			"　　".join(troop)+"\n"+label,hint,track,
			"胜 %d　　负 %d　　俘虏 %d 人" % [_game.battle.victories,_game.battle.defeats,Parties.count(_game.battle.captives)])


static func _hour(minute: float) -> String:
	return "%02d:%02d" % [int(minute/60)%24, int(minute)%60]


static func _time(minute: float) -> String:
	return "第%d日 %s" % [1 + floori(minute/Clock.DAY), _hour(minute)]


## 军报按游戏日归拢，日志仍逐场显示。每一则保留原始编号、时间和已读状态。
static func _report_key(event: Dictionary) -> String:
	return str(event.id) if event.personal else "day_%d" % floori(event.at / Clock.DAY)


static func _report_summary(events: Array) -> String:
	var first: Dictionary = events[0]
	if events.size() == 1:
		return ("" if first.read else "◆  ") + first.tag + "　·　" + _time(first.at)
	var unread := 0
	for event: Dictionary in events:
		if not event.read:
			unread += 1
	return ("◆ %d 未读" % unread if unread else "已阅") + "　·　最新 " + _hour(first.at)


func _report_rows(journal: bool) -> Array:
	var grouped := {}
	for event: Dictionary in _game.war.dispatches():
		if event.personal != journal:
			continue
		var key := _report_key(event)
		if not grouped.has(key):
			grouped[key] = []
		grouped[key].append(event)
	var rows := []
	for key: String in grouped:
		var events: Array = grouped[key]
		var first: Dictionary = events[0]
		var title: String = first.title if events.size() == 1 else "第%d日军报　·　%d 则" % [1+floori(first.at / Clock.DAY),events.size()]
		rows.append({"key":key, "title":title, "events":events, "sub":_report_summary(events)})
	return rows


func _step_report(delta: int) -> void:
	if _tab != "reports" or _record.is_empty():
		return
	var index: int = _record.index + delta
	if index < 0 or index >= _record.events.size():
		return
	_report_id = _record.events[index].id
	_report(false)


func _report(journal: bool) -> void:
	# 时钟定期刷新信息页。按下与松开之间隐藏按钮会取消这次点击。
	var paging: bool = not _record.is_empty() and _record.events.size() > 1
	for step: Button in _report_steps:
		if step.visible != paging:
			step.visible = paging
	if _record.is_empty():
		_detail("行军日志" if journal else "各地军报","尚无记录","军籍与亲历战斗" if journal else "本国、邻国与军籍所在国",[],
				"投效、解籍以及亲历的战斗会记入日志。" if journal else "有新的宣战、交锋、城池易主或停战消息后，军报会送到这里。","选择记录阅读详情")
		return
	var events: Array = _record.events
	var index := maxi(0, events.find_custom(func(item): return item.id == _report_id))
	var event: Dictionary = events[index]
	_record.index = index
	_report_id = event.id
	var v: Dictionary = _views.reports
	v.scroll.size.y = 139.0 if paging else 200.0
	if v.get("event_id",-1) != event.id:
		v.scroll.scroll_vertical = 0
		v.event_id = event.id
	if not event.read:
		event.read = true
		_sheet._tabs.lore.queue_redraw()
		var row: Dictionary = _buttons.reports[_record.key]
		row.b.text = _report_summary(events)
		row.button.tooltip_text = _record.title + "　" + row.b.text
	var scope: String = event.a
	if event.b != "" and event.b != event.a:
		scope += ("　与　" if scope != "" else "")+event.b
	var tag := "行军日志" if journal else "各地军报"
	if paging:
		tag += "　 /　当日 %d / %d" % [index+1,events.size()]
		for i in 2:
			var step := _report_steps[i]
			var disabled := index == (0 if i == 0 else events.size()-1)
			if step.disabled != disabled:
				step.disabled = disabled
			step.modulate.a = 0.44 if disabled else 1.0
	_detail(tag,event.title,_time(event.at)+"　·　"+Clock.year_text(event.at),
			[["类别",event.tag],["涉及势力",scope if scope != "" else "野外"],["纪事","第%d则"%int(event.id)]],
			event.body,"选择记录阅读详情","","◆ 为尚未翻阅的消息")


func _activate() -> void:
	if _record.is_empty():
		return
	if _tab == "town":
		var street = _world.recruit_street
		if not street or street.place.get("id","") != _last_site:
			return
		street.tracking = "" if street.tracking == _record.key else _record.key
		street.sync()
	elif _tab == "field":
		var field := _game.parties
		field.tracking = "" if field.tracking == _record.key else _record.key
	else:
		return
	_sheet.dismissed.emit()
