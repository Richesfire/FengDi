shader_type spatial;
// 物件自身的纹理，随镜头保留世界尺度。0 石材，1 木材，2 毡布，3 釉面。
uniform vec3 pigment : source_color;
uniform int finish = 0;
varying vec3 local_point;
float hash(vec2 p) {
	vec3 f = fract(p.xyx * vec3(.1031,.1030,.0973));
	f += dot(f, f.yzx + 33.33);
	return fract((f.x+f.y)*f.z);
}
float pigment_noise(vec2 p) {
	vec2 cell=floor(p), a=fract(p);
	a=a*a*(3.-2.*a);
	return mix(mix(hash(cell),hash(cell+vec2(1.,0.)),a.x),
	           mix(hash(cell+vec2(0.,1.)),hash(cell+1.),a.x),a.y);
}
void vertex() {
	local_point=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec3 pos=local_point;
	vec2 uv=vec2(pos.x+.64*pos.z,pos.y+.32*pos.z);
	float broad=pigment_noise(uv*3.5);
	float mid=pigment_noise(uv*vec2(17.,23.)+broad);
	float fine=pigment_noise(uv*94.);
	float value=.66+.4*broad+.22*mid+.14*fine;
	if(finish==1) {
		float ring=pigment_noise(vec2(uv.x*2.,pos.y*77.+mid*.7+broad*3.));
		value*=.67+.62*ring;
	} else if(finish==2) {
		vec2 thread=uv*vec2(137.,151.);
		vec2 wave=sin(thread)*(1.-smoothstep(vec2(.75),vec2(3.),fwidth(thread)));
		value*=.95+.07*(wave.x+wave.y)+.13*fine;
	} else if(finish==0) {
		float chip=pigment_noise(uv*41.+mid*.5);
		value*=.85+.26*chip+.21*smoothstep(.62,.87,chip);
	}
	ALBEDO=pigment*value;
	ROUGHNESS=finish==3?.39:.92;
	SPECULAR=finish==3?.44:.17;
}