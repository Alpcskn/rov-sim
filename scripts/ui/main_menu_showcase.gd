class_name MainMenuShowcase
extends Node3D

## Underwater Showcase Main Menu (scenes/main_menu_scene.tscn):
##   - Renders a single clean deep-ocean WorldEnvironment using the real env_baslangic.glb backdrop.
##   - Showcases the active ROVVehicle (built-in or custom CAD) hovering calmly with glowing dual LED beams,
##     gentle buoyancy bobbing, rising bubbles, and a softly curving tether cable rising toward the surface.
##   - Uses the Deep-Ocean Glassmorphic + Ice-Blue + Emerald + Amber-Gold UI system (zero fake currencies/store!).

const BlueprintPreviewScript := preload("res://scripts/ui/rov_blueprint_preview.gd")
const USVConfigScript := preload("res://scripts/core/usv_config.gd")

var _cfg: ROVConfig = null
var _world_env: WorldEnvironment = null
var _rov_pivot: Node3D = null
var _rov_model: Node3D = null
var _tether_mesh: MeshInstance3D = null
var _cam: Camera3D = null
var _sim_t: float = 0.0
var _hover_base_pos: Vector3 = Vector3(0.18, -1.35, -1.15)
var _cam_base_pos: Vector3 = Vector3(-0.35, -0.95, 2.35)

# UI refs
var _ui_layer: CanvasLayer = null
var _mav_dot: ColorRect = null
var _mav_lbl: Label = null
var _site_top_lbl: Label = null
var _health_top_lbl: Label = null
var _rov_card_title: Label = null
var _blueprint: Control = null
var _spec_rows: Dictionary = {}
var _checklist_box: VBoxContainer = null
var _tip_lbl: Label = null
var _controls_overlay: ControlsSettingsOverlay = null
var _dyno_overlay: DynoLabOverlay = null
var _picker_panel: PanelContainer = null
var _picker_title: Label = null
var _picker_list: VBoxContainer = null
var _picker_mode: String = ""

const SHOWCASE_MISSIONS: Array[Array] = [
	["baslangic", "Serbest Test Dalışı", "Tüm haritada serbest sürüş ve kontrol alıştırması"],
	["baslangic", "Slalom Halkaları (Görev 1)", "8 halkalık hassas manevra parkuru"],
	["baslangic", "Boru Hattı & Vana (Görev 2)", "Kaçak kontrolü ve acil vana kapatma"],
	["baslangic", "Kara Kutu Kurtarma (Görev 3)", "Newton kıskaç ile sepete numune taşıma"],
	["baslangic", "Akıntıda Sabit Kalma (Görev 4)", "DVL-A50 ile 0.70 m/s akıntıda konum tutma"],
	["baslangic", "Acil TMS Dönüşü (Görev 5)", "Arızalı M1 motorla üsse dönüş"],
	["baslangic", "Ticari Denetim (Görev 6)", "10 cm lazerli fotoğraf sertifikasyonu"],
	["baslangic", "Ağır Kurtarma (Görev 7)", "Kaldırma balonu ile dizel motor yükseltme"],
]


func _ready() -> void:
	_silence_underwater_audio()
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		_cfg = (gs.call("ensure_config") as ROVConfig).duplicate_config()
	else:
		_cfg = ROVConfig.create_bluerov2_standard()

	_setup_underwater_stage()
	_build_showcase_rov()
	_build_ui()
	_refresh_status_and_cards()
	_start_mavlink_if_needed()


func _silence_underwater_audio() -> void:
	var aud: Node = get_node_or_null("/root/ROVAudio")
	if aud != null and aud.has_method("silence_underwater_loops"):
		aud.call("silence_underwater_loops")
	var tree: SceneTree = get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("rov_audio"):
			if n != aud and n != null and n.has_method("silence_underwater_loops"):
				n.call("silence_underwater_loops")


func _setup_underwater_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.024, 0.085, 0.145)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.08, 0.24, 0.36)
	env.ambient_light_energy = 1.15
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.18
	env.fog_enabled = true
	env.fog_light_color = Color(0.032, 0.115, 0.195)
	env.fog_density = 0.032
	env.fog_depth_begin = 2.0
	env.fog_depth_end = 28.0
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.028
	env.volumetric_fog_albedo = Color(0.18, 0.48, 0.68)
	env.volumetric_fog_length = 22.0
	_world_env = WorldEnvironment.new()
	_world_env.name = "MenuWorldEnvironment"
	_world_env.environment = env
	add_child(_world_env)

	# Overhead ocean sunlight shafts
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62.0, -24.0, 0.0)
	sun.light_color = Color(0.45, 0.78, 0.96)
	sun.light_energy = 1.65
	sun.light_volumetric_fog_energy = 2.2
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-22.0, 145.0, 0.0)
	rim.light_color = Color(0.22, 0.62, 0.85)
	rim.light_energy = 0.75
	add_child(rim)

	# Atmospheric seabed stage (uses real env_baslangic.glb framed behind showcase camera!)
	var stage_res: Dictionary = EnvironmentAssetLoader.load_site_glb("baslangic")
	if bool(stage_res.get("ok", false)):
		var env_root := stage_res["node"] as Node3D
		if env_root != null:
			# Frame the sunken wreck / jacket rig silhouette cleanly, hiding distracting slalom rings
			_hide_slalom_rings(env_root)
			env_root.position = Vector3(1.2, 12.6, 25.0)
			env_root.rotation_degrees = Vector3(0.0, 8.0, 0.0)
			add_child(env_root)

	# Subtle front underwater fill light so KOBRA-6 red fairings & dome pop cleanly
	var hero_fill := OmniLight3D.new()
	hero_fill.position = Vector3(0.85, -0.55, 1.35)
	hero_fill.light_color = Color(0.76, 0.90, 1.0)
	hero_fill.light_energy = 2.4
	hero_fill.omni_range = 8.0
	add_child(hero_fill)

	# Seabed safety ground & dramatic volcanic hydrothermal vent chimneys beneath showcase ROV
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(56.0, 56.0)
	floor_mi.mesh = pm
	floor_mi.position = Vector3(0.0, -3.4, -4.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.032, 0.088, 0.132)
	fmat.roughness = 0.96
	floor_mi.material_override = fmat
	add_child(floor_mi)

	_build_showcase_vents_and_godrays()

	# Ambient rising bubble particles
	var bubbles := GPUParticles3D.new()
	bubbles.position = Vector3(-0.6, -2.9, -2.5)
	bubbles.amount = 64
	bubbles.lifetime = 4.6
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(5.5, 0.25, 3.8)
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 10.0
	pmat.initial_velocity_min = 0.45
	pmat.initial_velocity_max = 1.05
	pmat.gravity = Vector3(0.0, 0.12, 0.0)
	pmat.scale_min = 0.4
	pmat.scale_max = 1.2
	bubbles.process_material = pmat
	var sm := SphereMesh.new()
	sm.radius = 0.022
	sm.height = 0.044
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.68, 0.90, 1.0, 0.45)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = bmat
	bubbles.draw_pass_1 = sm
	add_child(bubbles)

	# Showcase camera
	_cam = Camera3D.new()
	_cam.fov = 44.0
	_cam.near = 0.05
	_cam.far = 120.0
	_cam.position = _cam_base_pos
	_cam.current = true
	add_child(_cam)
	_cam.look_at(_hover_base_pos + Vector3(-0.08, -0.02, 0.0), Vector3.UP)


