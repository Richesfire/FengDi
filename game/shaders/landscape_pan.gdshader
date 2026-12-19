shader_type canvas_item;
render_mode unshaded;
// 负位移让画面向左。只取画布右侧的余量，避免镜像城楼和拉长的边缘。
uniform float slide = 0.0;
uniform sampler2D next_layer : source_color, filter_linear, repeat_disable;
uniform float dissolve = 0.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 uv = UV - vec2(slide, 0.0);
	vec4 base = texture(TEXTURE, uv);
	if (dissolve > 0.0) {
		vec4 target = texture(next_layer, uv);
		float a = mix(base.a, target.a, dissolve);
		vec3 rgb = mix(base.rgb * base.a, target.rgb * target.a, dissolve);
		base = vec4(rgb / max(a, 0.00001), a);
	}
	COLOR = base * tint;
}
