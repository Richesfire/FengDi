shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

// 草丛：alpha 裁剪 + 顶点风摆（越靠叶尖摆得越大）
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float wind_strength = 1.0;
uniform float wind_speed = 1.6;
// 图集子区：一张草卡片只取图集里的一格（默认整张）
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec2 uv_offset = vec2(0.0, 0.0);

uniform bool streamed = false;
varying vec3 card;
varying float v_wind;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = wp.x * 0.27 + wp.z * 0.21;
	float s = sin(TIME * wind_speed + phase) * 0.5 + sin(TIME * wind_speed * 0.43 + phase * 1.7) * 0.5;
	float k = (1.0-UV.y)*(1.0-UV.y);
	card = INSTANCE_CUSTOM.rgb;
	if (streamed) {
		VERTEX *= 1.0-smoothstep(65.0,108.0,distance(CAMERA_POSITION_WORLD,MODEL_MATRIX[3].xyz));
	}
	VERTEX.x += s * 0.16 * k * wind_strength;
	VERTEX.z += s * 0.09 * k * wind_strength;
	v_wind = s * k;
}

void fragment() {
	vec4 c = texture(albedo_tex, streamed ? card.xy+UV*0.25 : uv_offset + UV * uv_scale);
	// 根部压暗，和地面自然衔接（不然像贴在土上的纸片）
	float root = mix(0.55, 1.0, smoothstep(0.0, 0.42, 1.0-UV.y));
	ALBEDO = c.rgb * tint * root * (streamed ? card.z : 1.0);
	if (streamed) {
		vec3 dry = mix(vec3(0.087,0.111,0.041),vec3(0.19,0.149,0.072),card.x);
		ALBEDO = mix(ALBEDO,dry*card.z*root,0.79);
		NORMAL = normalize(mix(NORMAL,mat3(VIEW_MATRIX)*vec3(0.0,1.0,0.0),0.66));
	}
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ROUGHNESS = 0.92;
	SPECULAR = 0.05;
	// 逆光时叶尖透亮一点
	BACKLIGHT = streamed ? vec3(0.09,0.085,0.044) : vec3(0.35,0.42,0.25);
}
