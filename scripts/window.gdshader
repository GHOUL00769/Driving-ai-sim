shader_type spatial;
// City walls: one window per UV tile, a random half of them lit at night.
render_mode diffuse_lambert, cull_back;
uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;
uniform float snow = 0.0;
varying vec3 world_pos;
varying float up;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL.y;
}
void fragment() {
	vec3 t = texture(tex, UV).rgb;
	vec3 c = mix(COLOR.rgb * t, vec3(0.92, 0.94, 0.98), snow * smoothstep(0.5, 0.9, up));
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 0.6;
	float glass = 1.0 - step(0.6, t.r);
	vec3 cell = floor(vec3(UV, (world_pos.x + world_pos.z) / 31.0));
	float lit = step(0.55, fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453));
	EMISSION = vec3(1.0, 0.75, 0.38) * glass * lit * night * 0.9;
}
