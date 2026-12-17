extends RefCounted
## 玩家部队的车队。按车号存放散件，空车不分配货单。军粮另计种类，不占物品格。
const Gear := preload("res://scripts/world/world_gear.gd")
const March := preload("res://scripts/world/march.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const CAPACITY := March.CART_CAPACITY
const LIMIT := CAPACITY * March.OVERLOAD_HARD
const MAX_CARTS := 1000000
var count := 0
var provisions: Array = []
var _goods := {}  # 车号 -> 模板编号 -> 逐件耐久，低耐久先取
var _ammo := {} # 与同车同款散件一起排序，旧档缺省满袋。
var _loads := {}  # 只由货单计算，禁止从存档读入重量


func has_cart(number: int) -> bool:
	return number > 0 and number <= count


func load_of(number: int) -> float:
	return float(_loads.get(number, 0.0)) if has_cart(number) else 0.0


func weight() -> float:
	var total := 0.0
	for n: float in _loads.values():
		total += n
	return total


func heaviest() -> float:
	var maximum := 0.0
	for n: float in _loads.values():
		maximum = maxf(maximum, n)
	return maximum


func quantity(number: int, id: String) -> int:
	return _goods.get(number, {}).get(id, []).size() if has_cart(number) else 0


func condition(number: int, id: String) -> int:
	return int(_goods[number][id][0]) if quantity(number, id) > 0 else -1


func move_item(gear: Gear, number: int, id: String, put: bool, load_limit: float) -> String:
	if not has_cart(number):
		return "队中没有这辆马车"
	if not gear.table.has_item(id):
		return "没有这件物品"
	var mass := float(gear.table.get_item(id).weight)
	if put:
		if gear.bag.count(id) <= 0:
			return "请先卸下身上的装备" if gear.worn(id) else "行囊中没有这件物品"
		if load_of(number) + mass > LIMIT + 0.000001:
			return "这辆马车已装不下，可换一辆车"
		var arrows := gear.arrow_count(id, false)
		var dur := gear.take_loose(id)
		if dur < 0:
			return "行囊中已无此物"
		if not _goods.has(number):
			_goods[number] = {}
		var stack: Array = _goods[number].get(id, [])
		var index := stack.bsearch(dur)
		if arrows > 0:
			var book: Dictionary = _ammo.get(number, {})
			while index < stack.size() and stack[index] == dur and Gear.remaining(book, id, index) < arrows:
				index += 1
			Gear.insert_ammo(book, id, index, arrows)
			if not book.is_empty():
				_ammo[number] = book
		stack.insert(index, dur)
		_goods[number][id] = stack
		_loads[number] = snappedf(load_of(number) + mass, 0.000001)
	else:
		if quantity(number, id) == 0:
			return "车上没有这件物品"
		if gear.weight() + mass > load_limit + 0.000001:
			return "随身行囊已装不下"
		if not gear.add(id, condition(number, id), arrow_count(number, id)):
			return "无法取回物品"
		var stack: Array = _goods[number][id]
		stack.pop_front()
		if _ammo.has(number):
			Gear.pop_ammo(_ammo[number], id)
			if _ammo[number].is_empty():
				_ammo.erase(number)
		if stack.is_empty():
			_goods[number].erase(id)
		if _goods[number].is_empty():
			_goods.erase(number)
			_loads.erase(number)
		else:
			_loads[number] = snappedf(load_of(number) - mass, 0.000001)
	return ""


func arrow_count(number: int, id: String) -> int:
	return Gear.remaining(_ammo.get(number, {}), id)


func ammo_manifest() -> Dictionary:
	var saved := {}
	for number: int in _ammo:
		saved[str(number)] = _ammo[number].duplicate(true)
	return saved


func manifest() -> Dictionary:
	var saved := {}
	for number: int in _goods:
		saved[str(number)] = _goods[number].duplicate(true)
	return saved


## 旧版只保存车数与粮种。迁移时全部散件仍归原有行囊，绝不复制。
func restore(data: Dictionary, gear: Gear, food_ids: Array) -> bool:
	var total: Variant = data.get("carts")
	if not Armies._whole(total, 0) or total > MAX_CARTS or not data.get("food") is Array:
		return false
	var stock: Variant = data.get("cargo", {} if data.get("v") == 1 else null)
	if not stock is Dictionary or stock.size() > total or (data.get("v") == 1 and not stock.is_empty()):
		return false
	var food := []
	for id in data.food:
		if total == 0 or id not in food_ids or id in food:
			return false
		food.append(id)
	var gear_data: Variant = data.get("gear")
	var split_sets: bool = gear_data is Dictionary and (gear_data.get("v") == 1 or gear_data.get("v") == 2)
	var goods := {}
	var loads := {}
	for key in stock:
		if not key is String or not key.is_valid_int() or str(key.to_int()) != key:
			return false
		var number := int(key)
		if number < 1 or number > total or not stock[key] is Dictionary or stock[key].is_empty():
			return false
		var items := {}
		var mass := 0.0
		for id in stock[key]:
			var pieces: Variant = stock[key][id]
			if not id is String or not gear.table.has_item(id) or not pieces is Array or pieces.is_empty():
				return false
			mass += float(gear.table.get_item(id).weight) * pieces.size()
			if mass > LIMIT + 0.000001:
				return false
			var sorted := []
			for dur in pieces:
				if not Armies._whole(dur, 0) or dur > 100:
					return false
				sorted.append(int(dur))
			sorted.sort()
			items[id] = sorted
			if split_sets and Gear.OLD_SETS.has(id):
				var guard: String = Gear.OLD_SETS[id]
				if stock[key].has(guard):
					return false
				items[guard] = sorted.duplicate()
				mass += float(gear.table.get_item(guard).weight) * pieces.size()
				if mass > LIMIT + .000001:
					return false
		loads[number] = snappedf(mass, 0.000001)
		goods[number] = items
	var extra: Variant = data.get("cargo_ammo", {})
	if not extra is Dictionary:
		return false
	var ammo := {}
	for key in extra:
		if not stock.has(key) or not extra[key] is Dictionary or extra[key].is_empty():
			return false
		var counts := {}
		for id in stock[key]:
			counts[id] = stock[key][id].size()
		if not Gear.valid_ammo(extra[key], counts):
			return false
		for id in extra[key]:
			for i in stock[key][id].size():
				if int(stock[key][id][i]) != goods[int(key)][id][i]:
					return false
		ammo[int(key)] = {}
		for id in extra[key]:
			ammo[int(key)][id] = extra[key][id].map(func(n): return int(n))
	_ammo = ammo
	count = int(total)
	provisions = food
	_goods = goods
	_loads = loads
	return true
