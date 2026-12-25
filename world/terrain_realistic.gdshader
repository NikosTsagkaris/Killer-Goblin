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
	for (int i = 0; i < 2; i++) {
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
	float micro = fbm(v_world_pos.xz * 0.45);
	float macro = fbm(v_world_pos.xz * 0.07);
	float strata = fbm(vec2(v_world_pos.x * 0.15 + v_world_pos.z * 0.15, v_world_pos.y * 0.85));

	// Slope weight: 1.0 = flat ground, 0.0 = vertical cliff
	float flat_w = smoothstep(0.58, 0.84, v_world_normal.y);
	float rock_w = clamp((1.0 - flat_w) + smoothstep(8.0, 12.0, v_world_pos.y) * 0.35, 0.0, 1.0);

	// Surface masks from vertex COLOR: r = road, g = camp mud, b = cobblestone plaza
	float road_w = v_masks.r;
	float camp_w = v_masks.g;
	float plaza_w = v_masks.b;

	vec3 grass_col = mix(vec3(0.09, 0.15, 0.07), vec3(0.18, 0.25, 0.11), macro * 0.7 + micro * 0.3);
	vec3 rock_col = mix(vec3(0.15, 0.15, 0.16), vec3(0.30, 0.29, 0.27), strata * 0.75 + micro * 0.25);
	vec3 dirt_col = mix(vec3(0.18, 0.13, 0.09), vec3(0.28, 0.21, 0.15), micro);
	vec3 cobble_col = mix(vec3(0.20, 0.19, 0.18), vec3(0.33, 0.31, 0.29), fbm(v_world_pos.xz * 1.4));

	if (use_textures) {
		grass_col = texture(grass_albedo, uv).rgb;
		rock_col = texture(rock_albedo, uv).rgb;
		dirt_col = texture(dirt_albedo, uv).rgb;
	}

	vec3 col = mix(grass_col, rock_col, rock_w);
	col = mix(col, dirt_col, clamp(road_w + camp_w, 0.0, 1.0));
	col = mix(col, cobble_col, plaza_w);

	float rough = mix(0.92, 0.84, rock_w);
	rough = mix(rough, 0.74, clamp(road_w + camp_w, 0.0, 1.0));
	rough = mix(rough, 0.80, plaza_w);

	// Procedural micro-bump normal perturbation (fast 1-octave noise)
	float eps = 0.08;
	float h0 = noise2d(v_world_pos.xz * 1.6);
	float hx = noise2d((v_world_pos.xz + vec2(eps, 0.0)) * 1.6);
	float hz = noise2d((v_world_pos.xz + vec2(0.0, eps)) * 1.6);
	vec3 proc_n = normalize(vec3((h0 - hx) * 2.2, 1.0, (h0 - hz) * 2.2));
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(v_world_normal, proc_n, 0.35)), 0.0)).xyz);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.02;
}
