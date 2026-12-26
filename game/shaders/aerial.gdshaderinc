// 冠层之外，地表、水面和远景使用同一光程。第一段贴合场景雾色，远端收敛到天空散射。
#include "res://shaders/clear_sky.gdshaderinc"
global uniform vec4 fd_haze;
global uniform int fd_detail;

vec4 aerial(vec3 ray, float metres, float height_m) {
	if (fd_haze.w<=0.) { return vec4(0.); }
	float density = fd_haze.w;
	vec3 haze = fd_haze.rgb;
	if (density<.001) {
		float upper_air = smoothstep(1500.,5100.,height_m);
		float low_sun = 1.-smoothstep(.0,.57,fd_sun.y);
		float lower_air = 1.-smoothstep(370.,1730.,height_m);
		density *= 1.+lower_air*(.085+.26*low_sun)-.165*upper_air;
		haze *= vec3(.871,.911,.922);
		if (metres>740.) {
			vec3 sky = air_light(ray,fd_sun);
			vec3 mid_haze = mix(haze,sky*vec3(.564,.625,.704),.59);
			haze = mix(haze,mid_haze,smoothstep(740.,6120.,metres));
			haze = mix(haze,sky,smoothstep(9200.,42400.,metres));
		}
	}
	return vec4(haze,1.-exp(-metres*density));
}
