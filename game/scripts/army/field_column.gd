extends Node3D

const Keys := preload("res://scripts/input/bindings.gd")
## 世界中的玩家部队。坐标只管随行与驻留，军队、马车及货物仍由各自的存档管理。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
const Wagon := preload("res://scripts/army/march_wagon.gd")
const Escort := preload("res://scripts/army/town_escort.gd")
var escort := Escort.new()
const Ranks := preload("res://scripts/army/march_ranks.gd")
const REACH := 3.25
const GAP := 8.2
const STEP := 0.55
const TRAIL := 118
const ROW_GAP := 7.15
const CART_WINDOW := 6 # 只实例化玩家身边的车列。沿车队向后走时窗口也随之滚动。
const CARDINALS := ["东","东南","南","西南","西","西北","北","东北"]
var waiting := false
var cars := {} # 真实车号从 1 开始
var ranks := Ranks.new()
var _game: Campaign
var _hero: CharacterBody3D
var _street: Street
var _surface: Callable
var _head := Vector2.INF
var _forward := Vector2.UP
var _trail := PackedVector2Array()
var _post := Vector2.INF
var _normal := Vector2.DOWN
var _town := ""
var _place_name := ""
var _previous := Vector2.INF
var _speed := 0.0
var _refresh := true
var _car_count := -1
var _window := -1
var _anchor_age := 0.0
var _shown := 0
var _mount_top := 0.0
var _mount_bottom := 0.0
var _pace := 0.0


func setup(game: Campaign, hero: CharacterBody3D, street: Street, surface: Callable) -> void:
	_game = game
	_hero = hero
	_street = street
	_surface = surface
	if _hero.mount_prompt != null:
		_mount_top = _hero.mount_prompt.offset_top
		_mount_bottom = _hero.mount_prompt.offset_bottom
	add_child(escort)
	escort.setup(game,street,hero,surface)
	add_child(ranks)
	ranks.setup(game,street,surface)


func reset() -> void:
	escort.reset()
	ranks.set_escort([])
	ranks.regroup()
	clear_prompt()
	waiting = false
	_post = Vector2.INF
	_town = ""
	_head = Vector2.INF
	_previous = Vector2.INF
	_speed = 0.0
	_refresh = true
	_trail.clear()
	ranks.hide()
	for car: Wagon in cars.values():
		car.activate(false)


func clear_prompt() -> void:
	if _shown == 0:
		return
	_shown = 0
	if is_instance_valid(_hero):
		_hero.world_interact_hint = ""
		if _hero.mount_prompt != null:
			_hero.mount_prompt.offset_top = _mount_top
			_hero.mount_prompt.offset_bottom = _mount_bottom


func _position() -> Vector2:
	return Vector2(_hero.global_position.x,_hero.global_position.z)


func _view() -> Vector2:
	var camera: Camera3D = _hero.camera_3d
	var f := -camera.global_basis.z if camera != null else -_hero.global_basis.z
	var flat := Vector2(f.x,f.z)
	return flat.normalized() if flat.length_squared()>0.0001 else Vector2.UP


func bearing() -> String:
	if not _head.is_finite():
		return ""
	var delta := _head-_position()
	var dir: String = CARDINALS[posmod(roundi(delta.angle()*4.0/PI),8)]
	return "%s　距你 %d 米" % [_place_name if waiting else dir,roundi(delta.length())]


func waiting_offset() -> Vector2:
	if not waiting or not _head.is_finite() or (_game.carts==0 and ranks.soldiers==0 and ranks.companions.is_empty()):
		return Vector2.ZERO
	return _head-_position()


func _ready_to_use() -> bool:
	return visible and _game.carts>0 and not _game.active_battle and (not _street.inside() or escort.car_number>0) \
			and not _hero.riding and _hero.kit_ready() and not _hero.lmb_held and not _hero.is_holding_cam


## 与骑乘共用镜头朝向判定。射线从人眼打向车厢，城墙、其他车辆及牵引马都能挡住。
func _score(car: Wagon, facing: Vector2) -> float:
	if not car.is_visible_in_tree() or not _game.train.has_cart(car.number) or (_street.inside() and car.number!=escort.car_number):
		return INF
	var offset := car.global_position-_hero.global_position
	var flat := Vector2(offset.x,offset.z)
	var dist := flat.length()
	if dist > REACH or dist < 0.1 or absf(offset.y)>1.48:
		return INF
	var dot := facing.dot(flat/dist)
	if dot < 0.5:
		return INF
	var ray := PhysicsRayQueryParameters3D.create(_hero.global_position+Vector3.UP*1.35,
			car.to_global(Vector3(0,1.13,-0.08)),1,[_hero.get_rid(),car.get_rid()])
	if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		return INF
	return dist+(1.0-dot)*4.0


