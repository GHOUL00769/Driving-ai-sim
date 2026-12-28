shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://scripts/lite.gdshaderinc"
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float wet = 0.0;
uniform float snow = 0.0;
uniform float night = 0.0;
uniform vec3 sky_light = vec3(0.6, 0.7, 0.8);
varying vec3 base;
varying vec3 sheen;
void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float steep = 1.0 - abs(normalize(CAMERA_POSITION_WORLD - world).y);
	base = to_linear(mix(COLOR.rgb * mix(1.0, 0.55, wet), vec3(0.86, 0.88, 0.93), snow * 0.5));
	lit = light_at(vec3(0.0, 1.0, 0.0)) + night * 0.5;
	// The small sun_color term stands in for the asphalt glint of the full shader.
	sheen = sun_color * 0.08 + to_linear(sky_light) * wet * (0.03 + steep * steep * steep * steep * 0.55)
		+ vec3(0.006, 0.008, 0.015) * night;
}
void fragment() {
	float g = texture(grain, UV).r;
	ALBEDO = base * g * g * lit + sheen;
}
