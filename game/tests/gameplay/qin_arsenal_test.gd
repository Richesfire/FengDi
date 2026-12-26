extends "res://tests/gameplay/campaign_test.gd"
## 从正式表到市集、携行、战斗和缴获。用隔离新局，拒绝打开玩家存档。
const Kit := preload("res://scripts/army/unit_kit.gd")
const Profile := Kit.Profile
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Salvage := preload("res://scripts/world/battle_salvage.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
const Props := preload("res://scripts/items/ground_props.gd")
const Kind := preload("res://scripts/items/item_categories.gd")
const Barding := preload("res://action/scripts/horse_barding.gd")


func _run() -> void:
	if "--fresh" not in OS.get_cmdline_user_args():
		quit(2)
		return
	region.load_world(clock,true)
	clock.set_country("秦")
	check(armies.load_catalog() and rules.setup() and game.setup() and game.choose_origin("merchant","ziwei"),"正式新局")
	game.money.test_purse = true
	game.money.gold = 200000
	_assortment()
	_trade_abroad()
	_quivers()
	_regiments()
	print("[秦地军市] 核对 ", _checks, " 项，失败 ", _fails)
	print("[秦地军市] ", "PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _assortment() -> void:
	var m := game.market
	var g := game.gear
	var shop := Trade.new(game,HOME,"market")
	var wares := shop.goods()
	var abroad := Trade.new(game,"linzi","market")
	var local := Trade.new(game,"v3_ch_003","market")
	var distinct := {}
	var human := 0
	var unique := 0
	var same_slots := 0
	var mounts := 0
	var parcel := 0
	var images := {}
	var shapes := {}
	check(wares.size()==g.ids.size()+game.money.food_ids().size()+2+m.animals.size(), "咸阳全品类")
	check(abroad.goods().size()<local.goods().size() and local.goods().size()<wares.size(),"临淄、戏、咸阳各有常备")
	for id: String in g.ids:
		var row := g.table.get_item(id)
		var origin: String = row.get("origin","")
		var title := g.display_name(id)
		check(id in wares and shop.price(id)>0 and not distinct.has(title),"独立品名、在售且有价 "+id)
		distinct[title] = id
		check(abroad.accepts(id) and abroad.in_store(id)==(origin==""),"外地只常备通用货 "+id)
		if row.kind == "misc":
			parcel += 1
			check(Kind.of(g,id) in ["material","books"] and not shop.can_move(id,Trade.STORE,"武1"),"随身杂物 "+id)
		elif row.slot == "马甲":
			mounts += 1
			check(m.seller(id)=="stable" and not shop.can_move(id,Trade.STORE,"马甲"),"马厩与步行限制 "+id)
			check(is_equal_approx(Barding.incoming(id,.5,1.),1.) and Barding.incoming(id,1.,0.)<1.,"下腿外露 "+id)
		else:
			human += 1
			unique += int(origin=="秦")
			same_slots += int(row.slot not in ["肩","内衬"])
			check(m.seller(id)=="arms","兵甲铺 "+id)
		if origin=="秦" and row.kind!="misc":
			if row.tier<=2:
				check(local.in_store(id),"县治常用 "+id)
			if row.tier==6:
				check(shop.stock(id)==1 and m.available("qm22",id)==0 and m.available("chengdu",id)==0,"都城重器 "+id)
			if row.tier<=5:
				if Profile.style(id) in ["crossbow","arrows","polearm","lance"] or row.slot in ["身","肩"]:
					check(m.available("qm22",id)>0,"栎阳军械 "+id)
				if Profile.style(id) in ["bow","arrows"] or row.slot=="内衬":
					check(m.available("chengdu",id)>0,"蜀地弓材与织物 "+id)
				if row.slot=="马甲":
					check(m.available("qm70",id)>0 and m.available("qm71",id)>0,"边郡骑装 "+id)
		var icon := Art.texture(id)
		check(icon!=null and icon.get_width()>=96 and icon.get_height()>=96,"实物图标 "+id)
		var drop := Props._make(id)
		check(drop!=null and drop.get_child_count()>0,"落地实物 "+id)
		if drop!=null and row.kind=="misc" and icon:
			var mesh := drop.get_child(0) as MeshInstance3D
			if mesh and mesh.mesh:
				images[icon.get_instance_id()] = true
				shapes[mesh.mesh.get_instance_id()] = true
				var bounds := mesh.transform * mesh.mesh.get_aabb()
				check(mesh.basis.is_equal_approx(Basis.IDENTITY) and absf(bounds.position.y)<.001,"杂货落地与正向 "+id)
		if drop:
			drop.free()
	check(human>=403 and unique>=348 and same_slots>=352,"人用去重，不借马甲、杂货或分体槽位补数")
	check(mounts==6 and parcel>=25 and images.size()==parcel and shapes.size()==parcel,"六阶马甲与独立杂物图模")
	print("[秦地军市] 咸阳 ",wares.size()," 款，戏 ",local.goods().size()," 款，临淄 ",abroad.goods().size()," 款。人用 ",human,"，不含肩和内衬 ",same_slots)


func _trade_abroad() -> void:
	var g := game.gear
	var id := "qin_body_general"
	var buy := Trade.new(game,HOME,"market")
	check(buy.change(id,1) and buy.complete(HOME).ok and g.bag.count(id)==1,"买下最后一件")
	check(game.market.available(HOME,id)==0,"售罄")
	var sell := Trade.new(game,"linzi","market",false,"arms")
	check(not sell.in_store(id) and sell.accepts(id) and sell.change(id,-1) and id in sell.goods(),"外地可收购异地货")
	check(sell.complete("linzi").ok and game.market.available("linzi",id)==1,"当地转售")
	var save: Dictionary = JSON.parse_string(JSON.stringify(game.snapshot()))
	check(game.restore(save) and game.market.available("linzi",id)==1 and game.market.available(HOME,id)==0,"两地库存存读")
	var redeem := Trade.new(game,"linzi","market")
	check(redeem.change(id,1) and redeem.complete("linzi").ok and game.market.available("linzi",id)==0,"异地回购")
	clock.advance(Clock.DAY)
	check(game.market.available(HOME,id)==1 and game.market.available("linzi",id)==0,"秦地补货，异地不生货")
	var mounted := Trade.new(game,HOME,"market",true)
	var defense := g.incoming()
	check(mounted.move("ma_bard_t6",Trade.STORE,"马甲") and mounted.complete(HOME).ok
			and is_equal_approx(defense,g.incoming()),"具装只作用于马")


func _quivers() -> void:
	var g := game.gear
	var bow := "w_qin_bow_shuo"
	var light := "w_qin_arrow_lu"
	var heavy := "w_qin_arrow_tie"
	for key: String in g.SLOTS:
		if g.hero.equip.get(key,"")!="":
			check(g.remove(g.hero.equip[key],key),"卸下原携行格")
	check(g.add(bow) and g.put_on(bow) and g.add(light,2) and g.put_on(light)
			and g.add(heavy,1) and g.put_on(heavy),"两种开封箭袋")
	check(Profile.shot_speed(bow,light)>Profile.shot_speed(bow,heavy)
			and Profile.ammo_power(bow,light)<Profile.ammo_power(bow,heavy),"轻箭快，重箭重击")
	check(g.arrow_id()==heavy and not g.consume_ranged(bow,light),"只扣当前箭袋")
	check(g.consume_ranged(bow,heavy) and g.arrow_id()==light and g.arrow_count(light)==2,"最后一支换袋不串余量")
	check(g.consume_ranged(bow,light) and g.arrow_count(light)==1,"备用箭正常发射")
	var loaded: Dictionary = JSON.parse_string(JSON.stringify(game.snapshot()))
	check(game.restore(loaded) and g.arrow_count(light)==1 and not g.worn(heavy),"真实余量存读")
	check(g.consume_ranged(bow,light) and not g.has_arrows(),"耗尽即卸下")
	var javelin := "w_qin_javelin_qi"
	check(Profile.capacity(javelin)==5 and Profile.capacity(light)==30 and
			Profile.shot_speed(javelin,light)==Profile.velocity(javelin) and Profile.ammo_power(javelin,heavy)==1.,"五支标枪不借箭加成")


func _regiments() -> void:
	var issued := {}
	var first := {}
	var file := FileAccess.get_file_as_string(Profile.Paths.d("generated/troops.json"))
	var source: Dictionary = JSON.parse_string(file)
	var units := 0
	for def: Dictionary in source.troops:
		if not def.id.begins_with("qin_t"):
			continue
		units += 1
		var spec := armies.template(def.id)
		var mounted: bool = spec.division in [3,4]
		check(Profile.issue_for(def.id,0)!=Profile.issue_for(def.id,1)
				and Profile.issue_for(def.id,0)==Profile.issue_for(def.id,2),"甲乙轮发 "+def.id)
		for serial in 2:
			var kit := Kit.issue(spec,false,serial)
			var arms := Kit.arms(kit,mounted)
			var who: String = def.name + ("甲" if serial==0 else "乙")
			var expected := Profile.issue_for(def.id,serial)
			check(arms==[expected.weapon,expected.shield,expected.ranged,expected.quiver]
					and kit.wear==expected.wear and kit.wear.has("身") and kit.wear.has("腿"),"配装实用 "+who)
			var pieces: Array = kit.wear.values()+arms
			pieces = pieces.filter(func(id): return id!="")
			for id: String in pieces:
				issued[id] = true
				if serial==0: first[id]=true
			if mounted and kit.get("barding","")!="":
				pieces.append(kit.barding)
			var found := {}
			for n in range(32):
				var loot := Salvage._choice(game.gear,spec,[serial,1,mounted],n)
				check(loot.id in pieces and (Profile.capacity(loot.id)==0 or loot.left==1),"余弹和缴获来自实装 "+who)
				found[loot.id] = 1
			check(found.size()==pieces.size(),"全套均可缴获 "+who)
			var actor := Fighter.new()
			root.add_child(actor)
			actor.setup("qin",def.id,serial,spec,false)
			check(actor._weapon==kit.main and actor._shield==kit.shield and actor.ranged_id==kit.ranged
					and actor._quiver_id==kit.quiver and actor.arrows==kit.ammo,"野战实装 "+who)
			check(actor._barding_id==kit.get("barding","") and is_equal_approx(actor._armor_mult,100./(100.+kit.protection)),"野战人马分甲 "+who)
			actor.free()
	check(units>=27 and first.size()>=160 and issued.size()>=225,"秦军实发人用去重")
	check(not Kit.issue(armies.template("qin_t1_01"),true,0).has("protection"),"有身份的伙伴不套普通军装")
	print("[秦地军市] ", units, " 个兵种，甲式 ", first.size(), " 件，甲乙合计 ", issued.size(), " 件")
