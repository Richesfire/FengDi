extends "res://tests/gameplay/campaign_test.gd"
## 两个入口共用库存，凭券只交付一次。每个环节都通过真实交易草稿和正式存档格式。


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	region.load_world(clock,true)
	clock.set_country("秦")
	check(armies.load_catalog() and rules.setup() and game.setup() and game.choose_origin("merchant","ziwei"),"开局")
	game.money.gold = 100_000
	_sellers()
	_tickets()
	_mounts()
	print("[街市] 核对 ",_checks," 项，失败 ",_fails)
	print("[街市] ","PASS" if not _fails else "FAIL")
	quit(1 if _fails else 0)


func _sellers() -> void:
	var all := Trade.new(game,HOME,"market")
	var arms := Trade.new(game,HOME,"market",false,"arms")
	var food := Trade.new(game,HOME,"market",false,"supply")
	var stable := Trade.new(game,HOME,"market",true,"stable")
	var bargaining := Trade.new(game,HOME,"market",false,"arms",true)
	var id := "w_javelin_t1"
	var initial := all.stock(id)
	check(all.goods().size()==arms.goods().size()+food.goods().size()+stable.goods().size(),"全城汇总三家，商品不重复")
	for item: String in all.goods():
		var n := 0
		for stall: Trade in [arms,food,stable]:
			if stall.in_store(item):
				n += 1
				check(stall.stock(item)==all.stock(item) and stall.price(item)==all.price(item),"共用库存标价 "+item)
		check(n==1,"唯一摊位 "+item)
	check(arms.in_store(id) and not food.change(id,1) and not stable.change(id,1),"不可跨摊购买")
	check(not food.change("cart",1) and stable.change("cart",1) and not stable.in_store("misc_linen"),"马贩只售车马鞍具")
	check(food.in_store("misc_linen") and not arms.in_store("misc_linen"),"麻布只在粮杂铺")
	check(arms.price(id)==200 and bargaining.price(id)<arms.price(id) and all.discount==0,"当面议价只改本次买价")
	check(all.change(id,1) and bargaining.change(id,1) and bargaining.complete(HOME).ok,"当面成交")
	check(not all.complete(HOME).ok and game.market.available(HOME,id)==initial-1,"旧货单失效，集市同步")
	check(game.gear.add(id,3) and game.gear.add(id,2),"两袋零散投矛")
	for n: int in [2,3]:
		var t := Trade.new(game,HOME,"market",false,"arms")
		check(t.piece_at(id,Trade.BAG).left==n and t.change(id,-1) and t.complete(HOME).ok,"开封按支入库")
		check(game.market.available(HOME,id)==(initial-1 if n==2 else initial),"不足一袋无新货")
	var remote := game.market.available("handan",id)
	var t := Trade.new(game,HOME,"market")
	check(t.change(id,1) and t.complete(HOME).ok and remote==game.market.available("handan",id),"各地库存独立")
	clock.advance(Clock.DAY)
	check(game.market.available(HOME,id)==initial,"次日按表补货")
	var bad := game.snapshot()
	bad.market[HOME][id].delta = -0.5
	var before := game.snapshot()
	check(not game.restore(bad) and game.snapshot()==before,"非法库存不可污染旧记录")


func _tickets() -> void:
	var item := "horse_riding"
	var order := Trade.new(game,HOME,"market",false,"stable")
	var base := order.stock(item)
	check(not game.armies.has_companions() and base>1 and order.change(item,1),"无部队买入马券")
	var start := game.money.gold
	order.reset()
	check(not order.complete(HOME).ok and game.stables.records.is_empty() and game.money.gold==start,"整单撤回不出票")
	check(order.change(item,1) and order.change(item,1),"同种两匹分券")
	var got := order.complete(HOME)
	check(got.ok and got.animals.size()==2 and game.money.gold==start-2*order.price(item),"一次支付两张券")
	check(not order.complete(HOME).ok and game.stables.pending(HOME)==got.animals,"不可重复入账")
	var ref: String = got.animals[0]
	check(not game.redeem_horse("handan",ref).ok and game.stables.pending().size()==2,"不能异地提领")
	var sheet := Trade.new(game,HOME,"market")
	check(sheet.stock(item)==base-2 and sheet.owned(item)==2 and not sheet.change(item,-1),"未核销马券不可作货品倒卖")
	check(sheet.change(item,1) and not sheet.change(item,1),"库存售罄不可超购")
	check(not game.stables.available(ref) and not game.stables.select(ref,game.gear),"未核销不能上马")
	var saved := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(saved,"",true,true))) and saved==game.snapshot(),"凭券原样存读")
	for fmt in [{"selected":ref},{"serial":2.1},{"base_armor":"ma_bard_t2"}]:
		var bad := saved.duplicate(true)
		bad.stables.merge(fmt,true)
		check(not game.restore(bad) and game.snapshot()==saved,"拒绝非法马籍 "+str(fmt))
	for fmt in [{"ticket":1},{"armor":"ma_bard_t2"},{"item":"w_arrow_t1"},{"city":"unknown"}]:
		var bad := saved.duplicate(true)
		bad.stables.records[ref].merge(fmt,true)
		check(not game.restore(bad) and game.snapshot()==saved,"拒绝伪券 "+str(fmt))
	check(game.redeem_horse(HOME,ref).ok and not game.redeem_horse(HOME,ref).ok and game.stables.pending().size()==1,"原厩只提一次")
	check(armies.add_troops("player","qin_t1_01",1),"招兵成行")
	order = Trade.new(game,HOME,"market")
	check(order.change(item,1),"有部队从集市购马")
	var direct := order.complete(HOME)
	check(direct.ok and game.stables.available(direct.animals[0]) and game.stables.pending().size()==1,"直接交付新马，旧券不自动核销")
	check(not game.redeem_horse(HOME,direct.animals[0]).ok and game.market.available(HOME,item)==0,"提领过的马不能复制")
	clock.advance(Clock.DAY)
	check(game.market.available(HOME,item)==1,"次日马厩只补一匹")


func _mounts() -> void:
	var g := game.gear
	var a := "ma_bard_t2"
	var b := "ma_bard_t4"
	check(g.add(a) and g.put_on(a),"原马着甲")
	check(game.stables.select("m1",g) and g.barding().is_empty() and g.bag.count(a)==0,"更换裸马，马甲留在原处")
	check(g.add(b) and g.put_on(b) and game.stables.select("m3",g) and g.barding().is_empty(),"第二匹马单独着甲")
	check(game.stables.barding("m1",g)==b and game.stables.barding("home",g)==a,"两匹马各有甲")
	var save := game.snapshot()
	check(game.restore(JSON.parse_string(JSON.stringify(save,"",true,true))) and game.snapshot()==save,"换马后马甲归属存读")
	check(game.stables.select("m1",g) and game.stables.barding("m1",g)==b and g.worn(b),"换回马籍一")
	check(game.stables.select("home",g) and g.worn(a) and not g.worn(b) and g.bag.count(b)==0,"原马复原，没有马甲副本")
