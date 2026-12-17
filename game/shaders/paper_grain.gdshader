shader_type canvas_item;
render_mode unshaded;

float hash21(vec2 p) {
	vec3 v = fract(vec3(p.xyx) * vec3(0.1031, 0.11369, 0.13787));
	v += dot(v, v.yzx + 19.19);
	return fract((v.x + v.y) * v.z);
}
void fragment() {
	vec2 uv = UV;
	float fiber = hash21(floor(FRAGCOORD.xy)) * 0.75 + hash21(floor(FRAGCOORD.xy * vec2(.27,.9))) * 0.25;
	float edge = smoothstep(.26, .81, length((uv - vec2(.55,.46)) * vec2(.96,1.1)));
	vec3 pigment = mix(vec3(.015,.019,.018), vec3(.65,.53,.39), smoothstep(.56,.95,fiber));
	COLOR = vec4(pigment, .012 + .034*abs(fiber-.5)*2.0 + edge*.052);
}