func target() -> int:
	if not _ready_to_use() or not _hero.is_processing_input() or _hero.world_ui_blocked:
		return 0
	var facing := _view()
	var best := INF
	var number := 0
	for car: Wagon in cars.values():
		var score := _score(car,facing)
		if score < best:
			best = score
			number = car.number
	return number


func can_use(number: int) -> bool:
	return _ready_to_use() and cars.has(number) and is_finite(_score(cars[number],_view()))


func _prompt(allow: bool) -> void:
	var number := target() if allow else 0
	if number == _shown:
		return
	if number==0:
		clear_prompt()
		return
	_shown = number
	_hero.world_interact_hint = Keys.caption("interact")+" · 打开辎重" + ("  ·  %d 号车"%number if _game.carts>1 else "")
	if _hero.mount_prompt != null:
		# 上马和车厢使用同一标签，读车号时避开第三人称角色的头部。
		_hero.mount_prompt.offset_top = -103.0
		_hero.mount_prompt.offset_bottom = -63.0


func _start(at: Vector2, heading: Vector2) -> void:
	_head = at
	_forward = heading
	_speed = 0.0
	_pace = 0.0
	_refresh = true
	_trail.clear()
	for i in TRAIL:
		_trail.append(at-heading*(STEP*i))


## 城内只移动玩家。到门边时按出口选择城外集结点，离开太远的旧门才改在另一面候命。
func _park(player: Vector2) -> void:
	var place := _street.place
	var center := Vector2(place.center.x,place.center.z)
	var half := float(place.half)
	var d := player-center
	var near_edge := maxf(absf(d.x),absf(d.y))>maxf(half*0.65,half-108.0)
	var side := Vector2.DOWN
	if near_edge and (half >= 1200.0 or place.kind == "县治"):
		if absf(d.x)>absf(d.y):
			side = Vector2(signf(d.x),0)
		elif absf(d.y)>0.1:
			side = Vector2(0,signf(d.y))
	if waiting and _town == place.id and (_normal == side or not near_edge):
		return
	var tangent := Vector2(side.y,-side.x)
	var town: bool = place.kind == "县治"
	var ordinary := not town and half<1200.0
	# 普通城南瓮城的外门朝东，外门在墙外约 30 米；咸阳南门的两座阙楼在墙外 16 米。
	var along := 35.0 if ordinary else (5.8 if town else 7.2)
	var out := 29.0 if ordinary else (12.0 if town else 35.0)
	_post = center+side*(half+out)+tangent*along
	_normal = side
	_town = place.id
	_place_name = str(CARDINALS[posmod(roundi(side.angle()*4.0/PI),8)])+("街口" if town else "门外")
	waiting = true
	_start(_post,-tangent)


func _field_start(player: Vector2) -> void:
	var heading := _view()
	if not _street.place.is_empty():
		var p := _street.place
		var d := player-Vector2(p.center.x,p.center.z)
		var distance := maxf(absf(d.x),absf(d.y))-float(p.half)
		if distance < 48.0:
			_park(player)
			return
	_start(player-heading*(GAP if _game.carts>0 else 4.3),heading)


func _advance(player: Vector2, dt: float) -> void:
	var delta := player-_head
	var gap := GAP if _game.carts>0 else 4.3
	if waiting:
		# 走向车队时它必须原地等。玩家从门口经过车队，继续向外走才开始跟随。
		if _street.place.get("id","")==_town and delta.length()<90.0 \
				and delta.dot(_normal)<gap+1.6 and absf(delta.cross(_normal))<35.0:
			_speed = 0.0
			return
		waiting = false
	if delta.length()<gap or _near_train(player):
		_speed = 0.0
		return
	var direction := delta.normalized()
	# 骑乘时人物附在坐骑上，人物自身的 velocity 不能代表队伍移动速度。
	var travel := _previous.distance_to(player)/maxf(0.0001,dt)
	_pace = lerpf(_pace,minf(130.0,travel),minf(1.0,dt*9.5))
	var catchup := minf(55.0,(delta.length()-gap)*1.25)
	var wanted := minf((delta.length()-gap)*3.8,maxf(maxf(7.0,_pace+2.0),catchup))
	_speed = move_toward(_speed,wanted,maxf(9.0,wanted*2.0)*dt)
	var meters := minf(_speed*dt,delta.length()-gap)
	if meters<0.0003:
		_speed = 0.0
		return
	var turn := 1.85*dt
	_forward = _forward.rotated(clampf(_forward.angle_to(direction),-turn,turn))
	# 车身转正后再加速，避免拉车马横着滑过车轴。
	var alignment := maxf(0.0,_forward.dot(direction))
	var next := _head+_forward*meters*alignment
	while _trail[0].distance_to(next)>=STEP:
		var p := _trail[0].move_toward(next,STEP)
		if p == _trail[0]:
			break
		_trail.insert(0,p)
		_trail.resize(TRAIL)
	_head = next


