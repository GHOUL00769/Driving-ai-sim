shader_type spatial;
render_mode unshaded;
#include "res://scripts/lite.gdshaderinc"
uniform float snow = 0.0;
uniform float dim = 1.0;
uniform float night = 0.0;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
varying vec3 base;
varying vec2 at;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	base = to_linear(mix(COLOR.rgb, vec3(0.9, 0.92, 0.96), snow * 0.9) * dim);
	lit = light_at(NORMAL);
}
void fragment() {
	float d = 0.62 + 0.76 * texture(detail, at / 9.0).r;
	vec3 c = base * d * d;
	ALBEDO = c * (lit + night * 0.16) + vec3(0.001, 0.0015, 0.004) * night;
}
