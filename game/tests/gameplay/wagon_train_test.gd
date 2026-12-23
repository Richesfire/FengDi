extends SceneTree
## 只用内存，覆盖没有马车、两车互不串货、堆叠、超载、旧档和异常输入。
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const HOME := "xianyang"
const COAT := "qin_body_t1"
const ITEM := "w_greatsword_t1"
var clock := Clock.new()
var armies := Armies.new(clock)
var rules := Rules.new(clock,armies)
var places := Regions.new()
var game := Campaign.new(clock,armies,rules,places)
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func verify(valid: bool,label: String) -> void:
	checks += 1
	if not valid:
		print("[马车] FAIL ",label)
		failures += 1


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	places.load_world(clock,true)
	verify(armies.load_catalog() and rules.setup() and game.setup() and game.choose_origin("merchant","ziwei"),"新局")
	var gear := game.gear
	verify(gear.add(ITEM) and gear.add(ITEM) and gear.add(ITEM),"三个散件")
	var before := game.snapshot()
	verify(not game.transfer_cargo(1,ITEM,true).ok and not game.transfer_cargo(1,ITEM,false).ok and game.snapshot()==before,"没车没有货物")
	verify(not game.execute(HOME,"food",game.money.food_ids()[0]).ok,"没车不能储粮")
	verify(game.execute(HOME,"pack").ok and game.carts==0 and game.personal_capacity()==40,"有驮具也没有车")
	verify(not game.execute("","cart").ok and not game.transfer_cargo(1,ITEM,true).ok,"城外不能买车，不能无车装货")
	verify(game.execute(HOME,"cart").ok and game.execute(HOME,"cart").ok and game.carts==2,"两辆车")
	verify(game.capacity()==340 and is_equal_approx(game.speed(),22),"五档速度与容量")
	var weight := game.total_load()
	verify(not game.transfer_cargo(2,COAT,true).ok and gear.worn(COAT),"不取身上的装备")
	for n in [-1,0,3]:
		verify(not game.transfer_cargo(n,ITEM,true).ok and not game.transfer_cargo(n,ITEM,false).ok,"车号越界")
	verify(not game.transfer_cargo(1,"missing",true).ok and not game.transfer_cargo(1,"food_grain",false).ok,"无效品类")
	game.active_battle = true
	verify(not game.transfer_cargo(1,ITEM,true).ok,"战斗期间不能存取")
	game.active_battle = false
	verify(game.transfer_cargo(2,ITEM,true).ok and game.train.quantity(2,ITEM)==1,"第二车装入一件")
	verify(game.transfer_cargo(1,ITEM,true).ok and game.train.quantity(1,ITEM)==2 and game.train.quantity(2,ITEM)==2 and gear.bag.count(ITEM)==1,"两辆共用库存")
	verify(game.transfer_cargo(1,ITEM,true).ok and not game.transfer_cargo(1,ITEM,true).ok and not gear.put_on(ITEM),"不能从车上直接穿戴")
	verify(gear.bag.count(ITEM)==0 and not gear.sell(ITEM,0) and is_equal_approx(weight,game.total_load()),"不能隔车出售，负重守恒")
	verify(game.execute(HOME,"food",game.money.food_ids()[0]).ok and game.food.size()==1 and game.train.manifest().size()==1,"军粮独立记账")
	before = game.snapshot()
	var back: Dictionary = JSON.parse_string(JSON.stringify(before,"",true,true))
	verify(game.restore(back) and game.snapshot()==before and game.train.quantity(2,ITEM)==3 and game.train.load_of(1)==7.5,"双车跨档")
	var split := before.duplicate(true)
	var arrow := "w_arrow_t1"
	split.cargo = {"1":{ITEM:2,arrow:1},"2":{ITEM:1,arrow:2}}
	split.cargo_ammo = {"1":{arrow:[22]},"2":{arrow:[7]}}
	verify(game.restore(split) and game.train.quantity(1,ITEM)==3 and game.train.quantity(2,arrow)==3,"合并旧双车实物")
	verify(game.train.arrow_count(2,arrow)==7 and game.train.ammo_manifest()["1"][arrow]==[7,22],"半袋合并保留原件和顺序")
	verify(game.transfer_cargo(1,arrow,false).ok and game.train.arrow_count(2,arrow)==22 and gear.loose_arrows(arrow)==7,"从任一辆优先取开封袋")
	verify(game.restore(before),"旧档迁移试验后复原")
	for broken in [{}, {"1":{ITEM:0}}, {"2":{ITEM:-2}}, {"1":{ITEM:1.5}}, {"1":{ITEM:true}}, {"0":{ITEM:[15]}}, {"3":{ITEM:[15]}}, {"01":{ITEM:[15]}}, {"1":{"fake":[14]}}, {"2":{ITEM:[101]}}, {"1":{ITEM:[-5]}}, {"1":{ITEM:[9.5]}}, {"2":{ITEM:[]}}, {"1":{"food_grain":[100]}}]:
		var wrong := before.duplicate(true)
		wrong.cargo = broken
		if broken.is_empty():
			wrong.erase("cargo")
		verify(not game.restore(wrong) and before==game.snapshot(),"坏货单不覆盖旧货单")
	var none := before.duplicate(true)
	none.carts = 0
	none.food = []
	verify(not game.restore(none) and before==game.snapshot(),"无车却有货拒绝")
	var legacy := before.duplicate(true)
	legacy.v = 1
	legacy.erase("cargo")
	verify(game.restore(legacy) and game.carts==2 and game.train.manifest().is_empty() and game.food.size()==1 and gear.snapshot()==before.gear,"旧档只补空货单")
	verify(game.restore(before) and game.transfer_cargo(1,ITEM,false).ok and gear.bag.count(ITEM)==1,"读档后按件取回")
	verify(game.transfer_cargo(2,ITEM,false).ok and gear.bag.count(ITEM)==2 and game.train.quantity(1,ITEM)==1,"第二辆取回同步第一辆")
	verify(gear.put_on(ITEM) and gear.worn(ITEM) and game.transfer_cargo(1,ITEM,true).ok and gear.worn(ITEM),"同款散件不动穿戴件")
	for i in 118:
		verify(gear.add(ITEM) and game.transfer_cargo(1,ITEM,true).ok,"填车 %d" % i)
	verify(game.train.load_of(1)==300.0 and game.speed()==22,"双车满载")
	verify(gear.add(ITEM) and game.transfer_cargo(1,ITEM,true).ok and is_equal_approx(game.speed(),17.6),"共享容量超载才减速")
	for i in 23:
		verify(gear.add(ITEM) and game.transfer_cargo(1,ITEM,true).ok,"加至两成")
	verify(gear.add(ITEM) and not game.transfer_cargo(1,ITEM,true).ok and game.train.load_of(1)==360 and gear.bag.count(ITEM)==1,"超过两成拒装，未吞物")
	var over := game.snapshot()
	over.cargo["1"][ITEM] += 1
	verify(not game.restore(over) and game.train.load_of(1)==360,"存档也校验载重")
	for i in 18:
		gear.add(ITEM)
	before = game.snapshot()
	verify(not game.transfer_cargo(1,ITEM,false).ok and before==game.snapshot(),"未从车上超额取出")
	verify(not game.can_buy_into_bag(ITEM) and not game.execute(HOME,"buy",ITEM).ok,"有空车也不自动扩大随身行囊")
	print("[马车] 核对 ",checks," 项，失败 ",failures)
	print("[马车] ", "PASS" if not failures else "FAIL")
	quit(0 if not failures else 1)
