shader_type spatial;
render_mode unshaded, cull_back;
#include "res://scripts/lite.gdshaderinc"
uniform float night = 0.0;
uniform float snow = 0.0;
varying vec3 color;
void vertex() {
	vec3 c = to_linear(mix(COLOR.rgb, vec3(0.92, 0.94, 0.98), snow * smoothstep(0.25, 0.7, NORMAL.y)));
	lit = light_at(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz));
	color = c * lit;
	if (COLOR.a < 0.9) {
		color += vec3(1.0, 0.72, 0.34) * night * (0.7 + COLOR.g * 0.6);
	} else {
		color += c * night * 0.12;
	}
}
void fragment() {
	ALBEDO = color;
}
