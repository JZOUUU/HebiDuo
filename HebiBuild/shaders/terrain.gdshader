shader_type spatial;
render_mode cull_disabled;

// Splat map: R, G, B = weights of layers 0..2; layer 3 gets whatever is left (1 - r - g - b).
uniform sampler2D splat : filter_linear, repeat_disable;
uniform sampler2D layer0 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D layer1 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D layer2 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D layer3 : source_color, filter_nearest_mipmap, repeat_enable;
uniform float tiling = 4.0; // metres per texture repeat
uniform vec2 terrain_origin = vec2(-32.0);
uniform float terrain_size = 64.0;

uniform bool show_grid = false;
uniform float grid_size = 0.5;
uniform float major_size = 2.0;
uniform float fade_distance = 60.0;
uniform bool bake_mode = false; // used when baking the colour map for GLB export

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
	vec3 w = texture(splat, (world_pos.xz - terrain_origin) / terrain_size).rgb;
	float w3 = clamp(1.0 - (w.r + w.g + w.b), 0.0, 1.0);
	float total = w.r + w.g + w.b + w3 + 1e-4;
	vec2 uv = world_pos.xz / tiling;
	vec3 col = (texture(layer0, uv).rgb * w.r + texture(layer1, uv).rgb * w.g
		+ texture(layer2, uv).rgb * w.b + texture(layer3, uv).rgb * w3) / total;
	if (show_grid && !bake_mode) {
		float dist = length(world_pos - CAMERA_POSITION_WORLD);
		float fade = 1.0 - smoothstep(fade_distance * 0.5, fade_distance, dist);
		col = mix(col, vec3(0.9), grid_line(world_pos.xz, grid_size, 1.0) * 0.08 * fade);
		col = mix(col, vec3(1.0), grid_line(world_pos.xz, major_size, 1.2) * 0.18 * fade);
	}
	if (bake_mode) {
		ALBEDO = vec3(0.0);
		EMISSION = col;
	} else {
		ALBEDO = col;
	}
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
