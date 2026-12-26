// 天空和远山共用同一条散射曲线，裁剪面前的雾色与同一束视线上的天空相接。
vec3 air_light(vec3 ray, vec4 sun) {
	float y = max(0.,ray.y);
	float mu = clamp(dot(ray,sun.xyz),-1.,1.);
	float glow = pow(max(0.,mu),4.);
	float sunset = exp(-pow(abs(sun.y-.032)*4.25,2.));
	float vertical = 1.-exp(-3.25*pow(y,.77));
	vec3 zenith = mix(vec3(.015,.030,.065),vec3(.042,.159,.372),sun.w);
	vec3 edge = mix(vec3(.060,.098,.153),vec3(.666,.794,.89),sun.w);
	edge = mix(edge,mix(vec3(.43,.295,.27),vec3(1.88,.65,.198),glow),sunset*.93);
	vec3 air = mix(edge,zenith,vertical);
	air += sun.w*vec3(.079,.104,.133)*(1.-vertical)*(.65+.35*mu*mu);
	float band = (y-.165)*6.;
	air += vec3(.145,.072,.056)*sunset*exp(-band*band);
	vec3 ground = mix(vec3(.009,.012,.020),vec3(.172,.151,.115),sun.w);
	air = mix(air,ground,smoothstep(.0,.58,-ray.y));
	vec3 sunlight = mix(vec3(1.,.39,.13),vec3(1.,.945,.805),smoothstep(.0,.35,sun.y));
	float phase = (.0095/pow(max(.015,1.035-mu),1.30)+.135*glow);
	return air+phase*sunlight*smoothstep(-.18,.105,sun.y);
}
