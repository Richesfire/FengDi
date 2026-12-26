shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D loaded : filter_nearest, repeat_disable;
uniform vec2 anchor;
uniform bool joining = false;
uniform vec2 geographic_offset;
uniform float east_scale = 1.0;
uniform sampler2D world_color : source_color, filter_linear_mipmap, repeat_disable;
uniform float veg_center = 0.75;
uniform float snow_line = 2800.0;
varying vec2 local_xz;
varying vec3 ground_normal;
varying float altitude;
#include "res://shaders/land_cover.gdshaderinc"
#include "res://shaders/aerial.gdshaderinc"
void vertex() {
	local_xz = VERTEX.xz;
	altitude = VERTEX.y;
	ground_normal = NORMAL;
	if (COLOR.a > .5 && VERTEX.y < 0.) { VERTEX.y = 0.; }
}
void fragment() {
	vec2 uv = (local_xz - anchor) / 256000.0 + vec2(0.5);
	if (!joining && texture(loaded, uv).r > 0.5) { discard; }
	vec2 field = geographic_offset + local_xz*vec2(east_scale,1.0);
	float snow = snow_cover(field,altitude,normalize(ground_normal));
	float slope = 1.0-clamp(normalize(ground_normal).y,0.0,1.0);
	vec3 ground = regional_surface(local_xz,field,altitude,snow);
	float soil;
	vec3 cover = land_cover(field,ground,ground,0.0,snow,slope,0.0,soil);
	ALBEDO = cover*cloud_light(local_xz);
	ALBEDO *= 1.0 - 0.17*smoothstep(0.30,0.72,slope);
	ROUGHNESS = .934-.108*smoothstep(.076,.31,slope);
	SPECULAR = .15;
	// 海平面延伸到远山网格。接缝网格沿用近景外缘实测高程，干地不绘制水。
	if (altitude < 0. && COLOR.a>.5) {
		NORMAL = VIEW_MATRIX[1].xyz;
		ALBEDO = vec3(.006,.038,.053);
		ROUGHNESS = .282;
		SPECULAR = .355;
	}
	FOG = aerial(mat3(INV_VIEW_MATRIX)*(-VIEW),length(VERTEX),altitude);
}
