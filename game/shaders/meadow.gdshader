shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_disabled;

// 同一阵风沿世界坐标穿过多块地表。根部留在坡面上，长穗比低矮地被更容易弯折。
uniform vec2 wind = vec2(0.80, 0.43);
varying vec3 plant;
varying float age;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float range_m = distance(CAMERA_POSITION_WORLD, base);
	float reach = INSTANCE_CUSTOM.a;
	float keep = 1.0 - smoothstep(reach-13.0, reach, range_m);
	age = INSTANCE_CUSTOM.x;
	plant = COLOR.rgb * INSTANCE_CUSTOM.y * .77;
	if (keep <= 0.0) {
		VERTEX = base;
	} else {
		vec2 p = VERTEX.xz;
		float wave = sin(dot(p, vec2(.31,.15)) - TIME * 1.51);
		float gust = sin(dot(p, vec2(.137,-.085)) - TIME * .83 + .53 * wave);
		float flutter = sin(dot(p,vec2(2.24,1.62)) - TIME * 3.75);
		float h = max(0.0, VERTEX.y - base.y);
		float sway = (.085 + .103 * wave + .094 * gust + .021 * flutter) * INSTANCE_CUSTOM.b;
		float bend = sway * h * smoothstep(0.0,.79,UV.y);
		VERTEX.xz += wind * bend;
		VERTEX.y -= abs(bend)*.095 + h*(1.0 - keep);
	}
}

void fragment() {
	vec3 up = mat3(VIEW_MATRIX) * vec3(0.,1.,0.);
	vec3 face = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL = normalize(mix(face, up, .71));
	float root = mix(.37,1.00,smoothstep(0.,.84,UV.y));
	float vein = 1.0 + .08*(1.0 - smoothstep(.0,.13,abs(UV.x-.5)));
	vec3 straw = vec3(1.19,.91,.69) * max(plant.g,plant.r*.85);
	vec3 color = mix(plant,straw,age*.82);
	ALBEDO = color * (root * vein);
	ROUGHNESS = .96;
	BACKLIGHT = color * (.073 + .17 * UV.y);
}

