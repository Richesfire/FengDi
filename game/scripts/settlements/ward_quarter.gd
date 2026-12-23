extends RefCounted
## 同一份街坊定位供建筑、招募路线、实体商户和城镇名录使用。所有偏移以城心为原点。
const NAMES := ["安里坊", "长乐坊", "平康坊", "永安坊"]
const SERVICES := [
	["market", "集市", "cn_shop", -1, 1],
	["market", "市摊", "cn_stall", -1, 1],
	["market", "马厩", "cn_stable", 1, 1],
	["forge", "铁匠铺", "cn_workshop", 1, -1],
	["tavern", "酒肆", "cn_wine_house", -1, -1],
	["post", "驿站", "cn_post", 1, -1],
]


static func stall(page: String, title: String, ward: String, at: Vector3, side: float) -> Dictionary:
	return {"page": page, "name": title, "ward": ward, "at": at, "facing": Vector3(-side, 0.0, 0.0)}

const Plan := preload("res://scripts/settlements/street_plan.gd")
const TURN := PI * 0.5


## 门洞和车道留空。小镇三人围谈，城中四人错开半步，沿任一位置向中街都可直行。
static func gathering(gate: Dictionary, town: bool) -> Array[Vector2]:
	var points: Array[Vector2] = []
	var offsets := [Vector2(5.75,2.65),Vector2(3.85,3.73),Vector2(5.9,4.75)] if town else [
			Vector2(6.45,2.78),Vector2(4.12,3.54),Vector2(4.45,5.46),Vector2(6.4,5.05)]
	for offset: Vector2 in offsets:
		points.append(Vector2(float(gate.x)-float(gate.side)*offset.x,
				float(gate.z)+signf(gate.z)*offset.y))
	return points


## 四处坊门仍按西北、东北、西南、东南登记，保证旧存档的已招募位置指向同一里坊。
static func draw(plan: Plan, town: bool, capital: bool) -> void:
	var gate_x := 12.0 if town else (20.0 if capital else 15.5)
	var gate_z := 13.4 if town else (18.0 if capital else 16.5)
	var block := 48.0 if town else 60.0
	var index := 0
	for facing: float in [-1.,1.]:
		for side: float in [-1.,1.]:
			var x := gate_x + (1.2 if index in [1,2] else 0.0)
			var z := gate_z + (1.0 if index == 3 else 0.0)
			_residential(plan,side,facing,x,z,block,town,index)
			plan.gates.append({"name":NAMES[index],"x":side*x,"z":facing*z,"side":side})
			index += 1
	_trade(plan,gate_x,block,town)
	if town:
		for d: float in [-1.,1.]:
			plan.entrance("cn_paifang",0.0,d*49.0,0.0)
			plan.prop("cn_stele",d*4.3,d*49.3)
			plan.prop("cn_tree_city_huai",-d*6.7,d*47.6)
		plan.pave(0,0,7.6,plan.extent*2.,Plan.HIGHWAY)
		plan.pave(0,0,2.*block,6.1,Plan.PATH)
		plan.pave(0,0,18.,45.,Plan.SQUARE)
	else:
		plan.pave(0,0,25.0 if capital else 15.0,2.*plan.extent,Plan.HIGHWAY)
		plan.pave(0,0,2.*plan.extent,13.0 if capital else 10.0,Plan.HIGHWAY)
		plan.pave(0,0,gate_x*2.+1.,block*2.,Plan.SQUARE)
		if capital:
			for side: float in [-1.,1.]:
				var sx := side * 750.0
				for n in 2:
					var row: Array = SERVICES[n if side < 0 else n + 2]
					plan.shops.append(stall(row[0],row[1],"西市" if side < 0 else "东市",
							Vector3(sx-side*(16.+n*16.),0,137.5),side))


