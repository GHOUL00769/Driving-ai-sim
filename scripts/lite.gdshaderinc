// Per-vertex sun + ambient lighting for the LOW preset.
uniform vec3 sun_dir = vec3(0.3, 0.8, 0.5);
uniform vec3 sun_color = vec3(1.0);
uniform vec3 ambient = vec3(0.25);
varying vec3 lit;

vec3 to_linear(vec3 c) {
	return c * (c * (c * 0.305306 + 0.682171) + 0.012523);
}

vec3 light_at(vec3 world_normal) {
	return ambient + sun_color * max(dot(world_normal, sun_dir), 0.0);
}
