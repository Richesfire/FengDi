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
	var tier := int(_gear.table.get_item(item).get("tier",0))
	return maxi(2,int(qty.get(p.get("kind",""),qty.default))-maxi(tier-1,0))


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