func _build_showcase_vents_and_godrays() -> void:
	# 1) Organic faceted seabed basalt rock formations & recessed hydrothermal fissures
	var basalt_dark := StandardMaterial3D.new()
	basalt_dark.albedo_color = Color(0.032, 0.068, 0.095)
	basalt_dark.roughness = 0.96
	var basalt_mid := StandardMaterial3D.new()
	basalt_mid.albedo_color = Color(0.048, 0.096, 0.128)
	basalt_mid.roughness = 0.92
	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(0.95, 0.34, 0.10)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.38, 0.10)
	ember_mat.emission_energy_multiplier = 1.65

	# Sculpt natural low seabed ridges & boulder clusters framing the lower floor
	var rock_clusters := [
		[Vector3(-3.2, -3.35, -3.6), Vector3(2.2, 0.95, 1.8), Vector3(8.0, 24.0, -12.0), true],
		[Vector3(-1.8, -3.42, -2.5), Vector3(1.15, 0.62, 0.95), Vector3(-6.0, 48.0, 10.0), false],
		[Vector3(-0.35, -3.45, -4.4), Vector3(1.85, 0.85, 1.55), Vector3(12.0, -32.0, 6.0), true],
		[Vector3(1.55, -3.38, -3.5), Vector3(1.60, 0.78, 1.35), Vector3(-10.0, 18.0, -8.0), false],
		[Vector3(3.1, -3.30, -4.8), Vector3(2.4, 1.15, 1.9), Vector3(5.0, -42.0, 14.0), true],
		[Vector3(0.45, -3.48, -2.3), Vector3(0.92, 0.42, 0.84), Vector3(14.0, 65.0, -5.0), false],
	]
	for rc in rock_clusters:
		var rock := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 1.65
		sm.radial_segments = 7
		sm.rings = 4
		rock.mesh = sm
		rock.position = rc[0] as Vector3
		rock.scale = rc[1] as Vector3
		rock.rotation_degrees = rc[2] as Vector3
		rock.material_override = basalt_dark if bool(rc[3]) else basalt_mid
		add_child(rock)

	# 2 subtle deep-sea hydrothermal vent cracks tucked into the lower seabed rocks
	for vp in [Vector3(-1.65, -3.05, -2.65), Vector3(1.42, -2.98, -3.55)]:
		var fissure := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.14
		fm.height = 0.08
		fm.radial_segments = 8
		fm.rings = 3
		fissure.mesh = fm
		fissure.position = vp
		fissure.scale = Vector3(1.3, 0.45, 0.85)
		fissure.material_override = ember_mat
		add_child(fissure)

		var vl := OmniLight3D.new()
		vl.position = vp + Vector3(0.0, 0.18, 0.0)
		vl.light_color = Color(1.0, 0.44, 0.16)
		vl.light_energy = 0.75
		vl.omni_range = 2.6
		add_child(vl)

		var plume := GPUParticles3D.new()
		plume.position = vp + Vector3(0.0, 0.06, 0.0)
		plume.amount = 22
		plume.lifetime = 4.2
		var pm_p := ParticleProcessMaterial.new()
		pm_p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm_p.emission_sphere_radius = 0.12
		pm_p.direction = Vector3(0.08, 1.0, 0.0)
		pm_p.spread = 16.0
		pm_p.initial_velocity_min = 0.24
		pm_p.initial_velocity_max = 0.56
		pm_p.gravity = Vector3(0.0, 0.05, 0.0)
		pm_p.scale_min = 0.6
		pm_p.scale_max = 1.9
		plume.process_material = pm_p
		var sm_p := SphereMesh.new()
		sm_p.radius = 0.048
		sm_p.height = 0.096
		var sm_mat := StandardMaterial3D.new()
		sm_mat.albedo_color = Color(0.24, 0.48, 0.62, 0.18)
		sm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm_p.material = sm_mat
		plume.draw_pass_1 = sm_p
		add_child(plume)

	# 2) Subtle silky diagonal ocean sunbeams slicing high behind the showcase ROV
	var shaft_mesh: ArrayMesh = ProceduralMeshes.build_volumetric_cone(0.38, 1.95, 12.5, 16)
	var shaft_mat: Material = PBRMaterials.get_volumetric_beam_mat(Color(0.32, 0.78, 0.98, 1.0), 0.042, 0.42)
	for sh_spec in [
		[Vector3(-1.4, 5.4, -6.4), Vector3(-76.0, 12.0, -22.0)],
		[Vector3(1.6, 5.6, -7.2), Vector3(-74.0, 10.0, -20.0)],
	]:
		var beam := MeshInstance3D.new()
		beam.mesh = shaft_mesh
		beam.position = sh_spec[0] as Vector3
		beam.rotation_degrees = sh_spec[1] as Vector3
		beam.material_override = shaft_mat
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(beam)


