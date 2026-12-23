extends RefCounted
## 一匹马对应一条马籍。未提领时只持凭券，已交付后凭券不能再次使用。
const Gear := preload("res://scripts/world/world_gear.gd")
const Market := preload("res://scripts/items/town_market.gd")
const BASE := "home"
const MAX_ANIMALS := 48
var records := {}
var selected := BASE
var revision := 0
var _base_armor := ""
var _serial := 0


func issue(city: String, animal: String, accompanied: bool) -> String:
	_serial += 1
	var ref := "m%d" % _serial
	records[ref] = {"city":city,"item":animal,"ticket":not accompanied,"armor":""}
	revision += 1
	return ref


func pending(city := "", animal := "") -> Array:
	var result := []
	for id: String in records:
		var row: Dictionary = records[id]
		if row.ticket and (city=="" or row.city==city) and (animal=="" or row.item==animal):
			result.append(id)
	return result


func redeem(city: String, id: String) -> bool:
	if not records.has(id) or not records[id].ticket or records[id].city!=city:
		return false
	records[id].ticket = false
	revision += 1
	return true


func delivered_count() -> int:
	var n := 0
	for row: Dictionary in records.values():
		n += int(not row.ticket)
	return n


## 无部队时暂存原厩。有了随行人员，不用特地回去提领。
func join_column() -> Array:
	var refs := pending()
	for ref: String in refs:
		records[ref].ticket = false
	if not refs.is_empty():
		revision += 1
	return refs


## 只收发玩家行囊与指定马匹的甲。换甲前验证总负重，不能从辎重或另一匹马借用。
func fit(id: String, item: String, gear: Gear, max_mass: float) -> String:
	if not available(id):
		return "这匹马已不在身边"
	var old := barding(id,gear)
	if old==item:
		return "马甲未变"
	if item!="" and (gear.slot(item)!=Gear.Equip.MOUNT_SLOT or gear.bag.count(item)<1):
		return "随身行囊中没有这副马甲"
	var after := gear.weight()
	var data := gear.snapshot()
	if old!="":
		after += gear.piece_weight(old)
		data.stock[old] = int(data.stock.get(old,0))+1
	if item!="":
		after -= gear.piece_weight(item)
		data.stock[item] -= 1
		if data.stock[item]==0:
			data.stock.erase(item)
	if after>maxf(max_mass,gear.weight())+.000001:
		return "行囊过重，无法收下卸出的马甲"
	if id==selected:
		if item=="":
			data.equipped.erase(Gear.Equip.MOUNT_SLOT)
		else:
			data.equipped[Gear.Equip.MOUNT_SLOT] = item
	if not gear.restore(data):
		return "装备已变动，请重新选择"
	if id!=selected:
		if id==BASE:
			_base_armor = item
		else:
			records[id].armor = item
	revision += 1
	return ""


func available(id: String) -> bool:
	return id==BASE or (records.has(id) and not records[id].ticket)


func barding(id: String, gear: Gear) -> String:
	if not available(id):
		return ""
	if id==selected:
		return gear.hero.equip.get(Gear.Equip.MOUNT_SLOT,"")
	return _base_armor if id==BASE else records[id].armor


## 换马时交接马甲格，卸下来的甲仍在原马身上，不放进玩家行囊。
func select(id: String, gear: Gear) -> bool:
	if id==selected or not available(id):
		return false
	var current := barding(selected,gear)
	var next := barding(id,gear)
	var data := gear.snapshot()
	data.equipped.erase(Gear.Equip.MOUNT_SLOT)
	if next!="":
		data.equipped[Gear.Equip.MOUNT_SLOT] = next
	if not gear.restore(data):
		return false
	if selected==BASE:
		_base_armor = current
	else:
		records[selected].armor = current
	selected = id
	if id==BASE:
		_base_armor = ""
	else:
		records[id].armor = ""
	revision += 1
	return true


func snapshot() -> Dictionary:
	if records.is_empty():
		return {}
	return {"v":1,"serial":_serial,"selected":selected,"base_armor":_base_armor,"records":records.duplicate(true)}


func restore(data: Variant, market: Market, gear: Gear) -> bool:
	if not data is Dictionary:
		return false
	if data.is_empty():
		return records.is_empty()
	if data.get("v")!=1 or not Market._number(data.get("serial"),1,MAX_ANIMALS) or not data.get("records") is Dictionary \
			or data.records.size()!=data.serial or not data.get("selected") is String or not _valid_armor(data.get("base_armor"),gear):
		return false
	var rows := {}
	for i in range(1,int(data.serial)+1):
		var ref := "m%d" % i
		var row: Variant = data.records.get(ref)
		if not row is Dictionary or not row.get("city") is String or market._places.place(row.city).is_empty() \
				or not row.get("item") is String or not market.animals.has(row.item) or not row.get("ticket") is bool \
				or not _valid_armor(row.get("armor"),gear) or ((row.ticket or data.selected==ref) and row.armor!=""):
			return false
		rows[ref] = {"city":row.city,"item":row.item,"ticket":row.ticket,"armor":row.armor}
	if data.selected==BASE:
		if data.base_armor!="":
			return false
	elif not rows.has(data.selected) or rows[data.selected].ticket:
		return false
	records = rows
	_serial = int(data.serial)
	selected = data.selected
	_base_armor = data.base_armor
	revision += 1
	return true


static func _valid_armor(value: Variant, gear: Gear) -> bool:
	return value is String and (value=="" or gear.slot(value)==Gear.Equip.MOUNT_SLOT)
