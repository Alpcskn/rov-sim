// Transparent draw priority (-2) is paired with AcrylicDome render_priority (+1) in UnderwaterWorld & PBRMaterials.
shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.12, 0.46, 0.66, 0.50);
uniform vec4 deep_color : source_color = vec4(0.03, 0.16, 0.32, 0.68);
uniform vec4 snell_sky_color : source_color = vec4(0.54, 0.78, 0.92, 1.0);
uniform vec4 snell_edge_color : source_color = vec4(0.04, 0.18, 0.32, 1.0);
uniform float snell_emission : hint_range(0.0, 1.0) = 0.24;
uniform float wave_amp : hint_range(0.0, 0.8) = 0.14;
uniform float wave_speed : hint_range(0.1, 3.0) = 1.05;

varying vec3 v_world_pos;

float wave_h(vec2 xz, float t) {
	float w1 = sin(xz.x * 0.32 + xz.y * 0.14 + t * 1.15) * 0.55;
	float w2 = cos(xz.y * 0.27 - xz.x * 0.18 + t * 0.92) * 0.35;
	float w3 = sin((xz.x - xz.y) * 0.62 + t * 1.65) * 0.16;
	return (w1 + w2 + w3) * wave_amp;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	VERTEX.y += wave_h(wp.xz, t);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * wave_speed;
	float eps = 0.28;
	float h0 = wave_h(v_world_pos.xz, t);
	float hx = wave_h(v_world_pos.xz + vec2(eps, 0.0), t);
	float hz = wave_h(v_world_pos.xz + vec2(0.0, eps), t);
	float r1 = sin(v_world_pos.x * 2.0 + t * 1.8) * cos(v_world_pos.z * 1.8 - t * 1.5) * 0.04;
	float r2 = sin(v_world_pos.x * 4.8 - v_world_pos.z * 4.2 + t * 2.4) * 0.025;
	vec3 wn = normalize(vec3((h0 - hx) * 0.42 + r1, 1.0, (h0 - hz) * 0.42 + r2));
	if (!FRONT_FACING) {
		wn = -wn;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	float ndv = clamp(abs(dot(NORMAL, normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.8);

	vec3 col = mix(deep_color.rgb, shallow_color.rgb, clamp(0.5 + h0 * 0.9 + r1 * 1.2, 0.0, 1.0));
	float alpha = mix(shallow_color.a, deep_color.a, fresnel);
	vec3 emis = vec3(0.0);

	// Environment-adaptive Snell's Window skylight when looking up from underwater
	if (!FRONT_FACING) {
		float snell = smoothstep(0.18, 0.72, ndv);
		float shimmer = 0.92 + 0.08 * sin(v_world_pos.x * 0.7 + t * 1.6) * cos(v_world_pos.z * 0.6 - t * 1.3);
		vec3 sky_glow = snell_sky_color.rgb * shimmer;
		col = mix(snell_edge_color.rgb, sky_glow, snell);
		emis = sky_glow * snell * snell_emission;
		alpha = mix(0.62, 0.26, snell);
	}

	ALBEDO = col;
	EMISSION = emis;
	ROUGHNESS = 0.08;
	METALLIC = 0.12;
	ALPHA = alpha;
}
