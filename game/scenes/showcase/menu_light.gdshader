shader_type canvas_item;
render_mode unshaded;
uniform sampler2D behind : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 extent;
float light_at(vec2 uv) {
	return dot(textureLod(behind,uv,0.).rgb,vec3(.213,.715,.072));
}
void fragment() {
	// 字号为单位的柔边，只在高亮背景下增强对比。邻域取样抑制枝叶闪动。
	vec2 p=(UV-.5)*extent;
	vec2 outside=max(abs(p)-vec2(1.17,extent.y*.5-3.85),vec2(0.));
	float falloff=1.-smoothstep(0.,1.,length(outside/vec2(4.8,3.8)));
	vec2 d=vec2(.30/extent.x,.30/extent.y)*fwidth(SCREEN_UV)/fwidth(UV);
	float near_light=light_at(SCREEN_UV);
	float surround=light_at(SCREEN_UV+d)+light_at(SCREEN_UV-d)
			+light_at(SCREEN_UV+vec2(d.x,-d.y))+light_at(SCREEN_UV+vec2(-d.x,d.y));
	float luma=mix(near_light,.25*surround,.48);
	float opacity=falloff*(.018+.46*smoothstep(.16,.87,luma));
	COLOR=vec4(.025,.036,.039,opacity*COLOR.a);
}
