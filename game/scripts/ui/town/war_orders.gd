extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 城务中的军令页。金额和出兵人数只作预览，执行时重新读取当前聚落和战局。
const CAPTION := {
	"invest":["发兵围城","调本国机动兵至多 32 人。守军停止每日征补。"],
	"storm":["强攻城门","亲兵出阵，破坏城防并杀伤守军。城防越强，我军伤亡越大。"],
	"sap":["掘壕破垒","削弱城防 30 点以上。工机越高，破坏越多。"],
	"lift":["撤围","幸存的围军返回本国。放弃本轮攻势。"],
	"sortie":["出城突击","亲兵出阵打击围营。敌人越多，突击风险越高。"],
	"repair":["抢修城防","修复至少 30 点城防。工机越高，修复越多。"],
	"relief":["开仓安民","资助城中百姓，声望 +3，部队士气 +8。"],
	"fortify":["调兵留守","从本国机动兵中再调至多 12 人补入驻军。"],
	"petition":["请封此城","需声望 10。城邑记入你的封地，离籍或失守后交还。"],
	"peace":["议和","解除双方围城，进入八轮休战。久战与口才可降低费用。"],
	"pact":["签订协约","双方互不侵犯。条约存续时不会自行开战。"],
	"ally":["缔结同盟","盟军视你为友军，可在野战中增援。对方的条约仍然有效。"],
	"break":["解除条约","退出同盟或协约，声望 −2，对方好感 −10。"],
	"declare":["提请宣战","两国军队转为敌对。需声望 8，休战期及有约时不可用。"],
}
var confirm := ""
var selected := ""
var viewing_map := false


func _choose(book, target: String) -> void:
	selected = target
	confirm = ""
	book._rebuild(true)


func _order(book, op: String, target: String) -> void:
	if confirm != op:
		confirm = op
		book._rebuild(true)
		book._message("再次点击确认执行。点「取消」可以收回军令。", book.WARN)
		return
	confirm = ""
	book._send("war_order",op,target)


func _orders(book, ids: Array, target := "") -> void:
	var game = book._game
	var y := 172
	for op: String in ids:
		var row: Array = CAPTION[op]
		var q: Dictionary = game.war.council.describe(game,book.city.id,op,target)
		var active := confirm==op and bool(q.ok)
		var title: String = ("确认" if active else "") + row[0]
		if q.get("cost",0)>0: title += "　%d 钱" % q.cost
		book._rect(book._body,380,y,688,73,Color("382c22") if active else Color("272722"))
		var b: Button = book._button(book._body,"Order_"+op,title,391,y+12,214,49,_order.bind(book,op,target),active,not q.ok)
		b.tooltip_text = row[1] if q.ok else q.message
		if active:
			book._button(book._body,"CancelOrder","取消",970,y+13,88,47,_choose.bind(book,selected))
		var body: String = row[1] if q.ok else q.message
		book._note(book._body,body,620,y+12,335 if active else 434,58,16,book.INK if q.ok else book.MUTED)
		y += 85


func _meter(book,x:int,y:int,value:int,cap:int,color:Color) -> void:
	book._rect(book._body,x,y,207,5,Color("4c4437"))
	book._rect(book._body,x,y,207*clampf(float(value)/maxi(1,cap),0,1),5,color)


func _routes(book) -> void:
	viewing_map = not viewing_map
	confirm = ""
	book._rebuild(false)


func _targets(book, caption := "可赴战场") -> void:
	var game = book._game
	var targets: Array = game.war.council.destinations(game,book.city.id)
	book._label(book._body,caption,380,149,675,44,19,book.GOLD)
	if targets.is_empty():
		book._note(book._body,"辖境内暂时无须救援的城池。若已投效，可在本国城镇查看相邻势力和条约。",385,215,650,95)
		return
	var speed: float = game.speed(book._hero.riding)
	var stack: Control = book._scroll_body(380,207,696,216,targets.size()*70)
	for i in targets.size():
		var item: Dictionary = targets[i]
		var y := i*70
		book._rect(stack,0,y,670,61,Color("2d2a23"))
		book._label(stack,item.kind+"　"+item.name,13,y+9,255,43,18,book.GOLD)
		var eta := "无法行军" if speed<=0 else "约 %.1f 日" % (item.km/speed)
		book._label(stack,"%s　·　%.1f 公里" % [item.side,item.km],262,y+4,237,27,16)
		book._label(stack,eta,262,y+30,237,27,15,book.MUTED)
		book._button(stack,"March_"+item.id,"前往此地",514,y+10,143,40,func(): book.journey.emit(item.id),false,speed<=0)
	book._message("行军消耗时间和补给。抵达时战局可能已有变化。")


