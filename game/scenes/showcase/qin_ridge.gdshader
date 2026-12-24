shader_type spatial;
render_mode cull_disabled;
uniform float seed=39.0;
uniform vec3 tint:source_color=vec3(.164,.236,.224);
uniform float amplitude=90.;
uniform float frequency=6.;
varying float ridge;
float rand(vec2 p) {
	vec3 a=fract(p.xyx*.1031);
	a+=dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}
float field(vec2 p){
	vec2 i=floor(p),f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}
void vertex(){
	vec2 pt=UV*vec2(frequency,3.3)+vec2(seed,-4.);
	float z=.0,a=.59;
	for(int i=0;i<6;i++){
		z+=a*(1.-abs(field(pt)*2.-1.));
		pt=mat2(vec2(1.4,1.54),vec2(-1.54,1.4))*pt;
		a*=.49;
	}
	float inner=1.-abs(UV.y*2.-1.);
	ridge=pow(max(0.,z-.10),1.7)*smoothstep(.0,.88,inner);
	VERTEX.y+=amplitude*ridge;
}
void fragment(){
	vec3 n=normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	NORMAL=faceforward(n,-VIEW,n);
	ALBEDO=tint*(.72+ridge*.7);
	ROUGHNESS=1.;
}