func _hide_slalom_rings(node: Node) -> void:
	var nm: String = String(node.name)
	if nm.begins_with("SlalomRing") or nm.begins_with("Pool_Hoop") or nm.contains("Hoop"):
		if node is Node3D:
			(node as Node3D).visible = false
		return
	for ch in node.get_children():
		_hide_slalom_rings(ch)


func _build_showcase_rov() -> void:
	if _rov_pivot != null and is_instance_valid(_rov_pivot):
		_rov_pivot.queue_free()
	_rov_pivot = Node3D.new()
	_rov_pivot.name = "ShowcaseROVPivot"
	_rov_pivot.position = _hover_base_pos
	# Face front dome (-Z local) toward lower-left viewer camera (+Z world) for hero 3/4 view!
	_rov_pivot.rotation_degrees = Vector3(6.0, 146.0, -3.0)
	add_child(_rov_pivot)

	var aabb := AABB(Vector3(-0.22, -0.14, -0.26), Vector3(0.44, 0.28, 0.52))
	if _cfg != null and not _cfg.cad_file_path.is_empty() and FileAccess.file_exists(_cfg.cad_file_path):
		var cres: Dictionary = CADImporter.load_cad_file(
			_cfg.cad_file_path, _cfg.unit_scale, _cfg.z_up_to_y_up, _cfg.auto_center, _cfg.hull_color, _cfg.cad_bow_axis, _cfg.cad_up_axis
		)
		if bool(cres.get("ok", false)):
			var raw_parts: Array[Dictionary] = []
			for rp in cres.get("parts", []):
				if rp is Dictionary:
					raw_parts.append(rp as Dictionary)
			CADOptimizer.apply_visibility_policy(raw_parts, _cfg.cad_optimization)
			var active_cl: Array[Dictionary] = _cfg.thruster_clusters
			if active_cl.is_empty():
				for cl in cres.get("thruster_clusters", []):
					if cl is Dictionary:
						active_cl.append(cl as Dictionary)
			var active_enc: Array[Dictionary] = _cfg.cad_enclosures
			if active_enc.is_empty():
				for enc in cres.get("detected_enclosures", []):
					if enc is Dictionary:
						active_enc.append(enc as Dictionary)
			var trans_tube: bool = bool(_cfg.cad_optimization.get("transparent_acrylic_tube", false))
			var pbr_opts: Dictionary = CADOptimizer.build_pbr_options(_cfg, raw_parts.size(), active_cl, active_enc)
			var batched: Dictionary = CADOptimizer.build_batched_hull_and_propellers(
				raw_parts, active_cl, trans_tube, _cfg.hull_color, pbr_opts
			)
			var cad_root := Node3D.new()
			cad_root.name = "ShowcaseCADRoot"
			var mi := MeshInstance3D.new()
			var bm: ArrayMesh = batched["hull_mesh"] as ArrayMesh
			mi.mesh = bm if bm.get_surface_count() > 0 else (cres.get("mesh") as Mesh)
			cad_root.add_child(mi)
			if bool(pbr_opts.get("replace_enclosure_with_glb", false)) and not active_enc.is_empty():
				CADOptimizer.spawn_glb_enclosures(cad_root, active_enc, true)
			if bool(pbr_opts.get("replace_thrusters_with_glb", false)):
				for td in _cfg.thrusters:
					var mdl_s: String = str(td.get("model", td.get("brand", "T200")))
					var diam_t: float = CADOptimizer.estimate_thruster_target_diameter(td, active_cl) if bool(td.get("from_cad_cluster", false)) else -1.0
					var gres: Dictionary = ROVAssetLoader.build_standalone_thruster(mdl_s, diam_t)
					if bool(gres.get("ok", false)) and gres.get("pod") is Node3D:
						var gp: Node3D = gres["pod"] as Node3D
						var pa_t: Array = td.get("position", [0.0, 0.0, 0.0])
						var ra_t: Array = td.get("rotation_deg", [0.0, 0.0, 0.0])
						gp.position = Vector3(float(pa_t[0]), float(pa_t[1]), float(pa_t[2]))
						gp.rotation_degrees = Vector3(float(ra_t[0]), float(ra_t[1]), float(ra_t[2]))
						cad_root.add_child(gp)
			else:
				var prop_m: Dictionary = batched.get("propeller_meshes", {}) as Dictionary
				for pk in prop_m.keys():
					var pinfo: Dictionary = prop_m[pk] as Dictionary
					var pmi := MeshInstance3D.new()
					pmi.mesh = pinfo["mesh"] as ArrayMesh
					pmi.position = pinfo["pivot"] as Vector3
					cad_root.add_child(pmi)
			BlueROV2Model.build_cad_modular_overlays(cad_root, _cfg)
			_rov_model = cad_root
			var ca: Variant = cres.get("aabb", aabb)
			if ca is AABB:
				aabb = ca as AABB
	else:
		var bres: Dictionary = BlueROV2Model.build_vehicle(_cfg if _cfg != null else ROVConfig.create_bluerov2_standard())
		if bres.has("node") and bres["node"] is Node3D:
			_rov_model = bres["node"] as Node3D
			var ba: Variant = bres.get("aabb", aabb)
			if ba is AABB:
				aabb = ba as AABB

	if _rov_model != null:
		# Scale gently so hero ROV always commands ~36% of screen width cleanly
		var max_d: float = maxf(0.25, aabb.size.length())
		var target_scale: float = clampf(1.38 / max_d, 0.25, 2.4)
		_rov_model.scale = Vector3.ONE * target_scale
		_rov_pivot.add_child(_rov_model)

	# Dual dramatic volumetric headlamp beams illuminating the dark water
	var cone_mesh: ArrayMesh = ProceduralMeshes.build_volumetric_cone(0.025, 1.65, 5.8, 22)
	for side_x in [-0.22, 0.22]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(side_x, 0.08, -0.34)
		sl.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
		sl.light_color = Color(0.88, 0.97, 1.0)
		sl.light_energy = 9.0
		sl.spot_range = 18.0
		sl.spot_angle = 40.0
		sl.light_volumetric_fog_energy = 3.8
		_rov_pivot.add_child(sl)
		var cone := MeshInstance3D.new()
		cone.mesh = cone_mesh
		cone.material_override = PBRMaterials.get_volumetric_beam_mat(Color(0.76, 0.95, 1.0, 1.0), 0.22, 0.72)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sl.add_child(cone)

	# Subtle dark neutral trailing tether curving upward toward the surface
	_tether_mesh = MeshInstance3D.new()
	var im := ImmediateMesh.new()
	_tether_mesh.mesh = im
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.09, 0.14, 0.18)
	tmat.roughness = 0.55
	_tether_mesh.material_override = tmat
	add_child(_tether_mesh)
	_redraw_showcase_tether()


