class_name PBRMaterials
extends RefCounted

## Cached procedural PBR texture & material factory (Carbon Fiber, Brushed Aluminum,
## Syntactic Foam, Rusted Subsea Steel, Concrete, Hazard Chevrons, Acrylic Glass, Volumetric Beams).
## Eliminates flat untextured surfaces completely with zero external binary assets.

static var _cache: Dictionary = {}


static func _get_or_build_tex(key: String, builder: Callable) -> ImageTexture:
	if _cache.has(key):
		return _cache[key] as ImageTexture
	var img: Image = builder.call() as Image
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _height_to_normal(height_img: Image, strength: float = 2.5) -> Image:
	var w: int = height_img.get_width()
	var h: int = height_img.get_height()
	var nimg := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(h):
		var ym: int = (y - 1 + h) % h
		var yp: int = (y + 1) % h
		for x in range(w):
			var xm: int = (x - 1 + w) % w
			var xp: int = (x + 1) % w
			var hl: float = height_img.get_pixel(xm, y).r
			var hr: float = height_img.get_pixel(xp, y).r
			var hd: float = height_img.get_pixel(x, ym).r
			var hu: float = height_img.get_pixel(x, yp).r
			var dx: float = (hl - hr) * strength
			var dy: float = (hd - hu) * strength
			var n := Vector3(dx, dy, 1.0).normalized()
			nimg.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	return nimg


