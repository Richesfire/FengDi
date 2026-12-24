extends RefCounted
## 地名避让只移动字，不移动拾取点。势力色表达据点归属，不推算虚构国界。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const NIGHT := Color("182625")
const PALETTE := {"秦":"384641","楚":"854638","燕":"635570","赵":"435076","韩":"94673c","齐":"3c645e","魏":"794958","匈奴":"746a39","沛":"a35b3b","项氏":"6f3b35"}
var _taken: Array[Rect2] = []

func banner(nation: String) -> Color:
	if PALETTE.has(nation): return Color(PALETTE[nation])
	return Color.from_hsv(float(posmod(nation.hash(),360))/360.0,.34,.41)

func begin(boxes: Array[Rect2]) -> void:
	_taken = boxes

func symbol(c: Control,row: Dictionary,p: Vector2,k: float,political: bool,lit: bool) -> void:
	var capital: bool = row.type=="capital"
	var nation := str(row.faction) if row.get("faction") else ""
	var tone := Color("edd59e")
	var r := (11.5 if capital else 8.0 if row.type=="city" else 6.0)*k
	if lit: r+=2*k
	var fill := Ink.SEAL if lit else (banner(nation) if political else Color("773d2e") if capital else Color("443d31"))
	var edge := Ink.PAPER if lit else tone
	if political: r*=1.2
	if row.type in ["capital","city"]:
		c.draw_circle(p,r+2.2*k,Color("122022c0"),true,-1,true)
		c.draw_circle(p,r,fill,true,-1,true)
		c.draw_arc(p,r,0,TAU,32,edge,1.5*k,true)
		if capital: c.draw_arc(p,r+3.5*k,0,TAU,36,Color("f0d599ce"),1.1*k,true)
		var roof := PackedVector2Array([p+Vector2(-.7,.05)*r,p+Vector2(-.35,-.12)*r,p-Vector2(0,.57)*r,p+Vector2(.35,-.12)*r,p+Vector2(.7,.05)*r])
		c.draw_colored_polygon(roof,edge)
		for s in [-1,1]: c.draw_line(p+Vector2(.3*s,0)*r,p+Vector2(.3*s,.44)*r,edge,maxf(1.2,r*.24))
		c.draw_line(p+Vector2(-.54,.44)*r,p+Vector2(.54,.44)*r,edge,1.4*k)
	else:
		Ink.diamond(c,p,r+1.6*k,NIGHT)
		Ink.diamond(c,p,r,edge)
		Ink.diamond(c,p,r*.68,fill)
		if row.kind in ["关","港","渡"]: Ink.diamond(c,p,r*.32,edge)

func label(c: Control,p: Vector2,caption: String,px: int,tint: Color,vs: Vector2,r: float) -> void:
	var font := Ink.font("serif")
	var w := ceilf(font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+10
	var h := float(px+8)
	for delta in [Vector2(0,r+h*.5),Vector2(0,-r-h*.5),Vector2(r+w*.5,0),Vector2(-r-w*.5,0)]:
		var rect := Rect2((p+delta-Vector2(w,h)*.5).round(),Vector2(w,h))
		if not Rect2(Vector2.ZERO,vs).encloses(rect): continue
		var free := true
		for box in _taken:
			if rect.intersects(box):
				free=false
				break
		if not free: continue
		_taken.append(rect.grow(2))
		var pos := Vector2(rect.position.x,rect.get_center().y+(font.get_ascent(px)-font.get_descent(px))*.5).round()
		c.draw_string_outline(font,pos,caption,HORIZONTAL_ALIGNMENT_CENTER,w,px,5,Color("e8d3a9e6"))
		c.draw_string(font,pos,caption,HORIZONTAL_ALIGNMENT_CENTER,w,px,tint)
		return
