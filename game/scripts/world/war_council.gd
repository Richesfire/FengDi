extends RefCounted
## 一条战线同一时间只围一城。围军从机动兵力调出，退兵只归还幸存者。
const Army := preload("res://scripts/world/world_armies.gd")
const SIEGE := ["invest","storm","sap","sortie","repair","lift"]
const SETTLE := ["relief","fortify","petition"]
const ENVOY := ["peace","pact","ally","break","declare"]
var camps := {}
var pending := {}


func at_front(war, front: Dictionary) -> String:
	for id: String in camps:
		var s: Dictionary = camps[id]
		if war.pair(s.a,s.b) == war.pair(front.a,front.b):
			return id
	return ""


func start(war, id: String, side: String, personal: bool) -> bool:
	var owner: String = war.owner(id)
	if not war.garrisons.has(id) or camps.has(id) or side=="匈奴" or not war.hostile(side,owner):
		return false
	var f: Dictionary = war.fronts[war.pair(side,owner)]
	var state: Dictionary = war.states[side]
	if not at_front(war,f).is_empty() or state.seats.is_empty() or state.army < 12:
		return false
	var sent := mini(32, state.army)
	state.army -= sent
	camps[id] = {"a":side,"b":owner,"men":sent,"wall":100,"rounds":0,"acted":-1,"joined":personal}
	war._news("围城",side,owner,side+"军围困"+war._region.place(id).name,
			"调出机动兵 %d 人。驻军停补，城外巡军和援兵的胜负会影响攻守。" % sent,personal)
	return true


func lift(war, id: String) -> void:
	if camps.has(id):
		var s: Dictionary = camps[id]
		var state: Dictionary = war.states[s.a]
		state.army = mini(state.cap,state.army+s.men)
		camps.erase(id)
		war.revision += 1


func _losses(war, s: Dictionary, attack: int, defense: int, win: bool) -> void:
	var f: Dictionary = war.fronts[war.pair(s.a,s.b)]
	f.casualties += attack + defense
	var record: Dictionary = war._record(s.a,s.b)
	var i := 0 if s.a < s.b else 1
	record.losses[i] += attack
	record.losses[1-i] += defense
	record.wins[i if win else 1-i] += 1


func _conclude(war, id: String) -> String:
	var s: Dictionary = camps[id]
	var g: Dictionary = war.garrisons[id]
	var title: String = war._region.place(id).name
	if s.men <= 0 or war.states[s.a].seats.is_empty():
		lift(war,id)
		war._news("解围",s.b,s.a,title+"之围已解","围军退却，守军恢复征补。",s.joined)
		return "围军已退，" + title + "解围"
	if g.men > 0 and (s.wall > 0 or g.men * 2 > s.men):
		return ""
	var earned: bool = s.joined and war.allegiance == s.a
	if not war.capture(id,s.a):
		return ""
	if earned:
		pending[id] = s.a
		war.renown += 4
	var message := "城门已开，守军缴械。" + ("赴当地长官处决定战后安置。" if earned else "")
	war._news("易主",s.a,s.b,s.a+"军攻下"+title,message,earned)
	if war.states[s.b].seats.is_empty():
		war._peace(war.fronts[war.pair(s.a,s.b)])
	return title + "易主，" + message


func turn(war, id: String) -> void:
	var s: Dictionary = camps[id]
	var g: Dictionary = war.garrisons[id]
	var f: Dictionary = war.fronts[war.pair(s.a,s.b)]
	f.last = id
	s.rounds += 1
	var loss := mini(s.men, 1 + int(g.men)/12 + int(s.wall)/40)
	var hit := mini(g.men, 2 + int(s.men)/6 + (3 if s.wall==0 else 0))
	s.wall = maxi(0,s.wall - 12 - int(s.men)/3)
	s.men -= loss
	g.men -= hit
	_losses(war,s,loss,hit,hit>loss)
	var name: String = war._region.place(id).name
	war._news("攻守",s.a,s.b,name+"围城第 %d 轮" % s.rounds,
			"攻方折损 %d，守方折损 %d。城防 %d%%，围军 %d，驻军 %d。" % [loss,hit,s.wall,s.men,g.men],s.joined)
	if _conclude(war,id).is_empty() and s.rounds >= 6:
		lift(war,id)
		war._news("解围",s.b,s.a,name+"守住了","围军粮道不继，余部归营。",s.joined)


