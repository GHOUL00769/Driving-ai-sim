shader_type spatial;
// Asphalt with rain (darker, mirrors the sky at grazing angles, puddles) and snow.
render_mode cull_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float wet = 0.0;
uniform float snow = 0.0;
uniform float night = 0.0;
uniform vec3 sky_light = vec3(0.6, 0.7, 0.8);
void fragment() {
	float g = texture(grain, UV).r;
	float patch = texture(grain, UV * 0.13).r;
	vec3 c = COLOR.rgb * g * mix(1.0, 0.55, wet);
	float cover = snow * smoothstep(0.55, 1.0, patch + g * 0.4);
	c = mix(c, vec3(0.86, 0.88, 0.93), cover * 0.85);
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = mix(0.85, 0.18, wet);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float puddle = mix(0.45, 1.0, smoothstep(0.75, 0.9, patch));
	EMISSION = pow(sky_light, vec3(2.2)) * wet * puddle * (0.04 + fresnel * 0.75)
		+ ALBEDO * night * 0.5 + vec3(0.006, 0.008, 0.015) * night;
}