## 在车尾或两车之间走动时不拖着整列车后退。
func _near_train(player: Vector2) -> bool:
	if _game.carts == 0:
		return false
	var offset := player-_head
	var depth := -offset.dot(_forward)
	return depth >= -3.0 and depth <= floori((_game.carts-1)*0.5)*ROW_GAP+4.4 \
			and absf(offset.cross(_forward))<6.7


func _point(meters: float) -> Vector2:
	if meters<=0.0:
		return _head-_forward*meters
	var rest := meters-_trail[0].distance_to(_head)
	if rest<=0.0:
		return _head.move_toward(_trail[0],meters)
	var index := mini(floori(rest/STEP),TRAIL-2)
	var a := _trail[index]
	var b := _trail[index+1]
	return a+(b-a)*(rest/STEP-index)


## 前、后各取一点求切向。各排沿同一条行军轨迹逐次过弯。
func frame(meters: float) -> Transform2D:
	var f := _forward
	if meters>0.05:
		var diff := _point(meters-1.85)-_point(meters+1.85)
		if diff.length_squared()>0.09:
			f = diff.normalized()
	return Transform2D(Vector2(f.y,-f.x),f,_point(meters))


func _car_window(player: Vector2) -> void:
	var rows := ceili(_game.carts*0.5)
	var closest := roundi((_head-player).dot(_forward)/ROW_GAP)
	var first := clampi(closest-2,0,maxi(0,rows-CART_WINDOW))
	if _window == first and _car_count == _game.carts:
		return
	_window = first
	_car_count = _game.carts
	_refresh = true
	var low := 1+first*2
	var high := mini(_car_count,low+CART_WINDOW*2-1)
	for n: int in cars.keys():
		if (n < low or n > high) and n!=escort.car_number:
			var old: Wagon = cars[n]
			old.activate(false)
			old.queue_free()
			cars.erase(n)
	for n in range(low,high+1):
		if not cars.has(n):
			var car := Wagon.new()
			add_child(car)
			car.setup(n)
			cars[n] = car


func _update_cars(dt: float, moving: bool) -> void:
	for n: int in cars:
		var car: Wagon = cars[n]
		car.loaded(_game.train.weight()>0.0 or (n==1 and not _game.food.is_empty()))
		if n==escort.car_number:
			continue
		if not moving and not _refresh:
			continue
		var row := floori((n-1)*0.5)
		var tr := frame(row*ROW_GAP)
		var axle := tr.origin+tr.x*(-3.9 if n%2==0 else 0.0)
		var old := Vector2(car.global_position.x,car.global_position.z)
		var moved := 0.0 if _refresh else axle.distance_to(old)
		car.activate(true)
		car.place(axle,tr.y,_surface,moved,moved/maxf(dt,0.0001))


func tick(dt: float, allow: bool, reading: bool) -> void:
	if not visible:
		clear_prompt()
		return
	if not _game.armies.has_companions() and _game.carts==0 and _game.stables.delivered_count()==0:
		if _head.is_finite() or not cars.is_empty():
			_car_window(_position())
			reset()
		return
	var player := _position()
	var inside := _street.inside()
	var old_car := escort.car_number
	escort.update_party(inside)
	ranks.set_escort(escort.members.keys())
	if old_car!=escort.car_number:
		_refresh = true
		_window = -1
	var old_speed := _speed
	var old := _head
	var last_heading := _forward
	var jumped := _previous.is_finite() and _previous.distance_to(player)>maxf(80.0,dt*180.0)
	if inside:
		ranks.regroup()
		_park(player)
	elif not _head.is_finite() or (jumped and (not waiting or player.distance_to(_post)>85.0)):
		waiting = false
		_field_start(player)
	elif not reading and not _game.active_battle:
		_advance(player,dt)
	elif _game.active_battle:
		_speed = 0.0
	_previous = player
	_car_window(player)
	_anchor_age += dt
	var moving := _head != old or _speed != old_speed or last_heading != _forward
	# 流式地形从粗网格更新为近景后，静止的车轮和脚底也要重新贴地。
	if _anchor_age>=1.0:
		_anchor_age = 0.0
		_refresh = _refresh or not moving
	_update_cars(dt,moving)
	escort.tick(dt,player,_view(),cars,reading)
	var nearby := _head.distance_squared_to(player)<240.0*240.0
	ranks.visible = nearby
	ranks.tick(dt,frame,_speed,nearby,moving or _refresh)
	_refresh = false
	_prompt(allow)
