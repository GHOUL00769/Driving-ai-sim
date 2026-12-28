shader_type spatial;
// Rain or snow in a box that wraps around the camera. All motion happens here,
// so it costs the CPU nothing.
render_mode unshaded, cull_disabled, world_vertex_coords, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.75, 0.8, 0.9, 0.45);
uniform float speed = 12.0;
uniform float sway = 0.0;
uniform vec2 drop = vec2(0.02, 0.5);
void vertex() {
	vec3 p = VERTEX;       // random seed position in a 40 x 14 x 40 box
	p.xz = mod(p.xz - CAMERA_POSITION_WORLD.xz, 40.0) - 20.0 + CAMERA_POSITION_WORLD.xz;
	p.y = mod(p.y - TIME * speed, 14.0) - 4.0 + CAMERA_POSITION_WORLD.y;
	p.x += sin(TIME * 1.7 + VERTEX.z) * sway;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	VERTEX = p + right * (UV.x - 0.5) * drop.x + vec3(0.0, (UV.y - 0.5) * drop.y, 0.0);
}
void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
