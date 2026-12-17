shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;
// cull_disabled：双面。水下抬头能看到水面（背面走偏暗青灰），水上看到正面。

// 3D 水面：海面/河/湖共用。几何是平的（y 由 GDScript 给），只做法线扰动，
// 避免在 180 km 的平面上做顶点位移（细分不够会穿帮，也没有必要）。
uniform vec3 deep_color : source_color = vec3(0.095, 0.225, 0.235);
uniform vec3 shallow_color : source_color = vec3(0.32, 0.42, 0.37);
uniform vec3 sky_color : source_color = vec3(0.62, 0.72, 0.82);
uniform float wave_scale = 0.055;     // 1/米：约 18 m 一个波长
uniform float wave_speed = 0.35;
uniform float wave_strength = 0.30;

varying vec3 wpos;
varying float vdepth;   // 0=岸边浅水 1=河心深水（旧字段，保留兼容）
varying float vdepth_cross;   // 1=河心 0=岸边
varying float wpos_width;     // 该点河宽（米）
varying float valpha;         // 边缘渐隐（远场）

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos_width = COLOR.r * 1000.0;    // GDScript 里存 width/1000
	vdepth_cross = COLOR.g;
	valpha = COLOR.a;
	vdepth = COLOR.g;
}

float wave_h(vec2 p, float t) {
	float bends = sin(dot(p,vec2(0.034,-0.061))+t*0.19)*1.7 + sin(p.x*0.11+p.y*0.08-t*0.42);
	float a = dot(p,vec2(0.34,0.51)) + bends;
	float b = dot(p,vec2(-0.59,0.21)) + sin(a*0.38);
	return sin(a+t*1.25)*0.38 + sin(b-t*1.7)*0.26 + sin(a*2.8+b*1.5+t*2.7)*0.15
			+ sin(b*4.9-a*1.35+t*3.1)*0.12;
}

void fragment() {
	float t = TIME;
	vec2 p = wpos.xz;
	// 中心差分求坡度 → 世界空间法线
	float e = 0.32;
	float h0 = wave_h(p, t);
	float hx = wave_h(p + vec2(e, 0.0), t);
	float hz = wave_h(p + vec2(0.0, e), t);
	float strength = wave_strength*(1.0-smoothstep(45.0,680.0,distance(wpos,CAMERA_POSITION_WORLD)));
	vec3 n = normalize(vec3((h0-hx)*strength,1.0,(h0-hz)*strength));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	// 水深由河宽决定（米）：depth = clamp(0.27 * 宽^0.55, 0.8, 25)
	// 竖向剖面：水线 COLOR.g = 1（河心）→ 0（岸边）；河心 ×1.3、岸边 ×0.5
	float width_m = max(wpos_width, 1.0);
	float depth_m = clamp(0.27 * pow(width_m, 0.55), 0.8, 25.0);
	float cross = clamp(vdepth_cross, 0.0, 1.0);
	depth_m *= mix(0.12, 1.55, smoothstep(0.05, 0.72, cross));
	float dn = clamp(depth_m / 25.0, 0.0, 1.0);
	vec3 col = mix(shallow_color, deep_color, dn);
	col = mix(col, sky_color, fres * 0.42);
	// 背面（水下看）偏暗青灰
	if (!FRONT_FACING) {
		col = mix(col * 0.55, vec3(0.16, 0.24, 0.24), 0.45);
	}
	ALBEDO = col;
	ALPHA = (wpos_width > 0.0 ? smoothstep(0.0,0.17,cross) * mix(0.68,0.98,smoothstep(0.1,0.52,cross)) : 0.96) * clamp(valpha,0.0,1.0);
	ROUGHNESS = 0.22;
	SPECULAR = 0.32;
	METALLIC = 0.0;
	// 近岸一点点白：条纹随波的相位，不取样深度也能看出水在动
	float crest = smoothstep(0.86, 1.0, h0) * 0.35;
	EMISSION = vec3(0.55, 0.62, 0.62) * crest * 0.06;
}
