extends Control
## 城内的一间屋。独立渲染并冻结街道，人物和账目都从玩家当前的聚落读取。
signal spoke(who: Dictionary, actor: Node3D, label: Label3D)
signal departed(door: bool)
const Keys := preload("res://scripts/input/bindings.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const Voice := preload("res://scripts/ui/town/town_dialogue.gd")
const Framing := preload("res://scripts/ui/town/conversation_view.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const SCENES := {"tavern":"tavern","inn":"inn","official":"court"}
const POSITION := {"tavern":"Host","inn":"Host","guest":"Guest","worker":"Worker",
		"official":"Officer","orders":"Marshal","envoy":"Envoy"}
const MID := HORIZONTAL_ALIGNMENT_CENTER
const Grain := preload("res://assets/interiors/furnish.gdshader")
const MAX_TALK := 2.85
const VIEW := Vector2(1440.,810.)
var shop := {}
var residents := {}
var private_guest := {}
var visitor: Actor
var hall: Node3D
var _stage: SubViewport
var _eye: Camera3D
var _book
var _game
var _blocks: Array[Rect2] = []
var _hud: Control
var _prompt: Label
var _mark: Label
var _caption: Label
var _yaw := 0.
var _pitch := -.135
var _hold := {}
var _listening := false
var _drift := Vector3.ZERO
var _focus := ""


func open(book, address: Dictionary, speaker := "") -> void:
	_book = book
	_game = book._game
	shop = address
	name = "Interior"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var display := SubViewportContainer.new()
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.stretch = true
	add_child(display)
	Ink.fill(display)
	_stage = SubViewport.new()
	_stage.name = "IndoorView"
	_stage.own_world_3d = true
	_stage.handle_input_locally = false
	_stage.gui_disable_input = true
	_stage.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_stage.msaa_3d = Viewport.MSAA_2X
	_stage.positional_shadow_atlas_size = 2048
	display.add_child(_stage)
	if shop.role=="inn" and speaker!="":
		var who: Dictionary = _game.visits.find(_game,shop,speaker)
		if who.get("role","")=="lodger" and not who.lobby:
			private_guest = who
	var file := "res://assets/interiors/%s.glb" % (SCENES[shop.role] if private_guest.is_empty() else "chamber")
	hall = (load(file) as PackedScene).instantiate() as Node3D
	_stage.add_child(hall)
	for child in hall.get_children():
		if child is Node3D and str(child.name).begins_with("Solid_"):
			var extent := Vector2(child.scale.x,child.scale.z)
			_blocks.append(Rect2(Vector2(child.position.x,child.position.z)-extent*.5,extent))
	_surfaces()
	_light()
	visitor = Actor.new()
	visitor.name = "Visitor"
	hall.add_child(visitor)
	visitor.setup(1,3)
	visitor.position = point("Start")
	if not private_guest.is_empty():
		# 单间从门槛内迎客，给身后的第三人称镜头留出一步。
		visitor.position.z = minf(visitor.position.z,point("Exit").z-1.46)
	visitor.scale = Vector3.ONE
	_contact(visitor)
	visitor.position.y = .018
	visitor.face_toward(Vector3.FORWARD)
	var model := visitor.get_child(0) as Node3D
	model.set_meta("fd_face",_game.identity.face)
	Outfit.apply(model,_game.gear.bag.equipped_by("player"),false)
	_eye = Camera3D.new()
	_eye.name = "WalkView"
	_eye.fov = 67
	_eye.far = 44.
	_eye.near = .045
	hall.add_child(_eye)
	_eye.make_current()
	_hud = _book._layer(self,0,0,VIEW.x,VIEW.y)
	var heading: Label = _book._label(_hud,shop.name,65,30,480,52,33,Ink.PAPER)
	heading.add_theme_font_override("font",Ink.font("title"))
	var place: Label = _book._label(_hud,_book.city.name+"　 /　 "+str(shop.get("ward","")),68,88,440,28,18,Ink.GOLD)
	if shop.role=="official":
		place.text = _book.city.name+"　 /　 "+_book.city.get("country","")
	var legend := "%s %s %s %s  行走      %s  显示姓名      Esc  返回" % [
		Keys.caption("move_forward"),Keys.caption("move_left"),Keys.caption("move_back"),
		Keys.caption("move_right"),Keys.caption("names")]
	var tip: Label = _book._label(_hud,legend,330,750,780,37,18,Ink.PAPER,MID)
	_caption = _book._label(_hud,"",767,38,610,43,20,Ink.PAPER,HORIZONTAL_ALIGNMENT_RIGHT)
	_prompt = _book._label(_hud,"",395,639,650,62,27,Ink.PAPER,MID)
	_prompt.name = "Action"
	_mark = _book._label(_hud,"·",703,384,34,42,27,Color("fff1d3b9"),MID)
	for label in [heading,place,tip,_caption,_prompt,_mark]:
		Voice._outline(label,4)
	resized.connect(fit)
	fit()
	refresh()
	listen(false)


func point(tag: String) -> Vector3:
	return (hall.get_node(tag) as Node3D).position


func fit() -> void:
	if _hud:
		var k := maxf(.01,minf(size.x/VIEW.x,size.y/VIEW.y))
		_hud.scale = Vector2.ONE*k
		_hud.position = ((size-VIEW*k)*.5).round()


func _surfaces() -> void:
	var architecture := hall.get_node("Hall") as MeshInstance3D
	var kinds := [
		["梁","木脚","黑木","木地板","旧木","阳木","磨木"],["漆柱","漆面","墨漆"],
		["暖席","缃席","茶布","帐布","帷幔","青锦","麻袋"],["石础","灰泥","灰墙","石沿","灰砖","淡砖","墨砖"]]
	for i in architecture.mesh.get_surface_count():
		var source := architecture.mesh.surface_get_material(i) as StandardMaterial3D
		for n in kinds.size():
			if source.resource_name not in kinds[n]:
				continue
			var surface := ShaderMaterial.new()
			surface.shader = Grain
			surface.set_shader_parameter("dye",source.albedo_color)
			surface.set_shader_parameter("fibre",n)
			surface.set_shader_parameter("grain_scale",.86 if n==0 else 1.)
			architecture.set_surface_override_material(i,surface)
			break


func _contact(actor: Node3D) -> void:
	var spot := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(1.03,.71)
	var shade := StandardMaterial3D.new()
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var radial := GradientTexture2D.new()
	radial.fill = GradientTexture2D.FILL_RADIAL
	radial.fill_from = Vector2(.5,.5)
	radial.fill_to = Vector2(1.,.5)
	radial.width = 64
	radial.height = 64
	radial.gradient = Gradient.new()
	radial.gradient.offsets = PackedFloat32Array([0.,.32,.74,1.])
	radial.gradient.colors = PackedColorArray([Color("1d100aae"),Color("23140991"),Color("29180d36"),Color("29180d00")])
	shade.albedo_texture = radial
	mesh.material = shade
	spot.mesh = mesh
	spot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spot.position.y = .033
	actor.add_child(spot)


func _light() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("322720")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c1cbd2")
	environment.ambient_light_energy = .42
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = .765
	var world := WorldEnvironment.new()
	world.environment = environment
	hall.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("d9e1ef")
	sun.light_energy = .46
	hall.add_child(sun)
	sun.rotation_degrees = Vector3(-48.,32.,0)
	var lamps := [Vector3(-3.52,2.86,-3.50),Vector3(3.52,2.86,-3.50),
			Vector3(-4.55,2.86,.28),Vector3(4.55,2.86,.28),
			Vector3(-3.65,2.83,4.02),Vector3(3.65,2.83,4.02),Vector3(0.,2.75,-5.85)]
	if not private_guest.is_empty():
		lamps = [point("LampA"),point("LampB")]
	for pair: Vector3 in lamps:
		var flame := OmniLight3D.new()
		flame.light_color = Color("ffca89")
		flame.light_energy = 1.25
		flame.omni_range = 5.95
		flame.position = pair
		hall.add_child(flame)
	var light := SpotLight3D.new()
	light.light_color = Color("fff4de")
	light.light_energy = 2.55
	light.spot_range = 10.
	light.spot_angle = 63.
	light.shadow_enabled = true
	hall.add_child(light)
	light.position = Vector3(-1.32,3.83,.82)
	light.look_at(Vector3(.0,.0,-2.13))


func refresh() -> void:
	var rows: Array = _game.visits.list(_game,shop) if private_guest.is_empty() else [private_guest]
	var still := {}
	for row: Dictionary in rows:
		still[row.id] = true
		if residents.has(row.id) and row.seed==residents[row.id].who.seed:
			residents[row.id].who = row
			continue
		_remove(row.id)
		var anchor: String = POSITION.get(row.get("post",row.role),"")
		if row.role=="lodger":
			anchor = "Lodger"+str(row.bed-1) if private_guest.is_empty() else "Lodger"
		elif row.role=="merc":
			anchor = "Merc1" if row.id.ends_with("merc1") else "Merc0"
		var actor := Actor.new()
		hall.add_child(actor)
		actor.setup(1,row.seed)
		actor.position = point(anchor)
		actor.face_toward(Vector3(0,0,3)-actor.position)
		Voice.dress(actor,row)
		_contact(actor)
		var plate := Label3D.new()
		plate.text = row.name+" · "+row.title
		plate.font = Ink.font()
		plate.outline_size = 8
		plate.font_size = 28
		plate.position.y = 2.035
		plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		plate.fixed_size = true
		plate.pixel_size = .00105
		plate.modulate = Ink.PAPER
		plate.hide()
		actor.add_child(plate)
		residents[row.id] = {"actor":actor,"label":plate,"who":row}
	for key: String in residents.keys():
		if not still.has(key):
			_remove(key)
	var purse := "%d 钱"%_game.money.gold
	_caption.text = purse
	if shop.role=="inn":
		var rate: Dictionary = _game.visits.lodging(_game,shop)
		_caption.text = "%s　　已住 %d / %d　　生命 %d / %d　　%s"%[
				rate.quality,rate.occupied,rate.beds,roundi(_book._hero.health),roundi(_book._hero.max_health),purse]
	elif shop.role=="tavern":
		_caption.text = "来客 %d 人　　 %s"%[maxi(0,rows.size()-1),purse]


func _remove(id: String) -> void:
	if not residents.has(id):
		return
	var body: Node3D = residents[id].actor
	residents.erase(id)
	body.hide()
	body.queue_free()


func listen(engaged: bool) -> void:
	_listening = engaged
	_hold.clear()
	_drift = Vector3.ZERO
	visitor.stride(0.)
	if engaged: visitor.show()
	_hud.visible = not engaged
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if engaged else Input.MOUSE_MODE_CAPTURED
	for row: Dictionary in residents.values():
		row.label.hide()
	if not engaged:
		visitor.end_talk()
		_eye.make_current()
		_view()


func _blocked(at: Vector3) -> bool:
	if absf(at.x)>7.33 or absf(at.z)>6.64:
		return true
	for area in _blocks:
		if area.grow(.275).has_point(Vector2(at.x,at.z)):
			return true
	for row: Dictionary in residents.values():
		if at.distance_squared_to(row.actor.position)<.415:
			return true
	return false


func _process(delta: float) -> void:
	if _listening or not is_visible_in_tree():
		return
	var dt := minf(delta,.08)
	_yaw += (float(_hold.has(KEY_LEFT))-float(_hold.has(KEY_RIGHT)))*dt*1.93
	var input := Vector3(float(_hold.has(KEY_D))-float(_hold.has(KEY_A)),0.,
			float(_hold.has(KEY_S))-float(_hold.has(KEY_W)))
	var dir := input.normalized().rotated(Vector3.UP,_yaw)
	_drift = _drift.move_toward(dir*(3.94 if _hold.has(KEY_SHIFT) else 2.18),dt*15.)
	var start := visitor.position
	var stride := _drift*dt
	for step in [Vector3(stride.x,0,0),Vector3(0,0,stride.z)]:
		if not _blocked(visitor.position+step):
			visitor.position += step
	var displacement := visitor.position-start
	if displacement.length_squared()>.0000001:
		visitor.face_toward(displacement)
	visitor.stride(displacement.length()/maxf(.001,dt))
	_view()



func _view() -> void:
	var ahead := Vector3.FORWARD.rotated(Vector3.UP,_yaw)
	var right := ahead.cross(Vector3.UP)
	var sight := ahead*cos(_pitch)+Vector3.UP*sin(_pitch)
	var focus := visitor.position+Vector3.UP*1.49
	var offset := -sight*2.18+right*.38
	# 镜头靠墙时沿视线收近，不穿过外墙、床帐或后排货架。
	var desired := focus+offset
	if shop.role=="inn":
		desired.x = clampf(desired.x,-3.04,3.04)
	_eye.position = Framing.room_point(hall,focus,desired)
	_eye.look_at(_eye.position+sight)
	visitor.visible = _eye.position.distance_to(focus)>.74
	var chosen := ""
	var best := 0.
	var names := Keys.held("names") or _hold.has(KEY_ALT)
	for id: String in residents:
		var row: Dictionary = residents[id]
		var vec: Vector3 = row.actor.position-visitor.position
		var dist := vec.length()
		row.label.visible = names and vec.dot(ahead)>0.
		if dist>MAX_TALK:
			continue
		var aim := _score(row.actor.position+Vector3.UP*1.38,dist)
		if aim>best:
			chosen = id
			best = aim
	var to_exit := point("Exit")-visitor.position
	if to_exit.length()<=1.95 and _score(point("Exit")+Vector3.UP*1.44,to_exit.length())>best:
		chosen = "door"
	_focus = chosen
	_prompt.visible = chosen!=""
	if chosen!="":
		_prompt.text = "%s　%s"%[Keys.caption("interact"),"离开" if chosen=="door" else "交谈"]


func _score(target: Vector3, distance: float) -> float:
	var to := (target-_eye.position).normalized()
	var straight := -_eye.basis.z.dot(to)
	if straight<.90:
		return 0.
	# 排除从角色背后穿过自身的射线，避免转身前误开门。
	var heading := Vector3.FORWARD.rotated(Vector3.UP,_yaw)
	if (target-visitor.position).dot(heading)<-.08:
		return 0.
	return straight-.0075*distance


func converse(id: String) -> void:
	if _listening or not residents.has(id):
		return
	var row: Dictionary = residents[id]
	var now: Dictionary = _game.visits.find(_game,shop,id)
	if now.is_empty() or now.seed!=row.who.seed:
		refresh()
		return
	listen(true)
	visitor.turn_for_talk(row.actor.global_position-visitor.global_position)
	spoke.emit(now,row.actor,row.label)


func handle(event: InputEvent) -> void:
	if _listening:
		return
	if event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()
		if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
			_yaw -= event.relative.x*.0031
			_pitch = clampf(_pitch-event.relative.y*.0026,-.68,.44)
			_view()
		return
	if not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if event.echo:
		return
	var key := Keys.code(event)
	if not event.pressed:
		_hold.erase(key)
	elif key in [KEY_ESCAPE,KEY_TAB]:
		departed.emit(false)
	elif key in [KEY_F,KEY_ENTER]:
		_view()
		if _focus=="door":
			departed.emit(true)
		elif _focus!="":
			converse(_focus)
	else:
		_hold[key] = true


func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		_hold.clear()
		_drift = Vector3.ZERO
