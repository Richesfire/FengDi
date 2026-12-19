extends SceneTree
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Recruits := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Field := preload("res://scripts/world/field_parties.gd")
const Battle := preload("res://scripts/world/field_battle.gd")
const HERE := Vector2(109.2,34.4)
const UNIT := "qin_t2_01"
const BANDIT := "outlaw_t1_01"
var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		print("[遭遇结算] FAIL ", message)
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
	_patrols(game)
	var field := game.parties
	var battle := game.battle
	var war := game.war
	var guard := field.ensure("p","patrol","秦","秦",HERE,"xianyang")
	var scout := field.ensure("s","vanguard","秦","楚",HERE,"xianyang")
	var outlaw := field.ensure("o","outlaw","秦","",HERE)
	var extra := field.ensure("e","deserter","秦","",HERE)
	check(not guard.is_empty() and not scout.is_empty() and not outlaw.is_empty(), "三个来源")
	check(not battle.begin("p",{},HERE) and not battle.begin("s",{},HERE), "不向中立军擅自开战")
	check(game.execute("xianyang","serve").ok and field.status(guard)=="友军" and field.status(scout)=="敌对", "军籍与战线")
	check(field.approach(outlaw,60,0.5)=="追击" and field.approach(outlaw,60,99.0)=="避战", "主动追击和避战")
	check(field.power({UNIT:1},60) == field.power({BANDIT:4},60) and field.power({UNIT:1},60,true,0.5) < field.power({UNIT:1},60), "兵阶平方与夜间坡地")
	check(army.add_troops("player",UNIT,63) and army.register("hero.test","韩青","hero",26,"player"), "正规军和独立英雄")
	outlaw.units = {BANDIT:5}
	check(battle.begin("o",{UNIT:2},HERE) and not battle.begin("o",{},HERE), "仅锁定已集合的出场者一次")
	game.active_battle = true
	check(army.available(UNIT)==2 and battle.remaining("player")==62 and Field.count(battle.current.deployed)==Battle.LIMIT-1, "跑出城的新兵不重复，预备队仍计入军力")
	check(battle.fallen("player",UNIT) and battle.fallen("player","hero.test",true) and not battle.fallen("player","hero.test",true), "战亡只登记一次")
	check(battle.call_reserves().size()==2 and battle.call_reserves().is_empty(), "普通兵递补，存活英雄占位")
	check(not battle.reinforce("p",5001.0) and battle.reinforce("p",100.0) and not battle.reinforce("p",90.0), "远队不可瞬移，同一友军只增援一次")
	var initial_guard: int = war.garrisons.xianyang.men
	var initial_army: int = war.states["秦"].army
	check(battle.fallen("p",guard.units.keys()[0]),"城防援军独立登记战损")
	check(not battle.reinforce("s",10.0), "双方都敌视的第三方不能算成队友")
	check(battle.finish(game,"victory",HERE).is_empty(), "敌军仍有战力不可结算胜利")
	clock.advance(11.0)
	check(not battle.reinforce("e",2.0), "十分钟后不能增援")
	check(battle.fallen("o",BANDIT,false,true), "钝击留下俘虏")
	battle.current.wounds["player:"+UNIT+":1"] = 21.0
	var save := game.snapshot()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(save,"",true,true))
	check(game.restore(decoded) and game.active_battle, "战中存档重新加载")
	# 城外驻点与队伍偏移已规整，完整快照须保持一致。
	var restored := game.snapshot()
	check(save.field_parties == restored.field_parties, "野外驻点和队列严格回读")
	check(Vector2(restored.battle.current.lon,restored.battle.current.lat)==HERE,"战场中心无漂移")
	save.battle.current.lon = restored.battle.current.lon
	save.battle.current.lat = restored.battle.current.lat
	check(restored==save,"交战队列、活口、伤势和俘虏读回")
	for key in ["serial","lost","deployed","stunned","friends","wounds"]:
		var bad := save.duplicate(true)
		var c: Dictionary = bad.battle.current
		match key:
			"serial": c.serial+=1
			"lost": c.lost.player[UNIT]=120
			"deployed": c.deployed[UNIT]=63
			"stunned": c.stunned.o[BANDIT]=6
			"friends": c.friends.append("o")
			"wounds": c.wounds["player:"+UNIT+":1"]=-4
		check(not game.restore(bad) and game.snapshot()==save,"拒绝破损交战记录 " + key)
	battle = game.battle
	field = game.parties
	war = game.war
	for i in 3: check(battle.fallen("o",BANDIT),"匿名士兵减员")
	check(battle.routed(true,44), "低士气且不足三成触发溃散")
	var old_money := game.money.gold
	var result := battle.finish(game,"victory",HERE)
	check(war.garrisons.xianyang.men == initial_guard-1 and war.states["秦"].army == initial_army and result.detail.contains("咸阳驻军损失1人"), "援军只扣本城驻军，战报列出余数")
	check(result.won and result.captured==2 and battle.captives.get(BANDIT)==2 and result.lost==1, "俘获一名倒地和一名溃兵")
	check(not army.profile("hero.test").alive and army.soldier_count()==62 and army.pending_battle("player").is_empty(),"士兵和独立人物分别记账")
	check(game.money.gold==old_money+result.money and result.dropped and game.ground.pieces.size()==1 and battle.finish(game,"victory",HERE).is_empty(), "只落一次战利品")
	check(not game.execute("","ransom",BANDIT).ok and not game.execute("xianyang","exchange",BANDIT).ok and battle.captives[BANDIT]==2, "野外不办理、没人失陷不能换人")
	check(battle.begin("e",{},HERE), "另一场遭遇")
	game.active_battle = true
	var broken := battle.finish(game,"defeat",HERE)
	check(not broken.won and broken.missing==UNIT and army.soldier_count()==61 and battle.missing[UNIT]==1, "战败失陷只扣一人")
	var after_loss := game.snapshot()
	check(game.restore(after_loss) and game.battle.missing[UNIT]==1,"失陷名册随档")
	battle = game.battle
	field = game.parties
	war = game.war
	check(game.execute("xianyang","exchange",BANDIT).ok and army.soldier_count()==62 and battle.missing.is_empty(), "一换一领回我方士兵")
	old_money = game.money.gold
	check(game.execute("xianyang","ransom",BANDIT).ok and game.money.gold==old_money+65 and not game.execute("xianyang","ransom",BANDIT).ok,"收赎不重复")
	battle.captives = {BANDIT:1}
	check(game.execute("xianyang","recruit_captive",BANDIT).ok and army.available(BANDIT)==1 and battle.captives.is_empty(), "招降写入真实名册")
	check(field.groups.o.units.is_empty(), "清剿后保留空驻地")
	clock.set_country("罗马")
	clock.advance(7.0*Clock.DAY)
	check(field.ensure("o","outlaw","秦","",HERE).units.is_empty(), "冻结区不提前复生")
	clock.set_country("秦")
	clock.advance(2.0*Clock.DAY)
	check(not field.ensure("o","outlaw","秦","",HERE).units.is_empty(), "在当地冷却后刷新")
	check(battle.begin("o",{},HERE), "重新遭遇")
	game.active_battle = true
	var count := army.soldier_count()
	var retreat := battle.finish(game,"retreat",HERE)
	check(not retreat.won and army.soldier_count()==count and battle.missing.is_empty() and retreat.money==0, "主动退却不拿钱、不凭空扣人")
	var left := field.ensure("fightA","patrol","秦","秦",HERE)
	var right := field.ensure("fightB","outlaw","秦","",HERE)
	left.units = {UNIT:6}
	right.units = {BANDIT:4}
	var clash := field.clash(left,right)
	check(clash.get("winner")=="fightA" and right.units.is_empty() and field.clash(left,right).is_empty(), "无玩家时巡军清剿，不能重复结算")
	var line: Dictionary = war.fronts[war.pair("秦","楚")]
	war._peace(line)
	check(not field.is_active(field.groups.s), "停战撤掉敌国游军")
	check(war.capture("xianyang","楚") and not field.is_active(field.groups.p), "据点易主，原守军撤走")
	var carry := game.snapshot()
	var bad_save := carry.duplicate(true)
	bad_save.field_parties.groups.o.lon=300
	check(not game.restore(bad_save) and game.snapshot()==carry,"经度损坏不污染现档")
	for n in 240:
		field.ensure("wander%d"%n,"raider","无名","",HERE)
	check(field.groups.size()<=Field.MAX_RECORDS and game.restore(game.snapshot()), "野外记录有上限，无主之地可以存读")
	print("[遭遇结算] %s　核对%d项，失败%d" % ["PASS" if failures==0 else "FAIL",checks,failures])
	quit(0 if failures==0 else 1)


