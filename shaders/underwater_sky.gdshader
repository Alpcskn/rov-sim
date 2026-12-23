shader_type sky;

// Procedural Underwater Vertical Optical Sky (Snell's Window Zenith -> Ocean Horizon -> Abyssal Nadir)
uniform vec3 zenith_color : source_color = vec3(0.14, 0.44, 0.62);
uniform vec3 horizon_color : source_color = vec3(0.055, 0.25, 0.40);
uniform vec3 nadir_color : source_color = vec3(0.008, 0.032, 0.072);
uniform vec3 sun_dir = vec3(-0.22, 0.88, -0.42);
uniform vec3 sun_glow_color : source_color = vec3(0.55, 0.84, 0.96);
uniform float sun_glow_strength : hint_range(0.0, 2.0) = 0.55;
uniform float depth_atten : hint_range(0.0, 1.0) = 0.85;

void sky() {
	vec3 dir = normalize(EYEDIR);
	float ey = clamp(dir.y, -1.0, 1.0);

	vec3 col;
	if (ey >= 0.0) {
		float up_t = pow(ey, 0.72);
		col = mix(horizon_color, zenith_color, up_t);
		// Subtle Snell's Window overhead skylight (~48.6 deg half-angle -> cos = 0.66)
		float snell_cone = smoothstep(0.50, 0.88, ey);
		float sun_dot = max(dot(dir, normalize(sun_dir)), 0.0);
		float sun_halo = pow(sun_dot, 10.0) * 0.55 + pow(sun_dot, 42.0) * 0.45;
		col += sun_glow_color * (snell_cone * 0.14 + sun_halo * 0.48) * sun_glow_strength * depth_atten;
	} else {
		float dn_t = pow(-ey, 0.62);
		col = mix(horizon_color, nadir_color, dn_t);
	}

	COLOR = max(col, vec3(0.0));
}
