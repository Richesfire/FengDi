shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_disabled;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
// 城景可固定树种。野外读每株数据，灌丛使用默认的细复叶。
uniform int species = -1;
uniform vec2 wind = vec2(.80,.43);
#include "res://shaders/forest_fade.gdshaderinc"
instance uniform bool near_crown = false;
varying flat float replacement;
varying vec3 hue;
varying vec3 crown_normal;
varying float distance_fade;
varying float crown_light;
varying flat float leaf;
varying flat float needles;

void vertex() {
	vec3 trunk = MODEL_MATRIX[3].xyz;
	vec3 offset = VERTEX - trunk;
	float meters = distance(CAMERA_POSITION_WORLD, trunk);
	replacement = near_crown ? tree_transition(distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,trunk),INSTANCE_CUSTOM.rgb) : 0.;
	int kind = species >= 0 ? species : int(round(INSTANCE_CUSTOM.a * 64.0)) - 36;
	bool shrub = kind > 18;
	bool willow = kind == 7 || kind == 11;
	hue = (species >= 0 && INSTANCE_CUSTOM.a < .5) ? vec3(1.) : INSTANCE_CUSTOM.rgb;
	distance_fade = smoothstep(45., 470., meters);
	leaf = UV.y < .5 ? 1. : 0.;
	needles = leaf * (UV.x < .5 ? 1. : 0.);
	float tip = (UV.x - (needles > .5 ? .01 : .51)) / .48;
	if (leaf > .5) {
		if (willow || shrub || kind == 6 || kind == 16) {
			UV = (UV - vec2(.5,0.)) * .5 + vec2(willow ? 0. : .25,.75);
			if (kind == 7) {
				VERTEX.y -= .60 * tip * tip;
			}
		}
	} else if (kind == 4) {
		UV.x += .25;
	}
	float height = smoothstep(.2, shrub ? 2. : 9.5, offset.y);
	crown_light = .64 + .36 * height;
	// 枝片共用树冠向外的缓坡法线，卡片本身的朝向只影响近处的小尺度明暗。
	crown_normal = mat3(VIEW_MATRIX) * normalize(vec3(offset.x,.74 + .46*max(offset.y,0.),offset.z));
	if (replacement>=1. || (species < 0 && INSTANCE_CUSTOM.a < .5) ||
			meters > 2600. + 535. * fract(hue.g*13. + hue.r*61.)) {
		VERTEX = trunk;
	} else if (meters < 180.) {
		// 与近草共用空间相位。主干只缓慢屈曲，枝梢随阵风叠加微颤。
		float wave = sin(dot(VERTEX.xz, vec2(.31,.15)) - TIME * 1.51);
		float gust = sin(dot(VERTEX.xz, vec2(.137,-.085)) - TIME*.83 + .53*wave);
		float flutter = sin(dot(VERTEX,vec3(1.17,.82,1.56)) - TIME*3.75);
		float sway = (.049*wave + .085*gust) * height * (shrub ? .44 : 1.);
		sway += leaf * tip * (.023*flutter + .041*wave) * (willow ? 1.42 : .80);
		VERTEX.xz += wind * sway * (1. - smoothstep(68.,180.,meters));
	}
}

void fragment() {
	// 限制跨图集边界的缩小滤波。避免细叶被相邻的实心树皮染成一条横线。
	vec2 limit = vec2(.013);
	vec2 dx = clamp(dFdx(UV), -limit, limit);
	vec2 dy = clamp(dFdy(UV), -limit, limit);
	vec4 surface = textureGrad(leaf_tex,UV,dx,dy);
	if (surface.a < mix(.45,.36,distance_fade) - .083*needles) { discard; }
	if (replacement>0. && tree_threshold(FRAGCOORD.xy)<replacement) { discard; }
	vec3 face = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 colour = surface.rgb * hue;
	if (leaf > .5) {
		vec3 mean_leaf = mix(vec3(.070,.098,.028),vec3(.043,.073,.038),needles);
		colour = mix(colour * vec3(.92,1.0,1.08), mean_leaf*hue, .32*distance_fade);
		colour *= crown_light;
		NORMAL = normalize(mix(face,normalize(crown_normal),.78+.11*distance_fade));
		BACKLIGHT = colour * vec3(.34,.43,.17);
	} else {
		NORMAL = face;
		colour *= .80;
	}
	ALBEDO = colour;
	ROUGHNESS = .93;
}
