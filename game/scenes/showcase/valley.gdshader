shader_type spatial;
render_mode cull_disabled;
uniform int landscape = 0;
uniform vec3 tint : source_color = vec3(.68,.59,.31);
uniform float relief = 1.;
varying vec2 xy;
varying float bank;
float hash(vec2 p) {
	vec3 q=fract(p.xyx*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float bend(float z) {
	return -16.+sin(.032*z+1.7)*47.+sin(.011*z)*54.+sin(.068*z)*6.;
}
void vertex(){
	xy = (MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	bank=abs(xy.x-bend(xy.y));
	float edge=smoothstep(31.,145.,length(xy));
	float hills=noise(xy*.013)*11.+noise(xy*.038)*4.8+noise(xy*.147)*.86;
	if(landscape==0){

		VERTEX.y+=relief*(hills*smoothstep(67.,177.,bank)+.22*noise(xy*.047)-1.04*(1.-smoothstep(7.,14.,bank)));
	}else{
		VERTEX.y+=relief*(hills*edge+.18*noise(xy*.7)*smoothstep(16.,42.,length(xy)));
	}
}
void fragment(){
	vec2 p=xy;
	float a=noise(p*.17), b=noise(p*.68), c=noise(p*4.14);
	float patches=noise(p*.036);
	vec3 grass=tint*(.51+patches*.57+a*.33+b*.17+c*.104);
	if(landscape==0){
		vec2 field=mat2(vec2(.92,-.39),vec2(.39,.92))*p*vec2(.092,.139)+vec2(noise(p*.018),noise(p*.025));
		float k=hash(floor(field));
		vec2 f=abs(fract(field)-.5);
		vec2 w=max(fwidth(field),vec2(.012));
		float path=1.-smoothstep(.455-w.x*.35,.5+w.x*.35,max(f.x,f.y));
		vec3 crop=mix(vec3(.061,.103,.055),vec3(.34,.284,.129),k)*(.91+.2*b);
		grass=mix(grass*.59,crop,path*.87*smoothstep(12.,18.,bank));
		grass=mix(grass,vec3(.48,.382,.24),1.-smoothstep(10.,13.+b*4.,bank));
	} else if(landscape==1) {
		float line=abs(length(p-vec2(1.,-5.))-8.);
		grass*=.7+.46*noise(p*12.)+.28*(noise(p*36.)-.5);
		grass=mix(grass,vec3(.29,.185,.094)*(.43+.57*a+.21*c+.31*noise(p*29.)),1.-smoothstep(.44,1.15+b*.85,line));
	} else {
		grass*=.78+.18*sin(p.x*5.+b)+.38*noise(p*.8);
	}
	vec3 n=normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	NORMAL=faceforward(n,-VIEW,n);
	ALBEDO=grass;
	ROUGHNESS=.93;
}
