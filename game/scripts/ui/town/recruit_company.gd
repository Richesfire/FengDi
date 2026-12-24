extends "res://scripts/ui/town/town_dialogue.gd"
## 每个回答都绑定同一坊口的真实名额。最后一句应允才交钱，不打开单独的招募面板。
const Rules := preload("res://scripts/settlements/recruitment.gd")
var offers: Array
var _picked := []
var _groups := []
var _gold := 0
var _mode := ""


func start(book, speaker: Node3D, plate: Label3D, rows: Array, _town: String) -> void:
	offers = rows
	_gold = offers[0].gold
	var indexes := {}
	for i in offers.size():
		var unit: String = offers[i].unit
		if not indexes.has(unit):
			indexes[unit] = _groups.size()
			_groups.append([])
		_groups[indexes[unit]].append(i)
	open(book,speaker,{"role":"recruit","player":speaker.get_parent()._hero},plate)
	name = "RecruitCompany"


func fit() -> void:
	size = VIEW
	var area: Vector2 = get_parent().size
	var ratio := maxf(.01,minf(area.x/VIEW.x,area.y/VIEW.y))
	scale = Vector2.ONE*ratio
	position = ((area-VIEW*ratio)*.5).round()


func tickets() -> Array:
	var selected := []
	for index: int in _picked: selected.append(offers[index].ticket)
	return selected


func _cost(group: Array) -> int:
	var cost := 0
	for index: int in group: cost += int(offers[index].cost)
	return cost


func _who(group: Array) -> String:
	var names := PackedStringArray()
	for ids: Array in _groups:
		var count := 0
		for i: int in ids:
			if group.has(i): count += 1
		if count: names.append("%s %d 人"%[offers[ids[0]].name,count])
	return "、".join(names)


func _reply_line(key: String, words: String, id := "") -> void:
	_option(key,words)
	if id!="": _choices.back().name = id


func present(_line := "") -> void:
	_busy = false
	_book._erase(_topics)
	_choices.clear()
	_talk_keys.text = "↑ ↓  选择　   回车  回应　   Esc  告辞"
	var count := offers.size()
	match _mode:
		"pick":
			_subtitle.text = "您看中谁，尽管点名。" if _picked.is_empty() else "已点了%s，合计 %d 钱。还要叫谁？"%[_who(_picked),_cost(_picked)]
			for ids: Array in _groups:
				for i: int in ids:
					if i in _picked: continue
					var who: Dictionary = offers[i]
					_reply_line("add_%d"%i,("叫上" if _picked.is_empty() else "再叫上")+"一名%s。　%d 钱"%[who.name,who.cost])
					break
			if not _picked.is_empty():
				_reply_line("confirm","就这 %d 人。　共 %d 钱"%[_picked.size(),_cost(_picked)])
				_reply_line("undo","最后点的那位，先留下。")
			_reply_line("again","我再想想。")
		"confirm":
			var price := _cost(_picked)
			var over := maxi(0,int(offers[0].soldiers)+_picked.size()-int(offers[0].limit))
			var note := "领了钱，我们就去城外候命。" if _picked.size()>1 else "领了钱，我这就去城外候命。"
			if over>0: note = "入队后超编 %d 人，每日多支 %d 钱。"%[over,over*Rules.COST_PER_DAY]
			if price>_gold: note = "您的盘缠还差 %d 钱。"%(price-_gold)
			_subtitle.text = "%s，共 %d 钱。%s"%[_who(_picked),price,note]
			if price<=_gold:
				_reply_line("hire","好，拿上这 %d 钱，去城外等我。"%price,"Hire")
			_reply_line("again","且慢，我再挑一挑。")
		_:
			_subtitle.text = "我是%s，愿跟您从军。给我 %d 钱安家就成。"%[offers[0].name,offers[0].cost]
			if count>1: _subtitle.text = "我是%s，连我在内一共 %d 人。您要带几个人走？"%[offers[0].name,count]
			_reply_line("one","就你一人，跟我走。　%d 钱"%offers[0].cost,"HireSpeaker")
			for n in range(2,count):
				_reply_line("take_%d"%n,"再带 %d 个弟兄。　共 %d 人，%d 钱"%[n-1,n,_cost(range(n))])
			if count>1:
				_reply_line("all","你们 %d 人都来。　共 %d 钱"%[count,_cost(range(count))],"HireAll")
			if _groups.size()>1:
				_reply_line("pick","你们各有什么本事？我来点人。")
	_reply_line("leave","告辞。")
	_arrange()


func _select(action: String) -> void:
	if _busy or not visible: return
	if action=="leave" or action=="hire":
		if action=="hire" and (_mode!="confirm" or _picked.is_empty() or _cost(_picked)>_gold): return
		super(action)
		return
	if action=="again" or action=="pick":
		_picked.clear()
		_mode = "pick" if action=="pick" else ""
	elif action=="undo":
		_picked.pop_back()
	elif action.begins_with("add_"):
		var i := int(action.trim_prefix("add_"))
		if i in _picked or i<0 or i>=offers.size(): return
		_picked.append(i)
		if _picked.size()==offers.size(): _mode = "confirm"
	else:
		_mode = "confirm"
		if action=="one": _picked = [0]
		elif action=="all": _picked = range(offers.size())
		elif action.begins_with("take_"): _picked = range(int(action.trim_prefix("take_")))
	present()
