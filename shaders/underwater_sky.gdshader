shader_type sky;

// Procedural Underwater Vertical Optical Sky (Snell's Window Zenith -> Ocean Horizon -> Abyssal Nadir)
// + Above-water maritime sky with drifting clouds, sun/moon discs, twinkling stars & storm lightning
uniform vec3 zenith_color : source_color = vec3(0.14, 0.44, 0.62);
uniform vec3 horizon_color : source_color = vec3(0.055, 0.25, 0.40);
uniform vec3 nadir_color : source_color = vec3(0.008, 0.032, 0.072);
uniform vec3 sun_dir = vec3(-0.22, 0.88, -0.42);
uniform vec3 sun_glow_color : source_color = vec3(0.55, 0.84, 0.96);
uniform float sun_glow_strength : hint_range(0.0, 2.0) = 0.55;
uniform float depth_atten : hint_range(0.0, 1.0) = 0.85;
uniform float above_water_t : hint_range(0.0, 1.0) = 0.0;

// Dynamic weather & day/night optional uniforms
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.20;
uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform float sim_time = 0.0;
uniform float lightning_flash : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.57);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float cloud_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(11.3, 5.7);
		a *= 0.5;
	}
	return v;
}

float star_layer(vec3 dir, float scale, float threshold, float time_s) {
	// Cube-projection avoids polar pinching at zenith
	vec3 ad = abs(dir);
	vec2 suv;
	float face_id;
	if (ad.y >= ad.x && ad.y >= ad.z) {
		suv = dir.xz / max(ad.y, 0.001);
		face_id = dir.y >= 0.0 ? 1.0 : 2.0;
	} else if (ad.x >= ad.z) {
		suv = dir.zy / max(ad.x, 0.001);
		face_id = dir.x >= 0.0 ? 3.0 : 4.0;
	} else {
		suv = dir.xy / max(ad.z, 0.001);
		face_id = dir.z >= 0.0 ? 5.0 : 6.0;
	}
	vec2 grid = suv * scale + vec2(face_id * 17.3, face_id * 9.1);
	vec2 cell = floor(grid);
	vec2 f = fract(grid) - 0.5;
	float rnd = hash21(cell);
	if (rnd < threshold) {
		return 0.0;
	}
	vec2 off = vec2(hash21(cell + vec2(3.7, 1.9)), hash21(cell + vec2(8.3, 5.1))) - 0.5;
	float d = length(f - off * 0.58);
	float core = smoothstep(0.11, 0.015, d);
	float twinkle = 0.72 + 0.28 * sin(time_s * (1.8 + rnd * 2.6) + rnd * 40.0);
	return core * twinkle * (0.45 + 0.55 * hash21(cell + vec2(12.4, 4.2)));
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float ey = clamp(dir.y, -1.0, 1.0);
	vec3 sdir = normalize(length(sun_dir) > 0.0001 ? sun_dir : vec3(0.0, 1.0, 0.0));

	vec3 col;
	if (ey >= 0.0) {
		float up_t = pow(ey, 0.72);
		col = mix(horizon_color, zenith_color, up_t);

		// Subtle Snell's Window overhead skylight (~48.6 deg half-angle -> cos = 0.66)
		float snell_cone = smoothstep(0.50, 0.88, ey);
		float sun_dot = max(dot(dir, sdir), 0.0);
		float sun_halo = pow(sun_dot, 10.0) * 0.55 + pow(sun_dot, 42.0) * 0.45;
		float halo_cloud_atten = mix(1.0, 1.0 - cloud_cover * 0.72, above_water_t);
		col += sun_glow_color * (snell_cone * 0.14 * (1.0 - above_water_t) + sun_halo * 0.48 * halo_cloud_atten) * sun_glow_strength * depth_atten;

		// Above-water maritime atmosphere: stars, sun/moon disc, drifting clouds, lightning & seamless horizon glow
		if (above_water_t > 0.001) {
			float sun_vis = max(0.0, 1.0 - cloud_cover * 0.85) * smoothstep(-0.04, 0.06, sdir.y);
			float moon_t = smoothstep(0.25, 0.72, night_factor);
			float cloud_mask = 0.0;

			// Crisp twinkling starfield when night_factor > 0.25
			if (night_factor > 0.25 && ey > 0.025) {
				float star_fade = smoothstep(0.25, 0.78, night_factor) * smoothstep(0.025, 0.28, ey);
				float st1 = star_layer(dir, 36.0, 0.968, sim_time);
				float st2 = star_layer(dir, 64.0, 0.978, sim_time * 0.85) * 0.65;
				vec3 star_col = mix(vec3(0.84, 0.91, 1.0), vec3(1.0, 0.95, 0.86), hash21(floor(dir.xz * 32.0)));
				col += star_col * (st1 + st2) * star_fade * 1.15 * max(0.0, 1.0 - cloud_cover * 0.95) * above_water_t;
			}

			// Sun disc (day/sunset) transitioning smoothly into glowing cool-white Moon disc (night)
			float sun_disc = smoothstep(0.9974, 0.9992, sun_dot) * 2.35 * sun_glow_strength * (1.0 - moon_t);
			float moon_disc_mask = smoothstep(0.9981, 0.9992, sun_dot) * moon_t;
			float moon_maria = 0.82 + 0.18 * vnoise(dir.xz * 120.0 + dir.y * 85.0);
			float moon_halo = pow(sun_dot, 20.0) * 0.30 * moon_t;
			vec3 moon_col = vec3(0.84, 0.91, 1.0);
			col += (sun_glow_color * sun_disc + moon_col * (moon_disc_mask * 1.55 * moon_maria + moon_halo)) * sun_vis * above_water_t;

			// Drifting procedural maritime cloud hemisphere
			if (ey > 0.015) {
				vec2 cloud_uv = dir.xz / max(ey + 0.14, 0.14) * 1.18 + vec2(sim_time * 0.010, sim_time * 0.004);
				float n_base = cloud_fbm(cloud_uv);
				float n_detail = cloud_fbm(cloud_uv * 2.15 + vec2(-sim_time * 0.006, 4.2));
				float n_cloud = mix(n_base, n_detail, 0.32);

				float edge_lo = mix(0.68, 0.14, cloud_cover);
				float edge_hi = mix(0.92, 0.56, cloud_cover);
				float dens = smoothstep(edge_lo, edge_hi, n_cloud) * smoothstep(0.0, 0.16, cloud_cover);
				float horiz_fade = smoothstep(0.015, 0.22, ey);
				cloud_mask = clamp(dens * horiz_fade, 0.0, 0.96);

				// Cloud base shade & sunlit/sunset/moonlit silver lining
				float silver = pow(sun_dot, 5.0) * 0.52 + pow(sun_dot, 16.0) * 0.48;
				float top_lit = clamp(0.32 + 0.68 * (n_detail - 0.22) * 1.4, 0.0, 1.0);
				vec3 c_day_dark = mix(vec3(0.46, 0.56, 0.68), vec3(0.16, 0.20, 0.26), smoothstep(0.55, 0.96, cloud_cover));
				vec3 c_day_lit = mix(vec3(0.96, 0.96, 0.95), sun_glow_color, 0.36);
				vec3 c_night_dark = vec3(0.018, 0.028, 0.048);
				vec3 c_night_lit = vec3(0.14, 0.20, 0.30);

				vec3 c_dark = mix(c_day_dark, c_night_dark, night_factor);
				vec3 c_lit = mix(c_day_lit, c_night_lit, night_factor);
				vec3 cloud_col = mix(c_dark, c_lit, clamp(top_lit * 0.72 + silver * 0.58 * (1.0 - cloud_cover * 0.35), 0.0, 1.0));

				// Lightning illuminates cloud bellies dramatically during storms
				cloud_col += vec3(0.68, 0.82, 1.0) * lightning_flash * (0.45 + 0.85 * dens);
				col = mix(col, cloud_col, cloud_mask * above_water_t * mix(0.88, 0.96, cloud_cover));
			}

			// Smooth horizon band glow blends ocean surface seamlessly across day, sunset, fog, night & storm
			float horiz_band = exp(-ey * 8.5) * above_water_t;
			vec3 horiz_tint = mix(horizon_color, sun_glow_color, 0.22 * (1.0 - cloud_cover * 0.62) * (1.0 - night_factor * 0.72));
			col += horiz_tint * horiz_band * 0.24;

			// Atmospheric storm lightning sky sheet flash
			if (lightning_flash > 0.001) {
				col += vec3(0.52, 0.66, 0.95) * lightning_flash * (0.24 + cloud_mask * 0.52) * above_water_t;
			}
		}
	} else {
		float dn_t = pow(-ey, 0.62);
		col = mix(horizon_color, nadir_color, dn_t);
		if (above_water_t > 0.001 && lightning_flash > 0.001) {
			col += vec3(0.32, 0.42, 0.64) * lightning_flash * 0.16 * above_water_t * (1.0 - dn_t);
		}
	}

	COLOR = max(col, vec3(0.0));
}
