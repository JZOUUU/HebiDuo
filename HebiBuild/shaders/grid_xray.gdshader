shader_type spatial;
// Grid lines drawn on top of everything (seen through walls and models), fading out with distance.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform float grid_size = 0.5;
uniform float major_size = 2.0;
uniform vec4 line_color : source_color = vec4(0.62, 1.0, 0.68, 0.6);
uniform vec4 major_color : source_color = vec4(0.80, 0.62, 1.0, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.5;
uniform vec3 focus = vec3(0.0);
uniform float radius = 30.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 p, float size, float width) {
	vec2 c = p / size;
	vec2 d = fwidth(c) * width;
	vec2 g = abs(fract(c - 0.5) - 0.5) / max(d, vec2(1e-5));
	return 1.0 - min(min(g.x, g.y), 1.0);
}

void fragment() {
	float fade = 1.0 - smoothstep(radius * 0.45, radius, length(world_pos.xz - focus.xz));
	float minor = grid_line(world_pos.xz, grid_size, 1.0) * line_color.a;
	float major = grid_line(world_pos.xz, major_size, 1.4) * major_color.a;
	vec3 col = mix(line_color.rgb, major_color.rgb, step(minor, major));
	ALBEDO = col;
	ALPHA = clamp(max(minor, major) * opacity, 0.0, 1.0) * fade;
}
