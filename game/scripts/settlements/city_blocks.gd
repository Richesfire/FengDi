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
			"paving":plan.paving(), "extent":plan.extent}


## 城轴固定，里巷按地块分合。大街先落位，后放院墙、正房和店面。
static func draw(city_id: String, half: float) -> Plan:
	var capital := half>=1200.
	var plan := Plan.new(half,city_id)
	Quarter.draw(plan,false,capital)
	var end := half-30.
	for side: float in [-1.,1.]:
		plan.pave(side*(half-18.),0,6.,2.*half-30.,Plan.PATH)
		plan.pave(0,side*(half-18.),2.*half-30.,6.,Plan.PATH)
		for d: float in [-1.,1.]:
			if capital:
				_capital(plan,side,d,end)
			else:
				_local(plan,side,d,end)
	if capital:
		# 两市有独立市墙，宫城前留仪仗广场。避让范围与实际构件使用相同的轴线。
		for s: float in [-1.,1.]:
			plan.pave(s*750.,150.,228.,228.,Plan.SQUARE)
			plan.pave(s*742.,150.,286.,9.,Plan.PATH)
			plan.pave(s*750.,150.,8.,226.,Plan.PATH)
			plan.pave(s*320.,-450.,12.,564.,Plan.HIGHWAY)
			plan.pave(0.,-450.+s*276.,660.,13.,Plan.HIGHWAY)
		plan.pave(0.,-148.,294.,77.,Plan.SQUARE)
	return plan


static func _local(p: Plan,s: float,d: float,end: float) -> void:
	var count := roundi(end/64.)
	var step := (end-64.)/(count-1)
	for i in count:
		var from_x := 0. if i==0 else 64.+(i-1)*step
		var to_x := 64.+i*step
		var gap := 6.2 if i==count-1 else (5.2 if i%3==0 else 3.4)
		p.pave(s*to_x,d*end*.5,gap,end+gap,Plan.PATH)
		p.pave(s*end*.5,d*to_x,end+gap,gap,Plan.PATH)
		for j in count:
			if i+j==0:
				continue
			var from_z := 0. if j==0 else 64.+(j-1)*step
			var to_z := 64.+j*step
			var kind := ""
			if i==0 and j==1:
				kind = ("office" if s<0 else "school") if d<0 else ("market" if s<0 else "granary")
			elif i==1 and j==0:
				kind = ("shrine" if s<0 else "drum") if d<0 else ("market" if s<0 else "smith")
			elif i==count-1 and j==1:
				kind = "garrison" if d<0 else "granary"
			elif j==count-1 and i==0:
				kind = "post" if s>0 else "garrison"
			elif i==count-2 and j==0 and d>0 and (s>0 or p.extent>600.):
				kind = "hostel"
			elif i==2 and j==count-2 and d<0 and s<0 and p.extent>600.:
				kind = "hostel"
			_lot(p,s,d,11.6 if i==0 else from_x+4.2,9.3 if j==0 else from_z+4.2,to_x-4.,to_z-4.,kind)


