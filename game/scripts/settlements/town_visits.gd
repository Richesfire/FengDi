extends RefCounted
## 街门、城务目录和室内共用同一座店。只保存已经离场的当日来客，固定人物沿用军队名册。
const People := preload("res://scripts/settlements/town_people.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const POST := ["official","orders","envoy"]
const DUTIES := ["掌户籍与军籍，可办理投效或解籍。","掌本地城防，议攻守与出征军令。","掌诸国往来，商谈停战与盟约。"]
const TITLES := ["郡守","都尉","行人"]
const OFFICE := ["治事堂","军议厅","会客堂"]
var _claimed := {}
var _day := -1


func _today(game) -> int:
	var stamp: int = game.market.day()
	if stamp!=_day:
		_claimed.clear()
		_day = stamp
	return stamp


func snapshot(game) -> Dictionary:
	_today(game)
	return {} if _claimed.is_empty() else {"day":_day,"used":_claimed.keys().duplicate()}


func restore(data: Variant, game) -> bool:
	if not data is Dictionary:
		return false
	if data.is_empty():
		return true
	if not Armies._whole(data.get("day"),0) or not data.get("used") is Array or data.used.size()>32768:
		return false
	var next := {}
	for key in data.used:
		if not key is String or key.length()>128 or next.has(key):
			return false
		var seg: PackedStringArray = key.split("/")
		if seg.size()!=3 or game.region.place(seg[0]).is_empty() or not seg[1].begins_with("tavern"):
			return false
		var suffix := seg[1].trim_prefix("tavern")
		if not suffix.is_valid_int() or int(suffix) not in range(8) or suffix!=str(int(suffix)) or seg[2] not in ["worker","merc0","merc1"]:
			return false
		next[key] = true
	if int(data.day)>game.market.day():
		return false
	_day = int(data.day)
	_claimed = next
	return true


static func _country(game, site: String) -> String:
	return game.region.place(site).get("country","")


static func _person(key: String,role: String,title: String,name_: String,desc: String) -> Dictionary:
	return {"id":key,"role":role,"title":title,"name":name_,"seed":People.seed_value(key),
			"greeting":desc,"choices":[],"outfit":{"身":"qin_body_t1","腿":"qin_boot_t1"}}


static func _keeper(shop: Dictionary) -> Dictionary:
	var line := "有热汤，也有空铺。先看看住几人，再定下要不要歇脚。" if shop.role=="inn" else "远道而来，先坐下歇口气。店里有人想投军，也有人在等活做。"
	return _person(shop.ref,shop.role,People.ROLES[shop.role],shop.owner,line)


func wine(game, shop: Dictionary) -> Array:
	var day := _today(game)
	var site: String = shop.ref.get_slice("/",0)
	var keeper := _keeper(shop)
	var all := [keeper]
	var guest: Dictionary = game.visitor(site)
	if shop.number==0 and not guest.is_empty() and guest.alive and not guest.joined:
		var companion := _person(guest.id,"guest","伙伴",guest.name,guest.line)
		companion.skill = "%s %d 级"%[guest.skill,guest.level]
		companion.fee = guest.cost
		companion.known = guest.known
		all.append(companion)
	var roll := People.seed_value("%s/%d"%[shop.ref,day])
	var culture: String = game.rules.CULTURES.get(_country(game,site),"levy")
	var types: Array = game.rules._by_culture.get(culture,{}).get(1,[])
	for i in 1+roll%2:
		var key := "%s/merc%d"%[shop.ref,i]
		if _claimed.has(key) or types.is_empty():
			continue
		var unit: String = types[posmod(roll+11*i,types.size())]
		var def: Dictionary = game.armies.template(unit)
		var row := _person(key,"merc","雇佣兵",People.person(key+str(day)),"我原是%s，出了这道门，便去城外候命。"%def.name)
		row.unit = unit
		row.skill = def.name
		row.fee = int(game.market.config.tavern.mercenary_fee)
		row.seed = People.seed_value(key+str(day))
		row.outfit = {"身":"qin_body_t2","腿":"qin_boot_t2","手":"qin_arm_t2","内衬":"qin_cloth_t2"}
		all.append(row)
	var helper: String = shop.ref+"/worker"
	if not _claimed.has(helper):
		var worker := _person(helper,"worker","工人",People.person(helper+str(day)),
				"我能抬担架、煎药换布。若营里有伤员，我去搭一把手。")
		worker.fee = int(game.market.config.tavern.worker_fee)
		worker.skill = "营中照护"
		worker.seed = People.seed_value(helper+str(day))
		all.append(worker)
	return all


func lodging(game, shop: Dictionary) -> Dictionary:
	var day := _today(game)
	var site: String = shop.ref.get_slice("/",0)
	var config: Dictionary = game.market.config.inn
	var kind: String = game.region.place(site).get("kind","县治")
	var rank := 2 if kind=="都" else 1 if kind=="城" else 0
	var beds := int(config.beds[mini(rank,config.beds.size()-1)])
	# 同一天、同一间客舍的客流固定。市镇只有一间时保留至少一个可用铺位。
	var occupied := posmod(People.seed_value("%s/%d/宿"%[shop.ref,day]),beds+(0 if shop.number==0 else 1))
	var ratio := float(occupied)/beds
	var hours := int(config.stay_hours)
	var bonus := roundi(float(config.bonus_health)*(1.-.70*ratio)) if occupied<beds else 0
	return {"fee":int(config.fee),"hours":hours,"beds":beds,"occupied":occupied,
			"quality":"客满" if occupied>=beds else "清静" if ratio<=.33 else "尚可" if ratio<.73 else "拥挤",
			"bonus":bonus,"heal":bonus+float(game.recovery_rate())*hours/24.,"date":day}


## 一铺一人，姓名和行当由当日门牌及铺号确定。只有在前堂的旅客参与近景更新。
const TRAVELLERS := [
	["布商","天明去市上看布价","我带了几匹新织的葛布，明早开市，正好赶个早。","seller"],
	["游士","顺路探访故交","我访一位故人。他说住在这条街上，找了半日，也没寻着。","scholar"],
	["木匠","来城里接修车的活","今儿从车行回来，袖子里还全是刨花。","seller"],
	["药师","在附近收购药材","山里的药草还没晒透，得等上一日。","scholar"],
	["驮夫","在此等商队会合","货包都捆好了，就等同行的车马来会合。",""],
	["书手","替人誊写文书","抄了一日的文书，借这盏灯歇一歇眼睛。","scholar"],
	["陶工","给酒肆送新烧的陶瓮","我车上的陶瓮刚卸下。碎了两只，好在酒肆还肯收货。","seller"],
	["行脚客","等天亮再动身","我是顺路投宿的。睡个安稳觉，明早再赶路。",""]
]


static func lobby_count(occupied: int) -> int:
	return mini(4,ceili(float(occupied)/4.))


static func lodger(shop: Dictionary, rate: Dictionary, bed: int) -> Dictionary:
	if bed<0 or bed>=rate.occupied:
		return {}
	var id := "%s/day%d/bed%d"%[shop.ref,rate.date,bed+1]
	var trade: Array = TRAVELLERS[posmod(People.seed_value(shop.ref+str(rate.date))+bed*3,TRAVELLERS.size())]
	var row := _person(id,"lodger",trade[0],People.person(id),trade[2])
	row.robe = trade[3]
	row.errand = trade[1]
	row.bed = bed+1
	row.lobby = bed<lobby_count(rate.occupied)
	row.outfit = {"身":"qin_body_t1","腿":"qin_boot_t1"}
	return row


func _inn(game, shop: Dictionary) -> Array:
	var rate := lodging(game,shop)
	var all := [_keeper(shop)]
	for n in lobby_count(rate.occupied):
		all.append(lodger(shop,rate,n))
	return all


func officials(game, shop: Dictionary) -> Array:
	var site: String = shop.ref.get_slice("/",0)
	var home: Dictionary = game.region.place(site)
	var owner: String = home.get("country","")
	var people := []
	for i in 3:
		var title: String = TITLES[i]
		if home.get("kind")=="县治":
			title = ["县令","县尉","主簿"][i]
		var key := "%s/%s/%d"%[shop.ref,owner,i]
		var name_ := People.person(key)
		var row := _person(key,"official",title,name_,DUTIES[i]+" 足下有何见教？")
		row.post = POST[i]
		row.room = OFFICE[i]
		row.nation = owner
		row.skill = DUTIES[i]
		row.outfit = {"身":"qin_body_t1","腿":"qin_boot_t2","内衬":"qin_cloth_t2"} if i!=1 else {"身":"qin_body_t4","肩":"qin_shoulder_t4","手":"qin_arm_t4","内衬":"qin_cloth_t4","腿":"qin_boot_t4"}
		row.absence = ""
		if owner=="" or not game.war.states.has(owner):
			row.absence = "此地尚无任命"
		elif game.war.attitude(owner)=="敌对":
			row.absence = "两军交恶，谢绝接见"
		elif game.active_battle:
			row.absence = "交战中，不受理拜会"
		elif i==1 and game.war.garrisons.has(site) and game.parties._available_guards(site)==0:
			row.absence = "随守军在外"
		people.append(row)
	return people


func list(game, shop: Dictionary) -> Array:
	match shop.role:
		"tavern": return wine(game,shop)
		"inn": return _inn(game,shop)
		"official": return officials(game,shop).filter(func(row):return row.absence=="")
	return []


func find(game,shop: Dictionary,actor_id: String) -> Dictionary:
	# 不在前堂的旅客只在被点名时解析。店址、日序和铺号全部相同才允许交谈。
	if shop.role=="inn" and actor_id!=shop.ref:
		var rate := lodging(game,shop)
		var prefix := "%s/day%d/bed"%[shop.ref,rate.date]
		if not actor_id.begins_with(prefix):
			return {}
		var number := actor_id.trim_prefix(prefix)
		if not number.is_valid_int() or number.length()>3:
			return {}
		var resident := lodger(shop,rate,int(number)-1)
		return resident if resident.get("id","")==actor_id else {}
	for row: Dictionary in list(game,shop):
		if row.id==actor_id:
			return row
	return {}


func interact(game, city: String, shop: Dictionary, actor_id: String, action: String, day: int) -> Dictionary:
	if game.active_battle or game.rules.origin=="" or city.is_empty() or game.region.place(city).is_empty():
		return game._no("现在不能在城内办理")
	if not shop.has("ref") or shop.ref!=("%s/%s%d"%[city,shop.role,shop.number]) or day!=_today(game):
		return game._no("这里的来客已经换过，请重新交谈")
	var who := find(game,shop,actor_id)
	if who.is_empty():
		return game._no("此人已离开")
	match action:
		"stay":
			if who.role!="inn":
				return game._no("请到客舍投宿")
			var rate := lodging(game,shop)
			if rate.occupied>=rate.beds or not game._debit(rate.fee):
				return game._no("没有空铺或盘缠不足")
			game._clock.advance(rate.hours*60.)
			game.recovery_due.emit(float(rate.bonus))
			return game._ok("已在%s歇息 %d 小时，付了 %d 钱。"%[shop.name,rate.hours,rate.fee])
		"meet","hero":
			if who.role=="guest":
				return game.execute(city,action)
		"employ":
			if who.role not in ["merc","worker"] or game.money.gold<who.fee:
				return game._no("盘缠不足或此人已另有安排")
			if who.role=="merc":
				if not game.armies.add_company(Armies.PLAYER,{who.unit:1}):
					return game._no("眼下不能入伍")
				game.practice("统御",.5)
			else:
				if game.armies.wounded()==0:
					return game._no("营中没有需要照护的伤兵，钱您收好。")
				game.armies.nurse(4)
			game.money.gold -= int(who.fee)
			_claimed[who.id] = true
			return game._ok("%s已在城外归队。"%who.name if who.role=="merc" else "已请%s到营中照护，伤兵康复进度增加四小时。"%who.name)
	return game._no("此人不办理这件事")
