shader_type spatial;
render_mode unshaded, cull_back;
#include "res://scripts/lite.gdshaderinc"
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;
uniform float snow = 0.0;
varying vec3 wall;
varying float block;
void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	block = floor((world.x + world.z) / 31.0);
	lit = light_at(NORMAL);
	wall = to_linear(mix(COLOR.rgb, vec3(0.92, 0.94, 0.98), snow * step(0.7, NORMAL.y))) * lit;
}
void fragment() {
	float t = texture(tex, UV).r;
	ALBEDO = wall * t * t;
	if (night > 0.0 && t < 0.6) {
		vec2 cell = floor(UV);
		float on = step(0.55, fract((cell.x * 0.7548 + cell.y * 0.5698 + block * 0.3183) * 7.31));
		ALBEDO += vec3(1.0, 0.54, 0.12) * on * night * 0.8;
	}
}
