extends RefCounted
## 只从本场倒地的敌军里挑尚可使用的实物。分开计算现钱与估价，卖掉后才有卖价。
const Kit := preload("res://scripts/army/unit_kit.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const MAX_DROPS := 4


static func value(tier: int) -> int:
	return 34 + 22 * tier * (tier-1)


static func forecast(units: Dictionary, army, looting: int) -> int:
	var base := 30
	for id: String in units:
		base += int(units[id]) * value(army.template(id).tier)
	return roundi(base*(1.0 + 0.05*looting))


## 仅战斗存档需要倒地时的临时配装序号、余弹、乘骑状态；兵种名册仍然只存合计。
static func record(c: Dictionary, company: String, unit: String, kit: Array) -> void:
	if not c.has("salvage"):
		c["salvage"] = {}
	if not c.salvage.has(company):
		c.salvage[company] = {}
	if not c.salvage[company].has(unit):
		c.salvage[company][unit] = []
	c.salvage[company][unit].append(kit.duplicate(true))


static func valid(c: Dictionary, field) -> bool:
	var rows: Variant = c.get("salvage",{})
	if not rows is Dictionary:
		return false
	for company in rows:
		if company not in c.foes or not rows[company] is Dictionary:
			return false
		for unit in rows[company]:
			var records: Variant = rows[company][unit]
			if not records is Array or records.is_empty() or records.size() > int(c.lost[company].get(unit,0)):
				return false
			for row in records:
				if not row is Array or row.size()!=3 or not row[2] is bool:
					return false
				for i in 2:
					if not (row[i] is int or row[i] is float) or not is_finite(row[i]) or row[i]<0 or floorf(row[i])!=row[i]:
						return false
				if row[0] >= field.groups[company].units[unit] or row[1] > 999:
					return false
	return true


static func _choice(gear: Gear, spec: Dictionary, state: Array, seed_: int) -> Dictionary:
	var kit := Kit.issue(spec,false,int(state[0]))
	var arms := Kit.arms(kit,state[2])
	var choices := []
	for id: String in arms:
		if id == "" or not gear.table.has_item(id):
			continue
		var n := Gear.full(id)
		if Gear.Profile.capacity(id) > 0:
			n = mini(n,int(state[1]))
			if n == 0:
				continue
		choices.append({"id":id,"left":n})
	# 兵器优先。部分甲衣尚能使用，按原本穿戴的部件取一件。
	var clothing: Array = kit.wear.values()
	if state[2] and kit.get("barding","") != "":
		clothing.append(kit.barding)
	if seed_%4 == 0 or choices.is_empty():
		var piece: String = clothing[(seed_/4)%clothing.size()]
		if gear.table.has_item(piece):
			return {"id":piece,"left":Gear.full(piece)}
	return choices[(seed_/4)%choices.size()] if not choices.is_empty() else {}


static func recover(game, c: Dictionary, at: Vector2, locate := Callable()) -> Array:
	if not at.is_finite():
		return []
	var pool := []
	for side: String in c.foes:
		var group: Dictionary = game.parties.groups[side]
		for unit: String in c.lost[side]:
			var spec: Dictionary = game.armies.template(unit)
			var recorded: Array = c.get("salvage",{}).get(side,{}).get(unit,[])
			for n in int(c.lost[side][unit]):
				# 早期战中存档没记录余弹。只取非消耗品，不凭空补满。
				var state: Array = recorded[n] if n < recorded.size() else [n,0,spec.division>=3]
				var roll := absi(hash([side,group.gen,unit,n,roundi(c.start*60)]))
				var candidate := _choice(game.gear,spec,state,roll)
				if not candidate.is_empty():
					candidate["order"] = int(spec.tier)*1000 + roll%1000
					pool.append(candidate)
	if pool.is_empty():
		return []
	pool.sort_custom(func(a,b):return a.order>b.order)
	var number := mini(MAX_DROPS,1+(pool.size()-1)/4)
	var sites: Array = locate.call(number) if locate.is_valid() else []
	var result := []
	for i in number:
		var piece: Dictionary = pool[i]
		var lon: float
		var lat: float
		if i < sites.size():
			lon = sites[i].lon
			lat = sites[i].lat
		else:
			# 无三维场景的规则结算，按战场中心摊开。
			var d := [Vector2.ZERO,Vector2(.78,.25),Vector2(-.68,.34),Vector2(.1,-.84)][i] as Vector2
			lon = wrapf(at.x + d.x / (111320.0 * maxf(.01,cos(deg_to_rad(at.y)))),-180.0,180.0)
			lat = at.y - d.y/110540.0
		var key: int = game.ground.spoils(game.gear,piece.id,lon,lat,piece.left)
		if key > 0:
			var sell: int = game.gear.resale_piece(piece.id,game.effective("交易"),piece.left)
			var label: String = game.gear.display_name(piece.id)
			if Gear.Profile.capacity(piece.id)>0:
				label += "（%d 支）"%piece.left
			result.append({"key":key,"id":piece.id,"left":piece.left,"name":label,"sell":sell})
	return result
