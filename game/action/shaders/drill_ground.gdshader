shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// 夯土、碎石和墙边草皮取自世界现有图集，按米铺设。只在边缘长草，练兵线保持开阔。
uniform sampler2D dust : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D gravel : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 half_size = vec2(24.0, 36.0);
uniform float relief : hint_range(0.0, 1.5) = 0.76;
varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

void fragment() {
	vec2 p = ground;
	vec2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
	vec3 grit = texture(gravel, p * 0.59).rgb;
	vec3 dry = texture(dust, turn * 0.27).rgb;
	vec3 clay = texture(earth, p * 0.135).rgb;
	vec3 grass = texture(verge, turn * 0.28).rgb;
	float variation = texture(earth, turn * 0.045 + 0.73).r;
	float patch = smoothstep(0.08, 0.24, variation + 0.32 * clay.g);
	float wear = 1.0 - smoothstep(1.1, 7.5, abs(p.x) + (patch - 0.5) * 1.6);
	vec2 edge = half_size - abs(p);
	float border = min(edge.x, edge.y);
	float margin = 1.0 - smoothstep(0.2, 3.6, border + 3.7 * (patch - 0.5) + 1.5 * (grit.r - 0.35));
	margin *= smoothstep(2.7, 5.8, abs(p.x));
	vec3 base = mix(clay, dry, 0.38 + 0.25 * wear + 0.13 * patch);
	base = mix(base, grit * vec3(0.83, 0.79, 0.72), 0.12 + 0.22 * patch);
	base *= (0.73 + 0.23 * patch) * vec3(0.97, 0.9, 0.8);
	ALBEDO = mix(base, grass * vec3(0.52, 0.47, 0.35), margin * 0.86);
	ROUGHNESS = 0.94;
	SPECULAR = 0.13;
	NORMAL_MAP = texture(detail, p * 0.59).rgb;
	NORMAL_MAP_DEPTH = relief * (1.0 - 0.50 * wear);
}
