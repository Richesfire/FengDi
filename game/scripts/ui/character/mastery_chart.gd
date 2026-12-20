extends Control
## 与四象共用天空和控件字体。兵器轮廓用星点与刻线描出，不需要复制七套人物模型。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Mastery := preload("res://action/scripts/weapon_mastery.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const PALE := Color("e2edea")
const GOLD := Color("ffda9b")
const COLD := Color("93bfce")
const COUNT := 7
const PITCH := TAU / COUNT
const TIPS := {"side":"单手剑及同类兵器，持盾也可修习。", "back":"双手剑及同类兵器。", "pole":"长矛、长枪与戟共用，持法和招式各异。",
		"bow":"命中敌人可提高开弓速度。", "crossbow":"命中敌人可提高装填与举弩速度。",
		"throw":"投掷命中敌人可提高引臂速度。", "empty":"徒手击中敌人可提高出拳速度。"}
var _book
var _skill: Mastery
var _prior_layer := 0
var _mist: Texture2D
var _spark: Texture2D
var _yaw := 0.0
var _goal := 0
var _mid := 640.0
var _tabs: Array[Button] = []
var _holding := false
var _start := 0.0
var _origin := 0.0
var _last_scroll := -100
var _progress: Label
var _detail: Label
var _dust := PackedVector3Array()
var selected := ""
var _paths := {}


func build(book, width: float) -> void:
	name = "MasteryChart"
	_book = book
	_skill = book._game.growth.mastery
	_prior_layer = book._header.z_index
	book._header.z_index = book._body.z_index + 1
	size = Vector2(width,720)
	mouse_filter = MOUSE_FILTER_IGNORE
	_mid = width * .5
	_goal = book._weapon_index
	_yaw = _goal
	_mist = Ink.art("celestial_mist")
	_spark = Ink.art("celestial_light")
	_paths = _figures()
	var rng := RandomNumberGenerator.new()
	rng.seed = 209209
	for i in 368:
		_dust.append(Vector3(rng.randf_range(-PI, PI), rng.randf_range(78,514), rng.randf_range(.41,1.58)))
	var back := Ink.button(self,"〈  四象星图",20,"script")
	back.name = "BackToStars"
	Ink.at(back, 152, 13, 135, 52)
	back.pressed.connect(_return_to_stars)
	var span := minf((width-610.0)/COUNT,137.0)
	for i in COUNT:
		var key: String = Mastery.KEYS[i]
		var b := Ink.button(self,"",18,"script")
		b.name = "Mastery_"+key
		Ink.at(b,_mid+(i-COUNT*.5)*span,5,span,65)
		b.accessibility_name = "%s，熟练度 %d" % [Mastery.NAMES[key],_skill.level(key)]
		b.pressed.connect(_turn_to.bind(i))
		b.draw.connect(_tab.bind(b,key))
		b.mouse_entered.connect(b.queue_redraw)
		b.mouse_exited.connect(b.queue_redraw)
		_tabs.append(b)
	for d in [-1,1]:
		var b := Ink.button(self,"〈" if d < 0 else "〉",32,"script")
		b.name = "ArmsPrev" if d < 0 else "ArmsNext"
		Ink.at(b,_mid+d*162-33,438,66,55)
		b.pressed.connect(_shift.bind(d))
	_progress = Ink.label(self,"",18,PALE,"body",MID)
	_progress.name = "MasteryProgress"
	Ink.at(_progress,24,499,width-48,36)
	_detail = Ink.label(self,"",18,Ink.PAPER,"body",MID)
	_detail.name = "MasteryEffect"
	_detail.add_theme_constant_override("line_spacing",9)
	Ink.at(_detail,32,564,width-64,77)
	book._message("拖动、滚轮或 ← → 切换兵器　　　右键返回四象星图　　　有效命中才积累熟练度",Color("a9bac0"))
	set_process(false)
	_present()


func _exit_tree() -> void:
	if is_instance_valid(_book) and is_instance_valid(_book._header):
		_book._header.z_index = _prior_layer


func _return_to_stars() -> void:
	_book._mastery_page(false)


func _tab(button: Button, key: String) -> void:
	var active := selected == key
	var color := GOLD if active else (PALE if button.is_hovered() else Color("abc0c8"))
	var mid := button.size.x*.5
	Ink.text(button,Mastery.NAMES[key],Vector2(0,19),21,color,"script",MID,mid*2)
	Ink.text(button,str(_skill.level(key)),Vector2(0,45),16,color,"serif",MID,mid*2)
	if active:
		Ink.rule(button,Vector2(mid-32,68),Vector2(mid+32,68),.83)


func _shift(step: int) -> void:
	_set_goal(_goal+step)


func _turn_to(index: int) -> void:
	_set_goal(_goal+wrapi(index-_goal,-3,4))


func _set_goal(index: int) -> void:
	_holding = false
	_goal = index
	_book._weapon_index = posmod(index,COUNT)
	if Ink.reduced_motion:
		_yaw = index
		_present()
	else:
		set_process(true)