func orders(book) -> void:
	var game = book._game
	var w = game.war
	var city: String = book.city.id
	var side: String = w.allegiance
	var g: Dictionary = w.garrisons.get(city,{})
	var s: Dictionary = w.council.camps.get(city,{})
	var ready: int = game.armies.soldier_count()-game.armies.wounded()
	var home: String = w.owner(city)
	var note := "军籍　%s\n可战　%d 人　　 负伤　%d 人\n士气　%d　　　 声望　%d" % [
			"自由身" if side=="" else side,ready,game.armies.wounded(),game.morale,w.renown]
	if side!="": note += "\n本国机动兵　%d 人" % w.states[side].army
	if not s.is_empty() and side in [s.a,s.b]:
		note += "\n\n" + ("击败城外巡军，城防 −25。" if side==s.a else "击败城外游军，迫退至多 8 人。")
	elif w.council.pending.has(city):
		note += "\n\n新领城池，择一策安顿军民。"
	else:
		note += "\n\n投效后可驰援本国城池，或率部前往敌方军镇发起围攻。"
	book._ledger("行军簿",note)
	if not s.is_empty() and side in [s.a,s.b]:
		book._button(book._body,"TrackSiege","追踪城外巡军" if side==s.a else "追踪截粮目标",52,281,273,39,book._send.bind("siege_guide"))
	book._button(book._body,"WarRoster","查看队伍",52,359,273,44,func(): book.roster_requested.emit())
	var title: String = book.city.name + "　·　" + ("无驻军" if g.is_empty() else home+"驻防")
	if not s.is_empty(): title = "%s围%s　·　第 %d 轮" % [s.a,book.city.name,s.rounds+1]
	if w.council.pending.has(city) and s.is_empty(): title = book.city.name+"　·　战后安置"
	book._label(book._body,title,380,5,678,46,24,book.GOLD)
	var capacity := int(g.get("cap",0))
	var values := [["驻军",int(g.get("men",0)),capacity,book.OK],["围军",int(s.get("men",0)),32,book.WARN],["城防",int(s.get("wall",100 if capacity else 0)),100,book.GOLD]]
	for i in 3:
		var stat: Array = values[i]
		var x := 380+i*234
		book._label(book._body,"%s　%d / %d" % [stat[0],stat[1],stat[2]],x,55,218,34,17)
		_meter(book,x,96,stat[1],stat[2],stat[3])
	if side=="":
		book._note(book._body,"你尚未投效。先回「当地长官」登记军籍，城外仍可自由清剿盗匪。",380,139,670,97,18)
		return
	if not s.is_empty() or w.council.pending.has(city) or (w.hostile(side,home) and not g.is_empty()):
		book._button(book._body,"OtherFronts","返回本城" if viewing_map else "其他战场",896,7,170,38,_routes.bind(book))
	if viewing_map:
		_targets(book)
		return
	if not s.is_empty():
		var f: Dictionary = w.fronts[w.pair(s.a,s.b)]
		var hours := ceili((w.TURN-f.phase)/60.0)
		book._label(book._body,"距下轮约 %d 时　·　每轮一令　·　围军粮秣最多维持六轮" % hours,380,115,695,39,17,book.MUTED)
		if side==s.a: _orders(book,["storm","sap","lift"])
		elif side==s.b: _orders(book,["sortie","repair"])
		else: book._message("此战与你的军籍无关。")
		if side in [s.a,s.b]: book._message("回到街道按 %s 等待可推进战局。城防耗尽且驻军不超过围军一半时，守军将降。"%Keys.caption("wait"))
	elif w.council.pending.has(city):
		book._label(book._body,"以下三策只可择一，决定会记入军报。",380,115,670,40,17,book.MUTED)
		_orders(book,["relief","fortify","petition"])
	elif w.hostile(side,home) and not g.is_empty():
		var elsewhere: String = w.council.at_front(w,w.fronts[w.pair(side,home)])
		if elsewhere!="":
			_targets(book,"本线战事已转至%s，可改赴前线" % game.region.place(elsewhere).name)
			return
		book._label(book._body,"开战须有 4 名可战士兵、30 士气及 12 名本国机动兵。",380,115,670,40,17,book.MUTED)
		_orders(book,["invest"])
	else:
		_targets(book)


func envoy(book) -> void:
	var game = book._game
	var w = game.war
	var side: String = w.allegiance
	var list := []
	for other: String in game._clock.neighbors(side) if side!="" else []:
		if w.fronts.has(w.pair(side,other)) and w.states.has(other) and not w.states[other].seats.is_empty(): list.append(other)
	list.sort()
	if side.is_empty() or w.owner(book.city.id)!=side or list.is_empty():
		book._ledger("使节","由本国长官代拟国书。")
		book._note(book._body,"请先投效一国，再到本国城镇与相邻势力交涉。当前没有可受理的使节事务。",383,66,656,134,20,book.GOLD)
		return
	if selected not in list: selected = list[0]
	book._rect(book._body,32,12,314,419,Color("2e261c"))
	book._label(book._body,side+"　·　相邻势力",52,25,271,42,22,book.GOLD)
	var scroll: Control = book._scroll_body(49,78,287,340,48*list.size())
	for i in list.size():
		var other: String = list[i]
		var tag: String = "交战" if w.hostile(side,other) else {"ally":"同盟","pact":"协约"}.get(w.treaties.get(w.pair(side,other),{}).get("kind",""),"中立")
		book._button(scroll,"SendTo_"+other,other+"　·　"+tag,0,48*i,258,42,_choose.bind(book,other),other==selected)
	var key: String = w.pair(side,selected)
	var f: Dictionary = w.fronts[key]
	var relation: String = w.treaties.get(key,{}).get("kind","")
	book._label(book._body,side+"　与　"+selected,380,14,668,47,25,book.GOLD)
	book._label(book._body,"我方声望 %d　　对方好感 %+d　　机动兵 %d 对 %d" % [w.renown,w.relation.get(selected,0),w.states[side].army,w.states[selected].army],380,69,682,40,18)
	var info := "已交锋 %d 轮　·　累计伤亡 %d 人" % [f.engaged,f.casualties] if f.war else "休战剩余 %d 轮" % f.truce if f.truce else "两国尚未交兵"
	book._label(book._body,info,380,116,682,35,17,book.MUTED)
	_orders(book,["peace"] if f.war else ["ally","break"] if relation=="pact" else ["break"] if relation=="ally" else ["pact","declare"],selected)
	book._message("条约与战事会影响野外敌我关系。每一轮相当于两日当地战局时间。")
