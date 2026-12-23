extends Control
## 对话保留场景和说话者，话题在身边，回应放在下方。临时镜头不写回玩家的朝向和视距。
signal chosen(action: String)
const Keys := preload("res://scripts/input/bindings.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Names := preload("res://scripts/settlements/town_people.gd")
const Identity := preload("res://scripts/world/player_identity.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const VIEW := Vector2(1440,810)
const GREETING := {
	"arms":"剑、弩、甲衣都在这里。想试哪一件？",
	"supply":"谷粟刚送来，布匹也有。客官要备几日的粮？",
	"stable":"马都在厩里。看中了便立券，随军的马，我叫人送出城去。",
	"forge":"要给自己换身甲，还是给营里的弟兄置办军装？",
	"post":"这几封信还缺人送。足下要往哪儿去？",
	"tavern":"进来坐。此间往来的人多，想找谁，问我便是。",
	"inn":"赶路辛苦了。要住店，还是先问问房钱？",
	"official":"城中诸事，都须按律办理。足下此来所为何事？"}
var subject := {}
var actor: Node3D
var negotiated := false
var _book
var _topics: Control
var _subtitle: Label
var _talk_keys: Label
var _mounts: Array = []
var _first := 0
var _choices: Array[Button] = []
var _current := 0
var _visited := {}
var _camera: Camera3D
var _previous: Camera3D
var _hidden: Array[Node3D] = []
var _nameplate: Label3D
var _light: OmniLight3D
var _return_line := ""
var _busy := false
var _plate_y := 0.0
var _actor_process := Node.PROCESS_MODE_INHERIT


func open(owner, speaker: Node3D, contact: Dictionary, plate: Label3D = null) -> void:
	_book = owner
	subject = contact
	actor = speaker
	_nameplate = plate
	if is_instance_valid(plate):
		_plate_y = plate.position.y
		plate.position.y = 1.965
	name = "Talk"
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_book._root.add_child(self)
	fit()
	_focus_actor()
	_topics = _book._layer(self,870,0,535,620)
	_subtitle = _book._label(self,"",120,660,1200,93,26,Ink.PAPER,MID)
	_subtitle.name = "Reply"
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.add_theme_font_override("font",Ink.font("serif"))
	_outline(_subtitle,7)
	_talk_keys = _book._label(self,"",825,753,569,39,16,Ink.MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	_outline(_talk_keys,4)
	present(subject.get("greeting",GREETING.get(subject.role,"足下有何见教？")))
	Ink.show_in(_topics,Vector2(28,0),.17)


func fit() -> void:
	var available: Vector2 = _book._root.size
	size = VIEW
	var k := minf(available.x/VIEW.x,available.y/VIEW.y)
	scale = Vector2.ONE*maxf(.01,k)
	position = ((available-VIEW*k)*.5).round()


static func _outline(control: Control, width: int) -> void:
	control.add_theme_color_override("font_outline_color",Color("0c100fc4"))
	control.add_theme_constant_override("outline_size",width)
	control.add_theme_color_override("font_shadow_color",Color("030606cc"))
	control.add_theme_constant_override("shadow_offset_y",2)


static func appearance(seed_id: int) -> Dictionary:
	var face := Identity.face()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id
	for key in Identity.SHAPES:
		face[key] = rng.randi_range(-56,56)
	face.knot = rng.randi_range(0,3)
	face.skin = rng.randi_range(0,3)
	face.beard = rng.randi_range(0,3)
	face.hair = rng.randi_range(0,2)
	return face


static func dress(speaker: Node3D, who: Dictionary) -> void:
	var model := speaker.get_child(0) as Node3D
	if model.has_meta("fd_face"):
		return
	model.set_meta("fd_face",appearance(int(who.seed)))
	var worn: Dictionary = who.get("outfit",{"身":"qin_body_t1","腿":"qin_boot_t1"})
	# 城中外衫和冠由二十号文件绑定。只覆盖这个人的外观，不改变装备和战斗属性。
	var robes := {"official":"prefect","envoy":"envoy","guest":"scholar","post":"scholar","inn":"keeper",
			"tavern":"keeper","stable":"seller","supply":"seller","arms":"seller"}
	var code: String = who.get("robe",robes.get(who.get("post",who.get("role","")),""))
	if code!="":
		worn = worn.duplicate()
		worn.erase("身")
		worn.erase("内衬")
	Outfit.apply(model,worn,false)
	if code!="":
		var library := load("res://assets/actors/town_costumes.res") as MeshLibrary
		var sk := model.get_node("ren/Skeleton3D") as Skeleton3D
		var skin := (sk.get_node("Body") as MeshInstance3D).skin
		var garb := library.get_item_mesh(library.find_item_by_name(code))
		Outfit._show_piece(sk,"TownRobe",garb,skin)
		if code in ["prefect","envoy","keeper"] and sk.has_node("RenKnot"):
			sk.get_node("RenKnot").hide()


func _focus_actor() -> void:
	if not is_instance_valid(actor):
		return
	if subject.get("seed",-1)>=0:
		dress(actor,subject)
	_actor_process = actor.process_mode
	actor.process_mode = Node.PROCESS_MODE_ALWAYS
	var view := actor.get_viewport()
	_previous = view.get_camera_3d()
	var hero: Node3D = subject.get("player",_book._hero)
	var viewer: Node3D = subject.get("viewer",hero)
	for body: Node3D in [viewer,hero.get("mount_horse")]:
		if body!=null and body.visible:
			body.hide()
			_hidden.append(body)
	var delta := viewer.global_position-actor.global_position
	delta.y = 0.0
	if delta.length_squared()<.02:
		delta = actor.global_basis.z
	delta = delta.normalized()
	actor.face_toward(delta)
	var lateral := Vector3.UP.cross(delta)
	var aim := actor.global_position+Vector3.UP*(1.425*actor.scale.y)
	var eye := aim+Vector3.UP*.22+delta*1.75
	var ray := PhysicsRayQueryParameters3D.create(aim,eye,1)
	var space := actor.get_world_3d().direct_space_state
	var hit := space.intersect_ray(ray)
	if not hit.is_empty():
		var barrier: Vector3 = hit.position
		eye = aim.lerp(eye,clampf(aim.distance_to(barrier)/1.77-.06,.44,1.))
	var d := eye.distance_to(aim)
	_camera = Camera3D.new()
	_camera.name = "TalkView"
	_camera.near = .045
	_camera.far = 2400.
	_camera.fov = clampf(rad_to_deg(2.0*atan(.675/d)),35.,76.)
	actor.get_parent().add_child(_camera)
	_camera.global_position = eye
	_camera.look_at(aim+lateral*.31,Vector3.UP)
	_camera.make_current()
	_light = OmniLight3D.new()
	_light.light_color = Color("ffe7c7")
	_light.light_energy = 1.42 if subject.has("shop_ref") else 1.85
	_light.omni_range = 3.25
	_camera.add_child(_light)
	_light.position = Vector3(-.68,.45,-.63)
	var fill := OmniLight3D.new()
	fill.light_color = Color("bacdd5")
	fill.light_energy = .65
	fill.omni_range = 2.35
	_camera.add_child(fill)
	fill.position = Vector3(.52,.37,-.78)


func finish() -> void:
	if is_instance_valid(_nameplate):
		_nameplate.hide()
		_nameplate.position.y = _plate_y
	if is_instance_valid(actor):
		actor.process_mode = _actor_process
	if is_instance_valid(_previous) and _previous.is_inside_tree():
		_previous.make_current()
	if is_instance_valid(_camera):
		_camera.queue_free()
	_camera = null
	for node in _hidden:
		if is_instance_valid(node):
			node.show()
	_hidden.clear()
	actor = null


func _process(_dt: float) -> void:
	if is_instance_valid(_nameplate):
		_nameplate.visible = visible and Keys.held("names")


func _draw() -> void:
	for i in 48:
		var t := float(i)/48.0
		draw_rect(Rect2(-500,489+i*7,2440,7.05),Color(0.014,0.022,0.024,.89*t*t))
		draw_rect(Rect2(650+i*17,-390,17.05,1600),Color(0.012,0.017,0.019,.68*smoothstep(.0,.72,t)))
	draw_rect(Rect2(-500,825,2440,550),Color("080d0ecf"))
	draw_rect(Rect2(1465,-390,600,1600),Color("080d0eb0"))
	var mid := Vector2(720,651)
	Ink.diamond(self,mid,3.1,Ink.GOLD)
	for side: float in [-1.,1.]:
		draw_line(mid+Vector2(10*side,0),mid+Vector2(147*side,0),Color("c49a5d7c"),1.0)
	if not _choices.is_empty():
		var pos := _topics.position
		var bottom := pos.y+_choices.size()*53.
		draw_line(Vector2(pos.x-11,pos.y-10),Vector2(pos.x-11,bottom+10),Color("c8aa7491"),1.1)
		for y: float in [pos.y-13,bottom+13]:
			Ink.diamond(self,Vector2(pos.x-11,y),3.1,Ink.GOLD)


func present(line := "") -> void:
	var from_shop := not visible
	_busy = false
	_mounts = []
	_talk_keys.text = "↑ ↓  选择　   回车  回应　   Esc  告辞"
	visible = true
	if line!="":
		_subtitle.text = line
		_return_line = line
	else:
		_subtitle.text = _return_line
	if from_shop:
		Ink.show_in(self,Vector2.ZERO,.14)
	_book._erase(_topics)
	_choices.clear()
	var role: String = subject.role
	if role in ["arms","supply","stable"]:
		_option("trade","看看你这里的货。")
		if role=="stable":
			var tickets: Array = subject.get("available",[])
			if not tickets.is_empty():
				_option("redeem","牵一匹到厩前，我要骑。　可领 %d 匹"%tickets.size())
		if not negotiated:
			_option("bargain","多有往来，价钱可否让些？")
		else:
			_option("price","按方才说好的价钱。")
	elif role=="forge":
		_option("forge","我想看看可用的甲胄。")
		_option("smith","给部下置办一批装备。")
	elif role=="post":
		_option("post","可有顺路的书信？")
	for extra: Array in subject.get("choices",[]):
		_option(extra[0],extra[1])
	if not subject.get("finished",false):
		_option("news","近来城里有什么消息？")
	_option("leave","告辞。")
	_arrange()


## 有多匹时先报马籍。这里只持有选择项，点选后仍由在场马贩核对原厩和当前骑手。
func choose_mount(rows: Array, first := 0) -> void:
	_busy = false
	_mounts = rows
	_first = first
	_subtitle.text = "想牵哪一匹？报个马籍，我这就给你带到厩前。"
	_talk_keys.text = "↑ ↓  选择　   回车  牵马　   Esc  返回"
	_book._erase(_topics)
	_choices.clear()
	for i in range(first,mini(first+4,rows.size())):
		var row: Dictionary = rows[i]
		_option("lead_"+str(row.ref),row.title)
	if rows.size()>4:
		_option("next_mount","再翻一页。　%d / %d"%[int(first/4.)+1,ceili(rows.size()/4.)])
	_option("return_stable","先不牵了。")
	_arrange()


func _arrange() -> void:
	_topics.position.y = clampf(415.-26.5*_choices.size(),105.,490.)
	_current = 0
	_mark(0)
	queue_redraw()


func _option(action: String, line: String) -> void:
	var i := _choices.size()
	var b: Button = _book._button(_topics,"Talk_"+action,"",0,i*53.,510,52,_select.bind(action))
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("action",action)
	b.mouse_entered.connect(_mark.bind(i))
	UI.open_button(b)
	var title: Label = _book._label(b,line,29,1,473,51,22,Ink.PAPER)
	title.name = "Line"
	title.add_theme_font_override("font",Ink.font("serif"))
	_outline(title,5)
	b.draw.connect(func():
		if b.get_meta("lit",false):
			Ink.wash(b,Rect2(0,3,500,45),Color("9e774441"),.34)
			Ink.diamond(b,Vector2(9,25),4.0,Ink.GOLD))
	_choices.append(b)


func _mark(index: int) -> void:
	if _choices.is_empty():
		return
	_current = posmod(index,_choices.size())
	for i in _choices.size():
		var b := _choices[i]
		var lit := _current==i
		b.set_meta("lit",lit)
		var seen := _visited.has(b.get_meta("action"))
		b.get_node("Line").add_theme_color_override("font_color",Ink.GOLD if lit else Ink.MUTED if seen else Ink.PAPER)
		b.queue_redraw()


func _select(action: String) -> void:
	if _busy or not visible:
		return
	if not _mounts.is_empty():
		if action in ["leave","return_stable"]:
			present()
			return
		if action=="next_mount":
			choose_mount(_mounts,0 if _first+4>=_mounts.size() else _first+4)
			return
	_busy = true
	_visited[action] = true
	chosen.emit(action)


func handle(e: InputEvent) -> void:
	var action := ""
	if e is InputEventKey:
		if e.pressed and not e.echo:
			match Keys.code(e):
				KEY_UP,KEY_W: _mark(_current-1)
				KEY_DOWN,KEY_S: _mark(_current+1)
				KEY_ENTER,KEY_KP_ENTER,KEY_F: action = _choices[_current].get_meta("action")
				KEY_ESCAPE,KEY_TAB: action = "leave"
	elif e is InputEventMouseButton and e.pressed:
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP: _mark(_current-1)
			MOUSE_BUTTON_WHEEL_DOWN: _mark(_current+1)
			MOUSE_BUTTON_RIGHT: action = "leave"
			_: return
	else:
		return
	get_viewport().set_input_as_handled()
	if action!="":
		_select(action)
