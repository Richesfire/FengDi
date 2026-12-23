extends RefCounted
## 店名和掌柜按聚落及地址稳定生成。菜单、实体大门和屋内人员都使用同一地址。
const ROLES := {"arms":"兵甲商","supply":"粮商","stable":"马贩","forge":"铁匠","post":"驿吏","tavern":"酒肆掌柜","inn":"店主","official":"长官"}
const SURNAMES := ["姜","田","范","冯","荣","施","徐","陶","卓","郑","吕","孟","邓","石","陈","程","胡","季","宋","曹","李","周","郑","吴"]
const NAMES := ["起","怀信","青","广","良","伯庸","无咎","成","和","临","远","简","正","景","迁","骞","宁","明","固","仲","阳","休","缨","路","璞"]
const WINE := ["长风","兰陵","归鸿","东篱","千钟","曲水","双槐","三川"]
const ROOMS := ["同归","四方","安行","柳下","平安","长亭","云舍","望山"]


static func person(key: String) -> String:
	return SURNAMES[posmod(hash(key+"/姓"),SURNAMES.size())]+NAMES[posmod(hash(key+"/名"),NAMES.size())]


static func seed_value(key: String) -> int:
	return posmod(hash("town/"+key),2_000_000_000)


static func arrange(place: Dictionary) -> void:
	var shops: Array = place.get("shops",[])
	var sequence := {}
	for index in shops.size():
		var shop: Dictionary = shops[index]
		var role: String = shop.page
		if role=="market":
			match shop.name:
				"集市","兵甲铺": role = "arms"
				"马厩": role = "stable"
				_: role = "supply"
		var i := int(sequence.get(role,0))
		sequence[role] = i+1
		var ref := "%s/%s%d" % [place.id,role,i]
		shop["role"] = role
		shop["counter"] = role if shop.page=="market" else ""
		shop["ref"] = ref
		shop["number"] = i
		shop["door"] = role in ["inn","tavern","official"]
		shop["owner"] = person(ref)
		shop["seed"] = seed_value(ref)
		var pick := seed_value(place.id+"/"+role)+i*3
		match role:
			"arms": shop.name = "兵甲铺"
			"supply": shop.name = "粮杂铺"
			"inn": shop.name = ROOMS[pick%ROOMS.size()]+"客舍"
			"tavern": shop.name = WINE[pick%WINE.size()]+"酒肆"
			"official": shop.name = "县署" if place.kind=="县治" else "官署"


static func caption(shop: Dictionary) -> String:
	return "%s · %s" % [shop.owner, ROLES.get(shop.role,shop.name)]