func _redraw_showcase_tether() -> void:
	if _tether_mesh == null or _rov_pivot == null:
		return
	var im := _tether_mesh.mesh as ImmediateMesh
	if im == null:
		return
	im.clear_surfaces()
	if _cfg != null and not _cfg.tether_enabled:
		return
	var start_p: Vector3 = _rov_pivot.global_position + (_rov_pivot.global_transform.basis * Vector3(0.0, 0.16, 0.30))
	var ctrl1: Vector3 = start_p + Vector3(0.45, 0.55, 0.25)
	var ctrl2: Vector3 = start_p + Vector3(1.15, 2.25, -0.35)
	var end_p: Vector3 = start_p + Vector3(1.70, 5.20, -0.90)
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var steps: int = 28
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var u: float = 1.0 - t
		var p: Vector3 = u*u*u * start_p + 3.0*u*u*t * ctrl1 + 3.0*u*t*t * ctrl2 + t*t*t * end_p
		im.surface_add_vertex(p)
	im.surface_end()


func _process(delta: float) -> void:
	_sim_t += delta
	if _rov_pivot != null:
		_rov_pivot.position = _hover_base_pos + Vector3(sin(_sim_t * 0.45) * 0.04, sin(_sim_t * 0.90) * 0.065, cos(_sim_t * 0.35) * 0.03)
		_rov_pivot.rotation_degrees = Vector3(6.0 + sin(_sim_t * 0.72) * 1.6, 146.0 + sin(_sim_t * 0.28) * 5.0, -3.0 + cos(_sim_t * 0.55) * 1.2)
		_redraw_showcase_tether()
	if _cam != null:
		_cam.position = _cam_base_pos + Vector3(sin(_sim_t * 0.22) * 0.09, cos(_sim_t * 0.18) * 0.04, 0.0)
		_cam.look_at(_hover_base_pos + Vector3(-0.18, -0.02, 0.0), Vector3.UP)
	# Keep MAVLink bridge alive in menu without arming
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if mav != null and bool(mav.get("enabled")):
		mav.call("step_bridge", delta, null, {})


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_F9 and _controls_overlay != null:
				if _controls_overlay.visible: _controls_overlay.close_overlay()
				else: _controls_overlay.open_overlay()
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_F10:
				_open_cad_workshop()
				get_viewport().set_input_as_handled()
			elif kev.keycode == KEY_ESCAPE:
				if _picker_panel != null and _picker_panel.visible:
					_picker_panel.visible = false
					get_viewport().set_input_as_handled()
				elif _controls_overlay != null and _controls_overlay.visible:
					_controls_overlay.close_overlay()
					get_viewport().set_input_as_handled()
				elif _dyno_overlay != null and _dyno_overlay.visible:
					_dyno_overlay.close_overlay()
					get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = CockpitTheme.get_theme()
	_ui_layer.add_child(root)

	# Soft directional vignette so text always stays ultra-legible over bright water beams
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_bar.offset_left = -640.0; top_bar.offset_top = 16.0; top_bar.offset_right = -20.0; top_bar.offset_bottom = 54.0
	CockpitTheme.style_ocean_glass(top_bar, "deep", 8)
	root.add_child(top_bar)

	var th := HBoxContainer.new()
	th.alignment = BoxContainer.ALIGNMENT_CENTER
	th.add_theme_constant_override("separation", 14)
	top_bar.add_child(th)

	_mav_dot = ColorRect.new()
	_mav_dot.custom_minimum_size = Vector2(8, 8)
	_mav_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mav_dot.color = CockpitTheme.OCEAN_EMERALD
	th.add_child(_mav_dot)

	_mav_lbl = Label.new()
	_mav_lbl.add_theme_font_size_override("font_size", 11)
	_mav_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	th.add_child(_mav_lbl)

	var sep1 := ColorRect.new(); sep1.custom_minimum_size = Vector2(1, 16); sep1.color = Color(0.28, 0.50, 0.65, 0.55); th.add_child(sep1)

	_site_top_lbl = Label.new()
	_site_top_lbl.add_theme_font_size_override("font_size", 11)
	_site_top_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	th.add_child(_site_top_lbl)

	var sep2 := ColorRect.new(); sep2.custom_minimum_size = Vector2(1, 16); sep2.color = Color(0.28, 0.50, 0.65, 0.55); th.add_child(sep2)

	_health_top_lbl = Label.new()
	_health_top_lbl.add_theme_font_size_override("font_size", 11)
	_health_top_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_EMERALD)
	th.add_child(_health_top_lbl)

	# Left Brand Logo & Vertical Navigation Stack
	var left_col := VBoxContainer.new()
	left_col.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left_col.offset_left = 42.0; left_col.offset_top = 48.0; left_col.offset_right = 336.0; left_col.offset_bottom = 700.0
	left_col.add_theme_constant_override("separation", 10)
	root.add_child(left_col)

	var logo_lbl := Label.new()
	logo_lbl.text = "ROVLab"
	logo_lbl.add_theme_font_size_override("font_size", 58)
	logo_lbl.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0, 1.0))
	logo_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.14, 0.24, 0.85))
	logo_lbl.add_theme_constant_override("shadow_offset_y", 4)
	logo_lbl.add_theme_constant_override("shadow_offset_x", 2)
	left_col.add_child(logo_lbl)

	var logo_rule := ColorRect.new()
	logo_rule.custom_minimum_size = Vector2(210, 2)
	logo_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	logo_rule.color = CockpitTheme.OCEAN_CYAN
	left_col.add_child(logo_rule)

	var sub_lbl := Label.new()
	sub_lbl.text = "SUALTI SİMÜLATÖRÜ  •  ARDUSUB & MAVLINK v2"
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	left_col.add_child(sub_lbl)

	var badge_row := HBoxContainer.new()
	left_col.add_child(badge_row)
	var badge_p := PanelContainer.new()
	badge_p.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.07, 0.30, 0.22, 0.92), CockpitTheme.OCEAN_EMERALD, 1, 4, 5))
	var badge_l := Label.new()
	badge_l.text = "v2.0 HAZIR"
	badge_l.add_theme_font_size_override("font_size", 10)
	badge_l.add_theme_color_override("font_color", Color(0.90, 1.0, 0.96))
	badge_p.add_child(badge_l)
	badge_row.add_child(badge_p)

	var spacer := Control.new(); spacer.custom_minimum_size = Vector2(0, 18); left_col.add_child(spacer)

	var btn_play := _make_menu_btn("DALIŞA BAŞLA", "play", "gold", 52, 17)
	btn_play.pressed.connect(_on_launch_dive)
	left_col.add_child(btn_play)

	var btn_missions := _make_menu_btn("GÖREVLER", "mission", "ghost", 42, 13)
	btn_missions.pressed.connect(func(): _open_picker("missions"))
	left_col.add_child(btn_missions)

	var btn_ws := _make_menu_btn("ROV ATÖLYESİ", "workshop", "ghost", 42, 13)
	btn_ws.pressed.connect(_open_workshop)
	left_col.add_child(btn_ws)

	var btn_veh := _make_menu_btn("ARAÇ SEÇ / HANGAR", "hull", "ghost", 42, 13)
	btn_veh.pressed.connect(func(): _open_picker("vehicles"))
	left_col.add_child(btn_veh)

	var btn_site := _make_menu_btn("BÖLGE & ORTAM", "globe", "ghost", 42, 13)
	btn_site.pressed.connect(func(): _open_picker("sites"))
	left_col.add_child(btn_site)

	var btn_cad := _make_menu_btn("DYNO & CAD (F10)", "cad", "ghost", 42, 13)
	btn_cad.pressed.connect(_open_cad_workshop)
	left_col.add_child(btn_cad)

	var btn_set := _make_menu_btn("AYARLAR & KONTROLLER", "settings", "ghost", 42, 13)
	btn_set.pressed.connect(func():
		if _controls_overlay != null:
			_controls_overlay.open_overlay()
	)
	left_col.add_child(btn_set)

	var btn_quit := _make_menu_btn("ÇIKIŞ", "quit", "danger", 40, 13)
	btn_quit.pressed.connect(func(): get_tree().quit())
	left_col.add_child(btn_quit)

	# Right Floating Active ROV Summary Card
	var right_p := PanelContainer.new()
	right_p.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	right_p.offset_left = -318.0; right_p.offset_top = -225.0; right_p.offset_right = -24.0; right_p.offset_bottom = 175.0
	CockpitTheme.style_ocean_glass(right_p, "ice", 12)
	CockpitTheme.attach_corner_frame(right_p, Color(0.34, 0.84, 0.97, 0.78), 11.0, 1.8)
	root.add_child(right_p)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right_p.add_child(rv)

	_rov_card_title = Label.new()
	_rov_card_title.add_theme_font_size_override("font_size", 12)
	_rov_card_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	rv.add_child(_rov_card_title)
	var r_rule := ColorRect.new(); r_rule.custom_minimum_size = Vector2(0, 1); r_rule.color = Color(0.28, 0.62, 0.80, 0.60); rv.add_child(r_rule)

	_blueprint = BlueprintPreviewScript.new()
	_blueprint.custom_minimum_size = Vector2(260, 146)
	rv.add_child(_blueprint)

	var spec_keys := [
		["depth", "Ezilme Derinliği"],
		["buoy", "Net Yüzdürme"],
		["thrust", "İtici Güç"],
		["tool", "Ön Donanım"],
		["tether", "Kablo Modu"],
	]
	for sk in spec_keys:
		var hb := HBoxContainer.new()
		rv.add_child(hb)
		var lk := Label.new(); lk.text = str(sk[1]); lk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lk.add_theme_font_size_override("font_size", 12); lk.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
		hb.add_child(lk)
		var lv := Label.new(); lv.text = "-"; lv.add_theme_font_size_override("font_size", 12)
		lv.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
		hb.add_child(lv)
		_spec_rows[str(sk[0])] = lv

	var btn_cust := _make_menu_btn("ATÖLYE & ÖZELLEŞTİR", "workshop", "gold", 38, 12)
	btn_cust.pressed.connect(_open_workshop)
	rv.add_child(btn_cust)

	# Bottom-right Compact Mission & Readiness Checklist Card
	var chk_p := PanelContainer.new()
	chk_p.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	chk_p.offset_left = -318.0; chk_p.offset_top = -132.0; chk_p.offset_right = -24.0; chk_p.offset_bottom = -20.0
	CockpitTheme.style_ocean_glass(chk_p, "deep", 10)
	CockpitTheme.attach_corner_frame(chk_p, Color(0.34, 0.84, 0.97, 0.62), 9.0, 1.5)
	root.add_child(chk_p)

	_checklist_box = VBoxContainer.new()
	_checklist_box.add_theme_constant_override("separation", 5)
	chk_p.add_child(_checklist_box)

	# Bottom-center Simulation Tip Pill Strip
	var tip_p := PanelContainer.new()
	tip_p.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	tip_p.offset_left = 360.0; tip_p.offset_top = -48.0; tip_p.offset_right = -346.0; tip_p.offset_bottom = -16.0
	CockpitTheme.style_ocean_glass(tip_p, "deep", 6)
	root.add_child(tip_p)

	_tip_lbl = Label.new()
	_tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip_lbl.clip_text = true
	_tip_lbl.add_theme_font_size_override("font_size", 11)
	_tip_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)
	tip_p.add_child(_tip_lbl)

	# Compact Picker Drawer (for Missions / Sites & Environment)
	_picker_panel = PanelContainer.new()
	_picker_panel.visible = false
	_picker_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_picker_panel.offset_left = 356.0; _picker_panel.offset_top = -210.0; _picker_panel.offset_right = 760.0; _picker_panel.offset_bottom = 240.0
	CockpitTheme.style_ocean_glass(_picker_panel, "gold", 12)
	CockpitTheme.attach_corner_frame(_picker_panel, CockpitTheme.OCEAN_GOLD_BRIGHT, 11.0, 1.8)
	root.add_child(_picker_panel)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	_picker_panel.add_child(pv)

	var ph := HBoxContainer.new()
	pv.add_child(ph)
	_picker_title = Label.new()
	_picker_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_title.add_theme_font_size_override("font_size", 13)
	_picker_title.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
	ph.add_child(_picker_title)
	var pclose := Button.new(); pclose.text = "✕"
	CockpitTheme.style_ocean_button(pclose, "ghost")
	pclose.pressed.connect(func(): _picker_panel.visible = false)
	ph.add_child(pclose)

	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pv.add_child(pscroll)
	_picker_list = VBoxContainer.new()
	_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_list.add_theme_constant_override("separation", 6)
	pscroll.add_child(_picker_list)

	_controls_overlay = ControlsSettingsOverlay.new()
	_controls_overlay.name = "MenuControlsOverlay"
	add_child(_controls_overlay)
	var ic: Node = get_node_or_null("/root/InputController")
	if ic != null:
		_controls_overlay.setup(ic)

	_dyno_overlay = DynoLabOverlay.new()
	_dyno_overlay.name = "MenuDynoOverlay"
	add_child(_dyno_overlay)

	CockpitTheme.disable_focus_tree(root)


