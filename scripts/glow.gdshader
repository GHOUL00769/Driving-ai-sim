shader_type spatial;
// Fake light on the ground (street lamps, headlights, wet reflections): an
// additive quad is far cheaper than a real light.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
uniform vec3 color : source_color = vec3(1.0, 0.82, 0.5);
uniform float strength = 0.0;
uniform float cone = 0.0;    // 1 = headlight beam that widens away from the car
void fragment() {
	float a;
	if (cone > 0.5) {
		float along = 1.0 - UV.y;
		float half_width = mix(0.14, 0.5, along);
		a = max(1.0 - abs(UV.x - 0.5) / half_width, 0.0) * smoothstep(0.0, 0.15, along) * (1.0 - smoothstep(0.45, 1.0, along));
	} else {
		a = max(1.0 - length(UV * 2.0 - 1.0), 0.0);
		a *= a;
	}
	ALBEDO = color * a * strength;
}
