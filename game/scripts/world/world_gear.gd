extends RefCounted
## 主角的行囊。库存只在 Inventory 记数量，磨损与持有件对应，静态模板不进档。
const Equip := preload("res://scripts/items/equipment.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const Money := preload("res://scripts/items/economy.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const LABELS := {"武1": "主手", "武2": "副手", "头": "头部", "身": "身甲", "肩": "肩甲", "腿": "足部", "手": "护臂", "内衬": "内衬"}
const LIMIT := 80
const VERSION := 3
const OLD_SETS := {"qin_body_t4":"qin_shoulder_t4", "qin_body_t5":"qin_shoulder_t5", "qin_body_t6":"qin_shoulder_t6"}
const Profile := preload("res://action/scripts/carry_profile.gd")
const SLOTS := Equip.WEAPON_SLOTS
var table := Equip.new()
var bag := Inventory.new()
var hero := {"id": "player", "strength": 5, "equip": {"_dur": {}}}
var _money: Money
const FULL := 30
var _worn_ammo := {}  # 身上的开封箭袋。未记录即为满袋。
var _loose_ammo := {} # 与散件耐久使用同一顺序，省略末尾满袋。
var _used := {}   # 仅存非全新散件，售出或替换时先取磨损较大的那一件。
var ids: Array = []
var revision := 0
# 四个携行格记录实物，切换只改变选中的编号。收起时仍保留原来的剑和盾。
var _main := ""
var _shield := ""
var _arrows := ""
var _stowed := true
# X 收纳和副手换下主手是两种状态。后者保留主手游标，再收盾也不倒退。
var _off_mode := false
var quiver := "waist"
var drawn: String:
	get: return "empty" if _stowed else style()
var use_shield: bool:
	get: return _shield != ""


func primary() -> String:
	return _main


func style() -> String:
	return Profile.kind(_main)


func shield_id() -> String:
	return _shield


func arrow_id() -> String:
	return _arrows


func shield_ready() -> bool:
	return use_shield and (_off_mode if _stowed else Profile.accepts_shield(_main))


func has_arrows() -> bool:
	return _arrows != ""


func effect_text(id: String) -> String:
	return Profile.description(id)


func rack() -> Array[String]:
	var result: Array[String] = []
	for key in SLOTS:
		var id: String = hero.equip.get(key, "")
		if id != "":
			result.append(id)
	return result


func choices(kind := "main") -> Array[String]:
	var result: Array[String] = []
	for id in rack():
		if (Profile.primary(id) if kind == "main" else Profile.kind(id) == kind):
			result.append(id)
	return result


func next_main(riding := false) -> String:
	var options := choices()
	if options.is_empty():
		return ""
	if _stowed and (not _off_mode or Profile.accepts_shield(_main)) and (not riding or Profile.mounted(_main)):
		return _main
	var start := options.find(_main)
	for step in range(1, options.size() + 1):
		var id := options[(start + step) % options.size()]
		if not riding or Profile.mounted(id):
			return id
	return ""


func draw(which: String) -> bool:
	if which == "empty":
		if _stowed:
			return false
		_stowed = true
	else:
		if which not in choices() or (not _stowed and _main == which):
			return false
		_main = which
		_stowed = false
	_off_mode = false
	revision += 1
	return true


func _choose_shield(id: String) -> void:
	if id != "" and (_stowed or not Profile.accepts_shield(_main)):
		_stowed = true
		_off_mode = true
	_shield = id


func switch_shield() -> bool:
	var options := choices("shield")
	if options.is_empty():
		return false
	# 双手占用时盾在背上，即便记得上次选中的盾，下滚也应取出它。
	if not shield_ready():
		_choose_shield(_shield if _shield in options else options[0])
	else:
		options.append("")
		_choose_shield(options[options.find(_shield) + 1])
	revision += 1
	return true


func select_extra(id: String) -> bool:
	match Profile.kind(id):
		"arrows":
			if id == _arrows or not worn(id):
				return false
			_arrows = id
		"shield":
			if not worn(id):
				return false
			_choose_shield("" if shield_ready() and _shield == id else id)
		_: return false
	revision += 1
	return true


func _match_slots(added: String) -> void:
	var mains := choices()
	if Profile.primary(added):
		_main = added
		_stowed = false
		_off_mode = false
	elif _main not in mains:
		_main = "" if mains.is_empty() else mains[0]
		_stowed = _stowed or _main == ""
		_off_mode = _off_mode and _shield != ""
	if Profile.kind(added) == "shield":
		_shield = added
	elif _shield != "" and not worn(_shield):
		_shield = ""
	if Profile.kind(added) == "arrows":
		_arrows = added
	elif not worn(_arrows):
		var ammo := choices("arrows")
		_arrows = "" if ammo.is_empty() else ammo[0]


func equipped_slot(id: String) -> String:
	if id == "":
		return ""
	for key in Equip.SLOTS:
		if hero.equip.get(key) == id:
			return key
	return ""


func destination(id: String) -> String:
	var category := slot(id)
	if category not in SLOTS:
		return category
	if worn(id):
		return equipped_slot(id)
	for key in SLOTS:
		if hero.equip.get(key, "") == "":
			return key
	return ""


func setup(money: Money) -> bool:
	_money = money
	var path := GP.d("generated/equipment.json")
	if not table.load_tables(path) or not bag.load_catalog(path):
		return false
	ids = table.to_dict().items.keys()
	for id: String in ids:
		if table.get_item(id).kind == "weapon" and Profile.kind(id) == "":
			push_error("缺少携行动作配置 " + id)
			return false
	return ids.size() == table.item_count()


func slot(id: String) -> String:
	var row := table.get_item(id)
	if row.is_empty():
		return ""
	if row.kind == "armor":
		return row.slot
	return "武1" if Profile.primary(id) else "武2"


func worn(id: String) -> bool:
	return equipped_slot(id) != ""


func carried() -> Array:
	var out := []
	for id in ids:
		if worn(id) or bag.count(id) > 0:
			out.append(id)
	return out


func arrow_count(id: String, on_body := true, index := 0) -> int:
	if Profile.kind(id) != "arrows":
		return 0
	if on_body:
		return int(_worn_ammo.get(id, FULL)) if worn(id) else 0
	if index < 0 or index >= bag.count(id):
		return 0
	return remaining(_loose_ammo, id, index)


static func remaining(book: Dictionary, id: String, index := 0) -> int:
	var rows: Array = book.get(id, [])
	return int(rows[index]) if index < rows.size() else FULL


static func insert_ammo(book: Dictionary, id: String, index: int, left: int) -> void:
	var rows: Array = book.get(id, [])
	if left == FULL and index >= rows.size():
		return
	while rows.size() < index:
		rows.append(FULL)
	rows.insert(index, left)
	book[id] = rows


static func pop_ammo(book: Dictionary, id: String) -> int:
	if not book.has(id):
		return FULL
	var left := int(book[id].pop_front())
	if book[id].is_empty():
		book.erase(id)
	return left


static func valid_ammo(book: Variant, counts: Dictionary) -> bool:
	if not book is Dictionary:
		return false
	for id in book:
		if not counts.has(id) or Profile.kind(id) != "arrows" or not book[id] is Array \
				or book[id].is_empty() or book[id].size() > counts[id]:
			return false
		for amount in book[id]:
			if not Armies._whole(amount) or amount > FULL:
				return false
	return true


## 只在游戏动作到达出手帧时调用，携行格若已变化则整次作废。
func consume_ranged(main: String, ammo: String) -> bool:
	if main != _main or drawn not in ["bow", "crossbow", "throw"] or not worn(main):
		return false
	var spent := main
	if drawn in ["bow", "crossbow"]:
		if ammo == "" or ammo != _arrows or arrow_count(ammo) == 0:
			return false
		var left := arrow_count(ammo) - 1
		if left > 0:
			_worn_ammo[ammo] = left
			revision += 1
			return true
		spent = ammo
	# 直接销掉当前件，避免把同款备用件的耐久或余量一起取走。
	if not bag.unequip_from(hero, equipped_slot(spent), table):
		return false
	bag.remove_item(spent)
	_worn_ammo.erase(spent)
	if spent == main:
		_stowed = true
		_off_mode = false
	_match_slots("")
	revision += 1
	return true


func add(id: String, durability := 100, left := FULL) -> bool:
	if left != FULL and (Profile.kind(id) != "arrows" or left < 1 or left > FULL):
		return false
	if not table.has_item(id) or durability < 0 or durability > 100:
		return false
	bag.add_item(id)
	_put_used(id, durability, left)
	revision += 1
	return true


## 只允许取出行囊散件。返回取出那件的耐久，负值表示库存不足。
func take_loose(id: String) -> int:
	if not table.has_item(id) or not bag.remove_item(id):
		return -1
	revision += 1
	return _take_used(id)


## 丢弃时必须取中选的那件。穿戴件不能先混入同名散件再按磨损排序。
func take_piece(id: String, on_body: bool) -> Dictionary:
	if not table.has_item(id):
		return {}
	var left := arrow_count(id, on_body) if Profile.kind(id) == "arrows" else FULL
	if not on_body:
		var loose := take_loose(id)
		return {} if loose < 0 else {"id": id, "dur": loose, "left": left}
	var dest := equipped_slot(id)
	if dest == "":
		return {}
	var dur := condition(id)
	if not bag.unequip_from(hero, dest, table):
		return {}
	bag.remove_item(id)
	_worn_ammo.erase(id)
	if dest in SLOTS:
		_match_slots("")
	revision += 1
	return {"id": id, "dur": dur, "left": left}


func _put_used(id: String, durability: int, left := FULL) -> void:
	var used: Array = _used.get(id, [])
	var index := used.bsearch(durability)
	if Profile.kind(id) == "arrows":
		while index < _loose_ammo.get(id, []).size() and loose_condition(id, index) == durability \
				and remaining(_loose_ammo, id, index) < left:
			index += 1
		insert_ammo(_loose_ammo, id, index, left)
	if durability < 100:
		if not _used.has(id):
			_used[id] = []
		_used[id].insert(index, durability)


func _take_used(id: String) -> int:
	pop_ammo(_loose_ammo, id)
	if not _used.has(id):
		return 100
	var dur := int(_used[id].pop_front())
	if _used[id].is_empty():
		_used.erase(id)
	return dur


func loose_condition(id: String, index: int) -> int:
	var pieces: Array = _used.get(id,[])
	return int(pieces[index]) if index >= 0 and index < pieces.size() else 100


func condition(id: String, on_body := true) -> int:
	if on_body and worn(id):
		return table.durability(hero, equipped_slot(id))
	return int(_used[id][0]) if _used.has(id) else 100


func put_on(id: String, requested := "") -> bool:
	var dest := destination(id) if requested == "" else requested
	if dest == "" or worn(id) or not bag.can_equip("player", dest, id):
		return false
	var previous: String = hero.equip.get(dest, "")
	var old := condition(previous) if previous != "" else 100
	if not bag.equip_to(hero, dest, id, table):
		return false
	_put_used(previous, old, _worn_ammo.get(previous, FULL))
	_worn_ammo.erase(previous)
	var left := remaining(_loose_ammo, id)
	if left < FULL:
		_worn_ammo[id] = left
	hero.equip._dur[id] = _take_used(id)
	if dest in SLOTS:
		_match_slots(id)
	revision += 1
	return true


func remove(id: String) -> bool:
	var dest := equipped_slot(id)
	if dest == "":
		return false
	var dur := condition(id)
	if not bag.unequip_from(hero, dest, table):
		return false
	_put_used(id, dur, _worn_ammo.get(id, FULL))
	_worn_ammo.erase(id)
	if dest in SLOTS:
		_match_slots("")
	revision += 1
	return true


func price(id: String) -> int:
	return int(table.get_item(id).get("price", 0))


func buy(id: String) -> bool:
	var amount := price(id)
	if amount <= 0 or amount > _money.gold or not add(id):
		return false
	_money.gold -= amount
	return true


func resale(id: String, trade: int, index := 0) -> int:
	var full := table.sell_price(id, clampi(trade, 0, 10)) if table.has_item(id) else 0
	if full > 0 and Profile.kind(id) == "arrows":
		return maxi(1, floori(full * float(remaining(_loose_ammo, id, index)) / FULL))
	return full


func sell(id: String, trade: int) -> bool:
	var income := resale(id, trade)
	if income <= 0 or _money.gold > Armies.MAX_EXACT - income or not bag.remove_item(id):
		return false
	_take_used(id)
	_money.gold += income
	revision += 1
	return true


func repair_price(id: String) -> int:
	if not worn(id) and bag.count(id) == 0:
		return 0
	var points := LIMIT - condition(id)
	return _money.repair_cost(id, points) if points > 0 else 0


func repair(id: String) -> bool:
	var bill := repair_price(id)
	if bill <= 0 or bill > _money.gold:
		return false
	if worn(id):
		hero.equip._dur[id] = LIMIT
	else:
		var left := remaining(_loose_ammo, id)
		_take_used(id)
		_put_used(id, LIMIT, left)
	_money.gold -= bill
	revision += 1
	return true


func damage_worn(hits: int) -> void:
	if hits > 0:
		table.durability_tick(hero, mini(3, hits) * bag.equipped_by("player").size())
		revision += 1


func weight() -> float:
	var total := _money.wallet_weight() + table.total_weight(hero)
	for id in bag.stock:
		total += float(table.get_item(id).weight) * int(bag.stock[id])
	return total


func protection() -> float:
	var parts: Dictionary = table.modifiers(hero).armor
	return 0.2 * parts.head + 0.6 * parts.body + 0.2 * parts.leg


func incoming() -> float:
	return 100.0 / (100.0 + protection())


func outgoing() -> float:
	var held := table.get_item(_main)
	if held.is_empty() or drawn != style():
		return 1.0
	var value := float(held.tier) * 0.08
	return Profile.power(_main) * (1.0 + value * (0.5 if condition(held.id) == 0 else 1.0))


func movement() -> float:
	return table.check_strength(hero).move_mult


static func empty_snapshot() -> Dictionary:
	return {"v": VERSION, "stock": {}, "equipped": {}, "dur": {}, "used": {}, "main": "",
			"shield": "", "arrows": "", "stowed": true, "off_mode": false, "quiver": "waist"}


func snapshot() -> Dictionary:
	var data := {"v": VERSION, "stock": bag.stock.duplicate(), "equipped": bag.equipped_by("player"),
			"dur": hero.equip._dur.duplicate(), "used": _used.duplicate(true), "main": _main,
			"shield": _shield, "arrows": _arrows, "stowed": _stowed, "off_mode": _off_mode, "quiver": quiver}
	if not _loose_ammo.is_empty():
		data["loose_ammo"] = _loose_ammo.duplicate(true)
	if not _worn_ammo.is_empty():
		data["worn_ammo"] = _worn_ammo.duplicate()
	return data


func _selection(data: Dictionary, by_slot: Dictionary) -> Dictionary:
	var mains := []
	var shields := []
	var arrows := []
	for key in SLOTS:
		if not by_slot.has(key):
			continue
		var id: String = by_slot[key]
		match Profile.kind(id):
			"shield": shields.append(id)
			"arrows": arrows.append(id)
			_: mains.append(id)
	if data.v == 1:
		# 老版本的备用双手剑没有库存记录。只保留有实物的装备，不给旧档补发。
		var old: String = by_slot.get("武1", "")
		var valid := ["back"]
		if old != "":
			valid.append(Profile.kind(old))
		var last: Variant = data.get("last_drawn", "back")
		var hand: Variant = data.get("drawn", "back")
		if last not in valid or hand not in [last, "empty"] or not data.get("use_shield", true) is bool \
				or data.get("quiver", "waist") not in ["waist","back"]:
			return {}
		return {"main": old, "shield": shields[0] if not shields.is_empty() and data.get("use_shield", true) else "",
				"arrows": arrows[0] if not arrows.is_empty() else "", "quiver": data.get("quiver", "waist"),
				"stowed": old == "" or hand != Profile.kind(old)}
	if not data.get("stowed") is bool or data.get("quiver") not in ["waist","back"]:
		return {}
	if not data.get("off_mode", false) is bool or (data.get("off_mode", false) and not data.stowed):
		return {}
	if data.get("main") not in ([""] if mains.is_empty() else mains) or (mains.is_empty() and not data.stowed):
		return {}
	if data.get("shield") not in shields + [""] or data.get("arrows") not in ([""] if arrows.is_empty() else arrows):
		return {}
	return data


func restore(data: Variant) -> bool:
	if not data is Dictionary or (data.get("v") != 1 and data.get("v") != 2 and data.get("v") != VERSION):
		return false
	for key in ["stock", "equipped", "dur", "used"]:
		if not data.get(key) is Dictionary:
			return false
	var stock := {}
	var used := {}
	var by_slot := {}
	var dur := {}
	for id in data.stock:
		if not id is String or not table.has_item(id) or not Armies._whole(data.stock[id]) or data.stock[id] > 10000000:
			return false
		stock[id] = int(data.stock[id])
	for id in data.used:
		var entries: Variant = data.used[id]
		if not stock.has(id) or not entries is Array or entries.size() > stock[id] or entries.is_empty():
			return false
		used[id] = []
		for value in entries:
			if not Armies._whole(value, 0) or value >= 100:
				return false
			used[id].append(int(value))
		used[id].sort()
	for key in data.equipped:
		var id: Variant = data.equipped[key]
		if key not in Equip.SLOTS or not id is String or id in dur or not table.has_item(id) \
				or not Armies._whole(data.dur.get(id), 0) or data.dur[id] > 100:
			return false
		if key in SLOTS:
			if table.get_item(id).kind != "weapon" or (data.v == 1 and key != slot(id)):
				return false
		elif key != slot(id):
			return false
		dur[id] = int(data.dur[id])
		by_slot[key] = id
	if dur.size() != data.dur.size():
		return false
	var loose: Variant = data.get("loose_ammo", {})
	var wearing: Variant = data.get("worn_ammo", {})
	if not valid_ammo(loose, stock) or not wearing is Dictionary:
		return false
	for id in loose:
		for i in used.get(id, []).size():
			if int(data.used[id][i]) != used[id][i]:
				return false
	for id in wearing:
		if not dur.has(id) or Profile.kind(id) != "arrows" or not Armies._whole(wearing[id]) or wearing[id] >= FULL:
			return false
	# v1/v2 披膊原属整甲。只改通过校验的局部副本，散件与穿戴件保留各自磨损。
	if data.v != VERSION:
		if by_slot.has("肩"):
			return false
		for coat: String in OLD_SETS:
			var guard: String = OLD_SETS[coat]
			if stock.has(guard):
				return false
			if stock.has(coat):
				stock[guard] = stock[coat]
				if used.has(coat):
					used[guard] = used[coat].duplicate()
			if by_slot.get("身") == coat:
				by_slot["肩"] = guard
				dur[guard] = dur[coat]
	var selected := _selection(data, by_slot)
	if selected.is_empty():
		return false
	_main = selected.main
	_shield = selected.shield
	_arrows = selected.arrows
	_stowed = selected.stowed
	_off_mode = selected.get("off_mode", false)
	quiver = selected.quiver
	_used = used
	_worn_ammo = wearing.duplicate()
	_loose_ammo = loose.duplicate(true)
	for id in _worn_ammo:
		_worn_ammo[id] = int(_worn_ammo[id])
	for id in _loose_ammo:
		_loose_ammo[id] = _loose_ammo[id].map(func(n): return int(n))
	bag.stock = stock
	bag.equipped = {"player": by_slot} if not by_slot.is_empty() else {}
	hero.equip = by_slot.duplicate()
	hero.equip["_dur"] = dur
	revision += 1
	return true
