extends RefCounted
## 浏览分类与穿戴槽、保管位置分开。集市和行囊使用同一份顺序。
const Gear := preload("res://scripts/world/world_gear.gd")
const NAMES := {"":"全部","weapon":"兵器","armor":"甲胄","mount":"车马鞍具","food":"粮食","material":"材料","books":"行囊与书籍"}
const WEAPON_ORDER := ["side","back","pole","lance","polearm","bow","crossbow","throw","shield","arrows"]
const ARMOR_ORDER := ["头","身","肩","内衬","手","腿"]


## 键的首位为大类，随后是同类内的用途、阶位、品名和稳定的物品编号。
static func order_key(gear: Gear, id: String, label := "") -> String:
	var kind := of(gear,id)
	var entry := gear.table.get_item(id)
	var pos := 0
	if kind == "weapon":
		pos = WEAPON_ORDER.find(Gear.Profile.style(id))
	elif kind == "armor":
		pos = ARMOR_ORDER.find(gear.slot(id))
	elif kind == "mount":
		pos = 0 if id.begins_with("horse_") else 1 if id=="cart" else 2 if id=="pack" else 3
	return "%02d/%02d/%04d/%s/%s" % [NAMES.keys().find(kind),pos,int(entry.get("tier",0)),label if label!="" else gear.display_name(id),id]


static func sorted_ids(gear: Gear, values: Array) -> Array:
	var keys := {}
	var result := values.duplicate()
	for id: String in result:
		keys[id] = order_key(gear,id)
	result.sort_custom(func(a,b): return keys[a] < keys[b])
	return result


static func of(gear: Gear, id: String) -> String:
	if id in ["cart", "pack"] or id.begins_with("horse_"):
		return "mount"
	if not gear.table.has_item(id):
		return "food"
	if gear.table.get_item(id).kind == "weapon":
		return "weapon"
	var slot := gear.slot(id)
	if slot == Gear.Equip.MOUNT_SLOT:
		return "mount"
	if slot != "杂":
		return "armor"
	var row: Dictionary = gear.table.get_item(id)
	var category := str(row.get("category", ""))
	if category in NAMES and category != "":
		return category
	var title := gear.display_name(id)
	if title in ["麻布", "铁料", "皮革", "木材", "生铁"]:
		return "material"
	for token in ["行囊", "背囊", "书", "典籍", "竹简"]:
		if token in title:
			return "books"
	return "material"
