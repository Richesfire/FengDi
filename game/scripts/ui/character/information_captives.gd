extends RefCounted
## 队伍页的俘虏名册。离城仍能查阅，点击时重新核对当前城镇与人数。
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Parties := preload("res://scripts/world/field_parties.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const ORDERS := ["recruit_captive","ransom","exchange","pardon"]
var panel := Control.new()
var _aside := ScrollContainer.new()
var _list := VBoxContainer.new()
var _sheet: Control
var _rows := {}
var _buttons := {}
var _place := ""
var _unit := ""
var _title: Label
var _condition: Label
var _returning: Label
var _hint: Label
var _feedback: Label


func build(sheet: Control, body: Control, fold: Control) -> void:
	_sheet = sheet
	panel.name = "CaptiveDetails"
	body.add_child(panel)
	Palace.at(panel,0,175,684,455)
	_aside.name = "CaptiveList"
	fold.add_child(_aside)
	Palace.at(_aside,13,250,317,409)
	_aside.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_aside.add_child(_list)
	_title = sheet._text(panel,"",6,15,655,62,32,Palace.PAPER)
	_condition = sheet._text(panel,"",8,85,660,40,18,Palace.MUTED)
	UI.edge(panel,Vector2(9,138),Vector2(658,138))
	_returning = sheet._text(panel,"",8,153,660,45,19,Palace.GOLD)
	_hint = sheet._text(panel,"",8,208,660,62,17,Palace.PAPER)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for i in ORDERS.size():
		var b: Button = sheet._button(["RecruitCaptive","RansomCaptive","ExchangeCaptive","PardonCaptive"][i],"",6+i*166,288,157,52)
		b.reparent(panel,false)
		UI.open_button(b,false,16)
		UI.accent(b)
		b.pressed.connect(_act.bind(ORDERS[i]))
		_buttons[ORDERS[i]] = b
	_feedback = sheet._text(panel,"",8,359,661,47,18,Palace.GOLD)
	set_open(false)


func set_open(value: bool) -> void:
	panel.visible = value
	_aside.visible = value
	if value:
		_feedback.text = ""
		refresh()
		Palace.show_in(panel,Vector2(10,0),.15)


func _pick(id: String) -> void:
	_unit = id
	_feedback.text = ""
	refresh()


func _act(order: String) -> void:
	if not panel.is_visible_in_tree() or _unit.is_empty() or not _sheet._world.sheet_open:
		return
	var world = _sheet._world
	var city: Dictionary = world.journey.town()
	if _place.is_empty() or city.get("id","") != _place:
		_feedback.text = "已离开原城镇，请重新选择"
		refresh()
		return
	var game: Campaign = _sheet._game
	var result := game.execute(_place,order,_unit)
	_feedback.text = result.message
	if result.ok:
		world._save_game()
	refresh()


func refresh() -> void:
	var game: Campaign = _sheet._game
	var c := game.battle
	var town: Dictionary = _sheet._world.journey.town()
	_place = town.get("id","")
	var ids := c.captives.keys()
	ids.sort()
	if _unit not in ids:
		_unit = "" if ids.is_empty() else ids[0]
	for key: String in _rows.keys():
		if key not in ids:
			_rows[key].hide()
			_rows[key].queue_free()
			_rows.erase(key)
	for id: String in ids:
		if not _rows.has(id):
			var button := Button.new()
			button.name = "Prisoner_" + id
			button.custom_minimum_size = Vector2(260,47)
			button.focus_mode = Control.FOCUS_NONE
			_list.add_child(button)
			UI.open_button(button,false,18)
			button.pressed.connect(_pick.bind(id))
			button.draw.connect(_sheet._draw_choice.bind(button))
			_rows[id] = button
		_rows[id].text = "%s　× %d" % [game.armies.template(id).name,c.captives[id]]
		UI.mark(_rows[id],id==_unit)
	var max_count := 5 + game.effective("俘虏管理") * 3
	_sheet._labels.roster_info.text = "在押 %d / %d 人　 ·　我方失陷 %d 人" % [Parties.count(c.captives),max_count,Parties.count(c.missing)]
	var rescue := c.exchange_target()
	_returning.text = "暂无己方士兵失陷" if rescue == "" else "可换回　%s　× %d" % [game.armies.template(rescue).name,c.missing[rescue]]
	var can_act := not _place.is_empty() and not game.active_battle
	_sheet._hint.text = "每次处理一人，成交后记入日志" if can_act else "入城后可招降、收赎、交换或遣返"
	_condition.text = "%s　　　盘缠 %d 钱　 ·　士气 %d" % [town.get("name","野外"),game.money.gold,game.morale]
	for button: Button in _buttons.values():
		button.visible = _unit != ""
		button.disabled = not can_act
	if _unit == "":
		_title.text = "队中暂无俘虏"
		_hint.text = "迫使敌人溃散，或用 0 → F3 → F3 下令全军留活口。获胜后，俘虏会随队同行。"
		return
	var spec := game.armies.template(_unit)
	var fee: int = game.rules.cost(spec.tier)/2
	_title.text = "%s　·　%d 阶　× %d" % [spec.name,spec.tier,c.captives[_unit]]
	_hint.text = "招降需要士气至少 35，每次降低 2 点。交换只领回确实失陷的己方士兵。"
	_buttons.recruit_captive.text = "招降　−%d 钱" % fee
	_buttons.recruit_captive.disabled = not can_act or game.money.gold < fee or game.morale < 35
	_buttons.ransom.text = "收赎　+%d 钱" % (spec.tier*65)
	_buttons.pardon.text = "遣返　声望 +1"
	_buttons.exchange.text = "交换一人"
	_buttons.exchange.disabled = not can_act or rescue == ""
