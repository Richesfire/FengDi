shader_type canvas_item;
render_mode unshaded;
uniform float reveal=0.;
void fragment() {
	// 仅保留右下署名与展开的选景抽屉衬底。
	float bottom=smoothstep(.90,1.,UV.y)*smoothstep(.65,1.,UV.x);
	float side=smoothstep(.78,1.,UV.x);
	float opacity=1.-(1.-.50*bottom)*(1.-side*reveal*.88);
	COLOR=vec4(vec3(.022,.037,.042),opacity);
}