static func get_carbon_fiber(tint: Color = Color(0.11, 0.12, 0.12), uv_scale: float = 4.0) -> StandardMaterial3D:
	var key: String = "mat_carbon_%s_%.1f" % [tint.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var albedo_tex := _get_or_build_tex("tex_carbon_alb", func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		for y in range(sz):
			for x in range(sz):
				var tx: int = (x / 8) % 2
				var ty: int = (y / 8) % 2
				var lx: float = float(x % 8) / 8.0
				var ly: float = float(y % 8) / 8.0
				var weave: float
				if (tx + ty) % 2 == 0:
					weave = 0.65 + 0.35 * sin(lx * PI) * (0.85 + 0.15 * sin(ly * PI * 4.0))
				else:
					weave = 0.52 + 0.32 * sin(ly * PI) * (0.85 + 0.15 * sin(lx * PI * 4.0))
				var v: float = clampf(weave, 0.25, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		return img
	)
	var normal_tex := _get_or_build_tex("tex_carbon_nrm", func() -> Image:
		return _height_to_normal(albedo_tex.get_image(), 2.2)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = albedo_tex
	mat.normal_enabled = true
	mat.normal_texture = normal_tex
	mat.normal_scale = 0.65
	mat.metallic = 0.28
	mat.roughness = 0.34
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.42
	mat.clearcoat_roughness = 0.24
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_brushed_metal(tint: Color = Color(0.18, 0.20, 0.20), metallic_v: float = 0.84, rough_v: float = 0.28, uv_scale: float = 3.0) -> StandardMaterial3D:
	var key: String = "mat_metal_%s_%.2f_%.2f_%.1f" % [tint.to_html(false), metallic_v, rough_v, uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var h_tex := _get_or_build_tex("tex_brushed_h", func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		var fn := FastNoiseLite.new()
		fn.seed = 41
		fn.frequency = 0.14
		for y in range(sz):
			var row_bias: float = fn.get_noise_2d(0.0, float(y) * 3.8) * 0.25
			for x in range(sz):
				var streak: float = fn.get_noise_2d(float(x) * 0.18, float(y) * 4.2) * 0.35 + row_bias
				var v: float = clampf(0.55 + streak, 0.2, 0.95)
				img.set_pixel(x, y, Color(v, v, v))
		return img
	)
	var n_tex := _get_or_build_tex("tex_brushed_nrm", func() -> Image:
		return _height_to_normal(h_tex.get_image(), 1.5)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = h_tex
	mat.normal_enabled = true
	mat.normal_texture = n_tex
	mat.normal_scale = 0.45
	mat.metallic = metallic_v
	mat.roughness = rough_v
	mat.roughness_texture = h_tex
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_syntactic_foam(tint: Color, uv_scale: float = 3.5) -> StandardMaterial3D:
	var key: String = "mat_foam_%s_%.1f" % [tint.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var h_tex := _get_or_build_tex("tex_foam_h", func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		var fn := FastNoiseLite.new()
		fn.seed = 109
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.22
		fn.fractal_octaves = 3
		for y in range(sz):
			for x in range(sz):
				var n: float = fn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
				var micro: float = fn.get_noise_2d(float(x) * 3.1, float(y) * 3.1) * 0.15
				var v: float = clampf(0.76 + (n - 0.5) * 0.22 + micro, 0.45, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		return img
	)
	var n_tex := _get_or_build_tex("tex_foam_nrm", func() -> Image:
		return _height_to_normal(h_tex.get_image(), 1.8)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = h_tex
	mat.normal_enabled = true
	mat.normal_texture = n_tex
	mat.normal_scale = 0.55
	mat.metallic = 0.12
	mat.roughness = 0.38
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.35
	mat.clearcoat_roughness = 0.30
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_rusted_marine_steel(tint: Color = Color(0.55, 0.48, 0.42), uv_scale: float = 0.65) -> StandardMaterial3D:
	var key: String = "mat_rust_%s_%.2f" % [tint.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var alb_tex := _get_or_build_tex("tex_rust_alb", func() -> Image:
		var sz: int = 192
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		var fn_base := FastNoiseLite.new()
		fn_base.seed = 202
		fn_base.frequency = 0.045
		fn_base.fractal_octaves = 4
		var fn_moss := FastNoiseLite.new()
		fn_moss.seed = 777
		fn_moss.frequency = 0.08
		fn_moss.fractal_octaves = 3
		for y in range(sz):
			for x in range(sz):
				var r_n: float = fn_base.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
				var m_n: float = fn_moss.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
				var steel := Color(0.28, 0.31, 0.30)
				var rust := Color(0.52, 0.24, 0.12)
				var bio := Color(0.14, 0.26, 0.16)
				var col: Color = steel.lerp(rust, smoothstep(0.35, 0.72, r_n))
				col = col.lerp(bio, smoothstep(0.58, 0.82, m_n) * 0.65)
				# Rivet / plate seam line every 64 px
				if x % 64 < 2 or y % 64 < 2:
					col = col.darkened(0.38)
				img.set_pixel(x, y, col)
		return img
	)
	var h_tex := _get_or_build_tex("tex_rust_h", func() -> Image:
		var src: Image = alb_tex.get_image()
		var sz: int = src.get_width()
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		for y in range(sz):
			for x in range(sz):
				var lum: float = src.get_pixel(x, y).get_luminance()
				img.set_pixel(x, y, Color(lum, lum, lum))
		return img
	)
	var n_tex := _get_or_build_tex("tex_rust_nrm", func() -> Image:
		return _height_to_normal(h_tex.get_image(), 4.2)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = alb_tex
	mat.normal_enabled = true
	mat.normal_texture = n_tex
	mat.normal_scale = 1.25
	mat.metallic = 0.42
	mat.roughness = 0.78
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_concrete(tint: Color = Color(0.36, 0.38, 0.36), uv_scale: float = 0.5) -> StandardMaterial3D:
	var key: String = "mat_conc_%s_%.2f" % [tint.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var h_tex := _get_or_build_tex("tex_conc_h", func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		var fn := FastNoiseLite.new()
		fn.seed = 313
		fn.frequency = 0.10
		fn.fractal_octaves = 4
		for y in range(sz):
			for x in range(sz):
				var n: float = fn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
				var v: float = clampf(0.45 + n * 0.45, 0.15, 0.95)
				if x % 32 == 0 or y % 32 == 0:
					v *= 0.72
				img.set_pixel(x, y, Color(v, v, v))
		return img
	)
	var n_tex := _get_or_build_tex("tex_conc_nrm", func() -> Image:
		return _height_to_normal(h_tex.get_image(), 3.2)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = h_tex
	mat.normal_enabled = true
	mat.normal_texture = n_tex
	mat.normal_scale = 1.0
	mat.metallic = 0.06
	mat.roughness = 0.90
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_hazard_stripe(primary: Color = Color(0.92, 0.16, 0.18), secondary: Color = Color(0.07, 0.08, 0.08), uv_scale: float = 2.0) -> StandardMaterial3D:
	var key: String = "mat_haz_%s_%s_%.1f" % [primary.to_html(false), secondary.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var tex_key: String = "tex_haz_%s_%s" % [primary.to_html(false), secondary.to_html(false)]
	var alb_tex := _get_or_build_tex(tex_key, func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		for y in range(sz):
			for x in range(sz):
				var band: int = ((x + y) / 16) % 2
				var base_c: Color = primary if band == 0 else secondary
				var wear: float = 0.92 + 0.08 * sin(float(x) * 0.7) * cos(float(y) * 0.5)
				img.set_pixel(x, y, base_c * wear)
		return img
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = alb_tex
	mat.roughness = 0.42
	mat.metallic = 0.18
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat


static func get_acrylic_glass() -> StandardMaterial3D:
	if _cache.has("mat_acrylic"):
		return _cache["mat_acrylic"] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.92, 0.88, 0.22)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.04
	mat.metallic = 0.15
	mat.rim_enabled = true
	mat.rim = 0.55
	mat.rim_tint = 0.4
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.04
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = 1
	_cache["mat_acrylic"] = mat
	return mat


static func get_emissive_led(col: Color, energy: float = 2.4) -> StandardMaterial3D:
	var key: String = "mat_led_%s_%.1f" % [col.to_html(false), energy]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.15
	_cache[key] = mat
	return mat


static func get_volumetric_beam_mat(col: Color, opacity: float = 0.16, scroll_spd: float = 0.45) -> ShaderMaterial:
	var sh := load("res://shaders/volumetric_beam.gdshader") as Shader
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("beam_color", col)
	sm.set_shader_parameter("opacity", opacity)
	sm.set_shader_parameter("scroll_speed", scroll_spd)
	return sm


static func get_rock_material(tint: Color = Color(0.22, 0.24, 0.22), uv_scale: float = 0.55) -> StandardMaterial3D:
	var key: String = "mat_rock_%s_%.2f" % [tint.to_html(false), uv_scale]
	if _cache.has(key):
		return _cache[key] as StandardMaterial3D

	var alb_tex := _get_or_build_tex("tex_rock_alb", func() -> Image:
		var sz: int = 128
		var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
		var fn := FastNoiseLite.new()
		fn.seed = 505
		fn.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn.frequency = 0.08
		var fn2 := FastNoiseLite.new()
		fn2.seed = 808
		fn2.frequency = 0.14
		fn2.fractal_octaves = 3
		for y in range(sz):
			for x in range(sz):
				var c: float = clampf(fn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5, 0.0, 1.0)
				var f: float = clampf(fn2.get_noise_2d(float(x), float(y)) * 0.5 + 0.5, 0.0, 1.0)
				var base_v: float = clampf(0.32 + c * 0.35 + f * 0.28, 0.12, 0.92)
				var moss: float = smoothstep(0.62, 0.88, f)
				var col := Color(base_v * 0.88, base_v * (0.92 + moss * 0.25), base_v * 0.82)
				img.set_pixel(x, y, col)
		return img
	)
	var n_tex := _get_or_build_tex("tex_rock_nrm", func() -> Image:
		return _height_to_normal(alb_tex.get_image(), 5.0)
	)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.albedo_texture = alb_tex
	mat.normal_enabled = true
	mat.normal_texture = n_tex
	mat.normal_scale = 1.4
	mat.roughness = 0.92
	mat.metallic = 0.04
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	_cache[key] = mat
	return mat