## 穿坊门先到有水井的公共小院，过巷才是各家的前院。北侧留正房，东西厢房相对。
static func _residential(p: Plan, s: float, d: float, front: float, mid: float, back: float,
		town: bool, index: int) -> void:
	var breadth := 8.6 if town else 9.9
	var near := mid - breadth
	var far := mid + breadth
	var gate := "cn_yard_gate" if town else "cn_ward_gate"
	var wall := Plan.WALL if town else Plan.WARD
	var gap := 2.0 if town else 4.0
	var yaw := -s * TURN
	var inner := front + (13.5 if town else 16.0)
	p.entrance(gate, s*front,d*mid,yaw)
	p.wall(s*front,d*near,s*front,d*(mid-gap),wall)
	p.wall(s*front,d*(mid+gap),s*front,d*far,wall)
	p.wall(s*front,d*near,s*back,d*near)
	p.wall(s*front,d*far,s*back,d*far)
	p.wall(s*back,d*near,s*back,d*far)
	p.prop("cn_lantern",s*(front-2.2),d*(mid+gap+1.0),yaw)
	p.prop("cn_tree_city_huai" if index in [0,3] else "cn_tree_city_liu",s*(front+4.2),d*(mid-4.7))
	p.prop("cn_well" if index in [0,3] else "cn_stele",s*(front+6.4),d*(mid+4.5),yaw)
	p.prop("cn_house_e" if town else "cn_house_d",s*(inner-3.8),d*(mid-4.7),0. if d>0 else PI)
	p.wall(s*inner,d*near,s*inner,d*(mid-2.25))
	p.wall(s*inner,d*(mid+2.25),s*inner,d*far)
	# 进院后的主屋靠外墙，次屋沿另一侧布置。小镇不照搬城池坊墙。
	var row := posmod(p.seed_id + index * 3,4)
	var house: String = ["cn_house_c","cn_house_a","cn_house_d","cn_house_a"][row]
	p.prop(house,s*(back-5.6),d*(mid-1.2),yaw)
	p.prop("cn_house_e",s*(inner+4.6),d*(mid+4.6),PI if d>0 else 0.)
	if back-inner > 23.:
		p.prop("cn_tree_city_huai",s*(inner+6.5),d*(mid-4.8))
	p.pave(s*(front+back)*.5,d*mid,back-front,2.*breadth)
	p.pave(s*(back-9.5)*.5,d*mid,back-9.5,3.5,Plan.PATH)
	p.pave(s*front*.5,d*mid,front+1.,2.*breadth-.5,Plan.SQUARE)


