extends Control
## 真正入室后才暂停。返回目录时重查聚落和住客，不保留上一次的方格。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Room := preload("res://scripts/ui/town/town_room.gd")
const TYPES := {"tavern":"酒肆","inn":"旅店","official":"会见当地长官"}
var room: Room
var _book
var _game
var _kind := ""
var day := -1
var from_menu := false
var selected := 0
var return_to_menu := false
var direct_guest := false


func start(book, shop: Dictionary, speaker: String, source_index: int) -> void:
	_book = book
	_game = book._game
	_kind = shop.role
	selected = maxi(0,source_index)
	from_menu = source_index>=0
	name = "Visit"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_book._root.color = Color("0f1514")
	room = Room.new()
	add_child(room)
	direct_guest = from_menu and speaker!="" and _kind in ["inn","tavern"]
	room.open(_book,shop,speaker)
	room.departed.connect(_leave)
	room.spoke.connect(_address)
	if speaker!="":
		room.converse(speaker)
	# 街景与室内的相机分离，只淡入这一层，不移动街面人物。
	Ink.show_in(_book._root,Vector2.ZERO,.205)


func _address(who: Dictionary, actor: Node3D, label: Label3D) -> void:
	var contact := who.duplicate(true)
	contact.viewer = room.visitor
	contact.shop_ref = room.shop.ref
	day = _game.market.day()
	_prepare(contact)
	_book.section = "conversation"
	_book.page = "talk"
	_book.speak(actor,contact,label,_book.visit_action.emit)


func _prepare(contact: Dictionary) -> void:
	var choices := []
	match contact.role:
		"tavern":
			choices.append(["visitors","今日堂中可有人愿意同行？"])
		"inn":
			var q: Dictionary = _game.visits.lodging(_game,room.shop)
			contact.greeting = "今日客满了。明日再来，我给您留意。" if q.occupied==q.beds else "已住了 %d 人，还有 %d 张铺。眼下%s，住一晚可恢复约 %d 点生命。"%[
						q.occupied,q.beds-q.occupied,q.quality,roundi(q.heal)]
			if q.occupied<q.beds:
				choices.append(["stay","歇息 %d 小时。　%d 钱"%[q.hours,q.fee]])
		"guest":
			if contact.known:
				choices.append(["hero","可愿与我同行？　%d 钱"%contact.fee])
			else:
				choices.append(["meet","敢问足下如何称呼？"])
		"merc":
			choices.append(["employ","入我麾下。　%s　%d 钱"%[contact.skill,contact.fee]])
		"worker":
			choices.append(["employ","劳你去营里照护伤兵。　%d 钱"%contact.fee])
		"official":
			choices.append([contact.post,{"official":"我为军籍一事而来。","orders":"请议本地攻守军令。","envoy":"有邦交之事相商。"}[contact.post]])
	contact.choices = choices


func present_result(message: String, done: bool) -> void:
	var topic: Dictionary = _book.talk.subject
	if done:
		if topic.role=="guest" and not topic.known:
			topic.known = true
			_prepare(topic)
		else:
			topic.choices = []
			topic.finished = true
	_book.talk.present(message)


func roster_text() -> String:
	var names := PackedStringArray()
	for row: Dictionary in _game.visits.list(_game,room.shop):
		if row.role!="tavern":
			names.append("%s是%s"%[row.name,row.title])
	return "今日堂里清静，改日再来坐坐。" if names.is_empty() else "，".join(names)+"。您去问问他们吧。"


func end_conversation() -> void:
	if direct_guest:
		_leave(false)
		return
	_book.end_talk()
	_book._paper.hide()
	_book._root.color = Color("0f1514")
	_book.page = _kind
	_book.section = "town"
	show()
	room.refresh()
	room.listen(false)


func _leave(door: bool) -> void:
	return_to_menu = from_menu and not door
	_book._dismiss()


func handle(e: InputEvent) -> void:
	room.handle(e)
