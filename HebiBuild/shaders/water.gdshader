shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.22, 0.58, 0.58, 0.55);
uniform vec4 deep_color : source_color = vec4(0.04, 0.16, 0.26, 0.93);
uniform vec4 foam_color : source_color = vec4(0.9, 0.95, 0.95, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.36, 0.27, 0.16, 1.0);
uniform float depth_fade = 2.5;
uniform float foam_width = 0.25;
uniform float wave_speed = 0.6;
uniform float wave_strength = 0.35;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;   // overall transparency (1 = as designed)
uniform float hue_shift : hint_range(-180.0, 180.0) = 0.0;  // degrees
uniform float dirt : hint_range(0.0, 1.0) = 0.0;     // murk + floating dirt clumps
uniform vec2 flow = vec2(0.0);                        // current direction * speed (m/s)
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

vec3 shift_hue(vec3 c, float deg) {
	vec3 h = rgb2hsv(c);
	h.x = fract(h.x + deg / 360.0);
	return hsv2rgb(h);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float waves(vec2 p) {
	float t = TIME * wave_speed;
	return sin(p.x * 1.3 + t * 2.0) * 0.5
		+ sin(p.y * 1.7 - t * 1.6) * 0.5
		+ sin((p.x + p.y) * 2.9 + t * 2.7) * 0.25
		+ sin((p.x - p.y) * 4.1 - t * 3.1) * 0.15;
}

void fragment() {
	// Everything on the surface drifts with the current.
	vec2 p = world_pos.xz - flow * TIME;
	float e = 0.05;
	float dx = (waves(p + vec2(e, 0.0)) - waves(p - vec2(e, 0.0))) / (2.0 * e);
	float dz = (waves(p + vec2(0.0, e)) - waves(p - vec2(0.0, e))) / (2.0 * e);
	float strength = wave_strength * (1.0 + length(flow) * 0.4);
	vec3 n = normalize(vec3(-dx * strength * 0.2, 1.0, -dz * strength * 0.2));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float scene_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	view.xyz /= view.w;
	float water_depth = max(-view.z - (-VERTEX.z), 0.0);

	float t = clamp(water_depth / depth_fade, 0.0, 1.0);
	vec3 col = shift_hue(mix(shallow_color.rgb, deep_color.rgb, t), hue_shift);
	float alpha = mix(shallow_color.a, deep_color.a, t);

	// Dirt: murky tint plus floating clumps of specks.
	if (dirt > 0.0) {
		col = mix(col, dirt_color.rgb, dirt * 0.55);
		alpha = mix(alpha, 1.0, dirt * 0.45);
		float clump = vnoise(p * 0.55 + 17.0);
		float speck = vnoise(p * 9.0);
		float m = smoothstep(1.15 - dirt * 0.5, 1.3, clump * 0.75 + speck * 0.6);
		col = mix(col, dirt_color.rgb * 0.7, m * 0.9);
		alpha = max(alpha, m * 0.95);
	}

	float foam = 1.0 - smoothstep(0.0, foam_width, water_depth);
	foam *= 0.6 + 0.4 * sin(waves(p * 2.0) * 3.0);
	col = mix(col, foam_color.rgb, clamp(foam, 0.0, 1.0) * 0.8);
	alpha = max(alpha, foam * 0.9);

	ALBEDO = col;
	ALPHA = clamp(alpha * opacity, 0.0, 1.0);
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.7;
}
