extends RefCounted
## 一张原创矢量纹样表。编辑器、军务和头顶圆标使用同一纹样和配色。
const Identity := preload("res://scripts/world/player_identity.gd")
const ATLAS := preload("res://assets/ui/flag_seals.svg")
const FRIEND := Color("99d6bd")
const GOLD := Color("dcb374")
const EDGE := Color("181917")


static func seal(c: CanvasItem, mark: int, pos: Vector2, side: float, ink: Color) -> void:
	var tile := ATLAS.get_size()/Vector2(6,4)
	c.draw_texture_rect_region(ATLAS,Rect2(pos-Vector2.ONE*side*.5,Vector2.ONE*side),
			Rect2(Vector2(mark%6,mark/6)*tile,tile),ink,false,true)


static func emblem(c: CanvasItem, flag: Dictionary, center: Vector2, diameter: float, alpha := 1.) -> void:
	var fill := Color(Identity.INKS[flag.field])
	var tone := Color(Identity.INKS[flag.ink])
	var size := diameter*float(flag.scale)*.01
	if absf(tone.get_luminance()-fill.get_luminance())<.25:
		var edge := Color(Color("f7e2b6") if fill.get_luminance()<.46 else EDGE,alpha*.97)
		for dir in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			seal(c,flag.mark,center+dir*maxf(.85,size*.012),size,edge)
	seal(c,flag.mark,center,size,Color(tone,alpha))


static func badge(c: CanvasItem, flag: Dictionary, at: Vector2, r: float, ally := false, alpha := 1.) -> void:
	var ring := FRIEND if ally else GOLD
	c.draw_circle(at,r+1.5,Color(EDGE,alpha*.87),true,-1.,true)
	c.draw_circle(at,r,Color(ring,alpha),true,-1.,true)
	c.draw_circle(at,r-maxf(1.4,r*.09),Color(Color(Identity.INKS[flag.field]),alpha),true,-1.,true)
	emblem(c,flag,at,r*1.68,alpha)
	if ally:
		c.draw_arc(at,r+3.5,-PI*.8,-PI*.2,14,Color(ring,alpha),1.8,true)


static func hanging(c: CanvasItem, flag: Dictionary, r: Rect2) -> void:
	var cloth := Color(Identity.INKS[flag.field])
	var ink := Color(Identity.INKS[flag.ink])
	var x:=r.position.x
	var y:=r.position.y
	var w:=r.size.x
	var h:=r.size.y
	var mid:=r.get_center()
	c.draw_rect(Rect2(x-18,y-10,w+36,10),Color("422e22"))
	c.draw_rect(Rect2(x-18,y-10,w+36,2),Color("b5905a"))
	for v in [x-18,x+w+18]:
		c.draw_circle(Vector2(v,y-5),7.,Color("bc9057"))
	for v in [x+14,mid.x-7,x+w-28]:
		c.draw_rect(Rect2(v,y-13,14,29),cloth.lightened(.14))
	var ends := PackedVector2Array([Vector2(x,y),Vector2(x+w,y),Vector2(x+w,y+h),Vector2(mid.x,y+h-w*.23),Vector2(x,y+h)])
	c.draw_colored_polygon(ends,cloth)
	for i in 52:
		var u: float = (i+.5)/52.
		var shade := sin(u*TAU*3.+.3)*.053+cos(u*TAU*6.7)*.036
		var length := h-w*.23*(1.-absf(u-.5)*2.)
		c.draw_rect(Rect2(x+i*w/52.,y,w/52.+.4,length),Color(Color.WHITE if shade>0 else Color.BLACK,absf(shade)))
	for n: float in [6.,12.]:
		var lower := y+h-n*1.6
		var path := PackedVector2Array([Vector2(x+n,y+n),Vector2(x+w-n,y+n),Vector2(x+w-n,lower),Vector2(mid.x,lower-w*.22),Vector2(x+n,lower),Vector2(x+n,y+n)])
		c.draw_polyline(path,Color(ink,.64 if n==6. else .38),2. if n==6. else 1.,true)
	for v in [x+22,x+w-22]:
		for row in 5:
			var p := Vector2(v,y+24+row*11)
			c.draw_polyline(PackedVector2Array([p+Vector2(-4,0),p+Vector2(0,-4),p+Vector2(4,0),p+Vector2(0,4),p+Vector2(-4,0)]),Color(ink,.62),1.2)
	emblem(c,flag,Vector2(mid.x,mid.y-w*.17),w*.84)