func _make_menu_btn(text_s: String, icon_key: String, variant: String, min_h: int, f_sz: int) -> Button:
	var b := Button.new()
	b.text = "  " + text_s
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_size_override("font_size", f_sz)
	var tint: Color = CockpitTheme.OCEAN_GOLD_BRIGHT if variant == "gold" else CockpitTheme.OCEAN_CYAN
	if variant == "danger":
		tint = Color(0.98, 0.56, 0.56)
	b.icon = CockpitTheme.make_icon_texture(icon_key, tint)
	CockpitTheme.style_ocean_button(b, variant)
	return b


func _open_picker(mode: String) -> void:
	if _picker_panel == null or _picker_list == null:
		return
	if _picker_panel.visible and _picker_mode == mode:
		_picker_panel.visible = false
		return
	_picker_mode = mode
	for ch in _picker_list.get_children():
		ch.queue_free()
	var gs: Node = get_node_or_null("/root/GameSession")
	if mode == "vehicles":
		_picker_title.text = "ARAÇ SEÇİMİ // HAZIR & KAYITLI ÖZEL ARAÇLAR"
		var is_custom_cur: bool = _cfg != null and (not _cfg.cad_file_path.is_empty() or not _cfg.custom_design_path.is_empty())
		var stock_list := [
			["bluerov2_std", "KOBRA-6 TAKTİK (6× T200)", "Dengeli 6-DoF vektörel keşif & müdahale ROV"],
			["bluerov2_heavy", "ANAKONDA-8 AĞIR İŞ (8× T200)", "Tam 6-DoF Pitch/Roll & yüksek yük kapasitesi"],
			["torpedo_hybrid", "ENGİN-X TORPİDO HİBRİT (6×)", "Düşük dirençli yüksek sürat uzun menzil gövde"],
			["goliath_catamaran", "GOLYAT-8 ÇİFT GÖVDE (8× T500)", "Endüstriyel 300 m ağır iş sınıfı & 16 kgf iticiler"],
			["micro_observer", "MANTİS-4 MİKRO KÜRE (4× M100)", "Dar alanlara giren kompakt gözlem aracı"],
		]
		CockpitTheme.make_ocean_section_header(_picker_list, "HAZIR ARAÇLAR (5)")
		for sv in stock_list:
			var vid: String = str(sv[0])
			var vb := Button.new()
			vb.text = "%s\n%s" % [str(sv[1]), str(sv[2])]
			vb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			vb.custom_minimum_size = Vector2(0, 46)
			var is_sel_s: bool = (not is_custom_cur) and _cfg != null and _cfg.variant_id == vid
			CockpitTheme.style_ocean_button(vb, "card_selected" if is_sel_s else "card_idle")
			vb.pressed.connect(func():
				_cfg = ROVConfig.create_by_variant(vid)
				if gs != null:
					gs.call("set_active_config", _cfg)
					gs.call("remember_builtin_variant", vid)
				_build_showcase_rov()
				_refresh_status_and_cards()
				_picker_panel.visible = false
			)
			_picker_list.add_child(vb)

		var customs: Array[Dictionary] = ROVConfig.discover_garage_designs()
		if not customs.is_empty():
			CockpitTheme.make_ocean_section_header(_picker_list, "★ KAYITLI ÖZEL ARAÇLARIM (%d)" % customs.size())
			for cd in customs:
				var dpath: String = str(cd["path"])
				var dname: String = str(cd["design_name"])
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 5)
				var cb := Button.new()
				var cad_t: String = " [CAD]" if bool(cd.get("has_cad", false)) else ""
				cb.text = "★ %s%s\n%d Motor  •  %.1f kg" % [dname, cad_t, int(cd.get("thruster_count", 0)), float(cd.get("dry_mass_kg", 0.0))]
				cb.alignment = HORIZONTAL_ALIGNMENT_LEFT
				cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cb.custom_minimum_size = Vector2(0, 46)
				var is_sel_c: bool = is_custom_cur and _cfg != null and (_cfg.custom_design_path == dpath or (_cfg.custom_design_path.is_empty() and _cfg.design_name == dname))
				CockpitTheme.style_ocean_button(cb, "card_selected" if is_sel_c else "card_idle")
				cb.pressed.connect(func():
					var loaded: ROVConfig = ROVConfig.load_from_file(dpath)
					if loaded != null:
						loaded.custom_design_path = dpath
						_cfg = loaded
						if gs != null:
							gs.call("set_active_config", _cfg)
							gs.call("remember_custom_design", dpath, true)
						_build_showcase_rov()
						_refresh_status_and_cards()
					_picker_panel.visible = false
				)
				row.add_child(cb)
				if bool(cd.get("deletable", false)):
					var db := Button.new()
					db.text = "🗑"
					db.custom_minimum_size = Vector2(36, 46)
					db.tooltip_text = "Kayıtlı özel aracı sil"
					CockpitTheme.style_ocean_button(db, "danger")
					db.pressed.connect(func():
						if ROVConfig.delete_garage_design(dpath):
							if gs != null and str(gs.get("last_custom_design_path")) == dpath:
								gs.set("last_custom_design_path", "")
								gs.call("remember_builtin_variant", "bluerov2_std")
							_picker_panel.visible = false
							_open_picker("vehicles")
					)
					row.add_child(db)
				_picker_list.add_child(row)
	elif mode == "missions":
		_picker_title.text = "GÖREV SEÇİMİ (BAŞLANGIÇ BÖLGESİ)"
		for m in SHOWCASE_MISSIONS:
			var mb := Button.new()
			mb.text = "%s\n%s" % [str(m[1]), str(m[2])]
			mb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			mb.custom_minimum_size = Vector2(0, 48)
			CockpitTheme.style_ocean_button(mb, "card_idle")
			mb.pressed.connect(func():
				if gs != null:
					gs.call("set_selected_site", "baslangic", UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
				_picker_panel.visible = false
				_on_launch_dive()
			)
			_picker_list.add_child(mb)
	else:
		_picker_title.text = "DALIŞ BÖLGESİ & SU ÜSTÜ ARACI"
		var cur_sid: String = str(gs.get("selected_site_id")) if gs != null else "baslangic"
		for sm in UnderwaterWorld.DIVE_SITES:
			var sid: String = str(sm["id"])
			var d_map := {"baslangic": 42, "havuz": 6.5, "baraj_dalisi": 35, "abisal_cukur": 350, "acik_deniz_kemi": 48}
			var sb := Button.new()
			if UnderwaterWorld.is_usv_site(sid):
				var clen: float = float(gs.call("get_effective_tether_length_m", sid)) if (gs != null and gs.has_method("get_effective_tether_length_m")) else 50.0
				sb.text = "%s\n♾ Sonsuz Okyanus · 16–48 m · Kablo %.0f m · Tüm Su Üstü Araçları" % [str(sm["title"]), clen]
				sb.custom_minimum_size = Vector2(0, 48)
			else:
				sb.text = "%s  —  Maks. %.0f m  •  Kablo %.0f m" % [str(sm["title"]), float(d_map.get(sid, 42)), float(sm.get("max_tether_m", 120.0))]
				sb.custom_minimum_size = Vector2(0, 40)
			sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			CockpitTheme.style_ocean_button(sb, "card_selected" if sid == cur_sid else "card_idle")
			sb.pressed.connect(func():
				if gs != null:
					gs.call("set_selected_site", sid, int(sm.get("default_profile", 0)))
				_refresh_status_and_cards()
				if UnderwaterWorld.is_usv_site(sid):
					_picker_panel.visible = false
					_open_picker("sites")
				else:
					_picker_panel.visible = false
			)
			_picker_list.add_child(sb)
		if UnderwaterWorld.is_usv_site(cur_sid):
			CockpitTheme.make_ocean_section_header(_picker_list, "SU ÜSTÜ ARACI SEÇİMİ (YALNIZCA AÇIK DENİZ)")
			var cur_usv: String = str(gs.get("selected_usv_variant")) if gs != null else "kemi_utras"
			for uv in USVConfigScript.get_variant_list():
				var uvid: String = str(uv["id"])
				var ub := Button.new()
				ub.text = "%s\n%s" % [str(uv["display_name"]), str(uv.get("description_tr", ""))]
				ub.alignment = HORIZONTAL_ALIGNMENT_LEFT
				ub.custom_minimum_size = Vector2(0, 46)
				CockpitTheme.style_ocean_button(ub, "card_selected" if uvid == cur_usv else "card_idle")
				ub.pressed.connect(func():
					if gs != null and gs.has_method("set_usv_selection"):
						gs.call("set_usv_selection", uvid, "blue_robotics" if uvid == "blueboat" else "")
					_refresh_status_and_cards()
					_picker_panel.visible = false
				)
				_picker_list.add_child(ub)
	_picker_panel.visible = true
	CockpitTheme.disable_focus_tree(_picker_panel)


func _refresh_status_and_cards() -> void:
	if _cfg == null:
		return
	var gs: Node = get_node_or_null("/root/GameSession")
	var sid: String = str(gs.get("selected_site_id")) if gs != null else "baslangic"
	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(sid)
	var site_name: String = str(meta.get("short_name", "Başlangıç"))
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	var mav_on: bool = mav != null and bool(mav.get("enabled"))
	if _mav_lbl != null:
		_mav_lbl.text = "MAVLink / QGC: %s" % ("BAĞLI (UDP 14550)" if mav_on else "KAPALI")
	if _mav_dot != null:
		_mav_dot.color = CockpitTheme.OCEAN_EMERALD if mav_on else CockpitTheme.OCEAN_GOLD_BRIGHT
	if _site_top_lbl != null:
		_site_top_lbl.text = "AKTİF BÖLGE: %s" % site_name.to_upper()
	if _health_top_lbl != null:
		var has_dmg: bool = gs != null and bool(gs.call("has_damage_or_drain"))
		var bat_pct: float = float(gs.get("battery_percent")) if gs != null else 100.0
		_health_top_lbl.text = "PİL: %%%d  •  HASAR: %s" % [int(roundf(bat_pct)), "VAR" if has_dmg else "YOK"]
		_health_top_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT if has_dmg else CockpitTheme.OCEAN_EMERALD)

	if _rov_card_title != null:
		_rov_card_title.text = "AKTİF ROV: %s" % _cfg.design_name.to_upper()
	if _blueprint != null:
		_blueprint.update_for_config(_cfg)

	var h: Dictionary = _cfg.analyze_hydrostatics()
	var enc_lbl: String = "Alüminyum" if str(_cfg.enclosure.get("material", "")) == "aluminum" else "Akrilik"
	var tm: String = str(gs.get("tether_mode")) if gs != null else "realistic"
	var tm_lbl: String = "Kablosuz (AUV)" if tm == "off" else ("Basitleştirilmiş" if tm == "simplified" else "Gerçekçi v6")
	var site_len: float = float(gs.call("get_effective_tether_length_m", sid)) if (gs != null and gs.has_method("get_effective_tether_length_m")) else float(meta.get("max_tether_m", 185.0))
	var is_usv_map: bool = UnderwaterWorld.is_usv_site(sid)
	var usv_vid: String = str(gs.get("selected_usv_variant")) if gs != null else "kemi_utras"
	var usv_cfg = USVConfigScript.create_by_variant(usv_vid)
	if _spec_rows.has("depth"): (_spec_rows["depth"] as Label).text = "%.0f m (%s)" % [_cfg.crush_depth_m, enc_lbl]
	if _spec_rows.has("buoy"): (_spec_rows["buoy"] as Label).text = "%+.2f kgf" % float(h["net_buoyancy_kgf"])
	if _spec_rows.has("thrust"): (_spec_rows["thrust"] as Label).text = "%dx %s" % [_cfg.thrusters.size(), str(_cfg.thrusters[0].get("model", _cfg.thrusters[0].get("brand", "T200"))) if not _cfg.thrusters.is_empty() else "Yok"]
	if _spec_rows.has("tool"): (_spec_rows["tool"] as Label).text = ROVConfig.get_front_tool_display_name(_cfg.get_front_tool_id())
	if _spec_rows.has("tether"): (_spec_rows["tether"] as Label).text = ("%.0f m (%s)" % [site_len, tm_lbl]) if tm != "off" else tm_lbl

	# Checklist card (real readiness info!)
	if _checklist_box != null:
		for ch in _checklist_box.get_children():
			ch.queue_free()
		CockpitTheme.make_ocean_section_header(_checklist_box, "DALIŞ KONTROL LİSTESİ")
		_add_check_line("✔ Bölge: %s (%s)" % [site_name, "Hazır"], CockpitTheme.OCEAN_EMERALD)
		if is_usv_map:
			var carry_r: bool = bool(gs.get("usv_carry_rov")) if (gs != null and gs.get("usv_carry_rov") != null) else true
			var mode_s: String = "ROVlu Tandem" if carry_r else "Sadece Tekne (Hızlı)"
			_add_check_line("🚤 %s • %s • %.0f m" % [usv_cfg.short_name, mode_s, site_len], CockpitTheme.OCEAN_CYAN)
			_add_check_line("🏝 Liman, Adalar, Fener, Gemi, Batık & Duba Pisti", CockpitTheme.OCEAN_EMERALD)
		elif sid == "abisal_cukur" and _cfg.crush_depth_m < 300.0:
			_add_check_line("⚠ Abisal için 300 m Alüminyum hazne önerilir", CockpitTheme.OCEAN_GOLD_BRIGHT)
		elif not _cfg.has_lasers():
			_add_check_line("⚠ Görev 6 için 10 cm lazer önerilir", CockpitTheme.OCEAN_GOLD_BRIGHT)
		else:
			_add_check_line("✔ Lumen LED, Kamera & Lazer Hazır", CockpitTheme.OCEAN_EMERALD)
		if gs != null and bool(gs.call("has_damage_or_drain")):
			_add_check_line("⚠ Atölyede Tamir & Şarj önerilir", Color(0.98, 0.48, 0.48))
		else:
			_add_check_line("✔ Araç Bakım & Batarya %100", CockpitTheme.OCEAN_EMERALD)

	if _tip_lbl != null:
		if is_usv_map:
			_tip_lbl.text = "🚤 Açık Deniz (USV): %s ile rastgele şamandıralara seyir yapın  •  [F] ROV İndir  •  [B] Tekne ↔ ROV  •  Kablo %.0f m" % [usv_cfg.short_name, site_len]
			_tip_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
		elif sid == "abisal_cukur" and _cfg.crush_depth_m < 300.0:
			_tip_lbl.text = "⚠ Uyarı: Abisal Çukur (350 m) için Atölyede 'Hazne & Batarya' sekmesinden Alüminyum 300 m seçin"
			_tip_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_GOLD_BRIGHT)
		else:
			_tip_lbl.text = "İpucu: Dalış sırasında ekipman değişimi sadece Dock/Ana Kalkış platformunda yapılır  •  [H] Bakım & Şarj"
			_tip_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT_DIM)