## 四条围墙之间均按同一套里坊尺度下分。御道比横街宽，通往二市的路保留车马通行宽度。
static func _capital(p: Plan,s: float,d: float,end: float) -> void:
	for i in 5:
		var ax := float(i*300)
		var bx := minf(end,ax+300.)
		for j in 5:
			var az := float(j*300)
			var bz := minf(end,az+300.)
			if i>0 and not (i==1 and d<0 and j<=2):
				p.pave(s*ax,d*(az+bz)*.5,12. if i%2 else 16.,bz-az+3.,Plan.HIGHWAY)
			if j>0 and not (i==0 and d<0 and j<3):
				p.pave(s*(ax+bx)*.5,d*az,bx-ax+3.,14. if j%2 else 11.,Plan.HIGHWAY)
			if i==2 and j==0 and d>0:
				continue
			var salt := posmod(hash([p.seed_id,s,d,i,j]),257)
			var xs := _cuts(ax,bx,salt,i==0 and j==0)
			var zs := _cuts(az,bz,salt*13+3,i==0 and j==0)
			# 宫城边界处的里巷接入环宫街，东西成对保留校场、仓城和太庙。
			if d<0 and i==0 and j in [1,2]:
				if j==1:
					continue
				zs = [731.,812.,900.]
			if d<0 and i==0 and j==0:
				zs = [0.,64.,132.]
			if d<0 and i==1 and j in [0,1,2]:
				xs = [331.,417.,502.,600.]
			for a in range(1,xs.size()):
				for b in range(1,zs.size()):
					if i+j==0 and a+b==2:
						continue
					var left: float = xs[a-1]
					var top: float = zs[b-1]
					var right: float = xs[a]
					var bottom: float = zs[b]
					var u := left+(10. if a==1 else 3.6)
					var v := top+(10. if b==1 else 3.6)
					if left==0.:
						u = 17.8 if bottom<=132. else 27.
					var r := right-(10. if right==bx and bx<end else 3.6)
					var f := bottom-(10. if bottom==bz and bz<end else 3.6)
					var bounds := Rect2(minf(u*s,r*s),minf(v*d,f*d),r-u,f-v)
					if a>1:
						p.pave(left*s,d*(top+bottom)*.5,4.6,bottom-top+.5,Plan.PATH)
					if b>1:
						p.pave(s*(left+right)*.5,d*top,right-left+.5,4.1,Plan.PATH)
					if _reserved(bounds):
						continue
					var kind := ""
					if i+j==0 and a==1 and b==2:
						kind = ("office" if s<0 else "school") if d<0 else ("market" if s<0 else "granary")
					elif i+j==0 and a==2 and b==1:
						kind = ("shrine" if s<0 else "hall") if d<0 else "smith"
					elif i==1 and j==0 and d>0 and a==xs.size()-1 and b==2:
						kind = "hostel"
					elif i==4 and j==0 and a==2 and d<0 and b==1:
						kind = "hostel" if s>0 else "garrison"
					elif i==0 and j==4 and a==1 and b==2:
						kind = "hostel" if s<0 else "post"
					elif (i==4 and a==xs.size()-1 or j==4 and b==zs.size()-1):
						kind = ["grove","stockyard","granary","garden","garrison"][posmod(salt+a+2*b,5)]
					elif i==0 and a==1 and b%2==0:
						kind = "bazaar"
					_lot(p,s,d,u,v,r,f,kind)


static func _cuts(a: float,b: float,seed_id: int,central: bool) -> Array:
	if central:
		return [a,64.,136.,215.,b]
	var result := [a]
	var count := 3 if b-a<299. or seed_id%3==1 else 4
	for k in range(1,count):
		var offset := float(posmod(seed_id*(k+5)+k*17,9)-4)
		result.append(snappedf(lerpf(a,b,float(k)/count)+offset,.5))
	result.append(b)
	return result


static func _reserved(area: Rect2) -> bool:
	for plot: Rect2 in [Rect2(-330.,-730.,660.,565.),Rect2(-835.,-487.,170.,135.),
			Rect2(664.,-488.,172.,136.),Rect2(-525.,-882.,150.,116.),Rect2(375.,-882.,150.,116.),
			Rect2(183.,183.,34.,34.),Rect2(131.,-90.,38.,32.),Rect2(-141.,1421.,44.,40.),
			Rect2(1421.,99.,40.,42.),Rect2(-56.,1440.,112.,55.)]:
		if plot.intersects(area):
			return true
	return false


static func _lot(p: Plan, s: float, d: float, x1: float, z1: float, x2: float, z2: float, use: String) -> void:
	var c := Vector2(s*(x1+x2)*.5,d*(z1+z2)*.5)
	var size := Vector2(x2-x1,z2-z1)
	var n := posmod(hash([p.seed_id,c]),1399)
	if size.x<40. or size.y<48.:
		use = "garden"
	if use=="":
		if n%14==0:
			use = "grove"
		elif n%13==1 and size.x>53.:
			use = "stockyard"
		elif n%9==2:
			use = ["shrine","smith","market","granary"][n%4]
		elif size.x>53. and n%3==0:
			use = "alley"
		else:
			use = "home"
	match use:
		"home": _houses(p,c,size,n)
		"alley","garden","stockyard","bazaar": _neighborhood(p,c,size,use,n)
		_: _civic(p,c,size,"drum" if use=="hall" else use,n)