func route_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_Q,KEY_E]:
		if event.pressed and not event.echo:
			_shift(-1 if event.keycode in [KEY_LEFT,KEY_Q] else 1)
		return true
	if not event is InputEventMouse:
		return false
	var p: Vector2 = get_global_transform_with_canvas().affine_inverse()*event.position
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_return_to_stars()
			return true
		if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
			if event.pressed and Time.get_ticks_msec()-_last_scroll>=85:
				_last_scroll = Time.get_ticks_msec()
				_shift(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and p.y>84 and p.y<429:
				_holding = true
				_start = p.x
				_origin = _yaw
				set_process(false)
				return true
			if _holding and not event.pressed:
				var offset := 0
				if absf(p.x-_start)<7.0 and absf(p.x-_mid)>_mid*.26:
					offset = (1 if p.x>_mid else -1) * (2 if absf(p.x-_mid)>_mid*.73 else 1)
				_set_goal(roundi(_yaw)+offset)
				return true
	elif event is InputEventMouseMotion and _holding:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT)==0:
			_set_goal(roundi(_yaw))
		else:
			_yaw = _origin + (_start-p.x)/(_mid*.51)
			_present()
		return true
	return false


func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and _holding:
		_set_goal(roundi(_yaw))


func _process(delta: float) -> void:
	_yaw = lerpf(_yaw,float(_goal),1.0-exp(-11.5*delta))
	if absf(_yaw-_goal)<.0008:
		_yaw = _goal
		set_process(false)
	_present()


func _present() -> void:
	var key: String = Mastery.KEYS[posmod(roundi(_yaw),COUNT)]
	if key != selected:
		selected = key
		var n := _skill.level(key)
		var xp := _skill.total(key)-Mastery.threshold(n)
		var need := Mastery.threshold(n+1)-Mastery.threshold(n)
		var progress := "已臻圆满" if n>=Mastery.LIMIT else "本级历练  %.2f / %.2f" % [xp,need]
		_progress.text = "熟练度  %d / %d　　　　%s" % [n,Mastery.LIMIT,progress]
		var k := _skill.fraction(key)*100.0
		var effect := "起手  +%.1f%%　　　挥击  +%.1f%%　　　收势  +%.1f%%" % [Mastery.RAISE*k, Mastery.STRIKE*k, Mastery.RECOVER*k]
		if key in ["bow","crossbow","throw"]:
			effect = "%s速度  +%.1f%%" % [{"bow":"开弓","crossbow":"装填与举弩","throw":"引臂"}[key],Mastery.RAISE*k]
		var bonus := roundi(100.0*Mastery.STUDY*_book._game.growth.level("武器掌握"))
		var study := "武器掌握使历练增加 %d%%。" % bonus if bonus > 0 else "武器掌握每级多获 %d%% 历练。" % roundi(100.0*Mastery.STUDY)
		_detail.text = effect + "\n" + TIPS[key] + "　" + study
		for b in _tabs:
			b.queue_redraw()
	var sky: TextureRect = _book._sky
	sky.pivot_offset = sky.size*.5
	sky.scale = Vector2.ONE*1.13
	sky.position = Vector2(-sin(_yaw*PITCH)*sky.size.x*.044,cos(_yaw*PITCH)*sky.size.y*.015)
	queue_redraw()


func _draw() -> void:
	var center := Vector2(_mid,264)
	var extent := Vector2(size.x*1.29,693)
	var phase := _yaw*PITCH
	draw_texture_rect(_mist,Rect2(center-extent*.5+Vector2(-sin(phase)*90,0),extent),false,Color(.73,.91,1,.72))
	for star in _dust:
		var a := wrapf(star.x-phase,-PI,PI)
		if absf(a)<2.35:
			var at := Vector2(_mid+_mid*1.15*sin(.5*a),star.y+14*sin(a))
			draw_circle(at,star.z,Color(COLD,.72),true,-1.0,true)
	for i in range(roundi(_yaw)-2,roundi(_yaw)+3):
		var offset := (i-_yaw)*PITCH
		var depth := 1.0/(1.0+1.29*(1.0-cos(offset)))
		var anchor := center + Vector2(_mid*1.13*sin(offset*.5),38*(1.0-depth))
		var key: String = Mastery.KEYS[posmod(i,COUNT)]
		_emblem(anchor,depth,key)
	var fog := Color("050c13f5")
	_band(0,145,Color("040912fc"),Color(fog,0))
	_band(368,140,Color(fog,0),fog)
	_band(508,212,fog,Color("05090dfe"))
	Ink.rule(self,Vector2(40,76),Vector2(size.x-40,76),.55,false)
	Ink.rule(self,Vector2(45,652),Vector2(size.x-45,652),.49,false)
	Ink.text(self, Mastery.NAMES[selected], Vector2(_mid-133,466),39,GOLD,"title",MID,266)
	var n := _skill.level(selected)
	var amount := 1.0 if n>=Mastery.LIMIT else clampf(inverse_lerp(Mastery.threshold(n),Mastery.threshold(n+1),_skill.total(selected)),0.0,1.0)
	var a := Vector2(_mid-260,548)
	var b := Vector2(_mid+260,548)
	draw_line(a,b,Color(Ink.BRASS,.57),2,true)
	if amount>0:
		draw_line(a,a.lerp(b,amount),GOLD,2.5,true)
		Ink.diamond(self,a.lerp(b,amount),4,GOLD)
	Ink.diamond(self,a,4,Ink.BRASS,true)
	Ink.diamond(self,b,4,Ink.BRASS,true)


