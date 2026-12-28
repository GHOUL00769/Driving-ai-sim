shader_type sky;
// Gradient sky with soft clouds, sun and night stars. No TIME, so it is cheap.
uniform vec3 top_color : source_color = vec3(0.25, 0.5, 0.92);
uniform vec3 horizon_color : source_color = vec3(0.72, 0.82, 0.92);
uniform float clouds = 0.35;
uniform float daylight = 1.0;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;

void sky() {
	float up = max(EYEDIR.y, 0.0);
	vec3 col = mix(horizon_color, top_color, pow(up, 0.55));
	if (LIGHT0_ENABLED) {
		float d = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		col += LIGHT0_COLOR * (pow(d, 900.0) * 2.0 + pow(d, 12.0) * 0.18) * (1.0 - clouds * 0.7);
	}
	vec2 uv = EYEDIR.xz / (up + 0.18) * 0.22;
	float n = texture(noise, uv).r * 0.7 + texture(noise, uv * 2.9).r * 0.3;
	float cover = smoothstep(0.72 - clouds * 0.55, 0.92 - clouds * 0.45, n) * smoothstep(0.0, 0.12, up);
	vec3 cloud_col = mix(horizon_color * 1.1, vec3(1.0, 0.98, 0.95), daylight * (1.0 - clouds * 0.55));
	col = mix(col, cloud_col, cover * 0.9);
	vec2 cell = floor(EYEDIR.xz / (up + 0.35) * 150.0);
	float star = step(0.996, fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453));
	col += vec3(star) * (1.0 - daylight) * (1.0 - cover) * smoothstep(0.1, 0.3, up) * (1.0 - clouds);
	if (EYEDIR.y < 0.0) {
		col = horizon_color * mix(1.0, 0.55, min(-EYEDIR.y * 4.0, 1.0));
	}
	COLOR = col;
}
