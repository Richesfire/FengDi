shader_type canvas_item;
render_mode unshaded;
uniform sampler2D world_frame : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform float progress : hint_range(0.,1.) = 1.;
uniform vec2 heading = vec2(0.);

// 保留场景明暗和天色，让四个方向始终可辨。只在轮盘可见时采样。
void fragment() {
	vec2 p = (SCREEN_UV - vec2(0.5)) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	float r = length(p);
	vec3 scene = textureLod(world_frame, SCREEN_UV + heading * .0018 * progress, 3.15 * progress).rgb;
	float y = dot(scene, vec3(0.22, 0.67, 0.11));
	vec3 ink = mix(vec3(0.068, 0.071, 0.063), vec3(0.038, 0.045, 0.043), smoothstep(0.22, 0.68, r));
	vec3 field = mix(vec3(y), scene, 0.72) * (0.29 + 0.22 * smoothstep(0.12, 0.63, r));
	vec3 color = ink + field * (1.0 - 0.76 * smoothstep(0.45, 0.99, r));
	vec2 offset = p - heading * vec2(.40,.27);
	float pool = exp(-dot(offset, offset)*32.) * dot(heading,heading);
	color += pool * vec3(.063,.031,.008);
	COLOR = vec4(color, progress);
}

