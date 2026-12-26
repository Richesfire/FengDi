extends RefCounted
## 只保存每座城与常备库存的差额。箭、投矛按支入库，凑齐整袋才上架。
const Gear := preload("res://scripts/world/world_gear.gd")
const Keys := preload("res://scripts/items/item_categories.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const SELLERS := {"arms":"兵甲铺","supply":"粮杂铺","stable":"马厩"}
const CAP := 999_999_999
var config := {}
var animals := {}
var _ledger := {}
var _clock: Clock
var _places: Regions
var _gear: Gear
var _foods: Array
var revision := 0


func setup(clock: Clock, places: Regions, gear: Gear, food_ids: Array) -> bool:
	_clock = clock
	_places = places
	_gear = gear
	_foods = food_ids.duplicate()
	var file := FileAccess.open(GP.d("town_services.json"),FileAccess.READ)
	if file==null:
		return false
	var obj: Variant = JSON.parse_string(file.get_as_text())
	if not obj is Dictionary or obj.get("schema")!=1:
		return false
	for key in ["market","inn","tavern","livestock"]:
		if not obj.get(key) is Dictionary:
			return false
	var market: Dictionary = obj.market
	if not market.get("stock") is Dictionary or not market.stock.has("default"):
		return false
	for qty in market.stock.values():
		if not _number(qty,1,999):
			return false
	for key in ["daily","bargain_percent","bargain_cap"]:
		if not _number(market.get(key),1,100):
			return false
	if market.bargain_percent>market.bargain_cap or market.bargain_cap>25:
		return false
	if obj.livestock.is_empty():
		return false
	for key: String in obj.livestock:
		var a: Variant = obj.livestock[key]
		if not key.begins_with("horse_") or not a is Dictionary or a.get("animal")!="horse" or not a.get("name") is String \
				or a.name.strip_edges()=="" or not _number(a.get("price"),1,1_000_000) or not _number(a.get("stock"),1,99):
			return false
	for key in ["stay_hours","fee","bonus_health"]:
		if not _number(obj.inn.get(key),1,24 if key=="stay_hours" else 9999):
			return false
	if not obj.inn.get("beds") is Array or obj.inn.beds.is_empty():
		return false
	for n in obj.inn.beds:
		if not _number(n,1,300):
			return false
	for key in ["mercenary_fee","worker_fee"]:
		if not _number(obj.tavern.get(key),1,9999):
			return false
	config = obj
	animals = obj.livestock
	return true


static func _number(value: Variant, low: int, high: int) -> bool:
	return (value is float or value is int) and is_finite(value) and value>=low and value<=high and floorf(value)==value


func day() -> int:
	return floori(_clock.minute/Clock.DAY)


func catalog() -> Array:
	return _gear.ids + ["cart","pack"] + animals.keys() + _foods


func seller(item: String) -> String:
	if not _gear.table.has_item(item) and item not in ["cart","pack"] and not animals.has(item) and item not in _foods:
		return ""
	match Keys.of(_gear,item):
		"mount": return "stable"
		"weapon","armor": return "arms"
	return "supply"


func offer(level: int) -> int:
	var rules: Dictionary = config.market
	return mini(int(rules.bargain_cap),int(rules.bargain_percent)+maxi(0,level))


func _unit(item: String) -> int:
	return maxi(1,Gear.Profile.capacity(item))


func _base(city: String, item: String) -> int:
	if animals.has(item):
		return int(animals[item].stock)
	var p := _places.place(city)
	var qty: Dictionary = config.market.stock
	var row := _gear.table.get_item(item)
	var tier := int(row.get("tier",0))
	var amount := maxi(2,int(qty.get(p.get("kind",""),qty.default))-maxi(tier-1,0))
	if row.get("origin","") == "":
		return amount
	# 换旗不搬走匠作。外地仍可向对口铺面卖货，转卖的实物另记在本地账中。
	if p.get("homeland","") != row.origin or not _local_stock(p,row):
		return 0
	return mini(amount,1 if tier == 6 else 2 if tier == 5 else 4 if tier == 4 else amount)


## 同一聚落的货架可复现，读档、排序或翻日不会改款。次日只补卖掉的数量。
static func _local_stock(place: Dictionary, row: Dictionary) -> bool:
	if place.kind == "都":
		return true
	var tier := int(row.tier)
	var style := Gear.Profile.style(row.id) if row.kind == "weapon" else ""
	var slot: String = row.slot
	var draw := posmod(hash(place.id + "/" + row.id),100)
	if row.kind == "misc":
		# 行旅用品和常见原料随处可见，锦绢与珍材以成都等大市为主。
		return row.price <= 75 or place.kind == "城" or draw < 26
	if tier <= 2:
		return true
	match place.id:
		"qm22": # 栎阳军械
			if tier <= 5 and (style in ["crossbow","arrows","polearm","lance"] or slot in ["身","肩"]):
				return true
		"wan","qm21": # 宛、平阳的铁器
			if tier <= 5 and style in ["side","back","pole","polearm","lance"] and "铁" in Gear.Profile.tags(row.id):
				return true
		"chengdu": # 蜀地弓材与织物
			if tier <= 5 and (style in ["bow","arrows"] or slot == "内衬"):
				return true
		"qm70","qm71","v3_ch_125": # 北地、陇西骑装
			if tier <= 5 and (slot == Gear.Equip.MOUNT_SLOT or (style != "" and Gear.Profile.mounted(row.id)
					and (style in ["bow","throw","pole","lance"] or "骑" in row.name))):
				return true
	if place.kind == "关" and tier <= 4 and style in ["shield","crossbow","arrows","lance"]:
		return true
	# 非专营品的常备比例。六阶只在都城，县治以一、二阶为主。
	if place.kind == "城":
		return draw < [0,100,100,72,42,16,0][tier]
	return draw < [0,100,100,35,9,0,0][tier]


func _balance(city: String, item: String) -> int:
	var entry: Dictionary = _ledger.get(city,{}).get(item,{})
	if entry.is_empty():
		return 0
	var diff := int(entry.delta)
	var elapsed := maxi(0,day()-int(entry.day))
	var restock := 1 if animals.has(item) else int(config.market.daily)
	return signi(diff)*maxi(0,absi(diff)-elapsed*restock*_unit(item))


func available(city: String, item: String) -> int:
	if seller(item)=="" or _places.place(city).is_empty():
		return 0
	return maxi(0,floori(_base(city,item)+float(_balance(city,item))/_unit(item)))


## 商店、街摊和马厩只在整单校验通过后调用一次。
func settle(city: String, bought: Dictionary, sold: Dictionary, opened: Dictionary) -> void:
	var ids := bought.duplicate()
	ids.merge(sold)
	if ids.is_empty():
		return
	var entries: Dictionary = _ledger.get(city,{})
	for id: String in ids:
		var delta := _balance(city,id)-int(bought.get(id,0))*_unit(id)
		if opened.has(id):
			for qty: int in opened[id]:
				delta += qty
		else:
			delta += int(sold.get(id,0))*_unit(id)
		if delta==0:
			entries.erase(id)
		else:
			entries[id] = {"delta":delta,"day":day()}
	if entries.is_empty():
		_ledger.erase(city)
	else:
		_ledger[city] = entries
	revision += 1


func snapshot() -> Dictionary:
	return _ledger.duplicate(true)


func checked(data: Variant) -> Variant:
	if not data is Dictionary:
		return null
	var result := {}
	for city in data:
		if not city is String or _places.place(city).is_empty() or not data[city] is Dictionary:
			return null
		result[city] = {}
		for item in data[city]:
			var e: Variant = data[city][item]
			if not item is String or seller(item)=="" or not e is Dictionary or not _number(e.get("day"),0,Armies.MAX_EXACT) \
					or not _number(e.get("delta"),-CAP,CAP):
				return null
			result[city][item] = {"day":int(e.day),"delta":int(e.delta)}
	return result


func install(ledger: Dictionary) -> void:
	_ledger = ledger
	revision += 1
