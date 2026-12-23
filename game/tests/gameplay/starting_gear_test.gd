extends SceneTree
## 实际出身表、装备表和旧档迁移。全程在内存中运行。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const EXPECT := {
	"poor":[300, ["qin_body_t1"]],
	"military":[1000, ["qin_body_t2","w_sword_t1","w_shield_t1"]],
	"merchant":[Rules.MERCHANT_START_GOLD, ["qin_body_t1","w_sword_t1"]]
}
var _checks := 0
var _errors := 0


func check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_errors += 1
		print("[初装] FAIL ", label)


func _fixture() -> Campaign:
	var clock := Clock.new()
	var army := Armies.new(clock)
	var rules := Rules.new(clock, army)
	var game := Campaign.new(clock, army, rules, Regions.new())
	check(army.load_catalog() and rules.setup() and game.setup(), "载入正式配置")
	return game


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	for id: String in EXPECT:
		var game := _fixture()
		var gear := game.gear
		var before := game.snapshot()
		check(not game.choose_origin(id, "unknown") and not game.choose_origin("fake", "taiwei")
				and game.snapshot() == before and game.money.gold == 0 and game.rules.origin == "", "无效选项原子拒绝")
		check(game.choose_origin(id, "tianshi") and game.money.gold == EXPECT[id][0] and game.growth.root == "tianshi", "出身与根骨 " + id)
		check(gear.carried().size() == EXPECT[id][1].size() and gear.bag.stock.is_empty(), "战装和行囊按出身发放 " + id)
		var alternate := gear.snapshot_for(Gear.CIVIL)
		check(alternate.equipped=={"身":"qin_body_t1"} and alternate.stock.is_empty(),"另发独立便服 "+id)
		for item in EXPECT[id][1]:
			check(gear.worn(item) and gear.bag.total(item) == 1, "穿戴 " + item)
		check(gear.drawn == ("empty" if id == "poor" else "side") and gear.shield_ready() == (id == "military"), "主手副手 " + id)
		var snap := game.snapshot()
		check(not game.choose_origin("merchant", "ziwei") and game.snapshot() == snap and game.money.gold == EXPECT[id][0], "不可重选")
		var loaded := _fixture()
		check(loaded.rules.restore(_json(game.rules.snapshot())) and loaded.restore(_json(snap))
				and loaded.snapshot() == snap and not loaded.choose_origin(id, "taiwei"), "跨实例读档只发一次 " + id)
		print("[初装] ", id, " ", game.money.gold, " 钱 ", gear.rack(), " ", gear.drawn, " 盾=", gear.shield_ready())
		if id == "poor":
			check(not gear.draw("back") and not gear.draw("w_greatsword_t1") and gear.next_main() == "", "无装备不能凭空出剑")
		if id == "military":
			_rack(game)
	var bad := _fixture()
	bad._starting.military.append("missing")
	check(not bad.choose_origin("military", "ziwei") and bad.gear.carried().is_empty() and bad.money.gold == 0
			and bad.rules.origin == "" and bad.growth.root == "", "发放至一半失败整笔回滚")
	_migrate()
	_shield_turn()
	print("[初装] 核对 ", _checks, " 项，失败 ", _errors)
	print("[初装] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _json(data: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(data, "", true, true))


func _rack(game: Campaign) -> void:
	var gear := game.gear
	for item in ["w_bow_t1","w_arrow_t1"]:
		check(gear.add(item) and gear.put_on(item), "单独占格 " + item)
	check(gear.rack().size() == 4 and gear.has_arrows() and gear.drawn == "bow" and not gear.shield_ready(), "剑盾弓箭四格")
	var original := gear.snapshot()
	var weight := gear.weight()
	for i in 20:
		check(game.execute("", "draw", gear.next_main()).ok and gear.drawn == ("side" if i % 2 == 0 else "bow")
				and gear.shield_ready() == (i % 2 == 0), "仅轮换主手")
	check(gear.snapshot() == original and gear.weight() == weight and not gear.shield_ready(), "轮换不复制物品、箭袋与盾互不干扰")
	check(game.execute("", "quiver").ok and gear.quiver == "rear" and game.execute("", "draw", gear.next_main()).ok, "后腰箭袋")
	check(game.execute("", "shield").ok and not gear.shield_ready() and gear.worn("w_shield_t1"), "收盾留在携行格")
	check(game.execute("", "draw", "empty").ok and gear.drawn == "empty" and gear.restore(_json(gear.snapshot())), "收纳中读档")
	check(game.execute("", "draw", gear.primary()).ok and not gear.shield_ready() and gear.primary() == "w_sword_t1", "拔出时保持收盾")
	check(gear.add("w_sword_t2") and not gear.put_on("w_sword_t2"), "携行已满不暗中卸下")
	check(game.execute("", "wear", "w_sword_t2", "武3").ok and gear.primary() == "w_sword_t2"
			and gear.bag.count("w_bow_t1") == 1 and gear.bag.count("w_sword_t2") == 0, "替换一格，旧件回到行囊")
	check(gear.draw(gear.next_main()) and gear.primary() == "w_sword_t1" and gear.draw(gear.next_main())
			and gear.primary() == "w_sword_t2", "两把同类武器按实物轮换")
	check(gear.remove("w_sword_t2") and gear.primary() == "w_sword_t1" and gear.remove("w_sword_t1") and gear.drawn == "empty", "卸下最后主手")
	check(gear.put_on("w_bow_t1") and gear.bag.count("w_bow_t1") == 0 and gear.remove("w_arrow_t1") and not gear.has_arrows(), "重新入格且箭袋独立")
	var safe := gear.snapshot()
	for pair in [["main","w_sword_t2"], ["stowed",2], ["arrows","w_shield_t1"], ["shield","w_arrow_t1"], ["quiver","left"]]:
		var invalid := safe.duplicate(true)
		invalid[pair[0]] = pair[1]
		check(not gear.restore(invalid) and gear.snapshot() == safe, "错误选择不覆盖 " + pair[0])
	var duplicate := safe.duplicate(true)
	duplicate.equipped["武3"] = "w_bow_t1"
	check(not gear.restore(duplicate) and gear.snapshot() == safe, "同一物品不能重复装备")
	check(gear.add("w_sword_t3") and gear.put_on("w_sword_t3") and gear.add("w_shield_t2") and gear.put_on("w_shield_t2"), "双盾")
	check(gear.switch_shield() and not gear.use_shield and gear.switch_shield() and gear.shield_id() == "w_shield_t1"
			and gear.switch_shield() and gear.shield_id() == "w_shield_t2", "盾牌与空副手成环")


func _shield_turn() -> void:
	var game := _fixture()
	var gear := game.gear
	for item in ["w_sword_t1", "w_greatsword_t1", "w_shield_t1", "w_spear_t1"]:
		check(gear.add(item) and gear.put_on(item), "入格 " + item)
	check(gear.drawn == "pole" and gear.shield_ready(), "单手长杆配盾")
	check(gear.draw("w_greatsword_t1") and not gear.shield_ready(), "双手自动收盾")
	check(gear.switch_shield() and gear.drawn == "empty" and gear.shield_ready(), "切盾让出右手")
	var held := gear.snapshot()
	check(gear.restore(_json(held)) and gear.shield_ready() and gear.next_main() == "w_spear_t1", "读档保留左手和下一顺位")
	check(gear.switch_shield() and not gear.shield_ready() and gear.next_main() == "w_spear_t1", "再次收盾保留顺位")
	check(gear.switch_shield() and gear.draw(gear.next_main()) and gear.shield_ready() and gear.drawn == "pole", "上滚跳过原双手、矛盾同持")
	check(gear.draw("empty") and not gear.shield_ready() and gear.next_main() == "w_spear_t1", "普通收纳不跳号")
	check(gear.draw("w_greatsword_t1") and gear.select_extra("w_shield_t1") and gear.shield_ready(), "行囊取盾与滚轮一致")
	check(gear.remove("w_shield_t1") and not gear.shield_ready() and gear.next_main() == "w_spear_t1", "卸盾后无幽灵挂件")
	held.erase("off_mode")
	check(gear.restore(held) and not gear.shield_ready() and gear.next_main() == "w_greatsword_t1", "旧二版存档保持普通收纳")
	check(gear.remove("w_spear_t1") and gear.remove("w_sword_t1") and gear.draw("w_greatsword_t1")
			and gear.switch_shield() and gear.next_main() == "w_greatsword_t1", "唯一主手回绕")


func _migrate() -> void:
	var game := _fixture()
	var gear := game.gear
	var old := {"v":1, "stock":{}, "equipped":{"武1":"w_sword_t1","武2":"w_shield_t1"},
			"dur":{"w_sword_t1":12,"w_shield_t1":87},"used":{},"drawn":"side","last_drawn":"side","use_shield":true,"quiver":"back"}
	check(gear.restore(_json(old)) and gear.shield_ready() and not gear.snapshot().has("dur"), "旧档剑盾状态")
	check(gear.quiver == "rear" and gear.snapshot().quiver == "rear" and old.quiver == "back", "旧一版背挂迁移为后腰，原档不变")
	var recent := gear.snapshot()
	recent.quiver = "back"
	check(gear.restore(recent) and gear.snapshot().quiver == "rear", "旧版背挂只在读档时迁移")
	old.drawn = "back"
	old.last_drawn = "back"
	check(gear.restore(old) and gear.drawn == "empty" and gear.next_main() == "w_sword_t1" and not gear.worn("w_greatsword_t1"), "旧虚拟备用不造物")
	check(game.rules.choose("military") and game.restore(Campaign.empty_snapshot()) and not game.choose_origin("military", "ziwei")
			and gear.carried().is_empty() and game.money.gold == 1000, "早期已选出身存档不补发")
