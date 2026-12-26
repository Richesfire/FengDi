extends RefCounted

const Keys := preload("res://scripts/input/bindings.gd")
## 穿戴、旧散件和未付款的新货分开暂存。退货按原件撤回，完成时才把整套行装写回世界。
const Gear := preload("res://scripts/world/world_gear.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const STORES := {"market":"集市"}
const MAX_LINE := 999
var shop := ""
var vendor := ""
var discount := 0
var _catalog := []
# 收购范围和上架现货分开。外地货仍可卖给对应铺面。
var _goods := {}
var _available := {}
var mounted := false
var city := ""
var lines := {}
var _game: Campaign
var _stamp: Array
var _closed := false
var outfit := Gear.new()
var loose := Gear.new()
var _initial: Dictionary
var _sold := {}
var _sold_ammo := {} # 箭袋和标枪袋按卖出顺序记录余量。
var _new_worn := {} # 每一套的每一格独立记待购实物，马甲为同一匹坐骑。
var _bought := {}
var _dressed: Dictionary
var revision := 0

const STORE := "store"
const BAG := "bag"


func _init(game: Campaign, place: String, store: String, riding := false, counter := "", negotiated := false) -> void:
	mounted = riding
	_game = game
	city = place
	shop = store
	vendor = counter
	if vendor in Campaign.Market.SELLERS and negotiated:
		discount = game.market.offer(game.effective("交易"))
	_catalog = game.market.catalog()
	if shop=="market":
		for id: String in _catalog:
			if vendor=="" or vendor==game.market.seller(id):
				_goods[id] = true
				_available[id] = game.market.available(place,id)
	_stamp = _version()
	_initial = game.gear.snapshot()
	for part: Gear in [outfit, loose]:
		part.table = game.gear.table
		part.hero.strength = game.gear.hero.strength
	reset()


func reset() -> void:
	if _closed:
		return
	lines.clear()
	_new_worn.clear()
	_bought.clear()
	_sold.clear()
	_sold_ammo.clear()
	var dressed := _initial.duplicate()
	var stock := Gear.empty_snapshot()
	for key in ["stock", "loose_ammo"]:
		stock[key] = dressed.get(key, {})
		dressed[key] = {}
	outfit.restore(dressed)
	_dressed = outfit.snapshot()
	loose.restore(stock)
	revision += 1


func _version() -> Array:
	return [shop, city, vendor, discount, _game.market.day(), _game.market.revision, _game.stables.revision, _game.revision, _game.gear.revision, _game.money.gold, _game.carts,
			_game.pack, _game.food.duplicate(), _game.effective("交易"), _game.gear.hero.strength]


func catalog() -> Array:
	return _catalog.duplicate()


func goods() -> Array:
	return _goods.keys().filter(in_store)


func accepts(id: String) -> bool:
	return _goods.has(id)


func stock(id: String) -> int:
	return maxi(0,int(_available.get(id,0))-bought(id))+sold(id)


func animal(id: String) -> bool:
	return _game.market.animals.has(id)


func pending_tickets(id: String) -> int:
	return _game.stables.pending("",id).size() if animal(id) else 0


func counter_name() -> String:
	return Campaign.Market.SELLERS.get(vendor,STORES.get(shop,"市集"))


func _food_count() -> int:
	var count := 0
	for id: String in _game.money.food_ids():
		count += bought(id)
	return count


func is_loose_item(id: String) -> bool:
	return _game.gear.table.has_item(id)


func title(id: String) -> String:
	if animal(id):
		return _game.market.animals[id].name + "券"
	if id in ["cart", "pack"]:
		return _game.money.vehicle(id).name
	return _game.gear.display_name(id) if is_loose_item(id) else _game.money.food_name(id)


func price(id: String, buying := true, index := 0) -> int:
	if not buying:
		return _game.gear.resale(id, _game.effective("交易"), index)
	var full := int(_game.market.animals[id].price) if animal(id) else _game.gear.price(id) if is_loose_item(id) else _game.money.price_of(id)
	return maxi(1,roundi(full*(100-discount)*0.01)) if full>0 else 0


func original(id: String) -> int:
	if animal(id):
		return pending_tickets(id)
	match id:
		"cart": return _game.carts
		"pack": return int(_game.pack)
	return _game.gear.bag.count(id) if is_loose_item(id) else int(id in _game.food)


func limit(id: String) -> int:
	var cap := mini(MAX_LINE,int(_available.get(id,0)))
	if animal(id):
		var free := Campaign.Stables.MAX_ANIMALS - _game.stables.records.size()
		for other: String in _game.market.animals:
			if other!=id:
				free -= bought(other)
		return mini(free,cap)
	if is_loose_item(id):
		return cap
	return mini(cap,Campaign.Train.MAX_CARTS-_game.carts if id=="cart" else 1-original(id))


func sold(id: String) -> int:
	return int(_sold.get(id, 0))


func bought(id: String) -> int:
	return int(_bought.get(id, 0))


func _worn_key(dest: String) -> String:
	return dest if dest == Gear.Equip.MOUNT_SLOT else outfit.active_set+"/"+dest


func show_set(which: String) -> bool:
	if _closed or not outfit.change_outfit(which):
		return false
	revision += 1
	return true


func pending_loose(id: String) -> int:
	return bought(id) - _new_worn.values().count(id)


func owned(id: String) -> int:
	if not is_loose_item(id):
		return original(id) + bought(id)
	return loose.bag.count(id) + pending_loose(id)


func owned_arrows(id: String) -> int:
	if Gear.Profile.capacity(id) == 0:
		return 0
	return loose.loose_arrows(id) + pending_loose(id) * Gear.full(id)


func in_store(id: String) -> bool:
	return sold(id)>0 or (id in _goods and int(_available.get(id,0))>0)


func _value(piece: Dictionary) -> int:
	return _game.gear.resale_piece(piece.id, _game.effective("交易"), piece.left)


func piece_at(id: String, source: String) -> Dictionary:
	if source == STORE and sold(id) > 0:
		return {"id":id, "left":_sold_ammo[id].back() if _sold_ammo.has(id) else Gear.full(id)}
	if source == STORE or (source == BAG and pending_loose(id) > 0):
		return {"id":id, "left":Gear.full(id), "new":true}
	var worn := source != BAG
	var left := Gear.full(id)
	if Gear.Profile.capacity(id) > 0:
		left = outfit.slot_count(source) if worn else loose.arrow_count(id, false)
	return {"id":id, "left":left, "new":worn and _new_worn.get(_worn_key(source)) == id}


func unit_price(id: String, source: String) -> int:
	if not is_loose_item(id):
		return price(id)
	var item := piece_at(id, source)
	return price(id) if item.get("new", false) else _value(item)


func _sync_line(id: String) -> void:
	var next := bought(id) - sold(id)
	if next == 0:
		lines.erase(id)
	else:
		lines[id] = next


func _buy(id: String, count: int) -> void:
	if count > 0:
		_bought[id] = count
	else:
		_bought.erase(id)


func change(id: String, step: int) -> bool:
	if absi(step) != 1:
		return false
	return move(id, STORE if step > 0 else BAG, BAG if step > 0 else STORE)


func can_move(id: String, source: String, target: String) -> bool:
	if not mounted and Gear.Equip.MOUNT_SLOT in [source,target]:
		return false
	if _closed or shop not in STORES or source == target or (STORE in [source,target] and id not in _goods):
		return false
	if not is_loose_item(id):
		return id in _goods and ((source == STORE and target == BAG and bought(id) < limit(id)) \
				or (source == BAG and target == STORE and bought(id) > 0))
	if source == STORE:
		if sold(id) == 0 and (not in_store(id) or bought(id) >= limit(id)):
			return false
	elif source == BAG:
		if owned(id) <= 0:
			return false
	elif source.is_empty() or outfit.hero.equip.get(source) != id:
		return false
	if target == STORE:
		return sold(id) < MAX_LINE or (pending_loose(id) > 0 if source == BAG else _new_worn.get(_worn_key(source)) == id)
	if target == BAG:
		return true
	if target.is_empty() or outfit.slot(id) == "杂" or (outfit.worn(id) and Gear.Profile.kind(id) != "throw" \
			and source in [STORE, BAG] and outfit.equipped_slot(id) != target):
		return false
	return target in Gear.SLOTS if outfit.slot(id) in Gear.SLOTS else outfit.slot(id) == target


func _take(id: String, source: String) -> Dictionary:
	var piece := piece_at(id, source)
	if source == STORE:
		if sold(id) > 0:
			if _sold_ammo.has(id):
				_sold_ammo[id].pop_back()
			_sold[id] -= 1
			if _sold[id] == 0:
				_sold.erase(id)
				_sold_ammo.erase(id)
		else:
			_buy(id, bought(id) + 1)
	elif source == BAG:
		if not piece.get("new", false):
			return loose.take_piece(id, false)
	else:
		outfit.take_piece(id, true, source)
		_new_worn.erase(_worn_key(source))
	return piece


func _stash(piece: Dictionary) -> void:
	if not piece.get("new", false):
		loose.add(piece.id, piece.left)


static func _swap(book: Dictionary, a: String, b: String) -> void:
	var first: Variant = book.get(a)
	if book.has(b):
		book[a] = book[b]
	else:
		book.erase(a)
	if first != null:
		book[b] = first
	else:
		book.erase(b)


func _swap_slots(source: String, target: String) -> bool:
	var state := outfit.snapshot()
	_swap(state.equipped, source, target)
	if state.has("worn_ammo"):
		_swap(state.worn_ammo, source, target)
	if not outfit.restore(state):
		return false
	_swap(_new_worn, _worn_key(source), _worn_key(target))
	return true


func move(id: String, source: String, target: String) -> bool:
	if not can_move(id, source, target):
		return false
	revision += 1
	if not is_loose_item(id):
		_buy(id, bought(id) + (1 if source == STORE else -1))
		_sync_line(id)
		return true
	if source in Gear.SLOTS and target in Gear.SLOTS:
		return _swap_slots(source, target)
	var piece := _take(id, source)
	if target == STORE:
		if piece.get("new", false):
			_buy(id, bought(id) - 1)
		else:
			_sold[id] = sold(id) + 1
			if Gear.Profile.capacity(id) > 0:
				if not _sold_ammo.has(id):
					_sold_ammo[id] = []
				_sold_ammo[id].append(piece.left)
	elif target == BAG:
		_stash(piece)
	else:
		var previous: String = outfit.hero.equip.get(target, "")
		if previous != "":
			_stash(_take(previous, target))
		# outfit 中从不留散件，避免同款旧箭袋抢先装到新货的位置。
		if not outfit.add(id, piece.left) or not outfit.put_on(id, target):
			reset()
			return false
		if piece.get("new", false):
			_new_worn[_worn_key(target)] = id
	_sync_line(id)
	return true


func _final_gear() -> Dictionary:
	var result := outfit.snapshot_for(_dressed.side)
	var stock := loose.snapshot()
	for key in ["stock", "loose_ammo"]:
		if stock.has(key):
			result[key] = stock[key]
	for id: String in _bought:
		if is_loose_item(id) and pending_loose(id) > 0:
			result.stock[id] = int(result.stock.get(id, 0)) + pending_loose(id)
	result.ammo_sizes = Gear.capacities(result.stock,result.equipped)
	return result


func equipment_changed() -> bool:
	return _dressed != outfit.snapshot_for(_dressed.side)


func dirty() -> bool:
	return not _bought.is_empty() or not _sold.is_empty() or equipment_changed()


func quote() -> Dictionary:
	var total := 0
	var units := 0
	var pieces := 0
	# 直接从结算后的实际穿戴和行囊计算，避免试装页影响负重。
	var data := _final_gear()
	var weight := _game.gear.stock_weight(data.stock,data.get("loose_ammo",{}))
	for key: String in data.equipped:
		if key != Gear.Equip.MOUNT_SLOT:
			weight += _game.gear.piece_weight(data.equipped[key],data.get("worn_ammo",{}).get(key,-1))
	var reason := ""
	var expected := {}
	var ids := _bought.duplicate()
	ids.merge(_sold)
	for id: String in ids:
		var incoming := bought(id)
		var outgoing := sold(id)
		var delta := incoming - outgoing
		if delta != 0:
			expected[id] = delta
		if incoming > limit(id) or (incoming > 0 and (id not in _goods or price(id) <= 0)) or outgoing > MAX_LINE or (outgoing>0 and id not in _goods):
			reason = "货品或数量已变，请重新选购"
			break
		units += incoming + outgoing
		total -= incoming * price(id)
		if _sold_ammo.has(id):
			for left: int in _sold_ammo[id]:
				total += _game.gear.resale_piece(id, _game.effective("交易"), left)
		elif outgoing > 0:
			total += outgoing * price(id, false)
		if is_loose_item(id):
			pieces += incoming + outgoing
	var balance := _game.money.gold + total
	weight += _game.money.wallet_weight(maxi(balance, 0))
	var changed := equipment_changed()
	if _closed or _version() != _stamp:
		reason = "货单已失效，请重新打开商铺"
	elif expected != lines or shop not in STORES:
		reason = "货品或数量已变，请重新选购"
	elif _game.active_battle or _game.rules.origin == "" or _game.region.place(city).is_empty():
		reason = "此时无法交易"
	elif _food_count() > 0 and _game.carts + bought("cart") == 0:
		reason = "军粮由车队运送，可在车马鞍具中同时选购马车"
	elif balance < 0:
		reason = "还差 %d 钱" % -balance
	elif balance > Campaign.Armies.MAX_EXACT:
		reason = "钱袋已满"
	elif weight > maxf(_game.gear.weight(), (_game.personal_capacity() + (15 if lines.has("pack") else 0)) * Campaign.March.OVERLOAD_HARD) + 0.000001:
		reason = "交易后行囊超重，请减少购入或先售出散件"
	return {"ok":reason == "" and (units > 0 or changed), "message":reason, "net":total, "weight":weight,
			"count":units, "pieces":pieces, "equipment_changed":changed}


func complete(actual_city: String) -> Dictionary:
	if actual_city != city or _closed:
		return {"ok":false, "message":"商铺已变，请重新打开"}
	var result := quote()
	if not result.ok:
		return result
	# restore 在全部校验成功后才替换真实库存。失败时不扣钱，不改马车和军粮。
	if (result.pieces > 0 or result.equipment_changed) and not _game.gear.restore(_final_gear()):
		return {"ok":false, "message":"行囊已变，本单未成交"}
	_game.market.settle(city,_bought,_sold,_sold_ammo)
	var accompanied := _game.armies.has_companions()
	var delivered := []
	for id: String in _game.market.animals:
		for n in bought(id):
			delivered.append(_game.stables.issue(city,id,accompanied))
	result["animals"] = delivered
	_game.train.count += bought("cart")
	_game.pack = _game.pack or bought("pack") > 0
	for id: String in _game.money.food_ids():
		if bought(id) > 0:
			_game.food.append(id)
	var purchases := 0
	for id: String in _bought:
		purchases += bought(id) * price(id)
	_game.war.commerce(_game.region.place(city).country, purchases, purchases + int(result.net))
	_game.money.gold += int(result.net)
	_closed = true
	_game.revision += 1
	if result.pieces > 0:
		_game.practice("交易", 0.5 * result.pieces)
	if _food_count() > 0:
		_game.practice("后勤", 0.5 * _food_count())
	result.message = "行装已更换" if result.count == 0 else "交易完成　%+d 钱" % result.net
	if bought("cart") > 0:
		result.message += "　马车在城外候命，靠近车身按 %s 装卸" % Keys.caption("interact")
	if not delivered.is_empty():
		result.message += ("　马匹已交由部队，正在前往城外" if accompanied else "　马券已入行囊，可在本城马厩提领")
	return result
