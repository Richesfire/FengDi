shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;

// 水位与水线仍由地形和河网相交产生。UV 是下游单位方向；海面 COLOR.r 为零。
uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
global uniform vec4 fd_sun;
#include "res://shaders/aerial.gdshaderinc"
uniform vec3 deep_color : source_color = vec3(0.178, 0.256, 0.223);
uniform vec3 shallow_color : source_color = vec3(0.34, 0.363, 0.257);
uniform float wave_strength : hint_range(0.0, 2.0) = 1.0;
uniform bool debug_water = false;
// xy 是包围圆中心，z 为半径平方，w 为有效脚印数。脚印 xy 为落点，z 年龄，w 强度。
uniform vec4 wake_area = vec4(0.0);
uniform vec4 wake_rings[8];
varying vec2 surface_xz;

void vertex() {
	surface_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

// Godot 的反向 Z。用射线到不透明表面的实际距离算透光和水线，
// 不能把渲染带宽当作真实的床深，尤其在弯道、浅滩和石块四周。
float view_depth(vec2 uv, mat4 inv_proj) {
	float z = textureLod(scene_depth, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	z = z * 2.0 - 1.0;
#endif
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, z, 1.0);
	return -v.z / max(v.w, 0.000001);
}

vec2 ripple(vec2 uv) {
	return texture(wave_normal, uv).rg * 2.0 - 1.0;
}

// 水流只带动中频波纹。交替重置两组采样，长时间运行后弯道仍不会越拉越长。
vec2 waves(vec2 p, vec2 current, float time, float sea, float range_m, out vec2 gust) {
	float a = fract(time * 0.125);
	float b = fract(a + 0.5);
	float fade = 1.0 - abs(2.0 * a - 1.0);
	vec2 wind = vec2(0.86, 0.51);
	mat2 along = mat2(vec2(wind.x, -wind.y), vec2(wind.y, wind.x));
	gust = ripple(along * (p - wind * time * 0.52) / vec2(428.0, 730.0));
	vec2 swell = ripple(along * (p - wind * time * 1.05) / vec2(26.0, 62.0));
	vec2 drift = p - wind * time * 0.25 + swell * 0.39;
	vec2 run = current * 4.8;
	vec2 waves_a = ripple((drift - run * (a - 0.5)) / vec2(8.3, 16.5));
	vec2 waves_b = ripple((drift - run * (b - 0.5)) / vec2(8.3, 16.5));
	vec2 chop = mix(waves_b, waves_a, smoothstep(0.0, 1.0, fade));
	vec2 capillary = ripple(along * (p + wind * time * 0.17 + chop * 0.048) / vec2(2.75, 5.7));
	vec2 n = transpose(along) * (swell * vec2(0.41, 0.23)
			+ capillary * vec2(0.35, 0.21) * (1.0 - smoothstep(17.0, 88.0, range_m)));
	n += chop * vec2(0.62, 0.31);
	float breeze = 0.72 + 0.43 * smoothstep(-0.12,0.08,gust.x);
	return (n * breeze + gust * 0.18) * wave_strength * mix(1.0, 1.32, sea)
			* (1.0 - smoothstep(200.0, 1670.0, range_m));
}

float rim(vec2 uv) {
	vec2 border = min(uv, 1.0 - uv);
	return min(border.x, border.y);
}

// 每一步先推出短暂的白沫和两道波前。波前向下游漂移，在跑动时相交成尾迹。
vec3 footfalls(vec2 p, vec2 flow, vec2 slope) {
	vec3 wake = vec3(0.0);
	vec2 offset = p - wake_area.xy;
	if (dot(offset, offset) < wake_area.z) {
		vec2 grain = textureLod(wave_normal, p * 0.79, 0.0).rg - vec2(0.5);
		for (int i = 0; i < int(wake_area.w); i++) {
			vec4 step_at = wake_rings[i];
			float age = step_at.z;
			vec2 r = p - step_at.xy - 0.34 * flow * age + 0.33 * slope + 0.26 * grain;
			float d = length(r);
			float front = d - (0.115 + (1.52 + 0.52 * step_at.w) * age);
			float power = step_at.w * (1.0 - smoothstep(0.11, 1.0, age));
			float band = 1.0 - smoothstep(0.0, 0.29 + age * 0.12, abs(front + 0.064));
			wake.xy += (r / max(0.035, d)) * power * band * sin(front * 27.0) * 0.125;
			wake.z += power * band * (1.0 - smoothstep(0.0, 0.38, age));
		}
		wake.z *= 0.15 + 0.85 * smoothstep(0.016, 0.079, abs(grain.r + slope.y * 0.55));
	}
	return wake;
}

// 近景才追踪岸边实物。折返到前景、穿过轮廓或离开屏幕时，
// RADIANCE.a 淡出，让原有天空辐照接过反射，保留太阳的 GGX 高光。
vec4 bank_reflection(vec3 start, vec3 dir, mat4 proj, mat4 inv_proj, float strength) {
	float step_m = 0.72 - start.z * 0.047;
	float prev = 0.0;
	for (int i = 0; i < 9; i++) {
		vec3 p = start + dir * step_m;
		vec4 h = proj * vec4(p, 1.0);
		vec2 uv = h.xy * (0.5 / max(h.w, 0.001)) + 0.5;
		if (h.w < 0.5 || rim(uv) < 0.0) { break; }
		float depth = view_depth(uv, inv_proj);
		if (depth < -p.z) {
			float end = step_m;
			float gap = -p.z - depth;
			for (int j = 0; j < 4; j++) {
				float mid = 0.5 * (prev + end);
				vec3 q = start + dir * mid;
				vec4 clip = proj * vec4(q, 1.0);
				vec2 test_uv = clip.xy * (0.5 / clip.w) + 0.5;
				float d = view_depth(test_uv, inv_proj);
				if (d < -q.z) {
					uv = test_uv;
					end = mid;
					gap = -q.z - d;
				} else {
					prev = mid;
				}
			}
			float confidence = (1.0 - smoothstep(0.02, 0.085, gap / max(end, 2.0)))
					* smoothstep(0.0, 0.068, rim(uv)) * smoothstep(0.07, 0.45, end);
			return vec4(textureLod(scene_color, uv, 0.0).rgb, confidence * strength);
		}
		prev = step_m;
		step_m *= 2.14;
	}
	return vec4(0.0);
}

void fragment() {
	float range_m = length(VERTEX);
	FOG = aerial(mat3(INV_VIEW_MATRIX)*(-VIEW),range_m,CAMERA_POSITION_WORLD.y+dot(VIEW_MATRIX[1].xyz,VERTEX));
	float ocean = 1.0 - step(0.001, COLOR.r);
	float channel = mix(COLOR.g, 1.0, ocean);
	vec3 up = VIEW_MATRIX[1].xyz;
	vec2 gust;
	vec2 slope = waves(surface_xz, UV, TIME, ocean, range_m, gust);
	vec3 wake = footfalls(surface_xz, UV, slope);
	slope += wake.xy;
	vec3 perturb = mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y);
	NORMAL = normalize(up + perturb) * (FRONT_FACING ? 1.0 : -1.0);
	float cosine = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float path = max(0.0, (view_depth(SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z) / max(VIEW.z, 0.01));
	float bed = path * abs(dot(up, VIEW));
	float edge = smoothstep(0.0, 0.1, channel) * COLOR.a;
	float silt = smoothstep(0.18, 0.61, COLOR.r) * (1.0 - ocean);
	vec3 river = mix(deep_color, vec3(0.081,0.074,0.040), silt);
	vec3 tint = mix(river, vec3(0.005, 0.038, 0.053), ocean);
	float shelf = 1.0 - smoothstep(0.12, 2.5, bed + 1.4 * gust.x);
	tint = mix(tint, mix(shallow_color,vec3(.013,.104,.116),ocean), shelf * (1.0 - 0.31 * ocean));
	tint *= 1.0 + gust.y * 0.48;
	float fresnel = 0.021 + 0.979 * pow(1.0 - cosine, 5.0);
	vec3 transmitted = vec3(0.0);
	vec4 reflected = vec4(0.0);
	// 平射时穿过的水层很长，浅滩只在俯视时能看清石子；背面保留水下折射窗。
	float transmission = FRONT_FACING ? exp(-path * mix(0.84 + silt, 0.368, ocean)) : smoothstep(0.59, 0.70, cosine);
	if (transmission > 0.001) {
		vec2 bend = perturb.xy * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]);
		vec2 uv = SCREEN_UV - bend * min(0.16, path * 0.19 / max(-VERTEX.z, 0.5)) * smoothstep(0.0, 0.06, rim(SCREEN_UV));
		// 防止折射把水线前方的石头、树干或人物拖进水里。
		if (view_depth(uv, INV_PROJECTION_MATRIX) < -VERTEX.z + 0.025) { uv = SCREEN_UV; }
		transmitted = textureLod(scene_color, uv, 0.0).rgb * transmission * (1.0 - fresnel);
		transmitted *= mix(vec3(1.),vec3(.42,.876,.97),ocean*smoothstep(.04,1.85,path));
	}
	vec3 r = reflect(-VIEW, NORMAL);
	float reflectance = (1.0 - smoothstep(125.0, 390.0, range_m)) * smoothstep(0.018, 0.09, dot(r, up))
			* (1.0 - smoothstep(0.45, 0.68, cosine));
	if (fd_detail>0 && FRONT_FACING && reflectance > 0.01) {
		reflected = bank_reflection(VERTEX, r, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, reflectance);
	}
	float wave_edge = bed - max(0.0, 0.035 + 0.22 * gust.x + 0.22 * slope.y);
	float wash = (1.0 - smoothstep(0.015, 0.092, wave_edge)) * smoothstep(0.036, 0.116, length(slope));
	float froth = wash * mix(0.35, 0.64, ocean);
	froth = max(froth, min(wake.z, 1.0) * smoothstep(0.028, 0.165, length(slope)) * 0.53);
	ALBEDO = mix(tint * (1.0 - transmission), vec3(0.55, 0.56, 0.48), froth);
	EMISSION = transmitted * (1.0 - froth);
	ROUGHNESS = 0.167 + smoothstep(14.0, 310.0, range_m) * 0.115 + froth * 0.4;
	SPECULAR = 0.355;
	RADIANCE = reflected;
	ALPHA = edge * smoothstep(0.0, 0.028, wave_edge);
	if (!FRONT_FACING) {
		// 折射窗之外是水下的全反射区。用水色和天空亮度代替天空下半球的白光。
		vec3 interior = mix(vec3(0.007, 0.018, 0.023), vec3(0.025, 0.074, 0.067), fd_sun.w);
		RADIANCE = vec4(interior, 1.0);
		ALBEDO = tint * (1.0 - transmission) * vec3(0.57, 0.98, 0.92);
		EMISSION = EMISSION * vec3(0.44, 0.72, 0.76) + interior * (1.0 - transmission) * (0.60 + slope.x);
		ALPHA = edge;
	}
	if (debug_water) {
		ALBEDO = vec3(1.0, 0.0, 1.0);
		EMISSION = ALBEDO;
	}
}