func _add_check_line(text_s: String, col: Color) -> void:
	var l := Label.new()
	l.text = text_s
	l.clip_text = true
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", col)
	_checklist_box.add_child(l)


func _open_workshop() -> void:
	var sm: Node = get_node_or_null("/root/SceneManager")
	if sm != null:
		sm.call("go_to_workshop")


func _open_cad_workshop() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	var sm: Node = get_node_or_null("/root/SceneManager")
	if gs != null:
		gs.set_meta("open_workshop_on_enter", true)
		gs.call("set_active_config", _cfg)
		if sm != null:
			sm.call("go_to_dive", str(gs.get("selected_site_id")), int(gs.get("selected_env_profile")), _cfg)


func _on_launch_dive() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	var sm: Node = get_node_or_null("/root/SceneManager")
	if gs != null:
		gs.call("set_active_config", _cfg)
		if sm != null:
			sm.call("go_to_dive", str(gs.get("selected_site_id")), int(gs.get("selected_env_profile")), _cfg)


func _start_mavlink_if_needed() -> void:
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if mav != null:
		mav.set("is_in_workshop", true)
		if not bool(mav.get("enabled")):
			if not OS.get_cmdline_user_args().has("--mavlink-off"):
				mav.call("start_bridge", "127.0.0.1", 14550, 14555)
