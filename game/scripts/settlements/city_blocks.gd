extends RefCounted
## 以四条城门大道和墙内巡道围出地块，依用途安排围院、侧巷和开门方向。
const Plan := preload("res://scripts/settlements/street_plan.gd")
const Quarter := preload("res://scripts/settlements/ward_quarter.gd")
const TURN := PI * .5


static func build(layout, city: Dictionary, center: Vector3, half: float) -> Dictionary:
	var plan := draw(str(city.id),half)
	_deploy(layout,plan,center)
	var gates := []
	for gate in plan.gates:
		var row := gate.duplicate()
		row.x += center.x
		row.z += center.z
		gates.append(row)
	return {"gates":gates,"shops":Quarter.world_shops(plan,center,layout._ground_y),
			"paving":plan.paving(), "extent":plan.extent, "streets":plan.secondary}


static func draw(city_id: String, half: float) -> Plan:
	var capital := half >= 1200.
	var plan := Plan.new(128. if capital else half, city_id)
	Quarter.draw(plan,false,capital)
	# 咸阳只改宫前街市，外郭、宫墙和两市继续沿城门轴定位。
	var end := 128. if capital else half-29.
	var count := 2 if capital else roundi(end/64.)
	var step := (end-64.)/(count-1)
	for s: float in [-1.,1.]:
		for k in range(1, count+1):
			var cross := s*(64.+step*(k-1))
			var gap := 6.2 if k == count else (5.2 if k%3==1 else 3.4)
			plan.pave(cross,0,gap,end*2.+gap,Plan.PATH)
			plan.pave(0,cross,end*2.+gap,gap,Plan.PATH)
			if k < count:
				var next := cross+s*step*.5
				plan.secondary.append(Vector2(next,4.0*s))
				if s>0:
					plan.secondary.append(Vector2(5.5,next))
					plan.secondary.append(Vector2(-5.5,next))
		for d: float in [-1.,1.]:
			for i in count:
				for j in count:
					if i+j == 0:
						continue
					var east := 0. if i == 0 else (64.+(i-1)*step)
					var south := 0. if j == 0 else (64.+(j-1)*step)
					var ox := 64. if i == 0 else (64.+i*step)
					var oz := 64. if j == 0 else (64.+j*step)
					var west_edge := (17. if capital else 11.6) if i==0 else (east+4.2)
					var near_edge := 9.3 if j==0 else south+4.2
					var pos := Vector2((west_edge+ox-4.)*.5*s,(near_edge+oz-4.)*.5*d)
					var size := Vector2(ox-4.-west_edge,oz-4.-near_edge)
					var variation := posmod(hash([plan.seed_id,i,j,s,d]),131)
					var use := "home"
					if i==0 and j==1:
						use = ("office" if s<0 else "school") if d<0 else ("market" if s<0 else "granary")
					elif i==1 and j==0:
						use = ("shrine" if s<0 else "drum") if d<0 else ("market" if s<0 else "smith")
					elif i==count-1 and j==1 and not capital:
						use = "garrison" if d<0 else "granary"
					elif j==count-1 and i==0:
						use = "post" if s>0 else "garrison"
					elif i+j > 2 and variation < 12:
						use = "grove"
					elif i>0 and j>0 and i%4 == 2 and j%3 == 2:
						use = "market" if variation%2 == 0 else "shrine"
					if use=="home":
						_houses(plan,pos,size,variation)
					else:
						_civic(plan,pos,size,use,variation)
	return plan


static func _deploy(layout, plan: Plan, origin: Vector3) -> void:
	for item in plan.parts:
		var x := origin.x + item.at.x
		var z := origin.z + item.at.y
		var at := Vector3(x,layout._ground_y(x,z),z)
		if not item.key.is_empty():
			layout._place(item.key,at,item.yaw,item.scale_x)
		if item.size != Vector3.ZERO:
			layout._collider(at+Vector3.UP*(item.size.y*.5-.08),item.size,item.yaw)
	for rect in plan.courts:
		var center := rect.get_center()
		layout.audit_yards.append([origin.x+center.x,origin.z+center.y,rect.size.x*.5,rect.size.y*.5])
	for rect in plan.lanes:
		var center := rect.get_center()
		layout.audit_roads.append([origin.x+center.x,origin.z+center.y,rect.size.x*.5,rect.size.y*.5])


