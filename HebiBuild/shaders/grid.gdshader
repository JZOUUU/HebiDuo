shader_type spatial;
render_mode cull_disabled;

uniform float grid_size = 0.5;
uniform float major_size = 2.0;
uniform bool show_grid = true;
uniform vec4 ground_color : source_color = vec4(0.30, 0.34, 0.29, 1.0);
uniform vec4 line_color : source_color = vec4(0.85, 0.92, 0.85, 0.22);
uniform vec4 major_color : source_color = vec4(0.95, 1.0, 0.95, 0.45);
uniform float fade_distance = 60.0;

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
	vec3 col = ground_color.rgb;
	if (show_grid) {
		float dist = length(world_pos - CAMERA_POSITION_WORLD);
		float fade = 1.0 - smoothstep(fade_distance * 0.5, fade_distance, dist);
		float minor = grid_line(world_pos.xz, grid_size, 1.0) * line_color.a * fade;
		float major = grid_line(world_pos.xz, major_size, 1.5) * major_color.a * fade;
		col = mix(col, line_color.rgb, minor);
		col = mix(col, major_color.rgb, major);
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
