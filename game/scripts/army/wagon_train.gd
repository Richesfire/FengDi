extends RefCounted
## 车号只用于核验眼前的车。所有车共用库存和总载重，军粮另计种类。
const Gear := preload("res://scripts/world/world_gear.gd")
const March := preload("res://scripts/army/march.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const CAPACITY := March.CART_CAPACITY
const LIMIT := CAPACITY * March.OVERLOAD_HARD
const MAX_CARTS := 1000000
var count := 0
var provisions: Array = []
var _goods := {}
var _ammo := {}
var _weight := 0.0


func has_cart(number: int) -> bool:
	return number>0 and number<=count


func weight() -> float:
	return _weight


func capacity() -> float:
	return count*CAPACITY


func load_of(number: int) -> float:
	return _weight if has_cart(number) else 0.0


func quantity(number: int, id: String) -> int:
	return int(_goods.get(id,0)) if has_cart(number) else 0


func move_item(gear: Gear, number: int, id: String, put: bool, load_limit: float) -> String:
	if not has_cart(number):
		return "队中没有这辆马车"
	if not gear.table.has_item(id):
		return "没有这件物品"
	var left := gear.arrow_count(id,false) if put else arrow_count(number,id)
	var mass := gear.piece_weight(id,left)
	if put:
		if gear.bag.count(id)<=0:
			return "请先卸下身上的装备" if gear.worn(id) else "行囊中没有这件物品"
		if _weight+mass>LIMIT*count+0.000001:
			return "车队总载重已满"
		if not gear.take_loose(id):
			return "行囊中已无此物"
		_goods[id] = quantity(number,id)+1
		if left>0 and left<Gear.full(id):
			Gear.insert_ammo(_ammo,id,left)
		_weight = snappedf(_weight+mass,.000001)
	else:
		if quantity(number,id)==0:
			return "辎重里没有这件物品"
		if gear.weight()+mass>load_limit+.000001:
			return "随身行囊已装不下"
		if not gear.add(id,left):
			return "无法取回物品"
		_goods[id] -= 1
		Gear.pop_ammo(_ammo,id)
		if _goods[id]==0:
			_goods.erase(id)
		_weight = 0.0 if _goods.is_empty() else maxf(0.0,snappedf(_weight-mass,.000001))
	return ""


func arrow_count(number: int, id: String) -> int:
	return Gear.remaining(_ammo,id) if has_cart(number) else 0


func ammo_sizes() -> Dictionary:
	return Gear.capacities(_goods)


## 沿用旧档外壳，统一写一份，不按车辆数量复制货物。
func ammo_manifest() -> Dictionary:
	return {"1":_ammo.duplicate(true)} if not _ammo.is_empty() else {}


func manifest() -> Dictionary:
	return {"1":_goods.duplicate()} if not _goods.is_empty() else {}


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
	for key in stock:
		if not key is String or not key.is_valid_int() or str(key.to_int()) != key:
			return false
		var number := int(key)
		if number < 1 or number > total or not stock[key] is Dictionary or stock[key].is_empty():
			return false
		var items := {}
		for id in stock[key]:
			var pieces: Variant = stock[key][id]
			if not id is String or not gear.table.has_item(id):
				return false
			# 旧档每件写一个值，迁移只取数组长度。新货单每种物品只有一个正整数。
			if pieces is Array:
				if gear_data is Dictionary and gear_data.get("v") in [4,5,Gear.VERSION]:
					return false
				for value in pieces:
					if not Armies._whole(value, 0) or value > 100:
						return false
				pieces = pieces.size()
			if not Armies._whole(pieces) or pieces > 10000000:
				return false
			items[id] = int(pieces)
			if split_sets and Gear.OLD_SETS.has(id):
				var guard: String = Gear.OLD_SETS[id]
				if stock[key].has(guard):
					return false
				items[guard] = int(pieces)
		goods[number] = items
	var extra: Variant = data.get("cargo_ammo", {})
	var caps: Variant = data.get("cargo_sizes", {})
	if not extra is Dictionary or not Gear.valid_sizes(caps):
		return false
	for key in extra:
		if not stock.has(key) or not extra[key] is Dictionary or extra[key].is_empty():
			return false
	var legacy: bool = gear_data is Dictionary and gear_data.get("v") in [1,2,3,4]
	var pooled := {}
	var ammo := {}
	# 先逐车验证旧货单，再合并件数和逐袋余量。不能直接把两半袋变成一满袋。
	for number: int in goods:
		var partial := {}
		if not Gear.restore_ammo(extra.get(str(number),{}),goods[number],partial,legacy,caps):
			return false
		for id: String in goods[number]:
			pooled[id] = int(pooled.get(id,0))+goods[number][id]
			if pooled[id]>10_000_000:
				return false
		for id: String in partial:
			ammo.get_or_add(id,[]).append_array(partial[id])
	for list: Array in ammo.values():
		list.sort()
	var total_mass := gear.stock_weight(pooled,ammo)
	if total_mass>LIMIT*int(total)+.000001:
		return false
	_ammo = ammo
	count = int(total)
	provisions = food
	_goods = pooled
	_weight = snappedf(total_mass,.000001)
	return true