## 守军伤亡已由野战结算扣过。这里只处理粮道、城防和围军撤离，不再扣同一批兵。
func objective(war, row: Dictionary) -> String:
	var s: Dictionary = camps.get(row.get("post",""),{})
	if not s.is_empty():
		if row.kind=="patrol" and row.country==s.b and war.allegiance==s.a: return "破防"
		if row.kind=="vanguard" and row.country==s.a and war.allegiance==s.b: return "截粮"
	return ""


func field(war, row: Dictionary, won: bool) -> String:
	var id: String = row.get("post","")
	if not camps.has(id) or not won:
		return ""
	var s: Dictionary = camps[id]
	var task := objective(war,row)
	if task=="破防":
		s.joined = true
		s.wall = maxi(0,s.wall-25)
		war.revision += 1
		return "击破城防巡军，城防降至 %d%%。" % s.wall
	if task=="截粮":
		var withdrawn := mini(8,s.men)
		s.men -= withdrawn
		var nation: Dictionary = war.states[s.a]
		nation.army = mini(nation.cap,nation.army+withdrawn)
		war.revision += 1
		return "截断敌军粮道，%d 名围军撤回。" % withdrawn
	return ""


func describe(game, city: String, op: String, other := "") -> Dictionary:
	var war = game.war
	var side: String = war.allegiance
	var owner: String = war.owner(city)
	var camp: Dictionary = camps.get(city,{})
	var guard: Dictionary = war.garrisons.get(city,{})
	if game.active_battle or not game.armies.pending_battle(Army.PLAYER).is_empty():
		return _no("正在交战")
	if side.is_empty():
		return _no("先在当地长官处投效一国")
	if game.region.place(city).is_empty() or war.states[side].seats.is_empty():
		return _no("当前无法调兵")
	if op in ENVOY:
		return _terms(game,owner,other,op)
	if guard.is_empty():
		return _no("此地没有驻军据点")
	if op in SETTLE:
		if pending.get(city,"") != side or owner != side or not camp.is_empty():
			return _no("此城没有待办的战后安置")
		if op == "petition" and war.renown < 10:
			return _no("请封需要 10 点声望")
		if op == "fortify" and (guard.men >= guard.cap or war.states[side].army < 1):
			return _no("没有可调兵力或驻军已满")
		return _quote(game,120 if op=="relief" else 0)
	if op not in SIEGE:
		return _no("军令无效")
	var ready: int = game.armies.soldier_count()-game.armies.wounded()
	if op=="invest":
		if owner==side or not war.hostile(side,owner) or side=="匈奴":
			return _no("只能包围交战国的军镇")
		if ready < 4 or game.morale < 30:
			return _no("起围需要可战士兵 4 人、士气 30")
		if war.states[side].army < 12:
			return _no("本国可调兵力不足 12 人")
		if not at_front(war,war.fronts[war.pair(side,owner)]).is_empty():
			return _no("这条战线已有围城")
		return _quote(game,120)
	if camp.is_empty() or side not in [camp.a,camp.b]:
		return _no("此地没有本军参与的围城")
	if (side == camp.a) != (op in ["storm","sap","lift"]):
		return _no("军令与当前攻守方不符")
	if op=="lift":
		return _quote(game,0) if camp.joined else _no("无权撤回他部围军")
	if camp.acted == camp.rounds:
		return _no("本轮已下令，待下一轮再议")
	if op in ["storm","sortie"] and ready < 2:
		return _no("出阵需要至少两名可战士兵")
	if op=="repair" and camp.wall>=100:
		return _no("城防完好")
	if op=="sap" and camp.wall<=0:
		return _no("城防已破")
	return _quote(game,80 if op in ["repair","sap"] else 0)


