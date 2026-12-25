shader_type canvas_item;
render_mode unshaded;
uniform float progress : hint_range(0.,1.) = 0.;
float value(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	vec3 h=vec3(37.1,91.7,0.);
	vec4 z=fract(sin(dot(i,h.xy)+vec4(0.,h.x,h.y,h.x+h.y))*43758.54);
	return mix(mix(z.x,z.y,f.x),mix(z.z,z.w,f.x),f.y);
}
void fragment() {
	vec2 p=UV*vec2(3.,5.);
	float ink=value(p)*.14+value(p*2.63)*.062+value(p*8.9)*.024;
	float field=(1.-UV.x)*.62+UV.y*.095+ink;
	float edge=progress*1.56-.31;
	float keep=smoothstep(edge-.30,edge+.30,field);
	vec3 old=texture(TEXTURE,UV).rgb;
	COLOR=vec4(old+vec3(.13,.098,.059)*(1.-abs(2.*keep-1.)),keep);
}
