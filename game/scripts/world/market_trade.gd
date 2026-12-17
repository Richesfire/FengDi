extends RefCounted
## 只存本次增减数量。预览、结算始终从同一套正式表重算，不把界面价格写回世界。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const STORES := {"market":"行装铺", "horses":"马贩", "produce":"菜市"}
const MAX_LINE := 999
var shop := ""
var city := ""
var lines := {}
var _game: Campaign
var _stamp: Array
var _closed := false


func _init(game: Campaign, place: String, store: String) -> void:
	_game = game
	city = place
	shop = store
	_stamp = _version()


func _version() -> Array:
	return [_game.revision, _game.gear.revision, _game.money.gold, _game.carts,
			_game.pack, _game.food.duplicate(), _game.effective("交易")]


func goods() -> Array:
	match shop:
		"horses": return ["cart", "pack"]
		"produce": return _game.money.food_ids()
		"market": return _game.gear.ids
	return []


func is_loose_item(id: String) -> bool:
	return _game.gear.table.has_item(id)


func title(id: String) -> String:
	match id:
		"cart": return "马车"
		"pack": return "驮具"
	return str(_game.gear.table.get_item(id).name) if is_loose_item(id) else _game.money.food_name(id)


func price(id: String, buying := true, index := 0) -> int:
	if not buying:
		return _game.gear.resale(id, _game.effective("交易"), index)
	match id:
		"cart": return Campaign.CART_PRICE
		"pack": return Campaign.PACK_PRICE
	return _game.gear.price(id) if is_loose_item(id) else _game.money.price_of(id)


func original(id: String) -> int:
	match id:
		"cart": return _game.carts
		"pack": return int(_game.pack)
	return _game.gear.bag.count(id) if is_loose_item(id) else int(id in _game.food)


func limit(id: String) -> int:
	if is_loose_item(id):
		return MAX_LINE if shop == "market" else 0
	return mini(MAX_LINE, Campaign.Train.MAX_CARTS - _game.carts) if id == "cart" else 1 - original(id)


func change(id: String, step: int) -> bool:
	if _closed or shop not in STORES or abs(step) != 1 or (id not in goods() and not is_loose_item(id)):
		return false
	var next := int(lines.get(id, 0)) + step
	if next > limit(id) or next < (-mini(original(id), MAX_LINE) if is_loose_item(id) else 0):
		return false
	if next == 0:
		lines.erase(id)
	else:
		lines[id] = next
	return true


func quote() -> Dictionary:
	var total := 0
	var weight := _game.gear.weight() - _game.money.wallet_weight()
	var units := 0
	var reason := ""
	var stock := goods()
	var buying_food := false
	for id in lines:
		var qty: Variant = lines[id]
		if shop not in STORES or not id is String or not qty is int or qty == 0 \
				or (qty > 0 and (id not in stock or qty > limit(id))) \
				or (qty < 0 and (not is_loose_item(id) or qty < -MAX_LINE or -qty > original(id))) \
				or price(id, qty > 0) <= 0:
			return {"ok":false, "net":0, "weight":_game.gear.weight(), "count":0, "message":"货品或数量已变，请重新选购"}
		if shop == "produce" and qty > 0:
			buying_food = true
		if qty < 0:
			for index in -int(qty):
				total += price(id, false, index)
		else:
			total -= price(id) * int(qty)
		units += absi(qty)
		if is_loose_item(id):
			weight += float(_game.gear.table.get_item(id).weight) * int(qty)
	var balance := _game.money.gold + total
	weight += _game.money.money_weight(maxi(balance, 0))
	if _closed or _version() != _stamp:
		reason = "货单已失效，请重新打开商铺"
	elif _game.active_battle or _game.rules.origin == "" or _game.region.place(city).is_empty():
		reason = "此时无法交易"
	elif buying_food and _game.carts == 0:
		reason = "请先向马贩购买马车，军粮由车队运送"
	elif balance < 0:
		reason = "还差 %d 钱" % -balance
	elif balance > Campaign.Armies.MAX_EXACT:
		reason = "钱袋已满"
	elif weight > maxf(_game.gear.weight(), (_game.personal_capacity() + (15 if lines.has("pack") else 0)) * Campaign.March.OVERLOAD_HARD) + 0.000001:
		reason = "交易后行囊超重，请减少购入或先售出散件"
	return {"ok":reason == "" and units > 0, "message":reason, "net":total, "weight":weight, "count":units}


func complete(actual_city: String) -> Dictionary:
	if actual_city != city or _closed:
		return {"ok":false, "message":"商铺已变，请重新打开"}
	var result := quote()
	if not result.ok:
		return result
	# 上面已核对所有数量、余额及最终负重。这里只可能因背包写入失败而回滚。
	var before := _game.gear.snapshot()
	var pieces := 0
	for id in lines:
		if not is_loose_item(id):
			continue
		var qty: int = lines[id]
		pieces += absi(qty)
		for i in absi(qty):
			if not (_game.gear.add(id) if qty > 0 else _game.gear.take_loose(id) >= 0):
				_game.gear.restore(before)
				return {"ok":false, "message":"行囊已变，本单未成交"}
	if shop == "horses":
		_game.train.count += int(lines.get("cart",0))
		_game.pack = _game.pack or lines.has("pack")
	elif shop == "produce":
		for id in lines:
			if not is_loose_item(id):
				_game.food.append(id)
	_game.money.gold += int(result.net)
	_closed = true
	_game.revision += 1
	if pieces > 0:
		_game.practice("交易", 0.5 * pieces)
	if shop == "produce" and result.count > pieces:
		_game.practice("后勤", 0.5 * (result.count - pieces))
	result.message = "交易完成　%+d 钱" % result.net
	if lines.has("cart"):
		result.message += "　马车在城外候命，靠近车身按 F 装卸"
	return result
