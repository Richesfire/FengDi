shader_type canvas_item;
render_mode unshaded;
uniform sampler2D world : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform bool reverse_side = false;
uniform float side_width = .425;
uniform float alpha = 1.;

void fragment() {
	vec2 p = SCREEN_UV;
	if (reverse_side) { p.x = 1. - p.x; }
	vec3 scene = textureLod(world, SCREEN_UV, 4.0).rgb;
	vec3 dye = mix(vec3(dot(scene,vec3(.25,.64,.11))), scene, .74);
	float clear = smoothstep(side_width - .135, side_width + .20, p.x);
	float rim = 1.-smoothstep(.22,.72, length((p - vec2(.62,.44))*vec2(1.02,1.)));
	float haze = smoothstep(.0,.28,p.y)*(1.-smoothstep(.58,1.,p.y));
	vec3 ink = mix(vec3(.036,.044,.049),vec3(.070,.078,.077),haze);
	vec3 silk = ink + dye*(.03 + clear*(.22+.23*rim)*haze);
	silk += vec3(.051,.032,.015) * (rim+.07) * clear * haze;
	COLOR = vec4(silk, alpha);
}
