shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled;

// 0 = 白天（不显示） 1 = 深夜
uniform float night = 0.0;
uniform float star_bright = 0.9;
uniform float moon_glow = 0.0;
uniform vec3 moon_dir = vec3(0.3, 0.5, -0.8);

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

void fragment() {
	vec3 d = normalize(vdir);
	// 三层不同密度的星点：细密小星 + 稀疏亮星
	float s1 = hash13(floor(d * 700.0));
	float s2 = hash13(floor(d * 190.0) + 7.0);
	float star = smoothstep(0.9900, 1.0, s1) * 0.9 + smoothstep(0.9970, 1.0, s2) * 2.2;
	// 银河带：沿一个倾斜大圆的高斯亮带
	float band = exp(-pow(dot(d, normalize(vec3(0.42, 0.72, -0.55))) * 3.2, 2.0));
	float milky = band * (0.035 + 0.05 * hash13(floor(d * 320.0)));
	// 月亮：一个小圆盘 + 柔和光晕
	float md = dot(d, normalize(moon_dir));
	float disk = smoothstep(0.99955, 0.99985, md);
	float halo = pow(max(md, 0.0), 220.0) * 0.35 + pow(max(md, 0.0), 22.0) * 0.02;
	float lum = clamp((star + milky + (disk * 1.1 + halo) * moon_glow) * night * star_bright, 0.0, 1.2);
	// 地平线以下不要星（地面会挡住，但保险一点）
	lum *= smoothstep(-0.05, 0.10, d.y);
	ALBEDO = vec3(lum) * vec3(0.92, 0.95, 1.0);
}
