shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled, fog_disabled;
// 只把背面向轮廓外扩一像素，仍使用场景深度，墙后的物件不会透出。
void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.);
	vec3 normal = MODELVIEW_NORMAL_MATRIX * NORMAL;
	vec2 dir = normal.xy;
	clip.xy += dir * inversesqrt(max(.02, dot(dir, dir))) * 2.2 * clip.w / VIEWPORT_SIZE;
	POSITION = clip;
}
void fragment() {
	ALBEDO = vec3(1., .86, .60);
	ALPHA = .80;
}
