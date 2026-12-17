shader_type spatial;
render_mode cull_disabled;

// 每段 48 帧，尾部再存首帧用于跨循环插值。矩阵存于线性浮点纹理中。
uniform sampler2D poses : filter_nearest, repeat_disable;
uniform vec2 phase = vec2(0.0);
uniform float gait = 0.0;

vec4 pose_row(int x, float y) {
	ivec2 a = ivec2(x,int(floor(y)));
	return mix(texelFetch(poses,a,0),texelFetch(poses,a+ivec2(0,1),0),fract(y));
}

vec4 anim_row(int x, vec2 ys, float blend) {
	vec4 a = pose_row(x,ys.x);
	if (blend < 0.001) { return a; }
	return mix(a,pose_row(x,ys.y),blend);
}

void vertex() {
	float idle = fract(phase.x + INSTANCE_CUSTOM.x)*48.0;
	float walk = fract(phase.y + INSTANCE_CUSTOM.y)*48.0;
	vec2 ys = vec2(idle,49.0+walk);
	float stride = INSTANCE_CUSTOM.w > 0.9 ? gait : INSTANCE_CUSTOM.w*4.0;
	float blend = stride;
	if (stride >= 1.0) {
		ys = vec2(49.0+walk,98.0+walk);
		blend = stride-1.0;
	}
	if (blend > 0.999) {
		ys.x = ys.y;
		blend = 0.0;
	}
	vec4 x = vec4(0.0);
	vec4 y = vec4(0.0);
	vec4 z = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		float w = CUSTOM1[i];
		if (w > 0.00001) {
			int bone = int(CUSTOM0[i]+0.5)*3;
			x += w*anim_row(bone,ys,blend);
			y += w*anim_row(bone+1,ys,blend);
			z += w*anim_row(bone+2,ys,blend);
		}
	}
	vec4 p = vec4(VERTEX,1.0);
	VERTEX = vec3(dot(x,p),dot(y,p),dot(z,p));
	NORMAL = normalize(vec3(dot(x.xyz,NORMAL),dot(y.xyz,NORMAL),dot(z.xyz,NORMAL)));
	COLOR.rgb *= mix(vec3(0.85,0.88,0.91),vec3(1.12,1.06,0.98),INSTANCE_CUSTOM.z);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.91;
}
