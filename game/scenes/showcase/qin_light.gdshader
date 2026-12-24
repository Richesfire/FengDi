shader_type sky;
render_mode use_debanding;
uniform vec3 disc=vec3(-.45,.18,-.88);
uniform vec3 zenith : source_color = vec3(.245,.445,.548);
uniform vec3 horizon : source_color = vec3(.95,.78,.535);
float hash21(vec2 p){
	vec3 q=fract(vec3(p.xyx)*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float cloud(vec2 v){
	vec2 a=floor(v),t=fract(v);
	t=t*t*(3.-2.*t);
	return mix(mix(hash21(a),hash21(a+vec2(1,0)),t.x),mix(hash21(a+vec2(0,1)),hash21(a+1.),t.x),t.y);
}
void sky(){
	vec3 ray=EYEDIR;
	vec3 sun=normalize(disc);
	float d=distance(ray,sun);
	float altitude=max(ray.y,0.0);
	vec3 base=mix(horizon,zenith,smoothstep(.0,.59,altitude));
	float glow=exp(-d*4.);
	base+=vec3(1.,.53,.18)*glow*.86;
	vec2 p=ray.xz/(altitude+.06)*1.15;
	float w=0.,g=.52;
	for(int i=0;i<6;i++){
		w+=g*cloud(p);
		p=mat2(vec2(1.65,1.24),vec2(-1.24,1.65))*p+16.5;
		g*=.5;
	}
	float layer=smoothstep(.47,.78,w)*smoothstep(.028,.17,altitude);
	vec3 vapor=mix(vec3(1.19,.92,.69),vec3(.27,.33,.36),smoothstep(.52,.83,w));
	base=mix(base,vapor+vec3(1.21,.68,.3)*glow,layer*.96);
	base+=vec3(1.,.73,.35)*(.10/max(.018,d)-.075)*smoothstep(.01,.1,altitude)*.68;
	base+=vec3(5.5,4.8,3.5)*(1.-smoothstep(.014,.015,d));
	COLOR=base;
}