static func _deploy(layout, plan: Plan, origin: Vector3) -> void:
	for item in plan.parts:
		var x := origin.x + item.at.x
		var z := origin.z + item.at.y
		var at := Vector3(x,layout._ground_y(x,z),z)
		if not item.key.is_empty():
			layout._place(item.key,at,item.yaw,item.scale_x)
		if item.size != Vector3.ZERO:
			layout._collider(at+Vector3.UP*(item.size.y*.5-.08),item.size,item.yaw)


## 巷北、巷南分别排院。院宽决定户数，进深决定厢房与后罩房，门口沿中巷进出。
static func _houses(p: Plan,c: Vector2,size: Vector2,n: int) -> void:
	var u := size.x*.5
	var v := size.y*.5
	var lane := c.y+(float(n%3)-1.)*minf(1.7,v*.05)
	var paving := Plan.FENCE if n%6==0 else Plan.WALL
	p.pave(c.x,c.y,size.x,size.y)
	p.pave(c.x,lane,size.x+13.,4.4,Plan.PATH)
	for side: float in [-1.,1.]:
		var count := maxi(2,floori(size.x/(20. if n%2==0 else 22.5)))
		var width := size.x/count
		var back := c.y+side*v
		var front := lane+side*2.8
		var depth := absf(back-front)
		p.wall(c.x-u,back,c.x+u,back,paving)
		p.wall(c.x-u,front,c.x-u,back,paving)
		for j in count:
			var variant := posmod(n*7+j*5+int(side)*3,31)
			var west := c.x-u+j*width
			var mid := west+width*.5
			var east := west+width
			var flip := 1. if variant%2==0 else -1.
			var street_shop := side>0 and variant%7<=1 and depth>=23.
			var gate := mid-flip*minf(2.8,width*.125)
			p.wall(east,front,east,back,paving)
			var porch := gate if not street_shop else west+3.
			if not street_shop:
				p.entrance("cn_yard_gate",gate,front,0. if side<0 else PI)
				p.wall(west,front,gate-2.,front,paving)
				p.wall(gate+2.,front,east,front,paving)
			else:
				p.prop("cn_shop",mid+2.4,front+side*3.95,PI)
				p.pave(mid,front,size.x/count,5.8,Plan.SQUARE)
			var main: String = ["cn_house_a","cn_house_c","cn_house_d","cn_house_a","cn_house_d"][variant%5]
			p.prop(main,mid-1.*flip,back-side*5.4,0. if side<0 else PI)
			var wing := mid+flip*(width*.5-4.1)
			if not street_shop:
				p.prop("cn_house_e",wing,front+side*6.8,-flip*TURN)
				if width>=23. and depth>=25.:
					p.prop("cn_house_e" if variant%3 else "cn_house_d",mid-flip*(width*.5-4.6),front+side*10.,flip*TURN)
				if depth>=33.:
					p.prop("cn_house_e",wing,back-side*14.3,-flip*TURN)
				if depth>=35. and width>23.:
					p.prop("cn_tree_city_huai",mid-flip*5.,back-side*14.4)
			elif depth>=29.:
				p.prop("cn_house_e",east-4.6,front+side*14.,-TURN)
			p.pave(porch,front+side*depth*.34,2.15,depth*.75,Plan.PATH)
			if variant%3==1:
				p.prop("cn_tree_city_liu" if variant%2 else "cn_tree_city_huai",west+2.2,back-side*3.8)
			elif width>=24. and depth>=27.:
				p.prop("cn_well",mid+flip*2.,front+side*11.8)
			if variant%5==1 and not street_shop:
				p.prop("street_wood",wing,front+side*2.3,0.)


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
		"hostel":
			for side: float in [-1.,1.]:
				var px := x+side*10.
				var pz := north+9.8
				p.prop("cn_wine_house" if side<0 else "cn_inn",px,pz)
				_door(p,"tavern" if side<0 else "inn",px,pz+7.)
				p.prop("cn_wine_flag" if side<0 else "cn_lantern",px+side*5.,pz+6.5)
				p.prop("cn_stable",x+side*(u-5.),south-10.,-side*TURN)
				p.prop("cn_tree_city_liu",x+side*(u-5.),z-2.)
				p.pave(px,z-2.,4.5,v+2.,Plan.PATH)
				p.pave(x+side*5.,z+4.,14.,4.,Plan.PATH)
			p.prop("cn_well",x+u-8.,z+5.)
		"office","school","shrine":
			if use=="office":
				_door(p,"official",x,north+19.0)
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


