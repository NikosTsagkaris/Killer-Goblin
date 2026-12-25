shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool use_textures = false;
uniform float tex_scale = 0.14;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_masks;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	for (int i = 0; i < 3; i++) {
		v += amp * noise2d(p);
		p *= 2.07;
		amp *= 0.45;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_masks = COLOR;
}

void fragment() {
	vec2 uv = v_world_pos.xz * tex_scale;
	float micro = fbm(v_world_pos.xz * 0.48);
	float macro = fbm(v_world_pos.xz * 0.055);
	float detail = noise2d(v_world_pos.xz * 2.4);
	float strata = fbm(vec2(v_world_pos.x * 0.14 + v_world_pos.z * 0.14, v_world_pos.y * 0.95));

	// Slope weight: 1.0 = flat ground, 0.0 = vertical cliff
	float flat_w = smoothstep(0.56, 0.84, v_world_normal.y);
	float rock_w = clamp((1.0 - flat_w) + smoothstep(7.5, 11.5, v_world_pos.y) * 0.35, 0.0, 1.0);
	float shore_w = smoothstep(0.55, -0.45, v_world_pos.y);

	// Surface masks from vertex COLOR: r = road, g = camp mud, b = cobblestone plaza
	float road_w = v_masks.r;
	float camp_w = v_masks.g;
	float plaza_w = v_masks.b;

	vec3 lush_grass = mix(vec3(0.08, 0.17, 0.06), vec3(0.18, 0.28, 0.10), micro * 0.65 + detail * 0.35);
	vec3 dry_meadow = mix(vec3(0.17, 0.21, 0.09), vec3(0.24, 0.24, 0.11), micro);
	vec3 grass_col = mix(lush_grass, dry_meadow, smoothstep(0.35, 0.72, macro));
	vec3 rock_col = mix(vec3(0.13, 0.13, 0.15), vec3(0.31, 0.29, 0.26), strata * 0.75 + detail * 0.25);
	rock_col = mix(rock_col, vec3(0.10, 0.16, 0.08), flat_w * 0.22 * micro);
	vec3 dirt_col = mix(vec3(0.19, 0.13, 0.08), vec3(0.31, 0.23, 0.15), micro * 0.7 + detail * 0.3);
	vec3 sand_col = vec3(0.24, 0.20, 0.14);
	float tile_edge = step(0.90, fract(v_world_pos.x * 0.8)) + step(0.90, fract(v_world_pos.z * 0.8));
	vec3 cobble_col = mix(vec3(0.21, 0.20, 0.19), vec3(0.35, 0.33, 0.30), fbm(v_world_pos.xz * 1.4));
	cobble_col *= mix(1.0, 0.72, clamp(tile_edge, 0.0, 1.0));

	if (use_textures) {
		grass_col = texture(grass_albedo, uv).rgb;
		rock_col = texture(rock_albedo, uv).rgb;
		dirt_col = texture(dirt_albedo, uv).rgb;
	}

	vec3 col = mix(grass_col, rock_col, rock_w);
	col = mix(col, sand_col, shore_w * 0.65 * (1.0 - plaza_w));
	col = mix(col, dirt_col, clamp(road_w + camp_w, 0.0, 1.0));
	col = mix(col, cobble_col, plaza_w);

	float rough = mix(0.90, 0.82, rock_w);
	rough = mix(rough, 0.72, clamp(road_w + camp_w, 0.0, 1.0));
	rough = mix(rough, 0.78, plaza_w);
	rough = mix(rough, 0.55, shore_w * 0.5);

	// Procedural micro-bump normal perturbation
	float eps = 0.08;
	float h0 = noise2d(v_world_pos.xz * 1.8);
	float hx = noise2d((v_world_pos.xz + vec2(eps, 0.0)) * 1.8);
	float hz = noise2d((v_world_pos.xz + vec2(0.0, eps)) * 1.8);
	vec3 proc_n = normalize(vec3((h0 - hx) * 2.4, 1.0, (h0 - hz) * 2.4));
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(v_world_normal, proc_n, 0.40)), 0.0)).xyz);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.02;
}