## 院落可有一进、二进或中间穿巷。正房南向，东西间檐下留出步行宽度。
static func _houses(p: Plan, c: Vector2, size: Vector2, n: int) -> void:
	var x := c.x
	var z := c.y
	var u := size.x*.5
	var v := size.y*.5
	var shift := float(n%5)-2.
	var split := x+shift
	var lane := z+float(n%3-1)*2.
	var yard_wall := Plan.FENCE if n%5 == 0 else Plan.WALL
	var paired := n%3 != 0
	p.pave(x,z,size.x,size.y)
	p.pave(x,lane,size.x+10.,3.7,Plan.PATH)
	for s: float in [-1.,1.]:
		var edge := x+s*u
		var at := (edge+split)*.5
		var span := absf(edge-split)
		var style := (n+int(s*2)+3)%4
		var main: String = ["cn_house_a","cn_house_c","cn_house_d","cn_house_a"][style]
		var flank := at+s*(span*.5-4.4)
		# 后院靠北墙，院门朝向横巷，门洞与正厅之间不摆道具。
		p.prop(main,at-s*1.4,z-v+5.8)
		p.prop("cn_house_e",flank,lane-7.5,-s*TURN)
		p.prop("cn_tree_city_liu" if n%3==0 else "cn_tree_city_huai",at-s*6.,lane-6.7)
		p.entrance("cn_yard_gate",at,lane-2.7,0.)
		p.wall(at-span*.5,lane-2.7,at-2.,lane-2.7,yard_wall)
		p.wall(at+2.,lane-2.7,at+span*.5,lane-2.7,yard_wall)
		p.wall(edge,z-v,edge,lane-2.7,yard_wall)
		p.pave(at,lane-5.2,2.5,10.4,Plan.PATH)
		# 南排近市可为铺宅，外坊则是多户共用井院。
		if paired:
			p.prop("cn_shop" if n%4==1 else "cn_house_d",at-s*2.,lane+8.1,PI)
			p.prop("cn_house_e" if n%2==0 else "cn_house_a",at+s*3.4,z+v-5.2,PI)
			p.prop("cn_tree_city_huai",at+s*7.6,lane+6.7)
		else:
			p.prop("cn_house_a",at+s*3.,z+v-6.3)
			p.prop("cn_house_e",flank,lane+7.4,-s*TURN)
			p.prop("cn_tree_city_liu",at-s*3.,z+v-6.)
		p.wall(edge,lane+3.3,edge,z+v,yard_wall)
	p.wall(x-u,z-v,x+u,z-v,yard_wall)
	p.wall(split,z-v,split,lane-2.7,yard_wall)
	p.wall(x-u,z+v,x+u,z+v,yard_wall)
	if paired:
		p.wall(split,lane+3.3,split,z+v,Plan.FENCE)
	else:
		p.prop("cn_well",split,lane+7.8)
		p.prop("cn_tree_city_huai",split+1.6,z+v-5.)
		p.pave(split,lane+6.3,15.,11.,Plan.SQUARE)


## 衙、学、庙有门廊与前庭。仓场、驿舍、工场为车马留装卸面，不在中轴摆建筑。
static func _civic(p: Plan, c: Vector2, size: Vector2, use: String, variant: int) -> void:
	var x := c.x
	var z := c.y
	var u := size.x*.5
	var v := size.y*.5
	var north := z-v
	var south := z+v
	var market := use=="market"
	var open := market or use in ["grove","post","smith","drum"]
	var wall := Plan.FENCE if open else Plan.WALL
	var gate := 6. if market else 4.
	p.pave(x,z,size.x,size.y,Plan.SOIL if use=="grove" else Plan.SQUARE)
	p.wall(x-u,north,x+u,north,wall)
	p.wall(x-u,north,x-u, z-4. if open else south,wall)
	p.wall(x+u,north,x+u, z-4. if open else south,wall)
	if open:
		for s: float in [-1.,1.]:
			p.wall(x+u*s,z+4.,x+u*s,south,wall)
		p.pave(x,z,size.x+10.,4.4,Plan.PATH)
	if use!="grove":
		p.entrance("cn_market_gate" if market else "cn_ward_gate",x,south,0.0)
		p.wall(x-u,south,x-gate,south,wall)
		p.wall(x+gate,south,x+u,south,wall)
		p.pave(x,z+v*.5+1.5,5.8,v+9.,Plan.PATH)
	match use:
		"office","school","shrine":
			p.prop({"office":"cn_yamen","school":"cn_school","shrine":"cn_temple"}[use],x,north+10.3)
			for s: float in [-1.,1.]:
				p.prop("cn_house_d" if use=="office" else "cn_shrine",x+s*(u-5.5),z+5.,-s*TURN)
				p.prop("cn_tree_city_liu",x+s*(u-6.),south-6.1)
				p.prop("cn_stele" if use=="school" else "cn_lantern",x+s*6.7,south-3.3)
			p.prop("cn_well",x+u-6.,north+5.6)
		"market":
			p.prop("cn_market",x,north+6.)
			p.prop("street_baskets",x-5.0,north+11.2)
			p.prop("street_jars",x+4.8,north+11.2)
			for s: float in [-1.,1.]:
				p.prop("cn_shop",x+s*(u-6.),north+6.3)
				p.prop("cn_market",x+s*(u-6.),south-10.4,-s*TURN)
				for k in 2:
					p.prop("cn_stall",x+s*(7.8+5.3*k),z-6.,0.)
					p.prop("cn_stall",x+s*8.,z+6.+5.2*k,-s*TURN)
				p.prop("cn_tree_city_huai",x+s*(u-4.8),z-5.)
		"garrison","post":
			p.prop("cn_barracks" if use=="garrison" else "cn_post",x,north+7.)
			p.prop("cn_watch_tower" if use=="garrison" else "cn_house_a",x-u+6.,south-7.)
			p.prop("cn_tree_city_liu",x+u-5.,north+6.)
			for k in 2:
				p.prop("cn_stable",x+u-5.,z+8.+8.0*k,-TURN)
		"granary","smith":
			p.prop("cn_granary_l" if use=="granary" else "cn_armory",x,north+8.)
			for s: float in [-1.,1.]:
				p.prop("cn_granary" if use=="granary" else "cn_workshop",x+s*(u-6.4),z+9.,-s*TURN)
				p.prop("cn_house_e",x+s*(u-6.),north+7.5)
				p.prop("cn_tree_city_huai",x+s*7.9,south-6.)
		"drum":
			p.prop("cn_drum_tower",x,north+9.)
			p.prop("cn_hall",x-u+8.,south-8.,TURN)
			p.prop("cn_tree_city_liu",x+u-6.,south-8.)
			p.prop("cn_stele",x+8.,z+6.)
		"grove":
			p.prop("cn_shrine",x-u+6.,north+6.)
			p.prop("cn_well_pavilion",x,z+7.)
			for i in 4:
				for j in 3:
					if i+j==0 or j==1:
						continue
					var k := float((i*13+j*7+variant)%5)-2.
					p.prop("cn_tree_city_huai" if i%2==0 else "cn_tree_city_liu",x+(i-1.5)*9.+k,z+(j-1)*14.+k)
