extends SceneTree
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Recruits := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		print("[势力战局] FAIL ", message)
		failures += 1


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	var clock := Clock.new()
	var army := Armies.new(clock)
	var rules := Recruits.new(clock, army)
	var regions := Regions.new()
	var game := Campaign.new(clock, army, rules, regions)
	regions.load_world(clock, true)
	clock.set_country("秦")
	check(army.load_catalog() and rules.setup() and game.setup() and rules.choose("merchant") and game.growth.select("ziwei"), "读取正式配置")
	var war := game.war
	check(war.hostile("秦", "楚") and not war.hostile("秦","罗马") and war.fronts.size() == regions.starting_edges.size(), "初始邻接与战争")
	check(game.execute("xianyang","serve").ok and war.attitude("秦")=="友军" and war.attitude("楚")=="敌对", "军籍决定敌我")
	check(war.grant_fief("xianyang") and not war.grant_fief("xianyang") and not war.grant_fief("chen"), "封地须有军籍且属本国，不能重复受封")
	check(not game.execute("chen","serve").ok and game.execute("xianyang","leave").ok and war.attitude("楚")=="中立", "不能直接改投敌军")
	check(war.fiefs.is_empty() and war.treaties[war.pair("楚","项氏")].kind=="ally" and war.treaties[war.pair("秦","南越")].kind=="pact","离籍交还封地，新局读取同盟与协约")
	check(war.treaty("秦","罗马","pact") and war.treaty("楚","罗马","ally") and not war.treaty("秦","楚","ally"), "协约与同盟独立，交战不可订盟")
	check(war.serve("秦"),"以军籍登记跨国交易")
	war.commerce("罗马",87,26)
	var trade: Dictionary = war.history[war.pair("秦","罗马")]
	check(trade.exports == [26,87] and trade.sales == [1,1] and war.serve(""),"进口和出口独立计数")
	var rome: Dictionary = war.states["罗马"].duplicate(true)
	var remote: Dictionary = war.fronts[war.pair("罗马","迦太基")].duplicate(true)
	clock.advance(Clock.DAY * 6.5)
	check(war.states["罗马"] == rome and war.fronts[war.pair("罗马","迦太基")] == remote, "不补算远方")
	check(war.fronts[war.pair("秦","楚")].round == 3 and war.states["秦"].turn == 6, "本国与邻国共同运行")
	check(war.reports.size() > 3 and war.reports[0].at > war.reports[-1].at, "等待期间按事件实际时刻记录")
	var battles: Dictionary = war.history[war.pair("秦","楚")]
	check(battles.wins[0]+battles.wins[1] > 0 and battles.losses[0]+battles.losses[1] == war.fronts[war.pair("秦","楚")].casualties,"按阵营记胜场与伤亡")
	var before: Dictionary = war.snapshot()
	clock.set_country("罗马")
	clock.advance(Clock.DAY)
	check(war.fronts[war.pair("罗马","迦太基")].round == 0 and war.states["罗马"].turn == 1, "到远国后从冻结点接着走")
	check(war.snapshot().states["秦"] == before.states["秦"], "离开后本国停止")
	clock.set_country("秦")
	var source := {"id":"xianyang","kind":"都","faction":"秦","routes":range(14)}
	var entry: Dictionary = rules.visit(source)[0]
	rules.economy.gold = 6000
	check(rules.hire(entry), "易主前招募")
	clock.advance(Clock.DAY * 0.5)
	check(war.capture("xianyang","楚") and regions.place("xianyang").country == "楚" and rules.next_refill("xianyang") == 720, "易主与进度迁移")
	clock.set_country("楚")
	clock.advance(Clock.DAY * 0.5)
	check(rules.visit(source).size() == 12 and rules.quote(rules.visit(source)[0]).faction.begins_with("秦"),"保持本地兵源")
	var saved := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved,"",true,true))) and game.snapshot() == saved, "领地、战报、进度全量回读")
	var broken := saved.duplicate(true)
	broken.war.posts.xianyang[1] = -10
	check(not game.restore(broken) and game.snapshot() == saved, "拒绝损坏的驻军")
	var damaged := saved.duplicate(true)
	damaged.war.history[war.pair("秦","楚")].wins[0] = -1
	check(not game.restore(damaged) and game.snapshot()==saved,"异常战绩不能写入存档")
	var old := saved.duplicate(true)
	for key in ["history","treaties","fiefs"]:
		old.war.erase(key)
	check(game.restore(old) and game.war.treaties.is_empty() and game.war.history.is_empty() and game.war.fiefs.is_empty(),"兼容更新前的战局，不追加条约和封地")
	var legacy := saved.duplicate(true)
	legacy.erase("war")
	check(game.restore(legacy) and regions.place("xianyang").country == "秦","旧档初始城权")
	var pool := {"id":"unassigned", "kind":"县治", "faction":"", "routes":range(8)}
	check(rules.visit(pool).size() == 6 and rules.restore(rules.snapshot()), "无主县可募乡兵与读档")
	print("[势力战局] %s　核对%d项，%d势力 / %d条战线 / %d处驻军" % ["PASS" if failures==0 else "FAIL", checks,war.states.size(),war.fronts.size(),war.garrisons.size()])
	quit(0 if failures==0 else 1)