func _terms(game, owner: String, target: String, op: String) -> Dictionary:
	var w = game.war
	var side: String = w.allegiance
	var key: String = w.pair(side,target)
	if owner!=side or not w.states.has(target) or not w.fronts.has(key) or w.states[target].seats.is_empty():
		return _no("须在本国城镇与相邻势力交涉")
	var f: Dictionary = w.fronts[key]
	var kind: String = w.treaties.get(key,{}).get("kind","")
	if op=="peace":
		if not f.war: return _no("双方并未交战")
		if w.renown < 3: return _no("议和需要 3 点声望")
		return _quote(game,maxi(120,420-20*f.engaged-10*game.effective("口才")))
	if f.war: return _no("交战中只能议和")
	if op=="declare":
		if f.truce>0: return _no("休战期内不能宣战")
		if kind!="": return _no("须先解除条约")
		if w.renown < 8: return _no("宣战需要 8 点声望")
		return _quote(game,300)
	if op=="break":
		return _quote(game,0) if kind!="" else _no("双方未缔约")
	if op=="pact" and kind=="": return _quote(game,180)
	if op=="ally" and kind=="pact":
		if w.renown<5: return _no("结盟需要 5 点声望")
		return _quote(game,280)
	return _no("请先核对两国现有条约")


func _quote(game, cost: int) -> Dictionary:
	if game.money.gold < cost:
		return _no("还差 %d 钱" % (cost-game.money.gold))
	return {"ok":true,"cost":cost,"message":""}


func _no(text: String) -> Dictionary:
	return {"ok":false,"message":text}

func execute(game, city: String, op: String, other: String) -> Dictionary:
	var q := describe(game,city,op,other)
	if not q.ok:
		return q
	var w = game.war
	var side: String = w.allegiance
	var name: String = game.region.place(city).name
	var text := ""
	if op in ENVOY:
		var key: String = w.pair(side,other)
		var f: Dictionary = w.fronts[key]
		match op:
			"peace":
				w._peace(f)
				w.relation[other] = maxi(-20,w.relation.get(other,0))
				text = "与%s议和，八轮内休战" % other
			"declare":
				f.war = true
				f.engaged = 0
				text = "向%s宣战，双方巡军转为敌对" % other
			"break":
				w.treaty(side,other,"")
				w.renown = maxi(0,w.renown-2)
				w.relation[other] = maxi(-100,w.relation.get(other,0)-10)
				text = "与%s解约，声望 −2" % other
			_:
				if not w.treaty(side,other,op): return _no("缔约条件已改变")
				w.relation[other] = maxi(0,w.relation.get(other,0))
				text = "与"+other+("结盟" if op=="ally" else "订立互不侵犯协约")
		w._news("使节",side,other,text,"出使花费 %d 钱。" % q.cost,true)
	elif op in SETTLE:
		match op:
			"petition":
				if not w.grant_fief(city): return _no("当前不能受封")
				text = name+"获封，已记入身份名录"
			"fortify":
				var g: Dictionary = w.garrisons[city]
				var n := mini(12,mini(g.cap-g.men,w.states[side].army))
				g.men += n
				w.states[side].army -= n
				text = "调 %d 名机动兵进驻%s" % [n,name]
			"relief":
				w.renown += 3
				game.morale = mini(100,game.morale+8)
				text = name+"开仓安民，声望 +3，士气 +8"
		pending.erase(city)
		w._news("安置",side,"",text,"这座城的战后安置已办结。",true)
	elif op=="invest":
		if not start(w,city,side,true): return _no("军情有变，未能起围")
		text = "已调兵围困"+name+"，本轮可下达军令"
	else:
		var s: Dictionary = camps[city]
		var guard: Dictionary = w.garrisons[city]
		if op=="lift":
			lift(w,city)
			text = "撤去围营，余部归队"
		else:
			var attacking: bool = side==s.a
			var corps := {}
			var power := 0
			for unit: Dictionary in game.armies.roster().units:
				var count: int = game.armies.available(unit.id)
				if count>0:
					corps[unit.id] = count
					power += count * unit.tier
			if op in ["storm","sortie"]:
				var ticket: Dictionary = game.armies.begin_battle(Army.PLAYER,corps)
				if ticket.is_empty(): return _no("部队已出阵")
				var risk := 1 + int(s.wall)/35 if attacking else 1 + int(s.men)/12
				var losses := {}
				for unit: String in corps:
					if risk<=0: break
					losses[unit] = mini(risk,corps[unit])
					risk -= losses[unit]
				var aid: Dictionary = game.armies.triage(losses,{},true,game.effective("医术"))
				if not game.armies.settle(Army.PLAYER,ticket.serial,losses,[],aid):
					return _no("无法清点出阵兵力")
				var casualties := 0
				var hurt := 0
				for n: int in losses.values(): casualties += n
				for n: int in aid.kept.values(): hurt += n
				var hit := clampi(3+power/3+game.effective("战术")+game.morale/25,3,24)
				if attacking:
					hit = mini(guard.men,maxi(1,hit-int(s.wall)/20))
					guard.men -= hit
					s.wall = maxi(0,s.wall-15)
				else:
					hit = mini(hit,s.men)
					s.men -= hit
				_losses(w,s,casualties if attacking else hit,hit if attacking else casualties,
						hit>=casualties if attacking else hit<casualties)
				game.armies.combat_practice(corps,losses,"",hit,hit>=casualties)
				game.practice("战术",1.0)
				text = "%s　敌损 %d，我军阵亡 %d、负伤 %d" % ["强攻" if attacking else "出击",hit,casualties-hurt,hurt]
			else:
				var h: int = s.wall
				var shift := 30 + mini(12,game.effective("工机")*2)
				s.wall = clampi(h + (shift if op=="repair" else -shift),0,100)
				game.practice("工机",1.0)
				text = "城防 %d%% → %d%%" % [h,s.wall]
			if attacking: s.joined = true
			s.acted = s.rounds
			var end := _conclude(w,city)
			if end!="": text += "　"+end
		w._news("军令",s.a,s.b,name+"军令",text,true)
	game.money.gold -= int(q.cost)
	game.parties.sync_patrols({})
	return game._ok(text)