func _patrols(game: Campaign) -> void:
	var initial := game.snapshot()
	var gold := game.money.gold
	var field := game.parties
	var war := game.war
	var guard: Dictionary = war.garrisons.xianyang
	var army: Dictionary = war.states["秦"]
	var before: int = army.army
	guard.men = 3
	var at := Vector2(108.692779541016,34.33)
	var a := field.ensure("test.a","patrol","秦","秦",at,"xianyang")
	var b := field.ensure("test.b","patrol","秦","秦",HERE,"xianyang")
	check(Field.count(a.units) == 3 and b.units.is_empty(), "同城各门合计不超过现有守军")
	a.dx = -127.123456789123
	a.dz = 26.012345678991
	var start := field.snapshot()
	check(a.lon == at.x and a.dx == -127.123456789123 and absf(start.groups["test.a"].lon-at.x)<1e-9, "取快照不改运行时位置")
	var replica := Field.new(game._clock, game.armies, war)
	var current := start
	for i in 12:
		check(replica.restore(JSON.parse_string(JSON.stringify(current,"",true,true))),"野外存档连续回读 %d"%i)
		current = replica.snapshot()
	check(current == start and Vector2(current.groups["test.a"].lon,current.groups["test.a"].lat)==at, "连续存读十二次，坐标与米制偏移不漂移")
	guard.men = 1
	field.sync_patrols({})
	check(Field.count(a.units)==1 and guard.men==1 and army.army==before,"战略守军已减员，巡队收拢不二次扣人")
	var outlaw := field.ensure("test.raid","outlaw","秦","",at)
	outlaw.units = {BANDIT:10}
	a.units = {UNIT:1}
	var clash := field.clash(a,outlaw)
	check(clash.get("loser") == a.id and guard.men == 0 and army.army==before,"自动遭遇也影响据点，机动兵力不重复扣除")
	check(not field.settle(a.id,{UNIT:1},true) and guard.men==0,"已清空的巡队不能重复减员")
	guard.men = 6
	var c := field.ensure("test.c","patrol","秦","秦",at,"xianyang")
	c.units = {UNIT:5}
	check(war.serve("楚") and game.battle.begin(c.id,{},at),"玩家迎战城防巡军")
	game.active_battle = true
	for n in 4:
		check(game.battle.fallen(c.id,UNIT,false,n==0),"登记巡军伤亡 %d"%n)
	var outcome := game.battle.finish(game,"victory",at)
	check(outcome.get("captured")==2 and guard.men==1 and army.army==before,"击晕者只扣一次，额外扣一名被俘溃兵")
	guard.men = 5
	var d := field.ensure("test.d","patrol","秦","秦",at,"xianyang")
	var losses: Dictionary = d.units.duplicate()
	check(war.capture("xianyang","楚") and not field.is_active(d),"易主后旧巡军失效")
	var after: int = guard.men
	check(field.settle(d.id,losses,true) and guard.men==after and army.army==before,"旧部战损不扣新守军")
	game.money.gold = gold
	check(game.restore(initial) and game.snapshot()==initial,"独立演练还原世界")
