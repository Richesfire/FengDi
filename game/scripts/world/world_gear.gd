extends RefCounted
## 行囊按模板堆叠，穿戴件独占格位。开封的箭袋与标枪袋按携行格保存余量。
const Equip := preload("res://scripts/items/equipment.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const Money := preload("res://scripts/items/economy.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const LABELS := {"武1": "主手", "武2": "副手", "头": "头部", "身": "身甲", "肩": "肩甲", "腿": "足部", "手": "护臂", "内衬": "内衬", "马甲": "马甲", "杂": "杂物"}
const VERSION := 6
const WAR := "war"
const CIVIL := "civil"
const OUTFITS := {WAR:"战时",CIVIL:"平民"}
var active_set := WAR
var _reserve := empty_snapshot()
const OLD_SETS := {"qin_body_t4":"qin_shoulder_t4", "qin_body_t5":"qin_shoulder_t5", "qin_body_t6":"qin_shoulder_t6"}
const Profile := preload("res://action/scripts/carry_profile.gd")
const SLOTS := Equip.WEAPON_SLOTS
var table := Equip.new()
var bag := Inventory.new()
var hero := {"id": "player", "strength": 5, "equip": {}}
var _money: Money
const FULL := 30 # 早期无弹药物品的存档占位值。实际每袋支数由物品表指定。
var _worn_ammo := {}  # 携行格 → 余量。允许同款标枪分袋佩挂。
var _loose_ammo := {} # 同类弹药先取余量少的，完整箭袋只记数量。
var ids: Array = []
var revision := 0
# 四个携行格记录实物，切换只改变选中的编号。收起时仍保留原来的剑和盾。
var _main := ""
var _shield := ""
var _arrows := ""
var _stowed := true
# 收纳和副手换下主手是两种状态。后者保留主手游标，再收盾也不倒退。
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


func display_name(id: String) -> String:
	var title := str(table.get_item(id).get("name", ""))
	return title + "袋" if Profile.kind(id) == "throw" and not title.ends_with("袋") else title


func effect_text(id: String) -> String:
	return str(table.get_item(id).get("description", "")) if slot(id) == "杂" else Profile.description(id)


func detail_text(id: String) -> String:
	var row := table.get_item(id)
	var note := str(row.get("description", ""))
	var caption := Profile.description(id) if row.get("kind") == "weapon" else display_name(id)
	return caption if note == "" else caption + "\n" + note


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
		if id not in result and (Profile.primary(id) if kind == "main" else Profile.kind(id) == kind):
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
	if category == "杂":
		return ""
	if category not in SLOTS:
		return category
	if worn(id) and Profile.kind(id) != "throw":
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
	if row.kind in ["armor", "misc"]:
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


static func full(id: String) -> int:
	var size := Profile.capacity(id)
	return size if size > 0 else FULL


func slot_count(key: String) -> int:
	var id: String = hero.equip.get(key, "")
	return int(_worn_ammo.get(key, Profile.capacity(id)))


func arrow_count(id: String, on_body := true, index := 0) -> int:
	if Profile.capacity(id) == 0:
		return 0
	if on_body:
		return slot_count(equipped_slot(id))
	if index < 0 or index >= bag.count(id):
		return 0
	return remaining(_loose_ammo, id, index)


## 同款标枪先用靠前的一格。手中这一支仍算在当前袋里，真正离手才销账。
func throw_bags(garments := {}, preview_slot := "", preview_left := -1) -> Array:
	var out := []
	for key in SLOTS:
		var id: String = (hero.equip if garments.is_empty() else garments).get(key, "")
		if Profile.kind(id) == "throw":
			var left := slot_count(key) if hero.equip.get(key)==id else full(id)
			out.append({"id":id, "slot":key, "left":preview_left if key==preview_slot and preview_left>0 else left})
	return out


func ready_count() -> int:
	if drawn in ["bow", "crossbow"]:
		return arrow_count(_arrows)
	return equipped_units(_main) if drawn=="throw" else 0


## 同款已装备弹药共用一个战斗计数。行囊、辎重和不同型号不汇入此数。
func equipped_units(id: String) -> int:
	var count := 0
	for key in SLOTS:
		if hero.equip.get(key) == id:
			count += slot_count(key)
	return count


func ammo_caption(id: String, key: String) -> String:
	var count := rack().count(id)
	if count>1 and Profile.kind(id)=="throw":
		return "%d 袋合计  %d / %d 支" % [count,equipped_units(id),count*Profile.capacity(id)]
	return "余量  %d / %d 支" % [slot_count(key),Profile.capacity(id)]


func shot_receipt() -> Dictionary:
	return {"rack":rack(), "arrows":_arrows, "bags":throw_bags(), "main":_main if not _stowed else ""}


func loose_arrows(id: String) -> int:
	return units(_loose_ammo, id, bag.count(id))


static func units(book: Dictionary, id: String, count: int) -> int:
	var capacity := Profile.capacity(id)
	var total := count * capacity
	for left: int in book.get(id, []):
		total -= capacity - left
	return total


static func remaining(book: Dictionary, id: String, index := 0) -> int:
	var rows: Array = book.get(id, [])
	return int(rows[index]) if index >= 0 and index < rows.size() else full(id)


static func insert_ammo(book: Dictionary, id: String, left: int) -> void:
	if left == full(id):
		return
	var rows: Array = book.get(id, [])
	rows.insert(rows.bsearch(left), left)
	book[id] = rows


static func pop_ammo(book: Dictionary, id: String) -> int:
	if not book.has(id):
		return full(id)
	var left := int(book[id].pop_front())
	if book[id].is_empty():
		book.erase(id)
	return left


## 保存当时的袋容量。改过表再读档时按原来的总支数重装，防止凭空补发。
static func capacities(stock: Dictionary, worn_items := {}) -> Dictionary:
	var caps := {}
	for id: String in stock.keys() + worn_items.values():
		var size := Profile.capacity(id)
		if size > 0:
			caps[id] = size
	return caps


static func old_capacity(id: String, legacy: bool, caps: Dictionary) -> int:
	if legacy:
		return 1 if Profile.kind(id) == "throw" else FULL
	return int(caps.get(id, full(id)))


static func valid_sizes(caps: Variant) -> bool:
	if not caps is Dictionary:
		return false
	for id in caps:
		if not id is String or Profile.capacity(id) == 0 or not Armies._whole(caps[id]) or caps[id] > 999:
			return false
	return true


static func pack_units(stock: Dictionary, book: Dictionary, id: String, amount: int) -> void:
	var capacity := Profile.capacity(id)
	var rest := amount % capacity
	stock[id] = int(stock.get(id, 0)) + amount / capacity + int(rest != 0)
	if rest > 0:
		insert_ammo(book, id, rest)


## 旧散装标枪一件只值一支。按库存和车厢分别转换，不遍历成千上万件满袋物品。
static func restore_ammo(source: Variant, stock: Dictionary, result: Dictionary, legacy: bool, caps: Dictionary) -> bool:
	if not source is Dictionary:
		return false
	for id in source:
		if not stock.has(id) or Profile.capacity(id) <= 0 or (legacy and Profile.kind(id) == "throw") \
				or not source[id] is Array or source[id].is_empty() or source[id].size() > stock[id]:
			return false
	for id: String in stock.keys():
		var size := Profile.capacity(id)
		if size == 0:
			continue
		var old := old_capacity(id, legacy, caps)
		var total := int(stock[id]) * old
		var rows := []
		for left in source.get(id, []):
			if not Armies._whole(left) or left > old:
				return false
			total -= old - int(left)
			if left < old:
				rows.append(int(left))
		if old != size:
			stock.erase(id)
			pack_units(stock, result, id, total)
		elif not rows.is_empty():
			rows.sort()
			result[id] = rows
	return true


func consume_ranged(main: String, ammo: String) -> bool:
	if main != _main or drawn not in ["bow", "crossbow", "throw"] or not worn(main):
		return false
	if drawn != "throw" and (ammo == "" or ammo != _arrows):
		return false
	var spent := main if drawn == "throw" else ammo
	var key := equipped_slot(spent)
	var left := slot_count(key)
	if left <= 0:
		return false
	if left > 1:
		_worn_ammo[key] = left - 1
	else:
		if not bag.unequip_from(hero, key, table):
			return false
		bag.remove_item(spent)
		_worn_ammo.erase(key)
		if spent == main and not worn(main):
			_stowed = true
			_off_mode = false
		_match_slots("")
	revision += 1
	return true


func add(id: String, left := -1) -> bool:
	if not table.has_item(id):
		return false
	if left == -1:
		left = full(id)
	if left != full(id) and (left < 1 or left >= Profile.capacity(id)):
		return false
	bag.add_item(id)
	insert_ammo(_loose_ammo, id, left)
	revision += 1
	return true


func take_loose(id: String) -> bool:
	if not table.has_item(id) or not bag.remove_item(id):
		return false
	pop_ammo(_loose_ammo, id)
	revision += 1
	return true


## 两袋即便同款也要从指定格取，不能误卖或误丢另一袋。
func take_piece(id: String, on_body: bool, requested := "") -> Dictionary:
	if not table.has_item(id):
		return {}
	if not on_body:
		var next := remaining(_loose_ammo, id)
		return {"id":id, "left":next} if take_loose(id) else {}
	var dest := equipped_slot(id) if requested == "" else requested
	var left := int(_worn_ammo.get(dest, full(id)))
	var held := dest == equipped_slot(_main)
	if dest == "" or hero.equip.get(dest) != id or not bag.unequip_from(hero, dest, table):
		return {}
	bag.remove_item(id)
	_worn_ammo.erase(dest)
	if held and not _stowed:
		_off_mode = shield_ready()
		_stowed = true
	elif id == _shield:
		_off_mode = false
	if dest in SLOTS:
		_match_slots("")
	revision += 1
	return {"id": id, "left": left}


func can_swap_quiver(id: String, dest: String) -> bool:
	return Profile.capacity(id) > 0 and dest in SLOTS and hero.equip.get(dest) == id \
			and bag.count(id) > 0 and slot_count(dest) != arrow_count(id, false)


func can_wear(id: String, dest: String) -> bool:
	if dest.is_empty() or not table.can_equip(hero, dest, id):
		return false
	if hero.equip.get(dest) == id:
		return can_swap_quiver(id, dest)
	return (not worn(id) or Profile.kind(id) == "throw") and bag.count(id) > 0


func put_on(id: String, requested := "") -> bool:
	var dest := destination(id) if requested == "" else requested
	if not can_wear(id, dest):
		return false
	var previous: String = hero.equip.get(dest, "")
	var old_left := int(_worn_ammo.get(dest, full(previous)))
	if previous != id and not bag.equip_to(hero, dest, id, table):
		return false
	var left := pop_ammo(_loose_ammo, id)
	if previous != "":
		insert_ammo(_loose_ammo, previous, old_left)
	_worn_ammo.erase(dest)
	if left < full(id):
		_worn_ammo[dest] = left
	if dest in SLOTS:
		_match_slots(id)
	revision += 1
	return true


func remove(id: String, requested := "") -> bool:
	var dest := equipped_slot(id) if requested == "" else requested
	if dest == "" or hero.equip.get(dest) != id or not bag.unequip_from(hero, dest, table):
		return false
	insert_ammo(_loose_ammo, id, _worn_ammo.get(dest, full(id)))
	_worn_ammo.erase(dest)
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
	return resale_piece(id, trade, remaining(_loose_ammo, id, index))


func resale_piece(id: String, trade: int, left: int) -> int:
	var full := table.sell_price(id, clampi(trade, 0, 10)) if table.has_item(id) else 0
	if full > 0 and Profile.capacity(id) > 0:
		return maxi(1, floori(full * float(left) / Profile.capacity(id)))
	return full


func sell(id: String, trade: int) -> bool:
	var income := resale(id, trade)
	if income <= 0 or _money.gold > Armies.MAX_EXACT - income or not take_loose(id):
		return false
	_money.gold += income
	return true


func piece_weight(id: String, left := -1) -> float:
	var mass := float(table.get_item(id).weight)
	if left >= 0 and Profile.kind(id) == "throw":
		mass *= float(left) / full(id)
	return mass


func stock_weight(stock: Dictionary, part: Dictionary) -> float:
	var total := 0.0
	for id: String in stock:
		var n := int(stock[id])
		total += piece_weight(id, units(part, id, n)) if Profile.kind(id) == "throw" else piece_weight(id) * n
	return total


func weight() -> float:
	var total := (_money.wallet_weight() if _money else 0.0) + table.total_weight(hero) + stock_weight(bag.stock, _loose_ammo)
	for key: String in _worn_ammo:
		var id: String = hero.equip[key]
		total += piece_weight(id, _worn_ammo[key]) - piece_weight(id)
	return total


func barding() -> Dictionary:
	var id: String = hero.equip.get(Equip.MOUNT_SLOT, "")
	return table.get_item(id) if id != "" else {}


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
	return Profile.power(_main) * (1.0 + value)


func movement() -> float:
	return table.check_strength(hero).move_mult


static func empty_snapshot() -> Dictionary:
	return {"v": VERSION, "stock": {}, "equipped": {}, "main": "",
			"shield": "", "arrows": "", "stowed": true, "off_mode": false, "quiver": "waist"}


func snapshot() -> Dictionary:
	var data := {"v": VERSION, "stock": bag.stock.duplicate(), "equipped": bag.equipped_by("player"),
			"main": _main, "shield": _shield, "arrows": _arrows, "stowed": _stowed, "off_mode": _off_mode, "quiver": quiver}
	data["side"] = active_set
	data["other"] = _reserve.duplicate(true)
	var caps := capacities(data.stock, data.equipped)
	if not caps.is_empty():
		data["ammo_sizes"] = caps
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
				or data.get("quiver", "waist") not in ["waist","rear","back"]:
			return {}
		return {"main": old, "shield": shields[0] if not shields.is_empty() and data.get("use_shield", true) else "",
				"arrows": arrows[0] if not arrows.is_empty() else "", "quiver": data.get("quiver", "waist"),
				"stowed": old == "" or hand != Profile.kind(old)}
	if not data.get("stowed") is bool or data.get("quiver") not in ["waist","rear","back"]:
		return {}
	if not data.get("off_mode", false) is bool or (data.get("off_mode", false) and not data.stowed):
		return {}
	if data.get("main") not in ([""] if mains.is_empty() else mains) or (mains.is_empty() and not data.stowed):
		return {}
	if data.get("shield") not in shields + [""] or data.get("arrows") not in ([""] if arrows.is_empty() else arrows):
		return {}
	return data


## 两套人装各占实物。只有行囊和当前坐骑的马甲不随换装移动。
func _outfit() -> Dictionary:
	var data := empty_snapshot()
	data.equipped = bag.equipped_by("player")
	data.equipped.erase(Equip.MOUNT_SLOT)
	data.main = _main
	data.shield = _shield
	data.arrows = _arrows
	data.stowed = _stowed
	data.off_mode = _off_mode
	data.quiver = quiver
	var sizes := capacities({},data.equipped)
	if not sizes.is_empty():
		data.ammo_sizes = sizes
	if not _worn_ammo.is_empty():
		data.worn_ammo = _worn_ammo.duplicate()
	return data


func _apply_outfit(data: Dictionary) -> void:
	var mounted: String = hero.equip.get(Equip.MOUNT_SLOT,"")
	var slots: Dictionary = data.equipped.duplicate()
	if mounted != "":
		slots[Equip.MOUNT_SLOT] = mounted
	if slots.is_empty():
		bag.equipped.erase("player")
	else:
		bag.equipped["player"] = slots
	hero.equip = slots.duplicate()
	_main = data.main
	_shield = data.shield
	_arrows = data.arrows
	_stowed = data.stowed
	_off_mode = data.get("off_mode",false)
	quiver = data.quiver
	_worn_ammo = data.get("worn_ammo",{}).duplicate()


func change_outfit(to: String) -> bool:
	if to not in OUTFITS:
		return false
	if to != active_set:
		var previous := _outfit()
		_apply_outfit(_reserve)
		_reserve = previous
		active_set = to
		revision += 1
	return true


func issue_civilian(tunic: String) -> bool:
	if active_set != WAR or slot(tunic)!="身" or not _reserve.equipped.is_empty():
		return false
	_reserve.equipped["身"] = tunic
	revision += 1
	return true


## 试穿与查看备用装束均在副本进行，不会卸下正在战斗的人物实装。
func view_outfit(which: String):
	if which == active_set or which not in OUTFITS:
		return self
	var copy = get_script().new()
	copy.table = table
	copy.ids = ids
	copy.hero.strength = hero.strength
	copy._money = _money
	copy.restore(snapshot())
	copy.change_outfit(which)
	return copy


func snapshot_for(which: String) -> Dictionary:
	var result := snapshot()
	if active_set == which:
		return result
	var alternate := _reserve.duplicate(true)
	alternate.other = _outfit()
	alternate.side = which
	if hero.equip.get(Equip.MOUNT_SLOT,"") != "":
		alternate.equipped[Equip.MOUNT_SLOT] = hero.equip[Equip.MOUNT_SLOT]
	alternate.stock = result.stock
	if result.has("loose_ammo"):
		alternate.loose_ammo = result.loose_ammo
	var sizes := capacities(result.stock,alternate.equipped)
	if not sizes.is_empty():
		alternate.ammo_sizes = sizes
	return alternate


func restore(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var which: Variant = data.get("side",WAR)
	var other: Variant = data.get("other",empty_snapshot())
	if data.get("v") != VERSION:
		which = WAR
		other = empty_snapshot()
	if which not in OUTFITS or not other is Dictionary or other.get("v")!=VERSION \
			or not other.get("equipped") is Dictionary or other.equipped.has(Equip.MOUNT_SLOT) \
			or other.get("stock")!={} or other.get("loose_ammo",{})!={} or other.has("other") or other.has("side"):
		return false
	# 两边都验证完再替换。改小每袋容量后，备用装多出的支数也要归入行囊。
	var checked = get_script().new()
	checked.table = table
	if not checked._restore_single(other) or not _restore_single(data):
		return false
	active_set = which
	_reserve = checked._outfit()
	for id: String in checked.bag.stock:
		var extra := units(checked._loose_ammo,id,checked.bag.count(id))
		pack_units(bag.stock,_loose_ammo,id,extra)
	return true


func _restore_single(data: Variant) -> bool:
	if not data is Dictionary or not Armies._whole(data.get("v")) or data.v > VERSION:
		return false
	if not data.get("stock") is Dictionary or not data.get("equipped") is Dictionary:
		return false
	var stock := {}
	var by_slot := {}
	for id in data.stock:
		if not id is String or not table.has_item(id) or not Armies._whole(data.stock[id]) or data.stock[id] > 10000000:
			return false
		stock[id] = int(data.stock[id])
	for key in data.equipped:
		var id: Variant = data.equipped[key]
		if key not in Equip.SLOTS or not id is String or not table.has_item(id) \
				or (id in by_slot.values() and (data.v < 5 or Profile.kind(id) != "throw")):
			return false
		if key in SLOTS:
			if table.get_item(id).kind != "weapon" or (data.v == 1 and key != slot(id)):
				return false
		elif key != slot(id):
			return false
		by_slot[key] = id
	var legacy: bool = data.v < 5
	var caps: Variant = data.get("ammo_sizes", {})
	var wearing: Variant = data.get("worn_ammo", {})
	var partial := {}
	if not valid_sizes(caps) or not wearing is Dictionary \
			or not restore_ammo(data.get("loose_ammo", {}), stock, partial, legacy, caps):
		return false
	var used := {}
	for key in wearing:
		var dest: Variant = by_slot.find_key(key) if legacy else key
		if not by_slot.has(dest) or not Armies._whole(wearing[key]):
			return false
		var id: String = by_slot[dest]
		if Profile.capacity(id) == 0 or wearing[key] >= old_capacity(id, legacy, caps):
			return false
	for key in by_slot:
		var id: String = by_slot[key]
		if Profile.capacity(id) == 0:
			continue
		var left := int(wearing.get(id if legacy else key, old_capacity(id, legacy, caps)))
		if left < full(id):
			used[key] = left
		elif left > full(id):
			pack_units(stock, partial, id, left - full(id))
	# 仅 v1/v2 将披膊算在整甲内。v3 已分件，旧 dur 和 used 不再参与装备属性。
	if data.v <= 2:
		if by_slot.has("肩"):
			return false
		for coat: String in OLD_SETS:
			var guard: String = OLD_SETS[coat]
			if stock.has(guard):
				return false
			if stock.has(coat):
				stock[guard] = stock[coat]
			if by_slot.get("身") == coat:
				by_slot["肩"] = guard
	var selected := _selection(data, by_slot)
	if selected.is_empty():
		return false
	_main = selected.main
	_shield = selected.shield
	_arrows = selected.arrows
	_stowed = selected.stowed
	_off_mode = selected.get("off_mode", false)
	# 旧档把箭袋记为背挂。仅迁移挂位，保留已选箭种和各袋余量。
	quiver = "rear" if selected.quiver == "back" else selected.quiver
	_worn_ammo = used
	_loose_ammo = partial
	bag.stock = stock
	bag.equipped = {"player": by_slot} if not by_slot.is_empty() else {}
	hero.equip = by_slot.duplicate()
	revision += 1
	return true
