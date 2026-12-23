shader_type spatial;
// 纹理沿梁柱、小案及木板的长边走。远处用像素覆盖范围淡出细丝，避免苇席闪烁。
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 dye : source_color;
uniform int fibre = 0;
uniform float grain_scale = 1.0;
varying vec3 pos;
varying vec3 facing;

float scatter(vec2 p) {
	vec3 u = fract(p.xyx * vec3(.1031, .1099, .0973));
	u += dot(u, u.yzx + 33.33);
	return fract((u.x + u.y) * u.z);
}
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(mix(scatter(i), scatter(i + vec2(1.,0.)), t.x),
	           mix(scatter(i + vec2(0.,1.)), scatter(i + vec2(1.,1.)), t.x), t.y);
}
float thread(float p) {
	return sin(p * 6.28318) * (1.0 - smoothstep(.2, .48, abs(fwidth(p))));
}
void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	facing = abs(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	bool top = facing.y > max(facing.x, facing.z);
	bool side = facing.x > facing.z;
	vec2 uv = top ? pos.xz : side ? pos.zy : pos.xy;
	uv *= grain_scale;
	float amount = 1.;
	float rough = .8;
	if (fibre == 0 || fibre == 1) {
		vec2 wood = top || fibre == 1 ? uv : uv.yx;
		float knots = value_noise(wood * vec2(4.45, 1.5))-.5;
		float warp = value_noise(wood * vec2(1.5, 2.1))*.9 + knots*.14;
		float x = wood.x * 27. + warp * 2.5;
		float lengthwise = value_noise(vec2(x*2.7, wood.y*2.45));
		amount = .80 + lengthwise*.24 + .155*knots + .06*thread(x) + .035*thread(x*4.2);
		rough = .74 + .19 * (lengthwise-.5);
	} else if (fibre == 2) {
		vec2 loom = uv * vec2(39.,56.);
		float spread = value_noise(vec2(floor(loom.x*.55),floor(loom.y*.18)));
		amount = .8 + .19*spread + .087*thread(loom.y + .08*thread(loom.x)) + .037*thread(loom.x);
		rough = .91;
	} else {
		amount = .82 + .22*value_noise(uv*2.3) + .085*(value_noise(uv*41.)-.5);
		rough = .92;
	}
	vec2 dist = vec2(7.94,7.36) - abs(pos.xz);
	float edge = top ? min(dist.x,dist.y) : min(pos.y,4.6-pos.y);
	float corners = .62 + .38*smoothstep(.0,1.18,edge);
	ALBEDO = dye.rgb * amount * corners;
	ROUGHNESS = rough;
	SPECULAR = .24;
}
