shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_disabled;

// 同一阵风沿世界坐标穿过多块地表。根部留在坡面上，长穗比低矮地被更容易弯折。
uniform vec2 wind = vec2(0.80, 0.43);
uniform sampler2D sprays : source_color, filter_linear_mipmap, repeat_disable;
global uniform int fd_detail;
varying vec3 plant;
varying float age;
varying vec2 spray_uv;
varying flat float fine;
varying vec3 slope_normal;
varying float distant;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float range_m = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, base);
	distant = smoothstep(13.,57.,range_m);
	float reach = INSTANCE_CUSTOM.a;
	if (IN_SHADOW_PASS) {
		reach = min(reach,fd_detail==2 ? 23. : 13.);
	}
	float keep = 1.0 - smoothstep(reach-(IN_SHADOW_PASS ? 5. : 14.), reach, range_m);
	age = INSTANCE_CUSTOM.x;
	plant = COLOR.rgb * INSTANCE_CUSTOM.y;
	fine = UV.x > 1.5 ? 1. : 0.;
	float tile = floor(UV.x) - 2.;
	spray_uv = .5*(vec2(mod(tile,2.),floor(tile*.5)) + vec2(fract(UV.x),.986-.972*UV.y));
	vec3 terrain_up = normalize(cross(MODEL_MATRIX[2].xyz, MODEL_MATRIX[0].xyz));
	slope_normal = mat3(VIEW_MATRIX) * terrain_up;
	if (keep <= 0.0) {
		VERTEX = base;
	} else {
		vec2 p = VERTEX.xz;
		float wave = sin(dot(p, vec2(.31,.15)) - TIME * 1.51);
		float gust = sin(dot(p, vec2(.137,-.085)) - TIME * .83 + .53 * wave);
		float flutter = sin(dot(p,vec2(2.24,1.62)) - TIME * 3.75);
		// 用根盘的斜面求草高，坡上同一株的上坡侧不会比下坡侧多摆动。
		float h = max(0.0, dot(VERTEX-base,terrain_up)/max(.1,terrain_up.y));
		float sway = (.085 + .103 * wave + .094 * gust + .021 * flutter) * INSTANCE_CUSTOM.b;
		float bend = sway * h * smoothstep(0.0,.79,UV.y);
		VERTEX.xz += wind * bend;
		VERTEX.y -= abs(bend)*.095 + h*(1.0 - keep);
	}
}

void fragment() {
	vec3 face = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 albedo;
	if (fine > .5) {
		vec4 tuft = texture(sprays,spray_uv,mix(-.87,-.26,distant));
		if (tuft.a < mix(.48,.39,distant)) { discard; }
		albedo = tuft.rgb*plant*vec3(.705,.755,.865);
		NORMAL = normalize(mix(NORMAL,slope_normal,.62));
	} else {
		float vein = 1.0 + .08*(1.0-smoothstep(.0,.13,abs(UV.x-.5)));
		albedo = plant*(.78*vein);
		NORMAL = normalize(mix(face,slope_normal,.71));
	}
	float root = mix(.56,1.,smoothstep(.0,.73,UV.y));
	vec3 straw = vec3(1.25,.94,.55) * max(albedo.g,albedo.r*.85);
	vec3 color = mix(albedo,straw,age*.87);
	ALBEDO = mix(color,vec3(dot(color,vec3(.33,.52,.15))),.15)*root;
	ROUGHNESS = .96;
	BACKLIGHT = color * (.041 + .22 * UV.y);
}

