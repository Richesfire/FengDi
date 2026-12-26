shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 与秦甲共享同一套图集。模型第二组 UV 的横坐标标明左右和部位，纵坐标为悬垂长度（米）。
uniform sampler2D lacquer : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm : filter_linear_mipmap_anisotropic;
uniform float grain_scale = 0.84;
instance uniform vec4 drape = vec4(0.0); // 掩膊和后帘的前后摆角、左右惯性、起伏
instance uniform vec4 clearance = vec4(0.0); // 左右前腿、左右后腿所需的最小外展角
instance uniform vec3 saddle_up = vec3(0.0, 1.0, 0.0);
instance uniform vec3 saddle_front = vec3(0.0, 0.0, 1.0);

void vertex() {
	float reach = UV2.y;
	if (reach > 0.0001) {
		float side = sign(UV2.x);
		float panel = abs(UV2.x);
		bool left = side > 0.0;
		float fore = left ? clearance.x : clearance.y;
		float hind = left ? clearance.z : clearance.w;
		float swing = drape.x;
		float flare = fore;
		if (panel > 3.5) {
			// 当胸绕上沿向前让位，中央接缝两侧保持同一位移。
			swing = max(max(clearance.x, clearance.y) * 0.78, drape.x * 0.38);
			flare = 0.0;
			side = 0.0;
		} else if (panel > 2.5) {
			swing = drape.y;
			flare = hind;
		} else if (panel > 1.5) {
			// 腹帘藏在骑手小腿之内，缩小幅度。
			swing = (drape.x + drape.y) * 0.19;
			flare = 0.0;
			side *= 0.23;
		}
		float angle = max(flare, drape.w + sign(side) * drape.z);
		vec3 outwards = cross(saddle_up, saddle_front);
		// 在马鞍的局部坐标里摆动，保持悬点不动，用小角度的弧长修正保持下摆长度。
		float lateral = side * angle;
		VERTEX += reach * (saddle_front * swing + outwards * lateral + saddle_up * (0.5 * (swing * swing + lateral * lateral)));
		vec3 tilt = (saddle_front * swing + outwards * lateral);
		NORMAL = normalize(NORMAL + saddle_up * dot(tilt, NORMAL) - tilt * dot(saddle_up, NORMAL));
	}
}

void fragment() {
	vec3 lacquer_orm = texture(orm, UV).rgb;
	ALBEDO = texture(lacquer, UV).rgb;
	ROUGHNESS = lacquer_orm.g;
	METALLIC = lacquer_orm.b;
	NORMAL_MAP = texture(grain, UV).rgb;
	NORMAL_MAP_DEPTH = grain_scale;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
