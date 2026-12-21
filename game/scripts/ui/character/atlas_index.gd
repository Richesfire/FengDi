extends RefCounted
## 图册只索引已经存在的资料，不生成军队、兵种或外交关系。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const CONTINENTS := ["亚洲","欧洲","非洲","北美洲","南美洲","大洋洲","南极洲"]
const ORIGINS := {
	"亚洲":["塞琉古","西域诸国","昆仑西王母","巴蜀巫","徐福","第二圣殿","孔雀","大宛","滇","夜郎","百越","日本","羌","匈奴","纳巴泰"],
	"欧洲":["罗马","马其顿","希腊城邦","日耳曼","凯尔特","霜歌"],
	"非洲":["托勒密埃及","库施","班图","迦太基","努米底亚"],
	"北美洲":["玛雅"], "南美洲":["塔万廷"]}
const BANDS := {"outlaw":"山贼","deserter":"溃卒","raider":"劫掠者"}
var catalog := {}
var troops := {}
var lands := {}
var groups := {}
var home := ""
var continent := ""
var _game: Campaign


static func area(p: Vector2) -> String:
	if p.y < -60: return "南极洲"
	if p.x < -30:
		if p.x < -125 and p.y < 23: return "大洋洲"
		return "北美洲" if p.y > 12 or (p.x < -77 and p.y > 7) else "南美洲"
	if p.x > 113 and p.y < -9: return "大洋洲"
	if p.x < 52 and p.y < 36 and (p.x < 33 or p.y < 13): return "非洲"
	if p.x < 60 and (p.y > 46 or (p.x < 29 and p.y >= 36)): return "欧洲"
	return "亚洲"


static func coords(p: Vector2) -> String:
	return "%s %.3f°　%s %.3f°" % ["东经" if p.x>=0 else "西经", absf(p.x), "北纬" if p.y>=0 else "南纬", absf(p.y)]


func _place(nation: String, fallback: String) -> String:
	for key: String in ORIGINS:
		if nation in ORIGINS[key]:
			return key
	var seat: Dictionary = _game.region.place(_game.war.states.get(nation,{}).get("home",""))
	return fallback if seat.is_empty() else area(Vector2(seat.lon,seat.lat))


func setup(world: Node) -> void:
	_game = world.campaign
	home = world.world_time.country
	continent = _place(home,area(world._player_lonlat()))
	catalog = _game.armies.catalog()
	troops.clear()
	lands.clear()
	var cultures := {}
	var labels := {}
	for id: String in catalog:
		var prefix := id.get_slice("_",0)
		if not cultures.has(prefix):
			cultures[prefix] = []
		cultures[prefix].append(id)
		labels[prefix] = catalog[id].faction
	var used := {}
	for nation: String in _game.war.states:
		var code := Rules.culture_of({"country":nation})
		if code.is_empty(): code = {"昆仑守者":"kunlun","徐福":"xufu"}.get(nation,"")
		troops[nation] = cultures.get(code,[])
		if not troops[nation].is_empty():
			used[code] = true
		lands[nation] = _place(nation,"亚洲")
	for code: String in cultures:
		var label: String = labels[code]
		if used.has(code) and label not in BANDS.values() and label != "乡兵":
			continue
		if not troops.has(label):
			troops[label] = []
			lands[label] = _place(label,continent if label in BANDS.values() or label == "乡兵" else "亚洲")
		if not used.has(code) or label not in _game.war.states:
			for id in cultures[code]:
				if not troops[label].has(id):
					troops[label].append(id)


func nations() -> Dictionary:
	var result := {}
	for land: String in CONTINENTS:
		result[land] = []
	for nation: String in lands:
		result[lands[nation]].append(nation)
	for rows: Array in result.values():
		rows.sort()
		if home in rows:
			rows.erase(home)
			rows.push_front(home)
	return result


func armies(world: Node) -> Dictionary:
	groups.clear()
	var result := {"正在统御":["player"],"远方军队":[],"邻近军队":[]}
	var here: Vector2 = world._player_lonlat()
	var own := here
	if world.field_column != null and world.wilds != null:
		var pos: Vector3 = world.player.global_position
		own = world.wilds._ll(Vector2(pos.x,pos.z)+world.field_column.waiting_offset())
	groups.player = {"ll":own, "name":"随行军队","distance":0.0}
	var live := {}
	if world.wilds != null:
		for item: Dictionary in world.wilds.directory():
			live[item.id] = item
	for row: Dictionary in _game.parties.groups.values():
		if row.units.is_empty() or not _game.parties.is_active(row):
			continue
		var known: Dictionary = live.get(row.id,{})
		var ll: Vector2 = known.get("ll",Vector2(row.lon,row.lat))
		var distance := float(known.get("distance",TG.distance_m(here.x,here.y,ll.x,ll.y)))
		groups[row.id] = {"name":_game.parties.label(row),"ll":ll,"row":row,"distance":distance,
			"mode":known.get("mode","最后驻地"),"status":_game.parties.status(row)}
		result["远方军队" if known.is_empty() else "邻近军队"].append(row.id)
	for seat: String in _game.war.garrisons:
		var post: Dictionary = _game.war.garrisons[seat]
		if post.men <= 0:
			continue
		var town := _game.region.place(seat)
		var meters := TG.distance_m(here.x,here.y,town.lon,town.lat)
		var id := "post_"+seat
		groups[id] = {"name":town.name+"驻军","ll":Vector2(town.lon,town.lat),"distance":meters,"guard":post}
		result["邻近军队" if meters <= 5000.0 else "远方军队"].append(id)
	for rows: Array in result.values():
		rows.sort_custom(func(a,b): return groups[a].distance < groups[b].distance)
	return result
