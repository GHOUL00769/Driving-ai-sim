shader_type spatial;
// Vertex-coloured scenery. A vertex alpha below 1 marks windows and lamps that
// glow at night. Snow settles on upward-facing surfaces.
render_mode diffuse_lambert, specular_disabled, cull_back;
uniform float night = 0.0;
uniform float snow = 0.0;
varying float up;
void vertex() { up = NORMAL.y; }
void fragment() {
	vec3 c = mix(COLOR.rgb, vec3(0.92, 0.94, 0.98), snow * smoothstep(0.25, 0.7, up));
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 0.9;
	EMISSION = COLOR.a < 0.9 ? vec3(1.0, 0.72, 0.34) * night * (0.7 + COLOR.g * 0.6) : ALBEDO * night * 0.12;
}