func read(war, data: Dictionary) -> bool:
	var seen := {}
	var deployed := {}
	for key in ["camps","pending"]:
		if not data.get(key,{}) is Dictionary: return false
	for id in data.get("camps",{}):
		var s: Variant = data.camps[id]
		if not id is String or not war.garrisons.has(id) or not s is Dictionary \
				or not s.get("a") is String or not s.get("b") is String or not s.get("joined") is bool \
				or war.owner(id)!=s.b or not war.hostile(s.a,s.b) or s.a=="匈奴" \
				or war.states[s.a].seats.is_empty():
			return false
		var link: String = war.pair(s.a,s.b)
		if seen.has(link): return false
		seen[link] = true
		for k in ["rounds","acted","wall","men"]:
			if not Army._whole(s.get(k),-1 if k=="acted" else 0): return false
		if s.rounds>=6 or s.acted>s.rounds or s.wall>100 or s.men>32 or s.men<=0 \
				or (s.joined and data.allegiance!=s.a): return false
		deployed[s.a] = int(deployed.get(s.a,0))+int(s.men)
		if deployed[s.a]+war.states[s.a].army>war.states[s.a].cap: return false
		var row: Dictionary = s.duplicate()
		for k in ["rounds","acted","wall","men"]: row[k] = int(row[k])
		camps[id] = row
	for id in data.get("pending",{}):
		if not id is String or not war.garrisons.has(id) or war.owner(id)!=data.allegiance \
				or data.pending[id]!=data.allegiance or id in war.fiefs: return false
		pending[id] = data.allegiance
	return true


func destinations(game, city: String) -> Array:
	var w = game.war
	var side: String = w.allegiance
	var targets := []
	if side=="" or game.region.place(city).is_empty(): return targets
	for id: String in w.garrisons:
		if id==city: continue
		var owner: String = w.owner(id)
		var s: Dictionary = camps.get(id,{})
		var task := ""
		var rank := 0
		if s.get("b","")==side: task = "驰援"
		elif s.get("a","")==side:
			task = "围城"
			rank = 1
		elif pending.get(id,"")==side:
			task = "安置"
			rank = 2
		elif w.hostile(side,owner) and s.is_empty() and side!="匈奴" and at_front(w,w.fronts[w.pair(side,owner)])=="":
			task = "进军"
			rank = 3
		if task=="": continue
		var town: Dictionary = game.region.place(id)
		if town.kind not in ["都","城","县治"]: continue
		targets.append({"id":id,"name":town.name,"kind":task,"side":owner,"km":w._km(city,id),"rank":rank})
	targets.sort_custom(func(a,b): return a.km<b.km if a.rank==b.rank else a.rank<b.rank)
	return targets