func _band(y: float,h: float,top: Color,bottom: Color) -> void:
	draw_polygon(PackedVector2Array([Vector2(0,y),Vector2(size.x,y),Vector2(size.x,y+h),Vector2(0,y+h)]),PackedColorArray([top,top,bottom,bottom]))


func _emblem(at: Vector2,z: float,key: String) -> void:
	var main := smoothstep(.66,.995,z)
	var r := 145.0*z
	var ink := Color(COLD.lerp(GOLD,main),.24+.72*z)
	draw_arc(at,r,0,TAU,100,Color(ink,.19*z),1.0,true)
	for i in 4:
		draw_arc(at,r+6*z,i*PI*.5+.19,(i+1)*PI*.5-.19,36,Color(ink,.47*z),1.1,true)
	for i in 48:
		var d := Vector2.from_angle(i*TAU/48)
		var mark := i%12==0
		draw_line(at+d*(r+2*z),at+d*(r+(12 if mark else 5)*z),Color(ink,.67*z if mark else .29*z),1.1,true)
		if mark:
			Ink.diamond(self,at+d*(r+6*z),3.6*z,ink)
	for chain: Array in _paths[key]:
		var line := PackedVector2Array()
		for point: Vector2 in chain:
			line.append(at+point*z)
		draw_polyline(line,Color(ink,.065*z),7.0*z,true)
		draw_polyline(line,ink,1.35*z+.5,true)
		for i in line.size():
			var bright := i==0 or i==line.size()-1
			var w := (31.0 if bright else 16.0)*z
			draw_texture_rect(_spark,Rect2(line[i]-Vector2.ONE*w*.5,Vector2.ONE*w),false,Color(ink,.68*z))
			Ink.diamond(self,line[i],(2.55 if bright else 1.48)*z,Color(PALE,ink.a))
	if z < .94:
		var title: String = "%s　%d" % [Mastery.NAMES[key],_skill.level(key)]
		Ink.text(self,title,at+Vector2(-83,r+32),14+8*z,Color(PALE,.95*z),"script",MID,166)


## 每一条折线都可单独调整。星点落在刀尖、护手、弓梢和机括处。
static func _figures() -> Dictionary:
	var maps := {
		"side":[[-74,78,-49,42,43,-73,79,-93,64,-57,-36,52,-74,78],[-61,29,-36,37,-22,60],[-48,46,79,-93],[-79,71,-65,84]],
		"back":[[-85,88,-40,34,33,-58,86,-90,55,-39,-26,46,-75,98,-85,88],[-67,13,-62,25,-22,58,-8,62],[-36,41,86,-90],[-67,62,-55,72],[-54,49,-43,60]],
		"pole":[[-91,104,49,-59,59,-51,-84,110], [49,-59,44,-74,95,-108,73,-52,59,-51],[54,-54,95,-108],[20,-30,2,-54,32,-42,43,-32,28,-19],[31,-40,38,-32]],
		"bow":[[-64,-103,-35,-91,-15,-68,12,-43,15,-18,15,18,12,43,-15,68,-35,91,-64,103],[-64,-103,-89,0,-64,103],[-89,0,95,0],[75,-8,95,0,75,8],[-76,-12,-61,0,-76,12]],
		"crossbow":[[-8,111,-10,-73,0,-96,10,-73,8,111,-8,111],[-115,-29,-83,-49,-42,-53,0,-47,42,-53,83,-49,115,-29],[-115,-29,0,33,115,-29],[0,-96,0,42],[-15,39,15,39]],
		"throw":[[-102,61,27,-74,22,-79,52,-98,35,-69,27,-74],[-81,88,60,-59,54,-64,87,-86,66,-53,60,-59],[-45,99,76,-27,71,-33,101,-52,81,-21,76,-27],[-63,9,0,70],[-34,-25,31,36]],
		"empty":[[-46,87,-46,51,-79,19,-83,-37,-62,-63,-39,-60,-22,-79,3,-71,31,-76,51,-62,69,-57,80,-33,72,10,48,53,48,87,-46,87],[-79,-14,-51,-28,-3,-9,-8,14,-42,6,-25,30],[-39,-60,-37,-22],[3,-71,4,-11,23,-4,33,-59],[23,-4,49,1,60,-47],[-46,54,48,54],[-43,70,45,70]]
	}
	for key in maps:
		for j in maps[key].size():
			var coords: Array = maps[key][j]
			var chain := []
			for i in range(0,coords.size(),2):
				chain.append(Vector2(coords[i],coords[i+1]))
			maps[key][j] = chain
	return maps