## 商户面向驿路，坐标由各自店面的实际进深反推。井市开敞，锻造、马厩有单独后场。
static func _trade(p: Plan, front: float, back: float, town: bool) -> void:
	var z0 := 31.0 if town else 37.0
	var z1 := 42.65 if town else 51.0
	var street := front - (6.4 if town else 4.3)
	var inner := street + 15.8
	for i in SERVICES.size():
		var row: Array = SERVICES[i]
		var s := float(row[3])
		var d := float(row[4])
		var yaw := -s * TURN
		var depth := float(Plan.SOLIDS[row[2]].z)*.5
		var x := street + depth + 2.4
		var z := d*(z1 if i in [1,5] else z0)
		p.prop(row[2],s*x,z,yaw)
		p.shops.append(stall(row[0], row[1], "南市" if d>0 else "北街",
				Vector3(s*street,0,z),s))
		p.pave(s*(x+depth)*.5,z,x+depth,7.0,Plan.SQUARE)
		if i in [0,3,4,5]:
			p.canopy("street_awning" if i in [0,4] else "street_indigo",s*(street+.84),z,yaw)
		if i == 0:
			p.prop("street_bales",s*(street+.88),z-2.82,yaw+.12)
			p.prop("street_jars",s*(street+.88),z+2.8,yaw)
		elif i == 4:
			p.prop("street_sign",-street-.1,z+4.45,yaw)
			p.prop("street_jars",-street-.69,z+3.05,yaw)
			p.prop("street_jars",-street-.82,z-3.34,yaw-.1)
			p.prop("cn_inn",-street-7.0,-z1-0.15,TURN)
		elif i == 1:
			p.prop("street_baskets",-street-.7,z-1.6,yaw-.13)
			p.prop("street_baskets",-street-1.,z+1.3,yaw+.14)
			p.prop("street_bales",-street-.7,z+3.1,yaw)
			p.prop("cn_stall",-x,z-4.6,yaw)
			p.prop("cn_stall",-x-5.5,z,PI)
		elif i == 2:
			p.prop("cn_stable",x,z1,yaw)
			p.prop("street_tether",street+.66,z0-2.25,yaw)
			p.prop("street_tether",street+.84,z1,yaw)
			p.prop("street_bales",street+1.15,z1+2.75,yaw+.05)
			p.prop("cn_tree_city_liu",street+1.6,z+5.2)
		elif i == 3:
			p.prop("cn_lantern",street+2.2,z+4.6)
			p.prop("street_rack",street+.64,z-3.85,yaw)
			p.prop("street_wood",street+.86,z+2.85,yaw)
		elif i == 5:
			p.prop("street_tether",street+.3,z-4.1,yaw)
			p.prop("street_bales",street+.65,z+3.10,yaw)
	p.shops.append(stall("inn","客舍","北街",Vector3(-street,0.,-z1-.15),-1.))
	p.prop("cn_lantern",-street-.5,-z1-4.5,TURN)
	for s: float in [-1.,1.]:
		for d: float in [-1.,1.]:
			var edge := 24.0 if town else 29.8
			var width := back-inner
			p.pave(s*(inner+back)*.5,d*(edge+back)*.5,width,back-edge)
			p.pave(s*(street+back)*.5,d*edge,back-street,3.35,Plan.PATH)
			var fence := Plan.FENCE if s>0 and d>0 else Plan.WALL
			p.wall(s*inner,d*(edge+1.8),s*inner,d*(back-5.),fence)
			p.wall(s*inner,d*back,s*back,d*back,fence)
			p.wall(s*back,d*back,s*back,d*(edge+1.8),fence)
			if s<0 and d<0:
				p.prop("cn_house_c",s*(back-6.),d*(back-7.),TURN)
				p.prop("street_wood",s*(back-10.8),d*(back-5.),TURN)
				p.prop("street_jars",s*(back-10.9),d*(back-7.6),TURN+.12)
				p.prop("cn_tree_city_liu",s*(inner+4.2),d*(edge+5.6))
				p.prop("cn_stable",s*(inner+6.),d*(back-4.3),0.0)
			elif s<0:
				p.prop("cn_granary",s*(back-7.),d*(back-5.1),PI)
				p.prop("cn_market",s*(inner+5.3),d*(edge+9.8),TURN)
				p.prop("street_bales",s*(back-5.9),d*(back-9.6),PI)
				p.prop("street_baskets",s*(back-8.1),d*(back-9.6),PI-.1)
				p.prop("cn_tree_city_huai",s*(back-5.),d*(edge+6.8))
			elif d<0 and town:
				# 县署在北街后院。沿巷口转入前庭，不穿过临街铁匠铺。
				var mid := (inner+back)*.5
				p.prop("cn_yamen_s",mid,-back+8.0)
				p.prop("cn_stele",mid+7.5,-edge-4.6)
				p.prop("cn_tree_city_huai",mid-8.,-edge-5.)
				p.pave(mid,-edge-6.,5.2,15.,Plan.PATH)
				p.shops.append({"page":"official","name":"县署","ward":"北街",
						"at":Vector3(mid,0.,-back+15.25),"facing":Vector3.BACK,
						"approach":[Vector2(0.,-edge),Vector2(mid,-edge)]})
			elif d<0:
				p.prop("cn_workshop",s*(back-5.3),d*(edge+7.6),-TURN)
				p.prop("street_wood",s*(back-10.5),d*(edge+7.8),-TURN)
				p.prop("street_rack",s*(back-10.5),d*(edge+10.9),-TURN)
				p.prop("cn_stable",s*(inner+5.8),d*(back-5.0))
				p.prop("cn_house_e",s*(back-5.5),d*(back-5.5))
			else:
				p.prop("cn_stable",s*(back-5.3),d*(back-6.),-TURN)
				p.prop("street_tether",s*(back-9.2),d*(back-6.),-TURN)
				p.prop("street_bales",s*(inner+3.),d*(back-9.),-TURN)
				p.prop("cn_tree_city_huai",s*(inner+4.3),d*(edge+5.5))
				p.wall(s*(inner+8.),d*(edge+3.4),s*(back-2.),d*(edge+3.4),Plan.FENCE)
				p.wall(s*(inner+8.),d*(edge+3.4),s*(inner+8.),d*(back-6.2),Plan.FENCE)
			if not town:
				p.prop("cn_tree_city_liu" if s<0 else "cn_tree_city_huai",s*(street-1.7),d*(back-3.4))
				p.prop("cn_lantern",s*(street-2.5),d*(z0+6.7))
	# 井台安在酒家和市集之间的小广场，十字口中央给人、车、马通行。
	var well_z := 5.0 if town else 8.85
	p.prop("cn_well_pavilion",-street-.8,well_z)
	p.prop("cn_tree_city_huai",-street-4.4,well_z-1.6)
	p.pave(-street,well_z,9.4,6.2,Plan.SQUARE)


static func world_shops(plan: Plan, center: Vector3, ground: Callable) -> Array:
	var shops := []
	for shop in plan.shops:
		var at: Vector3 = center + shop.at
		at.y = ground.call(at.x, at.z)
		var row := shop.duplicate()
		row.at = at
		shops.append(row)
	return shops