## 每间酒肆、客舍、官署只登记一处实体门槛。室内来客与菜单都从这个地址派生。
static func _door(p: Plan, kind: String, x: float, z: float) -> void:
	var ward := ("东" if x>0 else "西")+("南" if z>0 else "北")
	if absf(x)<100. and absf(z)<125.:
		ward = "府前街"
	else:
		ward += "大街" if absf(x)>absf(z) else "驿路"
	var caption: String = {"tavern":"酒肆","inn":"客舍","official":"官署"}[kind]
	p.shops.append({"page":kind,"name":caption,"ward":ward,"at":Vector3(x,0,z),"facing":Vector3.BACK})


## 住宅巷、井市、车马后场和果林有不同的出入口。横向里巷与纵向小巷交错。
static func _neighborhood(p: Plan, c: Vector2, extent: Vector2, use: String, n: int) -> void:
	var x := c.x
	var z := c.y
	var u := extent.x*.5
	var v := extent.y*.5
	if use=="garden":
		p.pave(x,z,4.,extent.y+8.,Plan.PATH)
		p.prop("cn_well_pavilion",x+u*.5,z+5.)
		for i in 5:
			for side: float in [-1.,1.]:
				var shift := sin(float(n+i*9)+side)*2.
				p.prop("cn_tree_city_huai" if i%3==1 else "cn_tree_city_liu",x+side*(u-4.)+shift,z+(i-2)*v*.39)
		return
	p.pave(x,z,extent.x,extent.y,Plan.SQUARE if use=="bazaar" else Plan.SOIL)
	p.pave(x,z,6.5 if use=="bazaar" else 4.4,extent.y+10.,Plan.PATH)
	for s: float in [-1.,1.]:
		var edge := x+u*s
		var front := x+s*3.8
		var mid := (edge+front)*.5
		var yaw := -s*TURN
		var north := z-v
		var south := z+v
		if use=="bazaar":
			for index in 4:
				var shop_z := z+(float(index)-1.5)*12.
				p.prop("cn_shop" if (n+index)%2 else "cn_market",x+s*10.,shop_z,yaw)
				p.prop("cn_stall",x+s*4.25,shop_z+2.,yaw)
			p.prop("cn_tree_city_huai",edge-s*4.,north+5.)
			p.prop("cn_tree_city_liu",edge-s*4.,south-5.)
			continue
		var fence := Plan.FENCE if use=="stockyard" else Plan.WALL
		p.wall(edge,north,edge,south,fence)
		p.wall(front,north,edge,north,fence)
		p.wall(front,south,edge,south,fence)
		p.wall(front,north,front,z-3.,fence)
		p.wall(front,z+3.,front,south,fence)
		if use=="stockyard":
			p.prop("cn_stable",mid,north+5.)
			p.prop("cn_house_e",edge-s*5.,south-6.,yaw)
			p.wall(front+s*4.,z+3.8,edge-s*2.,z+3.8,Plan.FENCE)
			p.prop("cn_tree_city_huai",edge-s*3.,z-4.)
			p.prop("cn_well",front+s*4.,south-6.)
		else:
			p.entrance("cn_yard_gate",front,z,yaw)
			p.prop("cn_house_c" if n%3==0 else "cn_house_a",mid,north+6.3)
			p.prop("cn_house_d",edge-s*5.6,z-4.,yaw)
			p.prop("cn_house_e",front+s*4.6,z+8.,yaw+PI)
			p.prop("cn_house_a",mid+s*2.,south-6.,PI)
			p.prop("cn_tree_city_liu",front+s*5.,z-8.)
			p.prop("cn_tree_city_huai",edge-s*4.,z+8.)
			p.pave(mid,z,absf(edge-front),3.5,Plan.PATH)
			if u>34.:
				p.prop("cn_well",mid,z+6.)
