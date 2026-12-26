@tool
extends RefCounted
## 只给地表加一层脚下的近场遮蔽。投影随身体移动，离地、离开镜头和上马后自然淡出。
const GROUND := 1 << 18
const SIDE := 96
static var _textures := {}


static func _texture(mounted: bool) -> Texture2D:
	if _textures.has(mounted):
		return _textures[mounted]
	var image := Image.create(SIDE,SIDE,false,Image.FORMAT_RGBA8)
	for y in SIDE:
		for x in SIDE:
			var u := 2.*(x+.5)/SIDE-1.
			var v := 2.*(y+.5)/SIDE-1.
			var r := u*u+v*v
			# 大范围是躯干遮去的天光。较窄的椭圆收在站姿的踝部和蹄下，边缘保留漫射。
			var shade := .38*exp(-r*3.7)
			if mounted:
				var dx := (absf(u)-.23)*5.4
				var dz := (absf(v)-.39)*4.3
				shade += .33*exp(-dx*dx-dz*dz)
			else:
				var dx := (absf(u)-.19)*5.1
				var dz := (v-u*.45)*3.4
				shade += .40*exp(-dx*dx-dz*dz)
			image.set_pixel(x,y,Color(.033,.024,.021,shade*(1.-smoothstep(.58,1.,r))))
	image.generate_mipmaps()
	var tex := ImageTexture.create_from_image(image)
	_textures[mounted] = tex
	return tex


static func attach(body: Node3D, mounted := false) -> void:
	if Engine.is_editor_hint() or DisplayServer.get_name()=="headless" or body.has_node(^"ContactShade"):
		return
	var printout := Decal.new()
	printout.name = "ContactShade"
	printout.cull_mask = GROUND
	printout.size = Vector3(1.82,1.12,3.04) if mounted else Vector3(1.46,.84,1.33)
	printout.position.y = .017
	printout.texture_albedo = _texture(mounted)
	printout.normal_fade = .62
	printout.upper_fade = .67
	printout.lower_fade = .91
	printout.distance_fade_enabled = true
	printout.distance_fade_begin = 16.
	printout.distance_fade_length = 16.
	body.add_child(printout)
