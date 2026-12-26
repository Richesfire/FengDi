shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, fog_disabled;

uniform float night = 0.0;
uniform vec2 drift;
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;

varying vec3 vdir;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	// 用世界位置减相机位置得到方向（穹顶跟着相机走）
	vdir = normalize((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD);
}

// 方向空间内的星点核随像素足迹变宽，转动镜头时不再整块闪烁。
float stars(vec3 dir, float cells, float limit) {
	vec3 p = dir*cells;
	vec3 k = floor(p);
	float seed = hash13(k);
	float r = length(fract(p)-vec3(.5));
	float footprint = clamp(.64*length(fwidth(p)),.13,.45);
	float strength = smoothstep(limit,1.,seed);
	return strength*(1.-smoothstep(.0,footprint,r))*(.12/footprint);
}

void fragment() {
	vec3 d = normalize(vdir);
	vec4 map = textureLod(weather,(drift + d.xz*1.98/max(d.y,.08))/31.,2.);
	float clear = 1.-smoothstep(.41,.71,map.r*.79+map.g*.21);
	float pin = stars(d,342.,.975)*1.24+stars(d,156.,.971)*1.55;
	float belt = exp(-pow(abs(dot(d,normalize(vec3(.42,.72,-.55))))*5.4,2.));
	float mist = belt*.012*smoothstep(.19,.81,map.b);
	float horizon = smoothstep(.01,.32,d.y);
	ALBEDO = vec3(.80,.87,1.)*(pin+mist)*clear*night*horizon;
}
