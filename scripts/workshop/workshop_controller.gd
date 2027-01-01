class_name WorkshopController
extends CanvasLayer

## Tactical Black / Crimson Red / Phosphor Green 3D ROV Design & CAD Engineering Workshop:
##   - Parametric Modular Vehicle Builder (5 chassis archetypes + live L/W/H dimensions + livery presets)
##   - Runtime .STL / .OBJ / .GLB / .GLTF CAD import with exact tetrahedral Volume, CoB, Inertia & Drag Areas
##   - BOM Component Mass/Buoyancy Auto-Calculator + Auto Fossen Drag & Lamb Added-Mass Estimator
##   - Surface raycast click-to-place thrusters, cameras & lights (+ X-symmetry & T200/T500/M100 + CW/CCW spin)
##   - Direct 1-Click Virtual Tow-Tank Dyno Lab launch + Save/Load .rov.json + Dive Launch

signal dive_requested(config: ROVConfig)
signal dyno_requested(config: ROVConfig)
signal menu_requested()
signal config_changed(config: ROVConfig)
signal design_saved(path: String)
signal balance_tutorial_requested()

const SHOW_EXTERNAL_CAD_UI: bool = true
const ArduSubLayoutMatcherRef := preload("res://scripts/cad/ardusub_layout_matcher.gd")
const CADPBRPainterScript := preload("res://scripts/cad/cad_pbr_painter.gd")

enum PlaceTool {
	SELECT_ONLY = 0,
	PLACE_THRUSTER = 1,
	PLACE_CAMERA = 2,
	PLACE_LIGHT = 3,
	GRAB_CAD_THRUSTER = 4,
	PLACE_BALLAST = 5,
}

enum WorkshopTab {
	MECHANICS = 0,
	BALANCE = 1,
	SOFTWARE = 2,
}

var config: ROVConfig = null
var active_tool: int = PlaceTool.SELECT_ONLY
var selected_kind: String = "thruster"
var selected_idx: int = 0
var mirror_symmetry: bool = true

var stage_root: Node3D
var _stage_env_node: WorldEnvironment = null
var orbit_pivot: Node3D
var camera_3d: Camera3D
var _preview_root: Node3D
var _raycast_body: StaticBody3D
var _gizmo_root: Node3D
var _selected_visual_node: Node3D = null

var _gizmo_dragging: bool = false
var _gizmo_axis: Vector3 = Vector3.RIGHT
var _gizmo_start_pos: Vector3 = Vector3.ZERO
var _gizmo_start_t: float = 0.0

var _cam_yaw_deg: float = -38.0
var _cam_pitch_deg: float = -22.0
var _cam_dist: float = 1.08
var _cam_target: Vector3 = Vector3.ZERO
var _orbiting: bool = false
var _panning: bool = false
var _last_mouse: Vector2 = Vector2.ZERO

# UI Controls
var _root_ui: Control
var _viewport_area: Control
var _design_name_edit: LineEdit
var _chassis_opt: OptionButton
var _sample_cad_opt: OptionButton
var _cad_info_lbl: Label
var _scale_opt: OptionButton
var _bow_axis_opt: OptionButton
var _up_axis_opt: OptionButton
var _zup_chk: CheckBox
var _center_chk: CheckBox
var _hull_color_btn: ColorPickerButton
var _btn_reset_hull_col: Button = null
var _hull_pbr_row: HBoxContainer = null
var _hull_pbr_opt: OptionButton = null
var _cad_glb_swap_box: VBoxContainer = null
var _chk_swap_thrusters: CheckBox = null
var _chk_swap_enclosure: CheckBox = null
var _chk_cad_pbr: CheckBox = null
var _cad_encl_info_lbl: Label = null
var _dim_x: SpinBox
var _dim_y: SpinBox
var _dim_z: SpinBox
var _grip_chk: CheckBox

var _mass_spin: SpinBox
var _vol_spin: SpinBox
var _crush_spin: SpinBox
var _water_opt: OptionButton
var _cog_x: SpinBox
var _cog_y: SpinBox
var _cog_z: SpinBox
var _cob_x: SpinBox
var _cob_y: SpinBox
var _cob_z: SpinBox
var _report_rtl: RichTextLabel

var _tool_opt: OptionButton
var _sym_chk: CheckBox
var _comp_list: ItemList
var _pos_x: SpinBox
var _pos_y: SpinBox
var _pos_z: SpinBox
var _rot_x: SpinBox
var _rot_y: SpinBox
var _rot_z: SpinBox
var _motor_preset_opt: OptionButton
var _fwd_kgf: SpinBox
var _rev_kgf: SpinBox
var _max_amp: SpinBox
var _spin_opt: OptionButton
var _rev_chk: CheckBox
var _fail_chk: CheckBox
var _thruster_props_box: VBoxContainer

var _cad_dialog: FileDialog
var _save_dialog: FileDialog
var _load_dialog: FileDialog
var _parts_section: VBoxContainer
var _parts_rows_box: VBoxContainer
var _parts_status_lbl: Label
var _bom_warn_lbl: Label = null
var _last_cad_orient_basis: Basis = Basis.IDENTITY
var _orient_axes_root: Node3D = null
var _orient_hint_lbl: Label = null
var _pos_spin_bound: float = 1.5
var _cad_parts: Array[Dictionary] = []
var _cad_clusters: Array[Dictionary] = []
var _cad_hull_aabb: AABB = AABB(Vector3(-0.2, -0.12, -0.24), Vector3(0.4, 0.24, 0.48))
var _cad_opt_modal: CADOptimizationModal = null
var _opt_summary_btn: Button = null
var _ardusub_frame_opt: OptionButton = null
var _ardusub_match_lbl: Label = null
var _highlight_wireframe: MeshInstance3D = null
var _workshop_prop_nodes: Array[Node3D] = []
var _blow_test_idx: int = -1
var _blow_test_timer: float = 0.0
var _blow_test_jet: Node3D = null
var _virtual_stick_overlay_3d: Node3D = null
var _part_density_cache: Dictionary = {}
var _last_cad_path_loaded: String = ""
var _suppress_ui_events: bool = false
var _last_cad_volume_l: float = 11.45
var _last_cad_cob: Vector3 = Vector3(0.0, 0.05, 0.0)
var _last_cad_drag_areas: Vector3 = Vector3.ZERO
var _left_panel_ref: PanelContainer = null
var _right_panel_ref: PanelContainer = null
var _balance_tab: BalanceStudioTab = null
var _software_tab: ArduSubSoftwareTab = null
var _tab_btn_mech: Button = null
var _tab_btn_bal: Button = null
var _tab_btn_sw: Button = null
var _active_tab_idx: int = 0
var _pending_ballast_mass_kg: float = 0.200
var _pending_ballast_mat: String = "lead"
var _pool_test_active: bool = false
var _pool_test_timer: float = 0.0
var _pool_stage: Node3D = null
var _pool_badge_lbl: Label = null
var _pool_vel: Vector3 = Vector3.ZERO
var _pool_ang_vel: Vector3 = Vector3.ZERO


func setup(parent_3d: Node3D, initial_cfg: ROVConfig) -> void:
	config = initial_cfg.duplicate_config()
	_build_3d_stage(parent_3d)
	_build_ui()
	if get_viewport() != null and not get_viewport().files_dropped.is_connected(_on_files_dropped):
		get_viewport().files_dropped.connect(_on_files_dropped)
	_rebuild_preview()
	_sync_ui_from_config()


func set_active(active: bool) -> void:
	visible = active
	if not active:
		stop_pool_test()
	if stage_root != null:
		stage_root.visible = active
	if _stage_env_node != null and is_instance_valid(_stage_env_node):
		if active and _stage_env_node.get_parent() == null:
			stage_root.add_child(_stage_env_node)
		elif not active and _stage_env_node.get_parent() != null:
			_stage_env_node.get_parent().remove_child(_stage_env_node)
	if camera_3d != null and active:
		camera_3d.current = true
		_rebuild_preview()
		_sync_ui_from_config()


func _exit_tree() -> void:
	if is_instance_valid(_stage_env_node) and _stage_env_node.get_parent() == null:
		_stage_env_node.free()
	_stage_env_node = null


func _build_3d_stage(parent_3d: Node3D) -> void:
	stage_root = Node3D.new()
	stage_root.name = "WorkshopStage"
	parent_3d.add_child(stage_root)

	# Sleek Dark-Blueprint Engineering Bay Cyclorama (Deep Ocean Navy — ROV metals & dome pop cleanly!)
	_stage_env_node = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.032, 0.062, 0.104)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.58, 0.74)
	env.ambient_light_energy = 0.92
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	env.ssao_enabled = true
	env.ssao_intensity = 0.80
	env.glow_enabled = true
	env.glow_intensity = 0.26
	env.glow_bloom = 0.07
	_stage_env_node.environment = env
	# Attached only while workshop mode is active to prevent dual WorldEnvironment conflicts during dive!

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	key_light.light_color = Color(1.0, 0.98, 0.95)
	key_light.light_energy = 1.72
	key_light.shadow_enabled = true
	stage_root.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(26.0, -142.0, 0.0)
	fill_light.light_energy = 0.76
	fill_light.light_color = Color(0.58, 0.84, 1.0)
	stage_root.add_child(fill_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-22.0, 150.0, 0.0)
	rim_light.light_energy = 0.82
	rim_light.light_color = Color(0.42, 0.86, 1.0)
	stage_root.add_child(rim_light)

	_build_workshop_grid(stage_root)

	orbit_pivot = Node3D.new()
	stage_root.add_child(orbit_pivot)

	camera_3d = Camera3D.new()
	camera_3d.near = 0.02
	camera_3d.far = 80.0
	orbit_pivot.add_child(camera_3d)
	_update_orbit_camera()

	_preview_root = Node3D.new()
	_preview_root.name = "PreviewROV"
	stage_root.add_child(_preview_root)

	_raycast_body = StaticBody3D.new()
	_raycast_body.collision_layer = 2
	stage_root.add_child(_raycast_body)

	_gizmo_root = Node3D.new()
	_gizmo_root.name = "TransformGizmo3D"
	stage_root.add_child(_gizmo_root)
	_build_gizmo_handles()

	_orient_axes_root = Node3D.new()
	_orient_axes_root.name = "CADOrientationAxes"
	_orient_axes_root.visible = false
	stage_root.add_child(_orient_axes_root)

	_highlight_wireframe = MeshInstance3D.new()
	_highlight_wireframe.name = "CADHoverHighlight"
	_highlight_wireframe.visible = false
	var hw_mat := StandardMaterial3D.new()
	hw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hw_mat.no_depth_test = true
	hw_mat.render_priority = 15
	hw_mat.albedo_color = Color(1.0, 0.78, 0.08)
	_highlight_wireframe.material_override = hw_mat
	stage_root.add_child(_highlight_wireframe)

	_blow_test_jet = Node3D.new()
	_blow_test_jet.name = "ThrusterBlowTestJet"
	_blow_test_jet.visible = false
	stage_root.add_child(_blow_test_jet)
	_build_blow_test_jet_visual()

	_virtual_stick_overlay_3d = Node3D.new()
	_virtual_stick_overlay_3d.name = "VirtualStickForceOverlay"
	_virtual_stick_overlay_3d.visible = false
	stage_root.add_child(_virtual_stick_overlay_3d)

	# Translucent 3-Second Virtual Balance Pool Stage (Submerged Hydrostatic Tank; waterline at y=+0.26m)
	_pool_stage = Node3D.new()
	_pool_stage.name = "VirtualPoolTank"
	_pool_stage.visible = false
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.10, 0.52, 0.72, 0.13)
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.cull_mode = BaseMaterial3D.CULL_BACK
	wmat.roughness = 0.12
	var tank_box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.4, 0.74, 2.4)
	tank_box.mesh = bm
	tank_box.position = Vector3(0.0, -0.11, 0.0) # Top waterline at y=+0.26m so ROV is fully submerged!
	tank_box.material_override = wmat
	_pool_stage.add_child(tank_box)
	stage_root.add_child(_pool_stage)


func _build_blow_test_jet_visual() -> void:
	for c in _blow_test_jet.get_children():
		c.queue_free()
	var jmat := StandardMaterial3D.new()
	jmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	jmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jmat.albedo_color = Color(0.14, 0.62, 1.0, 0.72)
	for ring_i in range(4):
		var mi := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.018 + float(ring_i) * 0.008
		tor.outer_radius = 0.025 + float(ring_i) * 0.008
		mi.mesh = tor
		mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		mi.position = Vector3(0.0, 0.0, 0.06 + float(ring_i) * 0.055)
		mi.material_override = jmat
		_blow_test_jet.add_child(mi)


func _process(delta: float) -> void:
	if not visible:
		return
	if _blow_test_timer > 0.0:
		_blow_test_timer = maxf(0.0, _blow_test_timer - delta)
		if _blow_test_idx >= 0 and _blow_test_idx < _workshop_prop_nodes.size():
			var pnode: Node3D = _workshop_prop_nodes[_blow_test_idx]
			if is_instance_valid(pnode):
				pnode.rotate_z(delta * 38.0)
		if _blow_test_jet != null and _blow_test_jet.visible:
			var t_phase: float = fmod(Time.get_ticks_msec() * 0.004, 1.0)
			for i in range(_blow_test_jet.get_child_count()):
				var ring := _blow_test_jet.get_child(i) as Node3D
				if ring != null:
					var frac: float = fmod(t_phase + float(i) * 0.25, 1.0)
					ring.position = Vector3(0.0, 0.0, 0.045 + frac * 0.24)
					var sc: float = 0.75 + frac * 0.75
					ring.scale = Vector3(sc, sc, sc)
		if _blow_test_timer <= 0.001:
			_blow_test_idx = -1
			if _blow_test_jet != null:
				_blow_test_jet.visible = false


func _physics_process(delta: float) -> void:
	if not visible:
		return
	if _pool_test_active and _preview_root != null and config != null:
		_step_pool_test(minf(delta, 0.05))


func _build_workshop_grid(parent: Node3D) -> void:
	# Sleek dark-blueprint engineering slate cyclorama floor
	var floor_mi := MeshInstance3D.new()
	var fp := PlaneMesh.new()
	fp.size = Vector2(7.5, 7.5)
	floor_mi.mesh = fp
	floor_mi.position = Vector3(0.0, -0.33, 0.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.044, 0.078, 0.124)
	fmat.roughness = 0.72
	fmat.metallic = 0.12
	floor_mi.material_override = fmat
	parent.add_child(floor_mi)

	var grid_imm := ImmediateMesh.new()
	var grid_mi := MeshInstance3D.new()
	grid_mi.mesh = grid_imm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	grid_mi.material_override = mat

	grid_imm.surface_begin(Mesh.PRIMITIVE_LINES)
	var y_floor: float = -0.32
	for i in range(-14, 15):
		var c := Color(0.11, 0.23, 0.35) if i % 5 != 0 else Color(0.24, 0.62, 0.82)
		var coord: float = float(i) * 0.1
		grid_imm.surface_set_color(c); grid_imm.surface_add_vertex(Vector3(-1.4, y_floor, coord))
		grid_imm.surface_set_color(c); grid_imm.surface_add_vertex(Vector3(1.4, y_floor, coord))
		grid_imm.surface_set_color(c); grid_imm.surface_add_vertex(Vector3(coord, y_floor, -1.4))
		grid_imm.surface_set_color(c); grid_imm.surface_add_vertex(Vector3(coord, y_floor, 1.4))

	# Bow (-Z) Deep Emerald Axis, Starboard (+X) Crimson Axis, Up (+Y) Charcoal
	grid_imm.surface_set_color(CockpitTheme.GREEN_BRIGHT)
	grid_imm.surface_add_vertex(Vector3(0.0, 0.0, 0.0)); grid_imm.surface_set_color(CockpitTheme.GREEN_BRIGHT)
	grid_imm.surface_add_vertex(Vector3(0.0, 0.0, -0.60))

	grid_imm.surface_set_color(CockpitTheme.RED_BRIGHT)
	grid_imm.surface_add_vertex(Vector3(0.0, 0.0, 0.0)); grid_imm.surface_set_color(CockpitTheme.RED_BRIGHT)
	grid_imm.surface_add_vertex(Vector3(0.45, 0.0, 0.0))

	grid_imm.surface_set_color(CockpitTheme.TEXT_PRIMARY)
	grid_imm.surface_add_vertex(Vector3(0.0, 0.0, 0.0)); grid_imm.surface_set_color(CockpitTheme.TEXT_PRIMARY)
	grid_imm.surface_add_vertex(Vector3(0.0, 0.38, 0.0))
	grid_imm.surface_end()
	parent.add_child(grid_mi)


func _clamp_cam_dist() -> void:
	var hull_r: float = maxf(0.28, _cad_hull_aabb.size.length() * 0.5) if _cad_hull_aabb.size.length() > 0.05 else 0.36
	var min_d: float = clampf(hull_r * 0.65, 0.35, 3.0)
	var max_d: float = maxf(6.0, hull_r * 3.2)
	_cam_dist = clampf(_cam_dist, min_d, max_d)


func _update_orbit_camera() -> void:
	if orbit_pivot == null or camera_3d == null:
		return
	_clamp_cam_dist()
	_cam_target.y = maxf(_cam_target.y, -0.18)
	orbit_pivot.position = _cam_target
	orbit_pivot.rotation_degrees = Vector3(_cam_pitch_deg, _cam_yaw_deg, 0.0)
	camera_3d.position = Vector3(0.0, 0.0, _cam_dist)
	# Prevent studio orbit camera from dipping underneath the cyclorama floor (y = -0.33)
	var cam_y_est: float = _cam_target.y - sin(deg_to_rad(_cam_pitch_deg)) * _cam_dist
	if cam_y_est < -0.22:
		var dy_allow: float = maxf(0.04, _cam_target.y - (-0.22))
		var max_pitch_rad: float = asin(clampf(dy_allow / maxf(0.25, _cam_dist), -0.95, 0.95))
		_cam_pitch_deg = minf(_cam_pitch_deg, rad_to_deg(max_pitch_rad))
		orbit_pivot.rotation_degrees = Vector3(_cam_pitch_deg, _cam_yaw_deg, 0.0)


func _build_ui() -> void:
	_root_ui = Control.new()
	_root_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_ui.theme = CockpitTheme.get_theme()
	add_child(_root_ui)

	# Top Cockpit Header Bar
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 52.0
	var top_sb := CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.BORDER_SUBTLE, 0, 0, 6)
	top_sb.border_width_bottom = 1
	top_bar.add_theme_stylebox_override("panel", top_sb)
	_root_ui.add_child(top_bar)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 8)
	top_bar.add_child(top_hbox)

	var btn_menu := Button.new()
	btn_menu.text = "☰ MENÜ"
	CockpitTheme.style_action_button(btn_menu, "dark")
	btn_menu.pressed.connect(func(): menu_requested.emit())
	top_hbox.add_child(btn_menu)

	var red_bar := ColorRect.new()
	red_bar.custom_minimum_size = Vector2(4, 28)
	red_bar.color = CockpitTheme.OCEAN_CYAN
	top_hbox.add_child(red_bar)

	var title := Label.new()
	title.text = "ROVLab CAD STÜDYOSU"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", CockpitTheme.OCEAN_TEXT)
	top_hbox.add_child(title)

	# 3-Tab Studio Switcher (1. Mechanics & CAD | 2. Balance, Foam & Ballast | 3. Software & ArduSub)
	_tab_btn_mech = Button.new()
	_tab_btn_mech.text = "🔧 1. ŞASİ & MOTORLAR"
	_tab_btn_mech.add_theme_font_size_override("font_size", 11)
	_tab_btn_mech.pressed.connect(func(): switch_workshop_tab(WorkshopTab.MECHANICS))
	top_hbox.add_child(_tab_btn_mech)

	_tab_btn_bal = Button.new()
	_tab_btn_bal.text = "⚖ 2. DENGE, KÖPÜK & DONANIM"
	_tab_btn_bal.add_theme_font_size_override("font_size", 11)
	_tab_btn_bal.pressed.connect(func(): switch_workshop_tab(WorkshopTab.BALANCE))
	top_hbox.add_child(_tab_btn_bal)

	_tab_btn_sw = Button.new()
	_tab_btn_sw.text = "🧠 3. YAZILIM & ARDUSUB"
	_tab_btn_sw.add_theme_font_size_override("font_size", 11)
	_tab_btn_sw.visible = SHOW_EXTERNAL_CAD_UI
	_tab_btn_sw.pressed.connect(func(): switch_workshop_tab(WorkshopTab.SOFTWARE))
	top_hbox.add_child(_tab_btn_sw)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(top_spacer)

	var btn_tut_top := Button.new()
	btn_tut_top.text = "📖 Öğretici"
	btn_tut_top.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(btn_tut_top, "ghost")
	btn_tut_top.pressed.connect(func(): balance_tutorial_requested.emit())
	top_hbox.add_child(btn_tut_top)

	var btn_pool_top := Button.new()
	btn_pool_top.text = "💧 3sn Havuz"
	btn_pool_top.add_theme_font_size_override("font_size", 11)
	CockpitTheme.style_ocean_button(btn_pool_top, "ghost")
	btn_pool_top.pressed.connect(toggle_pool_test)
	top_hbox.add_child(btn_pool_top)

	var btn_dyno := Button.new()
	btn_dyno.text = "🧪 DYNO"
	CockpitTheme.style_action_button(btn_dyno, "charcoal")
	btn_dyno.pressed.connect(func(): dyno_requested.emit(config.duplicate_config()))
	top_hbox.add_child(btn_dyno)

	var btn_save := Button.new()
	btn_save.text = "💾 Kaydet"
	btn_save.visible = SHOW_EXTERNAL_CAD_UI
	btn_save.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://designs"))
		_save_dialog.current_dir = ProjectSettings.globalize_path("user://designs")
		_save_dialog.current_file = config.design_name.replace(" ", "_").to_lower() + ".rov.json"
		_save_dialog.popup_centered(Vector2i(760, 500))
	)
	top_hbox.add_child(btn_save)

	var btn_load := Button.new()
	btn_load.text = "📂 Aç"
	btn_load.visible = SHOW_EXTERNAL_CAD_UI
	btn_load.pressed.connect(func(): _load_dialog.popup_centered(Vector2i(760, 500)))
	top_hbox.add_child(btn_load)

	var btn_dive := Button.new()
	btn_dive.text = "  SUYA İNDİR (F10) "
	btn_dive.icon = CockpitTheme.make_icon_texture("play", CockpitTheme.OCEAN_GOLD_BRIGHT)
	CockpitTheme.style_ocean_button(btn_dive, "gold")
	btn_dive.pressed.connect(func(): dive_requested.emit(config.duplicate_config()))
	top_hbox.add_child(btn_dive)

	# Center 3D Viewport Interaction Zone
	_viewport_area = Control.new()
	_viewport_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport_area.offset_left = 374.0
	_viewport_area.offset_right = -374.0
	_viewport_area.offset_top = 56.0
	_viewport_area.offset_bottom = -34.0
	_viewport_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport_area.gui_input.connect(_on_viewport_gui_input)
	_root_ui.add_child(_viewport_area)

	_pool_badge_lbl = Label.new()
	_pool_badge_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_pool_badge_lbl.offset_top = 60.0
	_pool_badge_lbl.offset_left = 390.0
	_pool_badge_lbl.offset_right = -390.0
	_pool_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pool_badge_lbl.visible = false
	_pool_badge_lbl.add_theme_font_size_override("font_size", 12)
	_pool_badge_lbl.add_theme_color_override("font_color", Color(0.46, 0.82, 0.98))
	_root_ui.add_child(_pool_badge_lbl)

	var hint_lbl := Label.new()
	hint_lbl.text = "3D STÜDYO: Sağ Tık = Döndür | Orta Tık = Kaydır | Sol Tık+Sürükle = 3D Gizmo Okları | Kırmızı = CoG (Ağırlık) | Yeşil = CoB (Kaldırma)"
	hint_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint_lbl.offset_top = -26.0
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	_root_ui.add_child(hint_lbl)

	# LEFT PANEL: Parametric Vehicle Builder, CAD Import, Mass/Hydrostatics & Engineering Report
	var left_panel := PanelContainer.new()
	_left_panel_ref = left_panel
	left_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_panel.offset_top = 56.0
	left_panel.offset_bottom = -28.0
	left_panel.offset_left = 10.0
	left_panel.offset_right = 374.0
	CockpitTheme.style_cockpit_glass(left_panel, "cyan", 8)
	CockpitTheme.attach_corner_frame(left_panel, Color(0.34, 0.84, 0.97, 0.68), 10.0, 1.6)
	_root_ui.add_child(left_panel)

	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_child(left_scroll)

	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 6)
	left_scroll.add_child(lv)

	CockpitTheme.make_section_header(lv, "1. ARAÇ ŞASİSİ & BOYUTLARI", false)
	_design_name_edit = LineEdit.new()
	_design_name_edit.placeholder_text = "Tasarım Adı"
	_design_name_edit.text_changed.connect(func(txt: String):
		if not _suppress_ui_events: config.design_name = txt
	)
	lv.add_child(_design_name_edit)

	var arch_row := HBoxContainer.new()
	lv.add_child(arch_row)
	var albl := Label.new()
	albl.text = "Şasi Tipi:"
	arch_row.add_child(albl)
	_chassis_opt = OptionButton.new()
	_chassis_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chassis_opt.add_item("Açık Kafes Taktik (6x)", 0)
	_chassis_opt.add_item("Ağır İş Sınıfı (8x)", 1)
	_chassis_opt.add_item("Torpido Hibrit AUV/ROV", 2)
	_chassis_opt.add_item("Çift Gövde Katamaran", 3)
	_chassis_opt.add_item("Mikro Küre Gözlem", 4)
	for id in ROVConfig.EXPEDITION:
		_chassis_opt.add_item(ROVConfig.EXPEDITION[id][1])
	_chassis_opt.item_selected.connect(_on_chassis_archetype_selected)
	arch_row.add_child(_chassis_opt)

	# Parametric Hull Dimensions (Width X, Height Y, Length Z)
	var dim_lbl := Label.new()
	dim_lbl.text = "Parametrik Boyutlar (En X, Yükseklik Y, Boy Z m):"
	dim_lbl.add_theme_font_size_override("font_size", 10)
	dim_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(dim_lbl)
	var dxyz := _add_vec3_spins(lv, 0.16, 1.40, 0.01, _on_parametric_dim_edited)
	_dim_x = dxyz[0]; _dim_y = dxyz[1]; _dim_z = dxyz[2]

	# External CAD Import Container (kept fully intact in background; hidden from UI when SHOW_EXTERNAL_CAD_UI == false)
	var ext_cad_box := VBoxContainer.new()
	ext_cad_box.add_theme_constant_override("separation", 5)
	ext_cad_box.visible = SHOW_EXTERNAL_CAD_UI
	lv.add_child(ext_cad_box)

	var warn_banner := PanelContainer.new()
	warn_banner.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.20, 0.14, 0.05, 0.92), CockpitTheme.OCEAN_GOLD_BRIGHT, 1, 6))
	ext_cad_box.add_child(warn_banner)
	var wbm := MarginContainer.new()
	wbm.add_theme_constant_override("margin_left", 8); wbm.add_theme_constant_override("margin_right", 8)
	wbm.add_theme_constant_override("margin_top", 5); wbm.add_theme_constant_override("margin_bottom", 5)
	warn_banner.add_child(wbm)
	var wb_lbl := Label.new()
	wb_lbl.text = "💡 Önerilen Formatlar: 1) .GLB (En net)  2) .3MF (FreeCAD'siz, birim & parça adları tam)  3) .STEP (Otomatik motor/hazne algılama)  4) .STL/.OBJ"
	wb_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wb_lbl.add_theme_font_size_override("font_size", 10)
	wb_lbl.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN)
	wbm.add_child(wb_lbl)

	var cad_btn_row := HBoxContainer.new()
	ext_cad_box.add_child(cad_btn_row)
	var btn_import_cad := Button.new()
	btn_import_cad.text = "📁 CAD İçe Aktar (.GLB/.3MF/.STEP/.STL/.OBJ)"
	btn_import_cad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_import_cad, "charcoal")
	btn_import_cad.pressed.connect(func(): _cad_dialog.popup_centered(Vector2i(820, 520)))
	cad_btn_row.add_child(btn_import_cad)

	var btn_clear_cad := Button.new()
	btn_clear_cad.text = "↺ Şasi"
	btn_clear_cad.pressed.connect(func():
		config = ROVConfig.create_bluerov2_standard()
		config.manual_hydrostatic_override = false
		_last_cad_orient_basis = Basis.IDENTITY
		selected_kind = "thruster"; selected_idx = 0
		_rebuild_preview()
		_sync_ui_from_config()
	)
	cad_btn_row.add_child(btn_clear_cad)

	var sample_row := HBoxContainer.new()
	ext_cad_box.add_child(sample_row)
	var slbl := Label.new()
	slbl.text = "Örnek CAD:"
	sample_row.add_child(slbl)
	_sample_cad_opt = OptionButton.new()
	_sample_cad_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_populate_sample_cads()
	_sample_cad_opt.item_selected.connect(_on_sample_cad_selected)
	sample_row.add_child(_sample_cad_opt)

	_cad_info_lbl = Label.new()
	_cad_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cad_info_lbl.add_theme_font_size_override("font_size", 10)
	_cad_info_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	ext_cad_box.add_child(_cad_info_lbl)

	var scale_row := HBoxContainer.new()
	ext_cad_box.add_child(scale_row)
	var scl_lbl := Label.new()
	scl_lbl.text = "CAD Birim:"
	scale_row.add_child(scl_lbl)
	_scale_opt = OptionButton.new()
	_scale_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scale_opt.add_item("Otomatik Algıla", 0)
	_scale_opt.add_item("Milimetre (0.001)", 1)
	_scale_opt.add_item("Santimetre (0.01)", 2)
	_scale_opt.add_item("Metre (1.0)", 3)
	_scale_opt.item_selected.connect(_on_cad_transform_changed)
	scale_row.add_child(_scale_opt)

	var axis_row := HBoxContainer.new()
	axis_row.add_theme_constant_override("separation", 4)
	ext_cad_box.add_child(axis_row)
	var blbl := Label.new()
	blbl.text = "Burun:"
	blbl.add_theme_font_size_override("font_size", 10)
	axis_row.add_child(blbl)
	_bow_axis_opt = OptionButton.new()
	_bow_axis_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for ax in ["-Z", "+Z", "+X", "-X", "+Y", "-Y"]:
		_bow_axis_opt.add_item(ax)
	_bow_axis_opt.item_selected.connect(_on_cad_transform_changed)
	axis_row.add_child(_bow_axis_opt)

	var ulbl := Label.new()
	ulbl.text = "Üst:"
	ulbl.add_theme_font_size_override("font_size", 10)
	axis_row.add_child(ulbl)
	_up_axis_opt = OptionButton.new()
	_up_axis_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for ax in ["+Y", "+Z", "-Z", "-Y", "+X", "-X"]:
		_up_axis_opt.add_item(ax)
	_up_axis_opt.item_selected.connect(_on_cad_transform_changed)
	axis_row.add_child(_up_axis_opt)

	var orient_row := HBoxContainer.new()
	ext_cad_box.add_child(orient_row)
	_zup_chk = CheckBox.new()
	_zup_chk.text = "Z-Yukarı (SolidWorks)"
	_zup_chk.toggled.connect(func(_b: bool): _on_cad_transform_changed(0))
	orient_row.add_child(_zup_chk)

	_center_chk = CheckBox.new()
	_center_chk.text = "Merkezle"
	_center_chk.toggled.connect(func(_b: bool): _on_cad_transform_changed(0))
	orient_row.add_child(_center_chk)

	var rot_lbl_cad := Label.new()
	rot_lbl_cad.text = "Hızlı Yön Çevirme (Turuncu Ok = BURUN / Yeşil = ÜST):"
	rot_lbl_cad.add_theme_font_size_override("font_size", 10)
	rot_lbl_cad.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	ext_cad_box.add_child(rot_lbl_cad)

	var rot90_row := HBoxContainer.new()
	rot90_row.add_theme_constant_override("separation", 3)
	ext_cad_box.add_child(rot90_row)
	for rspec in [
		["X+90°", Vector3.RIGHT, PI * 0.5],
		["X-90°", Vector3.RIGHT, -PI * 0.5],
		["Y+90°", Vector3.UP, PI * 0.5],
		["Y-90°", Vector3.UP, -PI * 0.5],
		["Z+90°", Vector3.BACK, PI * 0.5],
		["Z-90°", Vector3.BACK, -PI * 0.5],
	]:
		var rb := Button.new()
		rb.text = str(rspec[0])
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.add_theme_font_size_override("font_size", 10)
		var r_ax: Vector3 = rspec[1]
		var r_ang: float = float(rspec[2])
		rb.pressed.connect(func(): _apply_cad_quarter_turn(r_ax, r_ang))
		rot90_row.add_child(rb)

	var orient_act_row := HBoxContainer.new()
	orient_act_row.add_theme_constant_override("separation", 4)
	ext_cad_box.add_child(orient_act_row)

	var btn_flip_bow := Button.new()
	btn_flip_bow.text = "⇄ 180° Ön/Arka"
	btn_flip_bow.add_theme_font_size_override("font_size", 10)
	btn_flip_bow.pressed.connect(func(): _apply_cad_quarter_turn(Vector3.UP, PI))
	orient_act_row.add_child(btn_flip_bow)

	var btn_confirm_orient := Button.new()
	btn_confirm_orient.text = "✓ Yönü Onayla & Motorları Tara"
	btn_confirm_orient.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_confirm_orient.add_theme_font_size_override("font_size", 10)
	CockpitTheme.style_action_button(btn_confirm_orient, "green")
	btn_confirm_orient.pressed.connect(_confirm_orientation_and_rescan)
	orient_act_row.add_child(btn_confirm_orient)

	_orient_hint_lbl = Label.new()
	_orient_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_orient_hint_lbl.add_theme_font_size_override("font_size", 10)
	_orient_hint_lbl.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN)
	_orient_hint_lbl.visible = false
	ext_cad_box.add_child(_orient_hint_lbl)

	_grip_chk = CheckBox.new()
	_grip_chk.text = "Ön Newton Kıskaç Takılı"
	_grip_chk.toggled.connect(func(b: bool):
		if not _suppress_ui_events:
			config.set_front_tool_enabled(b)
			if config.use_modular_hydrostatics and not config.manual_hydrostatic_override:
				if config.auto_balance_on_equip:
					HydrostaticAssemblySolver.auto_balance_config(config, 0.16, config.water_density)
				else:
					config.sync_assembly_hydrostatics()
			_rebuild_preview()
			_sync_ui_from_config()
	)
	lv.add_child(_grip_chk)

	# Tactical Livery Swatches + Color Picker (Works on built-in ROVs AND all external CAD formats!)
	var col_row := HBoxContainer.new()
	col_row.add_theme_constant_override("separation", 4)
	lv.add_child(col_row)
	var col_lbl := Label.new()
	col_lbl.text = "Kaporta:"
	col_row.add_child(col_lbl)
	for swatch in [
		["Kızıl", Color(0.76, 0.11, 0.14)],
		["Karbon", Color(0.11, 0.13, 0.12)],
		["Yeşil", Color(0.08, 0.56, 0.24)],
		["Sarı", Color(0.86, 0.64, 0.08)],
	]:
		var sb_btn := Button.new()
		sb_btn.text = str(swatch[0])
		var sw_c: Color = swatch[1]
		sb_btn.pressed.connect(func():
			config.hull_color = sw_c
			_hull_color_btn.color = sw_c
			if not config.cad_file_path.is_empty():
				config.cad_optimization["paint_hull_override"] = true
			_rebuild_preview()
			_sync_ui_from_config()
		)
		col_row.add_child(sb_btn)
	_hull_color_btn = ColorPickerButton.new()
	_hull_color_btn.custom_minimum_size = Vector2(40, 24)
	_hull_color_btn.color_changed.connect(func(c: Color):
		if not _suppress_ui_events:
			config.hull_color = c
			if not config.cad_file_path.is_empty():
				config.cad_optimization["paint_hull_override"] = true
			_rebuild_preview()
	)
	col_row.add_child(_hull_color_btn)

	_btn_reset_hull_col = Button.new()
	_btn_reset_hull_col.text = "↺"
	_btn_reset_hull_col.tooltip_text = "Orijinal CAD renklerine dön (Gövde boyasını kaldır)"
	_btn_reset_hull_col.visible = false
	_btn_reset_hull_col.pressed.connect(func():
		config.cad_optimization["paint_hull_override"] = false
		config.cad_optimization["hull_pbr_finish"] = "auto"
		_rebuild_preview()
		_sync_ui_from_config()
	)
	col_row.add_child(_btn_reset_hull_col)

	_hull_pbr_row = HBoxContainer.new()
	_hull_pbr_row.add_theme_constant_override("separation", 4)
	_hull_pbr_row.visible = false
	lv.add_child(_hull_pbr_row)
	var hp_lbl := Label.new()
	hp_lbl.text = "Gövde PBR:"
	hp_lbl.add_theme_font_size_override("font_size", 10)
	_hull_pbr_row.add_child(hp_lbl)
	_hull_pbr_opt = OptionButton.new()
	_hull_pbr_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hull_pbr_opt.add_theme_font_size_override("font_size", 10)
	for fp in CADPBRPainterScript.FINISH_PRESETS:
		var fid: String = str(fp["id"])
		if fid == "custom_paint":
			continue
		_hull_pbr_opt.add_item(str(fp["label"]))
		_hull_pbr_opt.set_item_metadata(_hull_pbr_opt.item_count - 1, fid)
	_hull_pbr_opt.item_selected.connect(func(sel_i: int):
		if _suppress_ui_events:
			return
		var fid: String = str(_hull_pbr_opt.get_item_metadata(sel_i))
		config.cad_optimization["hull_pbr_finish"] = fid
		config.cad_optimization["paint_hull_override"] = (fid != "auto")
		_rebuild_preview()
	)
	_hull_pbr_row.add_child(_hull_pbr_opt)

	# Smart Blender GLB Hardware Replacement & PBR Controls (Visible whenever an external CAD model is loaded!)
	_cad_glb_swap_box = VBoxContainer.new()
	_cad_glb_swap_box.add_theme_constant_override("separation", 3)
	_cad_glb_swap_box.visible = false
	lv.add_child(_cad_glb_swap_box)
	CockpitTheme.make_section_header(_cad_glb_swap_box, "AKILLI 3B DONANIM DEĞİŞİMİ & PBR GÖRSEL", false)
	_chk_swap_thrusters = CheckBox.new()
	_chk_swap_thrusters.text = "⚡ Motorları 3B GLB ile Değiştir (Mitras/Utras)"
	_chk_swap_thrusters.add_theme_font_size_override("font_size", 10)
	_chk_swap_thrusters.toggled.connect(func(v: bool):
		if _suppress_ui_events: return
		config.cad_optimization["replace_thrusters_with_glb"] = v
		_rebuild_preview()
	)
	_cad_glb_swap_box.add_child(_chk_swap_thrusters)

	_chk_swap_enclosure = CheckBox.new()
	_chk_swap_enclosure.text = "🧪 Hazneyi 3B GLB ile Değiştir (Akrilik/Alu)"
	_chk_swap_enclosure.add_theme_font_size_override("font_size", 10)
	_chk_swap_enclosure.toggled.connect(func(v: bool):
		if _suppress_ui_events: return
		config.cad_optimization["replace_enclosure_with_glb"] = v
		_rebuild_preview()
	)
	_cad_glb_swap_box.add_child(_chk_swap_enclosure)

	_chk_cad_pbr = CheckBox.new()
	_chk_cad_pbr.text = "✨ Otomatik Gerçekçi PBR Malzemeler"
	_chk_cad_pbr.add_theme_font_size_override("font_size", 10)
	_chk_cad_pbr.toggled.connect(func(v: bool):
		if _suppress_ui_events: return
		config.cad_optimization["enable_pbr_materials"] = v
		_rebuild_preview()
	)
	_cad_glb_swap_box.add_child(_chk_cad_pbr)

	_cad_encl_info_lbl = Label.new()
	_cad_encl_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cad_encl_info_lbl.add_theme_font_size_override("font_size", 10)
	_cad_encl_info_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	_cad_encl_info_lbl.visible = false
	_cad_glb_swap_box.add_child(_cad_encl_info_lbl)

	# 1B. Per-Part Material Density, Auto CoG/CoB & Smart Motor/Camera Assignment (Visible when CAD loaded!)
	_parts_section = VBoxContainer.new()
	_parts_section.add_theme_constant_override("separation", 5)
	_parts_section.visible = false
	lv.add_child(_parts_section)

	CockpitTheme.make_section_header(_parts_section, "PARÇA BAZLI MALZEME, CoG/CoB & AKILLI ATAMA", true)
	var parts_act_row := HBoxContainer.new()
	parts_act_row.add_theme_constant_override("separation", 4)
	_parts_section.add_child(parts_act_row)

	var btn_parts_bal := Button.new()
	btn_parts_bal.text = "⚖ Parçalardan CoG/CoB"
	btn_parts_bal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_parts_bal, "green")
	btn_parts_bal.pressed.connect(apply_parts_mass_balance)
	parts_act_row.add_child(btn_parts_bal)

	var btn_auto_comp := Button.new()
	btn_auto_comp.text = "🤖 Motor/Kamera Bul"
	btn_auto_comp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_auto_comp, "red")
	btn_auto_comp.pressed.connect(auto_assign_components_from_parts)
	parts_act_row.add_child(btn_auto_comp)

	_opt_summary_btn = Button.new()
	_opt_summary_btn.text = "⚡ Optimizasyon & Gizli Parçaları Düzenle"
	_opt_summary_btn.pressed.connect(open_optimization_modal)
	_parts_section.add_child(_opt_summary_btn)

	_parts_status_lbl = Label.new()
	_parts_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_parts_status_lbl.add_theme_font_size_override("font_size", 10)
	_parts_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	_parts_section.add_child(_parts_status_lbl)

	_parts_rows_box = VBoxContainer.new()
	_parts_rows_box.add_theme_constant_override("separation", 3)
	_parts_section.add_child(_parts_rows_box)

	CockpitTheme.make_section_header(lv, "2. KÜTLE, HACİM, HİDRODİNAMİK & DENGE", true)

	var auto_row := HBoxContainer.new()
	lv.add_child(auto_row)
	var btn_bom := Button.new()
	btn_bom.text = "⚙ BOM Kütle/Denge"
	btn_bom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_bom, "green")
	btn_bom.pressed.connect(func():
		var bud: Dictionary = config.estimate_mass_budget_from_components()
		config.manual_hydrostatic_override = false
		config.dry_mass_kg = float(bud["dry_mass_kg"])
		config.displaced_volume_liters = float(bud["displaced_volume_liters"])
		config.cog_offset = bud["cog_offset"] as Vector3
		config.cob_offset = bud["cob_offset"] as Vector3
		var is_ok: bool = bool(bud.get("sanity_ok", true))
		if _bom_warn_lbl != null:
			_bom_warn_lbl.visible = not is_ok
			_bom_warn_lbl.text = "" if is_ok else ("⚠ " + str(bud.get("warning", "Şüpheli gövde boyutları — birim ölçeğini kontrol edin.")))
		_rebuild_markers_only()
		_sync_ui_from_config()
	)
	auto_row.add_child(btn_bom)

	var btn_hydro_est := Button.new()
	btn_hydro_est.text = "🌊 Oto Direnç/Added-Mass"
	btn_hydro_est.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_hydro_est.pressed.connect(func():
		config.estimate_hydrodynamics_from_geometry(AABB(-config.hull_size_hint * 0.5, config.hull_size_hint), _last_cad_drag_areas)
		_refresh_engineering_report()
	)
	auto_row.add_child(btn_hydro_est)

	_bom_warn_lbl = Label.new()
	_bom_warn_lbl.visible = false
	_bom_warn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bom_warn_lbl.add_theme_font_size_override("font_size", 10)
	_bom_warn_lbl.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN)
	lv.add_child(_bom_warn_lbl)

	_mass_spin = _add_labeled_spin(lv, "Kuru Kütle (kg):", 0.5, 350.0, 0.1, func(v: float):
		config.dry_mass_kg = v
		config.manual_hydrostatic_override = true
		_refresh_engineering_report()
	)

	var vol_row := HBoxContainer.new()
	lv.add_child(vol_row)
	var vl := Label.new()
	vl.text = "Hacim (Litre):"
	vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_row.add_child(vl)
	_vol_spin = SpinBox.new()
	_vol_spin.min_value = 0.2; _vol_spin.max_value = 400.0; _vol_spin.step = 0.05
	_vol_spin.value_changed.connect(func(v: float):
		if not _suppress_ui_events:
			config.displaced_volume_liters = v
			config.manual_hydrostatic_override = true
			_refresh_engineering_report()
	)
	vol_row.add_child(_vol_spin)
	var btn_auto_vol := Button.new()
	btn_auto_vol.text = "CAD'den"
	btn_auto_vol.pressed.connect(func():
		config.manual_hydrostatic_override = false
		config.displaced_volume_liters = max(0.5, _last_cad_volume_l)
		config.cob_offset = _last_cad_cob
		_rebuild_markers_only()
		_sync_ui_from_config()
	)
	vol_row.add_child(btn_auto_vol)

	_crush_spin = _add_labeled_spin(lv, "Ezilme Derinliği Limiti (m):", 20.0, 1000.0, 10.0, func(v: float):
		config.crush_depth_m = v
		config.manual_hydrostatic_override = true
		_refresh_engineering_report()
	)

	var water_row := HBoxContainer.new()
	lv.add_child(water_row)
	var wl := Label.new()
	wl.text = "Su Ortamı:"
	wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	water_row.add_child(wl)
	_water_opt = OptionButton.new()
	_water_opt.add_item("Deniz Suyu (1025 kg/m³)", 0)
	_water_opt.add_item("Tatlı Su / Havuz (1000)", 1)
	_water_opt.item_selected.connect(func(idx: int):
		if not _suppress_ui_events:
			config.water_density = 1025.0 if idx == 0 else 1000.0
			_refresh_engineering_report()
	)
	water_row.add_child(_water_opt)

	var cog_lbl := Label.new()
	cog_lbl.text = "Ağırlık Merkezi CoG (X, Y, Z m) [Kırmızı Küre]"
	cog_lbl.add_theme_font_size_override("font_size", 10)
	cog_lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
	lv.add_child(cog_lbl)
	var cog_xyz := _add_vec3_spins(lv, -0.8, 0.8, 0.005, _on_balance_edited)
	_cog_x = cog_xyz[0]; _cog_y = cog_xyz[1]; _cog_z = cog_xyz[2]

	var cob_lbl := Label.new()
	cob_lbl.text = "Yüzdürme Merkezi CoB (X, Y, Z m) [Yeşil Küre]"
	cob_lbl.add_theme_font_size_override("font_size", 10)
	cob_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	lv.add_child(cob_lbl)
	var cob_xyz := _add_vec3_spins(lv, -0.8, 0.8, 0.005, _on_balance_edited)
	_cob_x = cob_xyz[0]; _cob_y = cob_xyz[1]; _cob_z = cob_xyz[2]

	CockpitTheme.make_section_header(lv, "3. ÜRETİM ÖNCESİ MÜHENDİSLİK RAPORU", false)
	_report_rtl = RichTextLabel.new()
	_report_rtl.bbcode_enabled = true
	_report_rtl.fit_content = true
	_report_rtl.custom_minimum_size = Vector2(0, 185)
	_report_rtl.add_theme_font_size_override("normal_font_size", 11)
	lv.add_child(_report_rtl)

	# RIGHT PANEL: Thruster Templates, Surface Placement & Component Inspector
	var right_panel := PanelContainer.new()
	_right_panel_ref = right_panel
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_top = 56.0
	right_panel.offset_bottom = -28.0
	right_panel.offset_left = -374.0
	right_panel.offset_right = -10.0
	CockpitTheme.style_cockpit_glass(right_panel, "cyan", 8)
	CockpitTheme.attach_corner_frame(right_panel, Color(0.34, 0.84, 0.97, 0.68), 10.0, 1.6)
	_root_ui.add_child(right_panel)

	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(right_scroll)

	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 6)
	right_scroll.add_child(rv)

	CockpitTheme.make_section_header(rv, "4. HAZIR İTİCİ MOTOR ŞABLONLARI", true)

	var as_lbl := Label.new()
	as_lbl.text = "Bu araç hangi ArduSub diziliminde? (CAD konumlarını korur):"
	as_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	as_lbl.add_theme_font_size_override("font_size", 10)
	as_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	rv.add_child(as_lbl)

	_ardusub_frame_opt = OptionButton.new()
	_ardusub_frame_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for fspec in ArduSubLayoutMatcherRef.get_frame_options():
		_ardusub_frame_opt.add_item(str(fspec["name"]), int(fspec["id"]))
	_ardusub_frame_opt.select(1) # Vectored (BlueROV2 Standart 6)
	rv.add_child(_ardusub_frame_opt)

	var btn_apply_match := Button.new()
	btn_apply_match.text = "⚡ Konumları Koru & Açıları Hizala"
	CockpitTheme.style_action_button(btn_apply_match, "green")
	btn_apply_match.pressed.connect(func():
		var fid: int = _ardusub_frame_opt.get_selected_id() if _ardusub_frame_opt != null else 1
		apply_ardusub_layout_match(fid)
	)
	rv.add_child(btn_apply_match)

	_ardusub_match_lbl = Label.new()
	_ardusub_match_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ardusub_match_lbl.add_theme_font_size_override("font_size", 10)
	_ardusub_match_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	_ardusub_match_lbl.visible = false
	rv.add_child(_ardusub_match_lbl)

	var reset_sub_lbl := Label.new()
	reset_sub_lbl.text = "Sıfırdan Şablon Yerleştir (Konumları Sıfırlar):"
	reset_sub_lbl.add_theme_font_size_override("font_size", 10)
	reset_sub_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	rv.add_child(reset_sub_lbl)

	var preset_grid := HBoxContainer.new()
	rv.add_child(preset_grid)
	var b_v6 := Button.new()
	b_v6.text = "6x Vektörel"
	b_v6.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_v6.pressed.connect(func():
		config.apply_preset_vectored_6dof(config.hull_size_hint)
		selected_kind = "thruster"; selected_idx = 0
		_rebuild_preview(); _sync_ui_from_config()
	)
	preset_grid.add_child(b_v6)

	var b_h8 := Button.new()
	b_h8.text = "8x Heavy"
	b_h8.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_h8.pressed.connect(func():
		config.apply_preset_heavy_8dof(config.hull_size_hint)
		selected_kind = "thruster"; selected_idx = 0
		_rebuild_preview(); _sync_ui_from_config()
	)
	preset_grid.add_child(b_h8)

	var b_o4 := Button.new()
	b_o4.text = "4x Gözlem"
	b_o4.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_o4.pressed.connect(func():
		config.apply_preset_observation_4motor(config.hull_size_hint)
		selected_kind = "thruster"; selected_idx = 0
		_rebuild_preview(); _sync_ui_from_config()
	)
	preset_grid.add_child(b_o4)

	CockpitTheme.make_section_header(rv, "5. 3D YÜZEYE TIKLAYARAK MONTAJ", false)
	_tool_opt = OptionButton.new()
	_tool_opt.add_item("Sadece İncele / Seç", PlaceTool.SELECT_ONLY)
	_tool_opt.add_item("🎯 3B Parçadan Motor Yakala (8.5cm Küre)", PlaceTool.GRAB_CAD_THRUSTER)
	_tool_opt.add_item("Yüzeye Tıkla: + İtici Motor Ekle", PlaceTool.PLACE_THRUSTER)
	_tool_opt.add_item("Yüzeye Tıkla: + Kamera Taşı/Ekle", PlaceTool.PLACE_CAMERA)
	_tool_opt.add_item("Yüzeye Tıkla: + Lumen Fener Ekle", PlaceTool.PLACE_LIGHT)
	_tool_opt.item_selected.connect(func(idx: int): active_tool = _tool_opt.get_item_id(idx))
	rv.add_child(_tool_opt)

	_sym_chk = CheckBox.new()
	_sym_chk.text = "Sol/Sağ X-Simetrik İkiz (+Ters CW/CCW Pervane)"
	_sym_chk.button_pressed = true
	_sym_chk.toggled.connect(func(b: bool): mirror_symmetry = b)
	rv.add_child(_sym_chk)

	CockpitTheme.make_section_header(rv, "6. BİLEŞEN LİSTESİ & ÖZELLİKLER", false)
	_comp_list = ItemList.new()
	_comp_list.custom_minimum_size = Vector2(0, 145)
	_comp_list.item_selected.connect(_on_component_selected)
	rv.add_child(_comp_list)

	var list_btns := HBoxContainer.new()
	rv.add_child(list_btns)
	var btn_add_t := Button.new()
	btn_add_t.text = "+ Manuel Motor"
	btn_add_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CockpitTheme.style_action_button(btn_add_t, "green")
	btn_add_t.pressed.connect(func():
		var sd: int = 1 if (config.thrusters.size() % 2 == 0) else -1
		config.thrusters.append(ROVConfig.make_thruster("M%d Özel" % (config.thrusters.size() + 1), Vector3.ZERO, Vector3.ZERO, 5.25, 4.10, 24.0, false, sd, "T200"))
		selected_kind = "thruster"; selected_idx = config.thrusters.size() - 1
		_rebuild_preview(); _sync_ui_from_config()
	)
	list_btns.add_child(btn_add_t)

	var btn_del := Button.new()
	btn_del.text = "🗑 Sil"
	CockpitTheme.style_action_button(btn_del, "red")
	btn_del.pressed.connect(_delete_selected_component)
	list_btns.add_child(btn_del)

	var btn_auto_num := Button.new()
	btn_auto_num.text = "🔢 ArduSub Sırasıyla Otomatik Numaralandır (M1..MN)"
	btn_auto_num.pressed.connect(func():
		CADOptimizer.auto_number_thrusters_ardusub(config.thrusters)
		_rebuild_preview()
		_sync_ui_from_config()
	)
	rv.add_child(btn_auto_num)

	var pos_lbl := Label.new()
	pos_lbl.text = "Konum (X, Y, Z m):"
	pos_lbl.add_theme_font_size_override("font_size", 10)
	rv.add_child(pos_lbl)
	var pxyz := _add_vec3_spins(rv, -1.5, 1.5, 0.005, _on_selected_transform_edited)
	_pos_x = pxyz[0]; _pos_y = pxyz[1]; _pos_z = pxyz[2]

	var rot_lbl := Label.new()
	rot_lbl.text = "Yönelim Açısı (Pitch X, Yaw Y, Roll Z °):"
	rot_lbl.add_theme_font_size_override("font_size", 10)
	rv.add_child(rot_lbl)
	var rxyz := _add_vec3_spins(rv, -180.0, 180.0, 5.0, _on_selected_transform_edited)
	_rot_x = rxyz[0]; _rot_y = rxyz[1]; _rot_z = rxyz[2]

	var quick_dir_row := HBoxContainer.new()
	rv.add_child(quick_dir_row)
	for pair in [["İleri", Vector3(0, 0, 0)], ["Yukarı", Vector3(90, 0, 0)], ["45°R", Vector3(0, 45, 0)], ["45°L", Vector3(0, -45, 0)], ["Yanal", Vector3(0, -90, 0)]]:
		var qb := Button.new()
		qb.text = str(pair[0])
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ang: Vector3 = pair[1]
		qb.pressed.connect(func(): _rot_x.value = ang.x; _rot_y.value = ang.y)
		quick_dir_row.add_child(qb)

	_thruster_props_box = VBoxContainer.new()
	_thruster_props_box.add_theme_constant_override("separation", 5)
	rv.add_child(_thruster_props_box)

	var mp_row := HBoxContainer.new()
	_thruster_props_box.add_child(mp_row)
	var mpl := Label.new()
	mpl.text = "Motor Tipi:"
	mp_row.add_child(mpl)
	_motor_preset_opt = OptionButton.new()
	_motor_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for model in ROVConfig.THRUSTER_LIBRARY:
		var spec: Dictionary = ROVConfig.THRUSTER_LIBRARY[model]
		_motor_preset_opt.add_item("%s (%.2f kgf)" % [model, float(spec["fwd_kgf"])])
	_motor_preset_opt.item_selected.connect(_on_motor_preset_changed)
	mp_row.add_child(_motor_preset_opt)

	# Blow Direction Verification Controls (Phase 2: Blue Flow Arrow vs Green Thrust Arrow)
	var verify_row := HBoxContainer.new()
	verify_row.add_theme_constant_override("separation", 4)
	_thruster_props_box.add_child(verify_row)

	var btn_flip180 := Button.new()
	btn_flip180.text = "⇄ 180°"
	btn_flip180.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_flip180.add_theme_font_size_override("font_size", 10)
	btn_flip180.tooltip_text = "Mavi su üfleme ve yeşil itki yönünü 180° ters çevirir"
	btn_flip180.pressed.connect(_flip_selected_thruster_180)
	verify_row.add_child(btn_flip180)

	var btn_rot90 := Button.new()
	btn_rot90.text = "↻ 90°"
	btn_rot90.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_rot90.add_theme_font_size_override("font_size", 10)
	btn_rot90.tooltip_text = "Seçili motor yönünü 90° döndürür"
	btn_rot90.pressed.connect(_rotate_selected_thruster_90)
	verify_row.add_child(btn_rot90)

	var btn_snap_ax := Button.new()
	btn_snap_ax.text = "⌖ Hizala"
	btn_snap_ax.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_snap_ax.add_theme_font_size_override("font_size", 10)
	btn_snap_ax.tooltip_text = "Seçili motor açısını en yakın 45°/90° ArduSub eksenine oturtur"
	btn_snap_ax.pressed.connect(func():
		if selected_kind == "thruster" and selected_idx >= 0 and selected_idx < config.thrusters.size():
			config.thrusters[selected_idx] = ArduSubLayoutMatcherRef.snap_single_thruster_to_nearest_axis(config.thrusters[selected_idx])
			_rebuild_preview()
			_sync_ui_from_config()
	)
	verify_row.add_child(btn_snap_ax)

	var btn_blow_test := Button.new()
	btn_blow_test.text = "▶ Test"
	btn_blow_test.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_blow_test.add_theme_font_size_override("font_size", 10)
	btn_blow_test.tooltip_text = "3B üfleme yönü testi"
	CockpitTheme.style_action_button(btn_blow_test, "green")
	btn_blow_test.pressed.connect(_start_selected_thruster_blow_test)
	verify_row.add_child(btn_blow_test)

	var arrow_legend := Label.new()
	arrow_legend.text = "🔵 Mavi Ok: Suyu Üflediği Yön  |  🟢 Yeşil Ok: +PWM Aracı İttiği Yön"
	arrow_legend.add_theme_font_size_override("font_size", 10)
	arrow_legend.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	_thruster_props_box.add_child(arrow_legend)

	var roll_lbl := Label.new()
	roll_lbl.text = "Braket / Gövde Yönü (Roll Z° — İtki Değişmez):"
	roll_lbl.add_theme_font_size_override("font_size", 10)
	roll_lbl.add_theme_color_override("font_color", CockpitTheme.OCEAN_CYAN)
	_thruster_props_box.add_child(roll_lbl)

	var roll_row := HBoxContainer.new()
	roll_row.add_theme_constant_override("separation", 3)
	_thruster_props_box.add_child(roll_row)
	for rpair in [["↑ Üst", 0.0], ["← Sol", 90.0], ["→ Sağ", -90.0], ["↓ Alt", 180.0]]:
		var rb := Button.new()
		rb.text = str(rpair[0])
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.add_theme_font_size_override("font_size", 10)
		rb.tooltip_text = "Motor braketini %+.0f° roll konumuna çevirir (itki vektörü değişmez)" % float(rpair[1])
		var target_roll: float = float(rpair[1])
		rb.pressed.connect(func(): _set_selected_thruster_roll_deg(target_roll))
		roll_row.add_child(rb)

	var rb_step := Button.new()
	rb_step.text = "⟳ +90°"
	rb_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rb_step.add_theme_font_size_override("font_size", 10)
	rb_step.tooltip_text = "Motor gövdesini itki ekseni etrafında +90° çevirir (itki vektörü değişmez)"
	rb_step.pressed.connect(func(): _step_selected_thruster_roll_deg(90.0))
	roll_row.add_child(rb_step)

	var btn_auto_bracket := Button.new()
	btn_auto_bracket.text = "⌖ Braketi CAD Plakasına Oto Hizala"
	btn_auto_bracket.add_theme_font_size_override("font_size", 10)
	btn_auto_bracket.tooltip_text = "Seçili motorun braketini en yakın CAD sabitleme plakasına otomatik yönlendirir"
	btn_auto_bracket.pressed.connect(_auto_align_selected_thruster_bracket)
	_thruster_props_box.add_child(btn_auto_bracket)

	var sp_row := HBoxContainer.new()
	_thruster_props_box.add_child(sp_row)
	var spl := Label.new()
	spl.text = "Pervane Yönü:"
	sp_row.add_child(spl)
	_spin_opt = OptionButton.new()
	_spin_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin_opt.add_item("CW (+1) [Kızıl Pervane]", 0)
	_spin_opt.add_item("CCW (-1) [Yeşil Pervane]", 1)
	_spin_opt.item_selected.connect(func(_i: int): _on_selected_thruster_props_edited(0.0))
	sp_row.add_child(_spin_opt)

	_fwd_kgf = _add_labeled_spin(_thruster_props_box, "İleri Maks İtki (kgf):", 0.2, 40.0, 0.1, _on_selected_thruster_props_edited)
	_rev_kgf = _add_labeled_spin(_thruster_props_box, "Geri Maks İtki (kgf):", 0.2, 40.0, 0.1, _on_selected_thruster_props_edited)
	_max_amp = _add_labeled_spin(_thruster_props_box, "Maks Akım (Amper):", 1.0, 80.0, 0.5, _on_selected_thruster_props_edited)

	var chk_row := HBoxContainer.new()
	_thruster_props_box.add_child(chk_row)
	_rev_chk = CheckBox.new()
	_rev_chk.text = "Ters Kablo"
	_rev_chk.toggled.connect(func(_b: bool): _on_selected_thruster_props_edited(0.0))
	chk_row.add_child(_rev_chk)

	_fail_chk = CheckBox.new()
	_fail_chk.text = "Motor Arızalı"
	_fail_chk.toggled.connect(func(_b: bool): _on_selected_thruster_props_edited(0.0))
	chk_row.add_child(_fail_chk)

	# File Dialogs
	_cad_dialog = FileDialog.new()
	_cad_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_cad_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_cad_dialog.title = "3D CAD ROV Modeli Seç (.GLB / .3MF / .STEP / .STL / .OBJ)"
	_cad_dialog.filters = PackedStringArray(["*.glb, *.GLB, *.gltf, *.GLTF, *.3mf, *.3MF, *.step, *.STEP, *.stp, *.STP, *.stl, *.STL, *.obj, *.OBJ ; 3D CAD Modelleri"])
	_cad_dialog.file_selected.connect(_on_cad_file_picked)
	_root_ui.add_child(_cad_dialog)

	_save_dialog = FileDialog.new()
	_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_save_dialog.title = "ROV Tasarımını Kaydet"
	_save_dialog.filters = PackedStringArray(["*.rov.json ; ROVLab Tasarım Dosyası"])
	_save_dialog.current_dir = ProjectSettings.globalize_path("user://designs")
	_save_dialog.file_selected.connect(func(p: String):
		var out_p: String = p if p.ends_with(".rov.json") else p + ".rov.json"
		config.custom_design_path = out_p
		config.saved_timestamp = int(Time.get_unix_time_from_system())
		if config.save_to_file(out_p) == OK:
			design_saved.emit(out_p)
	)
	_root_ui.add_child(_save_dialog)

	_load_dialog = FileDialog.new()
	_load_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_load_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_load_dialog.title = "ROV Tasarımı Aç (.rov.json)"
	_load_dialog.filters = PackedStringArray(["*.rov.json, *.json ; ROVLab Tasarım Dosyası"])
	_load_dialog.current_dir = ProjectSettings.globalize_path("res://designs")
	_load_dialog.file_selected.connect(func(p: String):
		var loaded: ROVConfig = ROVConfig.load_from_file(p)
		if loaded != null:
			config = loaded
			selected_kind = "thruster"; selected_idx = 0
			_rebuild_preview(); _sync_ui_from_config()
	)
	_root_ui.add_child(_load_dialog)

	# Tab 2 (1): Modular Balancing, Foam Cutting & Ballast Mounting Studio
	_balance_tab = BalanceStudioTab.new()
	_balance_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_balance_tab.balance_changed.connect(func():
		stop_pool_test()
		_rebuild_preview()
		_sync_ui_from_config()
	)
	_balance_tab.selection_requested.connect(func(k: String, idx_s: int):
		selected_kind = k
		selected_idx = idx_s
		_sync_gizmo_transform()
	)
	_balance_tab.place_ballast_requested.connect(func(m_kg: float, mat_s: String):
		_pending_ballast_mass_kg = m_kg
		_pending_ballast_mat = mat_s
		active_tool = PlaceTool.PLACE_BALLAST
	)
	_balance_tab.pool_test_toggled.connect(toggle_pool_test)
	_balance_tab.tutorial_requested.connect(func(): balance_tutorial_requested.emit())
	_root_ui.add_child(_balance_tab)

	# Tab 3 (2): Software & ArduSub Firmware Studio (Phase 4)
	_software_tab = ArduSubSoftwareTab.new()
	_software_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_software_tab.software_updated.connect(func(): config_changed.emit(config))
	_software_tab.virtual_stick_updated.connect(show_virtual_stick_3d_vectors)
	_software_tab.test_in_water_requested.connect(func(): dive_requested.emit(config.duplicate_config()))
	_root_ui.add_child(_software_tab)

	# Post-Import Interactive CAD Optimization Modal (always above tabs!)
	_cad_opt_modal = CADOptimizationModal.new()
	_cad_opt_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cad_opt_modal.optimization_confirmed.connect(_on_cad_optimization_confirmed)
	_cad_opt_modal.parts_highlighted.connect(_on_modal_parts_highlighted)
	_root_ui.add_child(_cad_opt_modal)

	switch_workshop_tab(WorkshopTab.BALANCE if not SHOW_EXTERNAL_CAD_UI else WorkshopTab.MECHANICS)


func run_auto_balance_live() -> Dictionary:
	if _balance_tab != null and config != null:
		_balance_tab.bind_config(config)
		return _balance_tab.run_auto_balance()
	return {"ok": false}


func switch_workshop_tab(tab_idx: int) -> void:
	_active_tab_idx = clampi(tab_idx, WorkshopTab.MECHANICS, WorkshopTab.SOFTWARE)
	var is_mech: bool = (_active_tab_idx == WorkshopTab.MECHANICS)
	var is_bal: bool = (_active_tab_idx == WorkshopTab.BALANCE)
	var is_sw: bool = (_active_tab_idx == WorkshopTab.SOFTWARE)
	if not is_bal:
		stop_pool_test()
	if _left_panel_ref != null:
		_left_panel_ref.visible = is_mech
	if _right_panel_ref != null:
		_right_panel_ref.visible = is_mech
	if _balance_tab != null:
		_balance_tab.visible = is_bal
		if is_bal:
			_balance_tab.bind_config(config)
	if _software_tab != null:
		_software_tab.visible = is_sw
		if is_sw:
			_software_tab.bind_config(config)
	if _viewport_area != null:
		_viewport_area.offset_right = -374.0 if is_mech else (-384.0 if is_bal else -480.0)
	if _virtual_stick_overlay_3d != null and not is_sw:
		_virtual_stick_overlay_3d.visible = false
	if _orient_axes_root != null:
		_orient_axes_root.visible = is_mech and (config != null and not config.cad_file_path.is_empty())
	if _tab_btn_mech != null:
		CockpitTheme.style_ocean_button(_tab_btn_mech, "tab_active" if is_mech else "tab_idle")
	if _tab_btn_bal != null:
		CockpitTheme.style_ocean_button(_tab_btn_bal, "tab_active" if is_bal else "tab_idle")
	if _tab_btn_sw != null:
		CockpitTheme.style_ocean_button(_tab_btn_sw, "tab_active" if is_sw else "tab_idle")
	# Hide thruster arrows/M-badges on Tab 2 (Balance) so the user sees the clean Blender ROV!
	if _preview_root != null:
		for ch in _preview_root.get_children():
			if ch is Node3D and bool(ch.get_meta("is_thruster_overlay", false)):
				(ch as Node3D).visible = not is_bal
	_sync_gizmo_transform()


func _on_chassis_archetype_selected(idx: int) -> void:
	if _suppress_ui_events: return
	var map_v := ["bluerov2_std", "bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer"] + ROVConfig.EXPEDITION.keys()
	if idx >= 0 and idx < map_v.size():
		var previous := config
		config = ROVConfig.create_by_variant(map_v[idx])
		if previous != null:
			config.tether_type = previous.tether_type
			config.tether_enabled = previous.tether_enabled
		config.manual_hydrostatic_override = false
		_last_cad_orient_basis = Basis.IDENTITY
		selected_kind = "thruster"; selected_idx = 0
		_rebuild_preview(); _sync_ui_from_config()


func _on_parametric_dim_edited(_v: float) -> void:
	if _suppress_ui_events: return
	config.hull_size_hint = Vector3(_dim_x.value, _dim_y.value, _dim_z.value)
	if config.use_modular_hydrostatics and config.cad_file_path.is_empty():
		config.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks(config.variant_id, config.hull_size_hint)
		config.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights(config.variant_id, config.hull_size_hint)
		config.sync_assembly_hydrostatics()
	else:
		config.estimate_hydrodynamics_from_geometry(AABB(-config.hull_size_hint * 0.5, config.hull_size_hint))
	_rebuild_preview()
	_sync_ui_from_config()


func _on_motor_preset_changed(idx: int) -> void:
	if _suppress_ui_events or selected_kind != "thruster" or selected_idx >= config.thrusters.size():
		return
	var names := ROVConfig.THRUSTER_LIBRARY.keys()
	var mdl: String = str(names[clampi(idx, 0, names.size() - 1)])
	ROVConfig._apply_motor_rating(config.thrusters[selected_idx], mdl)
	_rebuild_preview()
	_sync_ui_from_config()


func _flip_selected_thruster_180() -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	var old_r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var old_rz: float = float(old_r[2]) if old_r.size() > 2 else 0.0
	var old_md: Vector3 = Vector3.ZERO
	var md_raw: Variant = t.get("cad_mount_dir", null)
	if md_raw is Array and (md_raw as Array).size() >= 3:
		old_md = Vector3(float(md_raw[0]), float(md_raw[1]), float(md_raw[2]))
	elif absf(old_rz) > 1.0:
		var ob := Basis.from_euler(Vector3(deg_to_rad(float(old_r[0])), deg_to_rad(float(old_r[1])), deg_to_rad(old_rz)), EULER_ORDER_YXZ)
		old_md = ob * Vector3.UP
	var cur_dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
	var flipped: Vector3 = -cur_dir
	var new_rot: Vector3 = CADOptimizer.thrust_dir_to_euler_deg(flipped)
	var new_rz: float = CADOptimizer.compute_roll_deg_for_mount_dir(new_rot.x, new_rot.y, old_md) if old_md.length_squared() > 1e-6 else 0.0
	t["rotation_deg"] = [new_rot.x, new_rot.y, new_rz]
	if old_md.length_squared() > 1e-6:
		old_md = old_md.normalized()
		t["cad_mount_dir"] = [old_md.x, old_md.y, old_md.z]
	_rebuild_preview()
	_sync_ui_from_config()


func _rotate_selected_thruster_90() -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var rx: float = float(r[0]) if r.size() > 0 else 0.0
	var new_y: float = wrapf((float(r[1]) if r.size() > 1 else 0.0) + 90.0, -180.0, 180.0)
	var rz: float = float(r[2]) if r.size() > 2 else 0.0
	t["rotation_deg"] = [rx, new_y, rz]
	var nb := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(new_y), deg_to_rad(rz)), EULER_ORDER_YXZ)
	var nup: Vector3 = (nb * Vector3.UP).normalized()
	t["cad_mount_dir"] = [nup.x, nup.y, nup.z]
	_rebuild_preview()
	_sync_ui_from_config()


func _set_selected_thruster_roll_deg(roll_deg: float) -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var rx: float = float(r[0]) if r.size() > 0 else 0.0
	var ry: float = float(r[1]) if r.size() > 1 else 0.0
	var rz: float = wrapf(roll_deg, -180.0, 180.0)
	if rz <= -179.9:
		rz = 180.0
	if absf(rz) < 0.01:
		rz = 0.0
	t["rotation_deg"] = [rx, ry, rz]
	var nb := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz)), EULER_ORDER_YXZ)
	var nup: Vector3 = (nb * Vector3.UP).normalized()
	t["cad_mount_dir"] = [nup.x, nup.y, nup.z]
	_rebuild_preview()
	_sync_ui_from_config()


func _step_selected_thruster_roll_deg(delta_deg: float) -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var cur_rz: float = float(r[2]) if r.size() > 2 else 0.0
	_set_selected_thruster_roll_deg(cur_rz + delta_deg)


func _auto_align_selected_thruster_bracket() -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	if _cad_parts.is_empty():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	var pos_v: Vector3 = ROVConfig.get_thruster_pos_local(t)
	var dir_v: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
	var hp: String = str(t.get("cad_housing_part", ""))
	var asm_root: String = CADOptimizer._extract_thruster_asm_root(hp)
	var all_set: Dictionary = {}
	var mem_set: Dictionary = {}
	for cl in _cad_clusters:
		var is_mine: bool = (not hp.is_empty() and str(cl.get("housing_part", "")) == hp)
		for mi in (cl.get("member_indices", []) as Array):
			all_set[int(mi)] = true
			if is_mine:
				mem_set[int(mi)] = true
	var m_res: Dictionary = CADOptimizer.estimate_thruster_mount_dir(pos_v, dir_v, asm_root, mem_set, _cad_parts, all_set)
	var mdir: Vector3 = m_res["mount_dir"] as Vector3
	if mdir.length_squared() < 1e-6:
		if _parts_status_lbl != null:
			_parts_status_lbl.text = "Bu motorun çevresinde CAD sabitleme plakası bulunamadı."
		return
	var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var rx: float = float(r[0]) if r.size() > 0 else 0.0
	var ry: float = float(r[1]) if r.size() > 1 else 0.0
	var new_rz: float = CADOptimizer.compute_roll_deg_for_mount_dir(rx, ry, mdir)
	t["rotation_deg"] = [rx, ry, new_rz]
	t["cad_mount_dir"] = [mdir.x, mdir.y, mdir.z]
	var bnames: Array[String] = m_res["bracket_part_names"] as Array[String]
	if not bnames.is_empty():
		t["cad_bracket_parts"] = bnames
	if _parts_status_lbl != null:
		_parts_status_lbl.text = "⌖ M%d braketi CAD plakasına hizalandı (Roll Z = %+.1f°)." % [selected_idx + 1, new_rz]
	_rebuild_preview()
	_sync_ui_from_config()


func _start_selected_thruster_blow_test() -> void:
	if selected_kind != "thruster" or selected_idx < 0 or selected_idx >= config.thrusters.size():
		return
	_blow_test_idx = selected_idx
	_blow_test_timer = 2.4
	if _blow_test_jet != null:
		var t: Dictionary = config.thrusters[selected_idx]
		var p: Array = t.get("position", [0.0, 0.0, 0.0])
		var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
		_blow_test_jet.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		_blow_test_jet.rotation_degrees = Vector3(float(r[0]), float(r[1]), float(r[2]))
		_blow_test_jet.visible = true


func open_optimization_modal() -> void:
	if _cad_opt_modal != null and not _cad_parts.is_empty():
		_cad_opt_modal.open_for_parts(_cad_parts, config.cad_optimization)


func _on_cad_optimization_confirmed(policy: Dictionary) -> void:
	config.cad_optimization = policy.duplicate(true)
	CADOptimizer.apply_visibility_policy(_cad_parts, config.cad_optimization)
	apply_parts_mass_balance()
	_rebuild_preview()
	_sync_ui_from_config()


func _on_modal_parts_highlighted(part_indices: Array[int]) -> void:
	if _highlight_wireframe == null:
		return
	if part_indices.is_empty():
		_highlight_wireframe.visible = false
		return
	var imm := ImmediateMesh.new()
	imm.surface_begin(Mesh.PRIMITIVE_LINES)
	for idx in part_indices:
		if idx < 0 or idx >= _cad_parts.size():
			continue
		var b: AABB = _cad_parts[idx].get("aabb", AABB()) as AABB
		if b.size.length() < 0.001:
			continue
		b = b.grow(0.003)
		var p0 := b.position
		var p1 := b.position + b.size
		var corners: Array[Vector3] = [
			Vector3(p0.x, p0.y, p0.z), Vector3(p1.x, p0.y, p0.z),
			Vector3(p1.x, p1.y, p0.z), Vector3(p0.x, p1.y, p0.z),
			Vector3(p0.x, p0.y, p1.z), Vector3(p1.x, p0.y, p1.z),
			Vector3(p1.x, p1.y, p1.z), Vector3(p0.x, p1.y, p1.z),
		]
		var edges := [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]]
		for e in edges:
			imm.surface_add_vertex(corners[int(e[0])])
			imm.surface_add_vertex(corners[int(e[1])])
	imm.surface_end()
	_highlight_wireframe.mesh = imm
	_highlight_wireframe.visible = true


func _populate_sample_cads() -> void:
	_sample_cad_opt.clear()
	_sample_cad_opt.add_item("-- Örnek CAD Seç --", 0)
	var samples := [
		["Taktik-6 Mitras Montaj (.3MF FreeCAD'siz)", "res://sample_cad/taktik_rov_3mf.3mf", false, -1.0],
		["Kustom-8 Mitras Full Montaj (.STEP 51 Parça)", "res://sample_cad/kustom8_mitras_full_montaj.step", false, -1.0],
		["Taktik ROV Montaj (Çok Parçalı .STEP)", "res://sample_cad/taktik_rov_montaj.step", false, -1.0],
		["X-ROV Vectored (mm, Z-Up STL)", "res://sample_cad/xrov_vectored_sasi_mm.stl", true, -1.0],
		["Mini Gözlem ROV (ASCII STL)", "res://sample_cad/mini_gozlem_rov.stl", false, -1.0],
		["Keşif Torpido ROV (OBJ+MTL)", "res://sample_cad/kesif_torpido_rov.obj", false, -1.0],
	]
	for i in range(samples.size()):
		_sample_cad_opt.add_item(str(samples[i][0]), i + 1)
		_sample_cad_opt.set_item_metadata(i + 1, samples[i])


func _on_files_dropped(files: PackedStringArray) -> void:
	if not visible or files.is_empty():
		return
	var cad_exts := ["glb", "gltf", "3mf", "step", "stp", "stl", "obj"]
	var sw_exts := ["param", "parm", "apj", "hex", "bin", "cpp", "lua"]
	for fpath in files:
		var ext: String = fpath.get_extension().to_lower()
		if cad_exts.has(ext):
			switch_workshop_tab(0)
			_on_cad_file_picked(fpath)
			return
		elif sw_exts.has(ext):
			switch_workshop_tab(WorkshopTab.SOFTWARE)
			if _software_tab != null:
				_software_tab.load_software_file(fpath)
			return


func apply_parts_mass_balance() -> Dictionary:
	if _cad_parts.is_empty():
		return {}
	config.manual_hydrostatic_override = false
	var bal: Dictionary = CADImporter.compute_assembly_mass_balance(_cad_parts, config.water_density)
	var deck_bounds: Vector2 = CADOptimizer.estimate_chassis_deck_bounds_y(_cad_parts, _cad_hull_aabb)
	config.set_meta("cad_deck_bottom_y", deck_bounds.x)
	config.set_meta("cad_deck_top_y", deck_bounds.y)
	config.cad_base_mass_kg = maxf(0.5, float(bal["dry_mass_kg"]))
	config.cad_base_volume_l = maxf(0.2, float(bal["displaced_volume_liters"]))
	config.cad_base_cog = bal["cog_offset"] as Vector3
	config.cad_base_cob = bal["cob_offset"] as Vector3
	if config.use_modular_hydrostatics:
		config.sync_assembly_hydrostatics()
	else:
		config.dry_mass_kg = config.cad_base_mass_kg
		config.displaced_volume_liters = config.cad_base_volume_l
		config.cog_offset = config.cad_base_cog
		config.cob_offset = config.cad_base_cob
	if _parts_status_lbl != null:
		_parts_status_lbl.text = "Parçalardan Hesaplandı: %.2f kg | %.2f L | Net %+.2f kgf | BG %.1f cm" % [
			config.dry_mass_kg, config.displaced_volume_liters,
			float(bal["net_buoyancy_kgf"]), (config.cob_offset.y - config.cog_offset.y) * 100.0
		]
	_rebuild_markers_only()
	_sync_ui_from_config()
	return bal


func auto_assign_components_from_parts() -> Dictionary:
	if _cad_parts.is_empty():
		return {}
	var det: Dictionary = CADImporter.auto_detect_components_from_parts(_cad_parts, _cad_hull_aabb)
	var det_t: Array = det.get("thrusters", [])
	var det_c: Array = det.get("cameras", [])
	var det_cl: Array = det.get("thruster_clusters", [])
	config.thruster_clusters.clear()
	for cl in det_cl:
		if cl is Dictionary:
			config.thruster_clusters.append((cl as Dictionary).duplicate(true))
	_cad_clusters = config.thruster_clusters.duplicate(true)
	if not det_t.is_empty():
		config.thrusters.clear()
		for td in det_t:
			config.thrusters.append(td)
		selected_kind = "thruster"
		selected_idx = 0
	if not det_c.is_empty():
		config.cameras.clear()
		for cd in det_c:
			config.cameras.append(cd)
	var sug_fid: int = ArduSubLayoutMatcherRef.suggest_frame_for_thrusters(config.thrusters)
	if _ardusub_frame_opt != null:
		var sidx: int = _ardusub_frame_opt.get_item_index(sug_fid)
		if sidx >= 0:
			_ardusub_frame_opt.select(sidx)
		if _ardusub_match_lbl != null and not det_t.is_empty():
			var sug_name: String = _ardusub_frame_opt.get_item_text(sidx) if sidx >= 0 else ""
			_ardusub_match_lbl.visible = true
			_ardusub_match_lbl.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN)
			_ardusub_match_lbl.text = "💡 Önerilen dizilim: %s. Açılar eğriyse 'Konumları Koru & Açıları Hizala' tıklayın." % sug_name
	if _parts_status_lbl != null:
		_parts_status_lbl.text = "Akıllı Kümeleme: %d motor (nozul+pervane), %d kamera algılandı!" % [det_t.size(), det_c.size()]
	_rebuild_preview()
	_sync_ui_from_config()
	return det


func apply_ardusub_layout_match(frame_id: int) -> Dictionary:
	if config == null:
		return {"ok": false}
	var res: Dictionary = ArduSubLayoutMatcherRef.apply_frame_layout_preserving_positions(config.thrusters, frame_id)
	if not bool(res.get("ok", false)):
		if _ardusub_match_lbl != null:
			_ardusub_match_lbl.visible = true
			_ardusub_match_lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
			_ardusub_match_lbl.text = str(res.get("message", "Eşleştirme başarısız."))
		return res
	var new_t: Array[Dictionary] = []
	for td in (res.get("thrusters", []) as Array):
		if td is Dictionary:
			new_t.append(td as Dictionary)
	config.thrusters = new_t
	config.ardusub_software["frame_config"] = frame_id
	if _ardusub_match_lbl != null:
		_ardusub_match_lbl.visible = true
		_ardusub_match_lbl.add_theme_color_override(
			"font_color",
			CockpitTheme.GREEN_BRIGHT if int(res["matched_count"]) == int(res["expected_count"]) else CockpitTheme.AMBER_WARN
		)
		_ardusub_match_lbl.text = str(res.get("message", ""))
	if _parts_status_lbl != null:
		_parts_status_lbl.text = str(res.get("message", ""))
	selected_kind = "thruster"
	selected_idx = 0
	_rebuild_preview()
	_sync_ui_from_config()
	return res


func _rebuild_parts_ui() -> void:
	if _parts_section == null or _parts_rows_box == null:
		return
	for ch in _parts_rows_box.get_children():
		ch.queue_free()
	_parts_section.visible = not _cad_parts.is_empty()
	if _cad_parts.is_empty():
		return

	if _parts_status_lbl != null and _parts_status_lbl.text.is_empty():
		_parts_status_lbl.text = "%d alt parça algılandı. Malzeme seçin veya MOTOR/KAMERA atayın." % _cad_parts.size()

	# Group identical decoded base names so repeated fasteners/hardware show as "İsim × N"
	var group_order: Array[String] = []
	var groups: Dictionary = {}
	for i in range(_cad_parts.size()):
		var p: Dictionary = _cad_parts[i]
		# Keep Parts Material list tidy by skipping hidden micro-fasteners (still editable via Optimization Modal!)
		if int(p.get("vis_class", 0)) == CADOptimizer.PartVisClass.HIDE_FASTENER and not bool(p.get("render_visible", true)):
			continue
		var raw_name: String = str(p.get("name", "PARCA_%d" % (i + 1)))
		var decoded_full: String = CADOptimizer.decode_iso10303_escapes(raw_name)
		var leaf: String = decoded_full.substr(decoded_full.rfind("/") + 1) if decoded_full.rfind("/") >= 0 else decoded_full
		var base_name: String = leaf
		var colon_i: int = base_name.rfind(":")
		if colon_i > 0:
			var suffix_s: String = base_name.substr(colon_i + 1).strip_edges()
			if suffix_s.is_valid_int():
				base_name = base_name.substr(0, colon_i).strip_edges()
		var encl_tag: String = " [İÇ]" if int(p.get("role_physics", 0)) == CADOptimizer.PhysicsRole.ENCLOSED_MASS_ONLY else ""
		var gkey: String = "%s|%s|%d" % [base_name, encl_tag, int(p.get("material_preset_idx", 2))]
		if not groups.has(gkey):
			group_order.append(gkey)
			groups[gkey] = {
				"base_name": base_name,
				"encl_tag": encl_tag,
				"indices": [],
				"vol_l": 0.0,
				"sample_names": [],
			}
		var g: Dictionary = groups[gkey] as Dictionary
		(g["indices"] as Array).append(i)
		g["vol_l"] = float(g["vol_l"]) + float(p.get("volume_liters", 0.0))
		if (g["sample_names"] as Array).size() < 4:
			(g["sample_names"] as Array).append(decoded_full)

	for gkey in group_order:
		var g: Dictionary = groups[gkey] as Dictionary
		var indices: Array = g["indices"] as Array
		var first_idx: int = int(indices[0])
		var first_p: Dictionary = _cad_parts[first_idx]
		var base_name: String = str(g["base_name"])
		var encl_tag: String = str(g["encl_tag"])
		var vol_l: float = float(g["vol_l"])
		var cnt: int = indices.size()
		var first_name: String = CADOptimizer.decode_iso10303_escapes(str(first_p.get("name", base_name)))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)

		var lbl := Label.new()
		lbl.text = ("%s × %d%s (%.2fL)" % [base_name, cnt, encl_tag, vol_l]) if cnt > 1 else ("%s%s (%.2fL)" % [base_name, encl_tag, vol_l])
		lbl.tooltip_text = "\n".join(PackedStringArray(g["sample_names"] as Array))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size = Vector2(92, 0)
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.add_theme_font_size_override("font_size", 10)
		row.add_child(lbl)

		var mat_opt := OptionButton.new()
		mat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mat_opt.custom_minimum_size = Vector2(76, 0)
		mat_opt.clip_text = true
		mat_opt.add_theme_font_size_override("font_size", 10)
		for mp_i in range(CADImporter.MATERIAL_PRESETS.size()):
			var mp: Dictionary = CADImporter.MATERIAL_PRESETS[mp_i]
			mat_opt.add_item(str(mp["label"]).split(" (")[0], mp_i)
		mat_opt.select(clampi(int(first_p.get("material_preset_idx", 2)), 0, CADImporter.MATERIAL_PRESETS.size() - 1))
		var grp_indices: Array = indices.duplicate()
		mat_opt.item_selected.connect(func(sel_m: int):
			var d_val: float = float(CADImporter.MATERIAL_PRESETS[sel_m]["density"])
			for p_idx_v in grp_indices:
				var pi: int = int(p_idx_v)
				_cad_parts[pi]["material_preset_idx"] = sel_m
				_cad_parts[pi]["density_kg_m3"] = d_val
				var pn_k: String = "%s::%s" % [config.cad_file_path, str(_cad_parts[pi].get("name", ""))]
				_part_density_cache[pn_k] = [sel_m, d_val]
		)
		row.add_child(mat_opt)

		var pbr_opt := OptionButton.new()
		pbr_opt.custom_minimum_size = Vector2(66, 0)
		pbr_opt.clip_text = true
		pbr_opt.tooltip_text = "Bu parça grubunun PBR yüzey / boyasını seç"
		pbr_opt.add_theme_font_size_override("font_size", 10)
		var short_finishes := [
			["auto", "🎨 Oto"],
			["hull_paint", "Kaporta"],
			["alu_silver", "Alu 6061"],
			["alu_black", "Elok.Siyah"],
			["alu_titanium", "Titanyum"],
			["alu_red", "Elok.Kızıl"],
			["alu_blue", "Elok.Mavi"],
			["stainless", "Çelik 316"],
			["carbon", "Karbon"],
			["foam_paint", "Köpük"],
			["foam_yellow", "Sarı Köpük"],
			["acrylic_clear", "Akrilik"],
			["hdpe_dark", "HDPE"],
			["brass", "Pirinç"],
		]
		var ov_key: String = CADPBRPainterScript.get_base_leaf_name(str(first_p.get("name", base_name)))
		var cur_ov_map: Dictionary = config.cad_optimization.get("part_pbr_overrides", {}) as Dictionary
		var cur_fin: String = str(cur_ov_map.get(ov_key, "auto"))
		var sel_fin_i: int = 0
		for sf_i in range(short_finishes.size()):
			pbr_opt.add_item(str(short_finishes[sf_i][1]))
			pbr_opt.set_item_metadata(sf_i, str(short_finishes[sf_i][0]))
			if str(short_finishes[sf_i][0]) == cur_fin:
				sel_fin_i = sf_i
		pbr_opt.select(sel_fin_i)
		var ov_key_cap: String = ov_key
		pbr_opt.item_selected.connect(func(fi: int):
			var chosen_f: String = str(pbr_opt.get_item_metadata(fi))
			var ovs: Dictionary = config.cad_optimization.get("part_pbr_overrides", {}) as Dictionary
			if chosen_f == "auto":
				ovs.erase(ov_key_cap)
			else:
				ovs[ov_key_cap] = chosen_f
			config.cad_optimization["part_pbr_overrides"] = ovs
			_rebuild_preview()
		)
		row.add_child(pbr_opt)

		var btn_m := Button.new()
		btn_m.text = "⚙"
		btn_m.tooltip_text = "Bu parçayı İtici Motor yap"
		btn_m.pressed.connect(func():
			var td: Dictionary = CADImporter.make_thruster_from_part(_cad_parts[first_idx], config.thrusters.size())
			config.thrusters.append(td)
			selected_kind = "thruster"
			selected_idx = config.thrusters.size() - 1
			_rebuild_preview()
			_sync_ui_from_config()
		)
		row.add_child(btn_m)

		var btn_c := Button.new()
		btn_c.text = "📷"
		btn_c.tooltip_text = "Bu parçayı FPV Kamera konumu yap"
		btn_c.pressed.connect(func():
			var cent: Vector3 = _cad_parts[first_idx].get("centroid", Vector3.ZERO) as Vector3
			if config.cameras.is_empty():
				config.cameras.append({"name": first_name, "position": [cent.x, cent.y, cent.z], "tilt_deg": -5.0, "fov": 96.0})
			else:
				config.cameras[0]["position"] = [cent.x, cent.y, cent.z]
				config.cameras[0]["name"] = first_name
			selected_kind = "camera"
			selected_idx = 0
			_rebuild_preview()
			_sync_ui_from_config()
		)
		row.add_child(btn_c)

		_parts_rows_box.add_child(row)


func _post_cad_import_workflow(auto_open_modal: bool = true) -> void:
	if _cad_parts.size() > 1:
		apply_parts_mass_balance()
		var det: Dictionary = CADImporter.auto_detect_components_from_parts(_cad_parts, _cad_hull_aabb)
		if not (det.get("thrusters", []) as Array).is_empty():
			auto_assign_components_from_parts()
		var summ: Dictionary = CADOptimizer.summarize_optimization(_cad_parts, bool(config.cad_optimization.get("transparent_acrylic_tube", false)))
		if _opt_summary_btn != null:
			_opt_summary_btn.text = "⚡ Optimizasyon (%d/%d gizli, -%%%.0f üçgen)" % [
				int(summ["hidden_total"]), int(summ["total_parts"]), float(summ["savings_pct"])
			]
		if auto_open_modal and int(summ["hidden_total"]) > 0 and not DisplayServer.get_name().to_lower().contains("headless"):
			open_optimization_modal()
	else:
		config.cad_base_mass_kg = maxf(0.5, float(_last_cad_volume_l) * 0.96)
		config.cad_base_volume_l = maxf(0.5, _last_cad_volume_l)
		config.cad_base_cog = _last_cad_cob - Vector3(0.0, 0.04, 0.0)
		config.cad_base_cob = _last_cad_cob
		config.displaced_volume_liters = max(0.5, _last_cad_volume_l)
		if config.use_modular_hydrostatics:
			config.sync_assembly_hydrostatics()
	if not config.use_modular_hydrostatics:
		config.estimate_hydrodynamics_from_geometry(AABB(-config.hull_size_hint * 0.5, config.hull_size_hint), _last_cad_drag_areas)
	_sync_ui_from_config()


func _on_sample_cad_selected(idx: int) -> void:
	if idx <= 0: return
	var meta: Variant = _sample_cad_opt.get_item_metadata(idx)
	if meta is Array:
		var arr: Array = meta
		config.cad_file_path = str(arr[1])
		config.custom_design_path = ""
		config.variant_id = "cad"
		config.chassis_type = "cad"
		config.manual_hydrostatic_override = false
		config.foam_blocks.clear()
		config.ballast_weights.clear()
		config.cad_enclosures.clear()
		config.cad_optimization["replace_thrusters_with_glb"] = true
		config.cad_optimization["replace_enclosure_with_glb"] = true
		config.cad_optimization["enable_pbr_materials"] = true
		config.cad_optimization["paint_hull_override"] = false
		config.cad_optimization["hull_pbr_finish"] = "auto"
		config.cad_optimization["part_pbr_overrides"] = {}
		config.z_up_to_y_up = bool(arr[2])
		config.cad_bow_axis = "-Z"
		config.cad_up_axis = "+Y"
		config.unit_scale = float(arr[3])
		config.design_name = str(arr[0]).split(" (")[0]
		_parts_status_lbl.text = ""
		if _bom_warn_lbl != null:
			_bom_warn_lbl.visible = false
		_rebuild_preview()
		_post_cad_import_workflow(true)


func _on_cad_file_picked(path: String) -> void:
	config.cad_file_path = path
	config.custom_design_path = ""
	config.variant_id = "cad"
	config.chassis_type = "cad"
	config.manual_hydrostatic_override = false
	config.foam_blocks.clear()
	config.ballast_weights.clear()
	config.cad_enclosures.clear()
	config.cad_optimization["replace_thrusters_with_glb"] = true
	config.cad_optimization["replace_enclosure_with_glb"] = true
	config.cad_optimization["enable_pbr_materials"] = true
	config.cad_optimization["paint_hull_override"] = false
	config.cad_optimization["hull_pbr_finish"] = "auto"
	config.cad_optimization["part_pbr_overrides"] = {}
	config.cameras.clear()
	config.lights.clear()
	config.design_name = path.get_file().get_basename()
	config.unit_scale = -1.0
	config.z_up_to_y_up = false
	config.cad_bow_axis = "-Z"
	config.cad_up_axis = "+Y"
	_parts_status_lbl.text = ""
	if _orient_hint_lbl != null:
		_orient_hint_lbl.visible = true
		_orient_hint_lbl.text = "1) Turuncu BURUN (-Z) ve yeşil ÜST (+Y) oklarını kontrol edin. Yan yatıksa ±90° döndürüp 'Yönü Onayla & Motorları Tara' tıklayın."
	if _bom_warn_lbl != null:
		_bom_warn_lbl.visible = false
	_rebuild_preview()
	_post_cad_import_workflow(true)
	_ensure_default_cad_cam_and_lights()


func _ensure_default_cad_cam_and_lights() -> void:
	var hs: Vector3 = _cad_hull_aabb.size if _cad_hull_aabb.size.length() > 0.05 else Vector3(0.36, 0.18, 0.42)
	var half_x: float = maxf(0.08, hs.x * 0.5)
	var half_y: float = maxf(0.05, hs.y * 0.5)
	var half_z: float = maxf(0.10, hs.z * 0.5)
	if config.cameras.is_empty():
		config.cameras.append({
			"name": "Ön FPV Kamera (Varsayılan)",
			"position": [0.0, half_y * 0.25, -half_z * 0.96],
			"tilt_deg": -5.0,
			"fov": 96.0,
		})
	if config.lights.is_empty():
		for sx in [-1.0, 1.0]:
			config.lights.append({
				"name": "Ön LED %s" % ("Sağ" if sx > 0.0 else "Sol"),
				"position": [sx * half_x * 0.42, half_y * 0.20, -half_z * 0.92],
				"rotation_deg": [-6.0, 0.0, 0.0],
				"lumens": 1800.0,
				"range": 24.0,
				"angle_deg": 48.0,
				"enabled": true,
			})
	_rebuild_preview()
	_sync_ui_from_config()


static func _vec_to_nearest_axis_str(v: Vector3) -> String:
	var ax: float = absf(v.x)
	var ay: float = absf(v.y)
	var az: float = absf(v.z)
	if ax >= ay and ax >= az:
		return "+X" if v.x >= 0.0 else "-X"
	if ay >= ax and ay >= az:
		return "+Y" if v.y >= 0.0 else "-Y"
	return "+Z" if v.z >= 0.0 else "-Z"


func _apply_cad_quarter_turn(axis: Vector3, angle_rad: float) -> void:
	if config == null or config.cad_file_path.is_empty():
		return
	var old_basis: Basis = CADImporter.build_orientation_basis(config.cad_bow_axis, config.cad_up_axis, config.z_up_to_y_up)
	var step_rot := Basis(axis.normalized(), angle_rad)
	var new_basis: Basis = (step_rot * old_basis).orthonormalized()
	var inv_b: Basis = new_basis.inverse()
	config.cad_bow_axis = _vec_to_nearest_axis_str(inv_b * Vector3.FORWARD)
	config.cad_up_axis = _vec_to_nearest_axis_str(inv_b * Vector3.UP)
	config.z_up_to_y_up = false
	var delta_rot: Basis = new_basis * old_basis.inverse()
	if not delta_rot.is_equal_approx(Basis.IDENTITY):
		_rotate_config_components(delta_rot)
	_last_cad_orient_basis = new_basis
	_last_cad_path_loaded = ""
	if _orient_hint_lbl != null:
		_orient_hint_lbl.visible = true
		_orient_hint_lbl.text = "Yön güncellendi (Burun: %s, Üst: %s). Düzgünse '✓ Yönü Onayla & Motorları Tara' tıklayın." % [config.cad_bow_axis, config.cad_up_axis]
	_rebuild_preview()
	if not _cad_parts.is_empty():
		apply_parts_mass_balance()
	elif not config.manual_hydrostatic_override and config.use_modular_hydrostatics:
		config.sync_assembly_hydrostatics()
	_sync_ui_from_config()


func _confirm_orientation_and_rescan() -> void:
	if _cad_parts.is_empty():
		return
	config.cameras.clear()
	config.lights.clear()
	apply_parts_mass_balance()
	auto_assign_components_from_parts()
	_ensure_default_cad_cam_and_lights()
	if _orient_hint_lbl != null:
		_orient_hint_lbl.visible = false


func _on_cad_transform_changed(_idx: int) -> void:
	if _suppress_ui_events: return
	var old_basis: Basis = CADImporter.build_orientation_basis(config.cad_bow_axis, config.cad_up_axis, config.z_up_to_y_up)
	match _scale_opt.get_selected_id():
		0: config.unit_scale = -1.0
		1: config.unit_scale = 0.001
		2: config.unit_scale = 0.01
		3: config.unit_scale = 1.0
	if _bow_axis_opt != null and _bow_axis_opt.selected >= 0:
		config.cad_bow_axis = _bow_axis_opt.get_item_text(_bow_axis_opt.selected)
	if _up_axis_opt != null and _up_axis_opt.selected >= 0:
		config.cad_up_axis = _up_axis_opt.get_item_text(_up_axis_opt.selected)
	config.z_up_to_y_up = _zup_chk.button_pressed
	config.auto_center = _center_chk.button_pressed
	var new_basis: Basis = CADImporter.build_orientation_basis(config.cad_bow_axis, config.cad_up_axis, config.z_up_to_y_up)
	var delta_rot: Basis = new_basis * old_basis.inverse()
	if not delta_rot.is_equal_approx(Basis.IDENTITY):
		_rotate_config_components(delta_rot)
	_last_cad_orient_basis = new_basis
	_last_cad_path_loaded = ""
	_rebuild_preview()
	if not _cad_parts.is_empty():
		apply_parts_mass_balance()
	elif not config.manual_hydrostatic_override and config.use_modular_hydrostatics:
		config.sync_assembly_hydrostatics()
	_sync_ui_from_config()


func _rotate_config_components(delta_rot: Basis) -> void:
	if config == null:
		return
	for t in config.thrusters:
		var p: Array = t.get("position", [0.0, 0.0, 0.0])
		if p.size() >= 3:
			var np: Vector3 = delta_rot * Vector3(float(p[0]), float(p[1]), float(p[2]))
			t["position"] = [np.x, np.y, np.z]
		var r: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
		var rx: float = float(r[0]) if r.size() > 0 else 0.0
		var ry: float = float(r[1]) if r.size() > 1 else 0.0
		var rz: float = float(r[2]) if r.size() > 2 else 0.0
		var tb := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz)), EULER_ORDER_YXZ)
		var old_md := Vector3.ZERO
		var md_raw: Variant = t.get("cad_mount_dir", null)
		if md_raw is Array and (md_raw as Array).size() >= 3:
			old_md = Vector3(float(md_raw[0]), float(md_raw[1]), float(md_raw[2]))
		elif absf(rz) > 1.0:
			old_md = tb * Vector3.UP
		var new_dir: Vector3 = (delta_rot * (tb * Vector3.FORWARD)).normalized()
		var new_eu: Vector3 = CADOptimizer.thrust_dir_to_euler_deg(new_dir)
		var new_rz: float = 0.0
		if old_md.length_squared() > 1e-6:
			var new_md: Vector3 = (delta_rot * old_md).normalized()
			new_rz = CADOptimizer.compute_roll_deg_for_mount_dir(new_eu.x, new_eu.y, new_md)
			t["cad_mount_dir"] = [new_md.x, new_md.y, new_md.z]
		t["rotation_deg"] = [new_eu.x, new_eu.y, new_rz]
	for cl in config.thruster_clusters:
		var clp: Array = cl.get("position", [0.0, 0.0, 0.0])
		if clp.size() >= 3:
			var nclp: Vector3 = delta_rot * Vector3(float(clp[0]), float(clp[1]), float(clp[2]))
			cl["position"] = [nclp.x, nclp.y, nclp.z]
		var cld: Array = cl.get("thrust_dir", [0.0, 0.0, -1.0])
		var ncld: Vector3 = (delta_rot * Vector3(float(cld[0]), float(cld[1]), float(cld[2]))).normalized() if cld.size() >= 3 else Vector3.FORWARD
		cl["thrust_dir"] = [ncld.x, ncld.y, ncld.z]
		cl["blow_dir"] = [-ncld.x, -ncld.y, -ncld.z]
		var cl_eu: Vector3 = CADOptimizer.thrust_dir_to_euler_deg(ncld)
		var cl_rz: float = 0.0
		var clm: Array = cl.get("mount_dir", [])
		if clm.size() >= 3:
			var old_clm := Vector3(float(clm[0]), float(clm[1]), float(clm[2]))
			if old_clm.length_squared() > 1e-6:
				var nclm: Vector3 = (delta_rot * old_clm).normalized()
				cl["mount_dir"] = [nclm.x, nclm.y, nclm.z]
				cl_rz = CADOptimizer.compute_roll_deg_for_mount_dir(cl_eu.x, cl_eu.y, nclm)
		cl["rotation_deg"] = [cl_eu.x, cl_eu.y, cl_rz]
	for c in config.cameras:
		var cp: Array = c.get("position", [0.0, 0.0, 0.0])
		if cp.size() >= 3:
			var ncp: Vector3 = delta_rot * Vector3(float(cp[0]), float(cp[1]), float(cp[2]))
			c["position"] = [ncp.x, ncp.y, ncp.z]
		var tilt_r: float = deg_to_rad(float(c.get("tilt_deg", -5.0)))
		var c_dir: Vector3 = (delta_rot * (Basis(Vector3.RIGHT, tilt_r) * Vector3.FORWARD)).normalized()
		c["tilt_deg"] = rad_to_deg(asin(clampf(c_dir.y, -0.99, 0.99)))
	for l in config.lights:
		var lp: Array = l.get("position", [0.0, 0.0, 0.0])
		if lp.size() >= 3:
			var nlp: Vector3 = delta_rot * Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
			l["position"] = [nlp.x, nlp.y, nlp.z]
		var lr: Array = l.get("rotation_deg", [0.0, 0.0, 0.0])
		var l_pitch_r: float = deg_to_rad(float(lr[0]) if lr.size() > 0 else 0.0)
		var l_yaw_r: float = deg_to_rad(float(lr[1]) if lr.size() > 1 else 0.0)
		var lb := Basis.from_euler(Vector3(l_pitch_r, l_yaw_r, 0.0), EULER_ORDER_YXZ)
		var l_dir: Vector3 = (delta_rot * (lb * Vector3.FORWARD)).normalized()
		var new_l_eu: Vector3 = CADOptimizer.thrust_dir_to_euler_deg(l_dir)
		l["rotation_deg"] = [new_l_eu.x, new_l_eu.y, 0.0]
	for fb in config.foam_blocks:
		var fp: Array = fb.get("position", [0.0, 0.10, 0.0])
		if fp.size() >= 3:
			var nfp: Vector3 = delta_rot * Vector3(float(fp[0]), float(fp[1]), float(fp[2]))
			fb["position"] = [nfp.x, nfp.y, nfp.z]
	for bw in config.ballast_weights:
		var bp: Array = bw.get("position", [0.0, -0.09, 0.0])
		if bp.size() >= 3:
			var nbp: Vector3 = delta_rot * Vector3(float(bp[0]), float(bp[1]), float(bp[2]))
			bw["position"] = [nbp.x, nbp.y, nbp.z]
	for enc in config.cad_enclosures:
		var ec: Array = enc.get("center", [0.0, 0.0, 0.0])
		if ec.size() >= 3:
			var nec: Vector3 = delta_rot * Vector3(float(ec[0]), float(ec[1]), float(ec[2]))
			enc["center"] = [nec.x, nec.y, nec.z]
		var ea: Array = enc.get("axis", [0.0, 0.0, -1.0])
		if ea.size() >= 3:
			var nea: Vector3 = (delta_rot * Vector3(float(ea[0]), float(ea[1]), float(ea[2]))).normalized()
			enc["axis"] = [nea.x, nea.y, nea.z]


func _on_balance_edited(_v: float) -> void:
	if _suppress_ui_events: return
	config.cog_offset = Vector3(_cog_x.value, _cog_y.value, _cog_z.value)
	config.cob_offset = Vector3(_cob_x.value, _cob_y.value, _cob_z.value)
	config.manual_hydrostatic_override = true
	_rebuild_markers_only()
	_refresh_engineering_report()


func _on_viewport_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_cam_dist *= 0.9
			_update_orbit_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_cam_dist *= 1.12
			_update_orbit_camera()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if not _try_start_gizmo_drag(mb.position):
					_handle_left_click_placement(mb.position)
			elif _gizmo_dragging:
				var keep_k: String = selected_kind
				var keep_i: int = selected_idx
				_gizmo_dragging = false
				_rebuild_preview()
				selected_kind = keep_k
				selected_idx = keep_i
				_sync_ui_from_config()
				_sync_gizmo_transform()
		_last_mouse = mb.position
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		var delta: Vector2 = mm.position - _last_mouse
		_last_mouse = mm.position
		if _gizmo_dragging:
			_update_gizmo_drag(mm.position)
		elif _orbiting:
			_cam_yaw_deg -= delta.x * 0.45
			_cam_pitch_deg = clampf(_cam_pitch_deg - delta.y * 0.45, -85.0, 85.0)
			_update_orbit_camera()
		elif _panning:
			var right: Vector3 = camera_3d.global_transform.basis.x
			var up: Vector3 = camera_3d.global_transform.basis.y
			_cam_target += (-right * delta.x + up * delta.y) * (_cam_dist * 0.0018)
			_update_orbit_camera()


func _build_gizmo_handles() -> void:
	if _gizmo_root == null:
		return
	for c in _gizmo_root.get_children():
		c.queue_free()

	# Center crisp pivot sphere
	var c_mi := MeshInstance3D.new()
	var csph := SphereMesh.new()
	csph.radius = 0.014; csph.height = 0.028
	c_mi.mesh = csph
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.no_depth_test = true
	cmat.render_priority = 12
	cmat.albedo_color = Color(0.98, 0.98, 0.98)
	c_mi.material_override = cmat
	_gizmo_root.add_child(c_mi)

	var axes_spec := [
		[Vector3.RIGHT, Color(0.90, 0.16, 0.20), Vector3(0.0, 0.0, -90.0), "GizmoX"],
		[Vector3.UP, Color(0.10, 0.78, 0.44), Vector3(0.0, 0.0, 0.0), "GizmoY"],
		[Vector3.BACK, Color(0.18, 0.22, 0.25), Vector3(90.0, 0.0, 0.0), "GizmoZ"],
	]
	for spec in axes_spec:
		var axis_v: Vector3 = spec[0]
		var col: Color = spec[1]
		var rot_d: Vector3 = spec[2]
		var gname: String = str(spec[3])

		var body := StaticBody3D.new()
		body.name = gname
		body.collision_layer = 4
		body.collision_mask = 0
		body.set_meta("gizmo_axis", axis_v)

		var amat := StandardMaterial3D.new()
		amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.no_depth_test = true
		amat.render_priority = 10
		amat.albedo_color = col

		var shaft := MeshInstance3D.new()
		var scyl := CylinderMesh.new()
		scyl.top_radius = 0.0055; scyl.bottom_radius = 0.0055; scyl.height = 0.13
		shaft.mesh = scyl
		shaft.material_override = amat
		shaft.position = axis_v * 0.065
		shaft.rotation_degrees = rot_d
		body.add_child(shaft)

		var tip := MeshInstance3D.new()
		var tcyl := CylinderMesh.new()
		tcyl.top_radius = 0.001; tcyl.bottom_radius = 0.016; tcyl.height = 0.036
		tip.mesh = tcyl
		tip.material_override = amat
		tip.position = axis_v * 0.145
		tip.rotation_degrees = rot_d
		body.add_child(tip)

		# Generous invisible click capsule along the axis for effortless mouse grabbing
		var cshape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.022
		cap.height = 0.18
		cshape.shape = cap
		cshape.position = axis_v * 0.09
		cshape.rotation_degrees = rot_d
		body.add_child(cshape)

		_gizmo_root.add_child(body)


func _get_selected_component_pos() -> Variant:
	if config == null:
		return null
	if selected_kind == "thruster" and selected_idx >= 0 and selected_idx < config.thrusters.size():
		var p: Array = config.thrusters[selected_idx].get("position", [0, 0, 0])
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	elif selected_kind == "camera" and selected_idx >= 0 and selected_idx < config.cameras.size():
		var p: Array = config.cameras[selected_idx].get("position", [0, 0, 0])
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	elif selected_kind == "light" and selected_idx >= 0 and selected_idx < config.lights.size():
		var p: Array = config.lights[selected_idx].get("position", [0, 0, 0])
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	elif selected_kind == "foam" and selected_idx >= 0 and selected_idx < config.foam_blocks.size():
		var p: Array = config.foam_blocks[selected_idx].get("position", [0, 0.10, 0])
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	elif selected_kind == "ballast" and selected_idx >= 0 and selected_idx < config.ballast_weights.size():
		var p: Array = config.ballast_weights[selected_idx].get("position", [0, -0.09, 0])
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	return null


func _set_selected_component_pos(new_pos: Vector3) -> void:
	var arr := [new_pos.x, new_pos.y, new_pos.z]
	if selected_kind == "thruster" and selected_idx >= 0 and selected_idx < config.thrusters.size():
		config.thrusters[selected_idx]["position"] = arr
	elif selected_kind == "camera" and selected_idx >= 0 and selected_idx < config.cameras.size():
		config.cameras[selected_idx]["position"] = arr
	elif selected_kind == "light" and selected_idx >= 0 and selected_idx < config.lights.size():
		config.lights[selected_idx]["position"] = arr
	elif selected_kind == "foam" and selected_idx >= 0 and selected_idx < config.foam_blocks.size():
		config.foam_blocks[selected_idx]["position"] = arr
	elif selected_kind == "ballast" and selected_idx >= 0 and selected_idx < config.ballast_weights.size():
		config.ballast_weights[selected_idx]["position"] = arr


func _sync_gizmo_transform() -> void:
	if _gizmo_root == null:
		return
	var pos_v: Variant = _get_selected_component_pos()
	var hide_for_clean_balance: bool = (
		_active_tab_idx == WorkshopTab.BALANCE
		and selected_kind == "thruster"
		and config != null
		and config.cad_file_path.is_empty()
		and ROVAssetLoader.has_builtin_glb(config.variant_id)
	)
	if pos_v is Vector3 and not hide_for_clean_balance:
		_gizmo_root.visible = true
		_gizmo_root.position = pos_v as Vector3
	else:
		_gizmo_root.visible = false


static func _closest_axis_t(ray_o: Vector3, ray_d: Vector3, axis_o: Vector3, axis_d: Vector3) -> float:
	var w0: Vector3 = axis_o - ray_o
	var a: float = axis_d.dot(axis_d)
	var b: float = axis_d.dot(ray_d)
	var c: float = ray_d.dot(ray_d)
	var d: float = axis_d.dot(w0)
	var e: float = ray_d.dot(w0)
	var denom: float = a * c - b * b
	if absf(denom) < 1e-5:
		return 0.0
	return (b * e - c * d) / denom


func _try_start_gizmo_drag(viewport_local_pos: Vector2) -> bool:
	if camera_3d == null or _gizmo_root == null or not _gizmo_root.visible:
		return false
	var global_mouse: Vector2 = _viewport_area.get_global_transform_with_canvas() * viewport_local_pos
	var origin: Vector3 = camera_3d.project_ray_origin(global_mouse)
	var dir: Vector3 = camera_3d.project_ray_normal(global_mouse)
	var space := camera_3d.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 25.0, 4)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return false
	var col_obj: Object = hit.get("collider")
	if col_obj == null or not col_obj.has_meta("gizmo_axis"):
		return false
	var start_v: Variant = _get_selected_component_pos()
	if not (start_v is Vector3):
		return false
	_gizmo_dragging = true
	_gizmo_axis = (col_obj.get_meta("gizmo_axis") as Vector3).normalized()
	_gizmo_start_pos = start_v as Vector3
	_gizmo_start_t = _closest_axis_t(origin, dir, _gizmo_start_pos, _gizmo_axis)
	return true


func _update_gizmo_drag(viewport_local_pos: Vector2) -> void:
	if camera_3d == null:
		return
	var global_mouse: Vector2 = _viewport_area.get_global_transform_with_canvas() * viewport_local_pos
	var origin: Vector3 = camera_3d.project_ray_origin(global_mouse)
	var dir: Vector3 = camera_3d.project_ray_normal(global_mouse)
	var cur_t: float = _closest_axis_t(origin, dir, _gizmo_start_pos, _gizmo_axis)
	var delta_t: float = cur_t - _gizmo_start_t
	var new_pos: Vector3 = (_gizmo_start_pos + _gizmo_axis * delta_t).clamp(
		Vector3(-_pos_spin_bound, -_pos_spin_bound, -_pos_spin_bound),
		Vector3(_pos_spin_bound, _pos_spin_bound, _pos_spin_bound)
	)
	new_pos = Vector3(snappedf(new_pos.x, 0.002), snappedf(new_pos.y, 0.002), snappedf(new_pos.z, 0.002))

	_set_selected_component_pos(new_pos)
	_gizmo_root.position = new_pos
	if _selected_visual_node != null and is_instance_valid(_selected_visual_node):
		_selected_visual_node.position = new_pos
	if (selected_kind == "foam" or selected_kind == "ballast" or selected_kind == "light") and config.use_modular_hydrostatics:
		config.sync_assembly_hydrostatics()
		_rebuild_markers_only()
		if _balance_tab != null and _balance_tab.visible:
			_balance_tab.refresh_all()

	_suppress_ui_events = true
	_pos_x.value = new_pos.x
	_pos_y.value = new_pos.y
	_pos_z.value = new_pos.z
	_suppress_ui_events = false
	_refresh_engineering_report()


func _handle_left_click_placement(viewport_local_pos: Vector2) -> void:
	if active_tool == PlaceTool.SELECT_ONLY or camera_3d == null:
		return
	var global_mouse: Vector2 = _viewport_area.get_global_transform_with_canvas() * viewport_local_pos
	var origin: Vector3 = camera_3d.project_ray_origin(global_mouse)
	var dir: Vector3 = camera_3d.project_ray_normal(global_mouse)
	var space := camera_3d.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 20.0, 2)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return

	var hit_pos: Vector3 = hit["position"]
	var hit_nrm: Vector3 = hit["normal"]
	var place_pos: Vector3 = hit_pos + hit_nrm * 0.025

	if active_tool == PlaceTool.GRAB_CAD_THRUSTER:
		if not _cad_parts.is_empty():
			var cl: Dictionary = CADOptimizer.grab_thruster_sphere(hit_pos, _cad_parts, _cad_hull_aabb, 0.085)
			if not cl.is_empty():
				cl["motor_num"] = config.thrusters.size() + 1
				config.thruster_clusters.append(cl)
				var built: Array[Dictionary] = CADOptimizer.build_thrusters_from_clusters([cl])
				if not built.is_empty():
					var td: Dictionary = built[0]
					td["motor_num"] = config.thrusters.size() + 1
					config.thrusters.append(td)
					selected_kind = "thruster"
					selected_idx = config.thrusters.size() - 1
					if _parts_status_lbl != null:
						_parts_status_lbl.text = "🎯 Küre Yakalama: %s (%d parça) M%d olarak eklendi!" % [
							str(cl["label"]), (cl["member_indices"] as Array).size(), int(td["motor_num"])
						]
	elif active_tool == PlaceTool.PLACE_THRUSTER:
		var idx_n: int = config.thrusters.size() + 1
		config.thrusters.append(ROVConfig.make_thruster("M%d Yüzey" % idx_n, place_pos, Vector3.ZERO, 5.25, 4.10, 24.0, false, 1, "T200"))
		if mirror_symmetry and absf(place_pos.x) > 0.03:
			var mirror_pos := Vector3(-place_pos.x, place_pos.y, place_pos.z)
			config.thrusters.append(ROVConfig.make_thruster("M%d İkiz" % (idx_n + 1), mirror_pos, Vector3.ZERO, 5.25, 4.10, 24.0, false, -1, "T200"))
		selected_kind = "thruster"; selected_idx = config.thrusters.size() - 1
	elif active_tool == PlaceTool.PLACE_CAMERA:
		if config.cameras.is_empty():
			config.cameras.append({"name": "Ana FPV Kamera", "position": [place_pos.x, place_pos.y, place_pos.z], "tilt_deg": -5.0, "fov": 92.0})
		else:
			config.cameras[0]["position"] = [place_pos.x, place_pos.y, place_pos.z]
		selected_kind = "camera"; selected_idx = 0
	elif active_tool == PlaceTool.PLACE_LIGHT:
		config.lights.append({
			"name": "Fener %d" % (config.lights.size() + 1),
			"position": [place_pos.x, place_pos.y, place_pos.z],
			"rotation_deg": [-6.0, 0.0, 0.0],
			"lumens": 1800.0, "range": 24.0, "angle_deg": 46.0, "enabled": true,
		})
		if mirror_symmetry and absf(place_pos.x) > 0.03:
			config.lights.append({
				"name": "Fener %d İkiz" % (config.lights.size() + 1),
				"position": [-place_pos.x, place_pos.y, place_pos.z],
				"rotation_deg": [-6.0, 0.0, 0.0],
				"lumens": 1800.0, "range": 24.0, "angle_deg": 46.0, "enabled": true,
			})
		selected_kind = "light"; selected_idx = config.lights.size() - 1
	elif active_tool == PlaceTool.PLACE_BALLAST:
		var sp_b := _balance_tab.get_selected_ballast_spec() if _balance_tab != null else {"mass_kg": _pending_ballast_mass_kg, "material": _pending_ballast_mat}
		var m_kg_b: float = float(sp_b["mass_kg"])
		var mat_b: String = str(sp_b["material"])
		var mg_b: int = int(roundf(m_kg_b * 1000.0))
		config.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight(
			"bw_%d" % (config.ballast_weights.size() + 1), "%dg %s" % [mg_b, mat_b], place_pos, m_kg_b, mat_b
		))
		var use_sym: bool = _balance_tab.is_ballast_symmetry_enabled() if (_active_tab_idx == WorkshopTab.BALANCE and _balance_tab != null) else mirror_symmetry
		if use_sym and absf(place_pos.x) > 0.03:
			config.ballast_weights.append(HydrostaticAssemblySolver.make_ballast_weight(
				"bw_%d" % (config.ballast_weights.size() + 1), "%dg İkiz (%s)" % [mg_b, mat_b],
				Vector3(-place_pos.x, place_pos.y, place_pos.z), m_kg_b, mat_b
			))
		if config.use_modular_hydrostatics:
			config.sync_assembly_hydrostatics()
		selected_kind = "ballast"; selected_idx = config.ballast_weights.size() - 1
		active_tool = PlaceTool.SELECT_ONLY

	_rebuild_preview()
	_sync_ui_from_config()


func _rebuild_preview() -> void:
	if _preview_root == null or config == null:
		return
	for c in _preview_root.get_children():
		c.queue_free()
	for c in _raycast_body.get_children():
		c.queue_free()

	var hull_aabb := AABB(Vector3(-0.18, -0.12, -0.24), Vector3(0.36, 0.24, 0.48))
	var loaded_cad: bool = false
	var cad_prop_meshes: Dictionary = {}
	_workshop_prop_nodes.clear()

	if not config.cad_file_path.is_empty() and FileAccess.file_exists(config.cad_file_path):
		var res: Dictionary = CADImporter.load_cad_file(
			config.cad_file_path, config.unit_scale, config.z_up_to_y_up, config.auto_center,
			config.hull_color, config.cad_bow_axis, config.cad_up_axis
		)
		if bool(res.get("ok", false)):
			var raw_parts: Variant = res.get("parts", [])
			_cad_parts.clear()
			if raw_parts is Array:
				for p_item in raw_parts:
					if p_item is Dictionary:
						var pd: Dictionary = (p_item as Dictionary).duplicate(true)
						var p_key: String = "%s::%s" % [config.cad_file_path, str(pd.get("name", ""))]
						if _part_density_cache.has(p_key):
							var ov: Array = _part_density_cache[p_key]
							pd["material_preset_idx"] = int(ov[0])
							pd["density_kg_m3"] = float(ov[1])
						_cad_parts.append(pd)

			var opt_sum: Dictionary = CADOptimizer.apply_visibility_policy(_cad_parts, config.cad_optimization)
			var active_clusters: Array[Dictionary] = config.thruster_clusters
			if active_clusters.is_empty():
				for cl in res.get("thruster_clusters", []):
					if cl is Dictionary:
						active_clusters.append(cl as Dictionary)
			_cad_clusters = active_clusters

			var det_encl: Array[Dictionary] = []
			for enc_raw in res.get("detected_enclosures", []):
				if enc_raw is Dictionary:
					det_encl.append((enc_raw as Dictionary).duplicate(true))
			if not det_encl.is_empty():
				config.cad_enclosures = det_encl
			var active_enclosures: Array[Dictionary] = config.cad_enclosures

			var transparent_tube: bool = bool(config.cad_optimization.get("transparent_acrylic_tube", false))
			var pbr_opts: Dictionary = CADOptimizer.build_pbr_options(config, _cad_parts.size(), active_clusters, active_enclosures)
			var batched: Dictionary = CADOptimizer.build_batched_hull_and_propellers(
				_cad_parts, active_clusters, transparent_tube, config.hull_color, pbr_opts
			)
			var batched_mesh: ArrayMesh = batched["hull_mesh"] as ArrayMesh
			cad_prop_meshes = batched["propeller_meshes"] as Dictionary
			var display_mesh: Mesh = batched_mesh if batched_mesh.get_surface_count() > 0 else (res["mesh"] as Mesh)

			var mi := MeshInstance3D.new()
			mi.mesh = display_mesh
			_preview_root.add_child(mi)

			if bool(pbr_opts.get("replace_enclosure_with_glb", false)) and not active_enclosures.is_empty():
				CADOptimizer.spawn_glb_enclosures(_preview_root, active_enclosures, true)
			if _cad_encl_info_lbl != null:
				if not active_enclosures.is_empty():
					var e0: Dictionary = active_enclosures[0]
					var mat_tr: String = "Alüminyum" if str(e0.get("material", "acrylic")) == "aluminum" else "Şeffaf Akrilik"
					var glb_st: String = "Blender GLB Aktif ✔" if bool(pbr_opts.get("replace_enclosure_with_glb", false)) else "Orijinal CAD Hazne"
					_cad_encl_info_lbl.visible = true
					_cad_encl_info_lbl.text = "🧪 Algılanan Hazne (%d): %s (Ø%.0fmm × %.0fcm, %s) — %s" % [
						active_enclosures.size(), str(e0.get("label", "Tüp")),
						float(e0.get("diameter_m", 0.11)) * 1000.0, float(e0.get("length_m", 0.30)) * 100.0,
						mat_tr, glb_st
					]
				else:
					_cad_encl_info_lbl.visible = false

			var cad_ov: Dictionary = BlueROV2Model.build_cad_modular_overlays(_preview_root, config)
			hull_aabb = res["aabb"] as AABB
			_cad_hull_aabb = hull_aabb
			var deck_b_prev: Vector2 = CADOptimizer.estimate_chassis_deck_bounds_y(_cad_parts, hull_aabb)
			config.set_meta("cad_deck_bottom_y", deck_b_prev.x)
			config.set_meta("cad_deck_top_y", deck_b_prev.y)
			_last_cad_orient_basis = CADImporter.build_orientation_basis(config.cad_bow_axis, config.cad_up_axis, config.z_up_to_y_up)
			_update_position_spin_bounds(hull_aabb)
			config.detected_unit_scale = float(res.get("detected_unit_scale", 1.0))
			config.hull_size_hint = hull_aabb.size
			_last_cad_volume_l = float(res.get("wetted_volume_liters", res.get("volume_liters", 11.45)))
			_last_cad_cob = res.get("wetted_cob", res.get("centroid_cob", Vector3(0.0, 0.05, 0.0))) as Vector3
			_last_cad_drag_areas = res.get("drag_areas", Vector3.ZERO) as Vector3
			if res.has("inertia_per_kg"):
				config.inertia_override = (res["inertia_per_kg"] as Vector3) * config.dry_mass_kg

			if _last_cad_path_loaded != config.cad_file_path:
				_last_cad_path_loaded = config.cad_file_path
				_rebuild_parts_ui()
			elif _parts_section != null:
				_parts_section.visible = not _cad_parts.is_empty()

			if _opt_summary_btn != null:
				_opt_summary_btn.text = "⚡ Optimizasyon (%d/%d gizli, %d draw-call)" % [
					int(opt_sum["hidden_total"]), int(opt_sum["total_parts"]), int(batched.get("draw_call_count", 1))
				]

			var col := CollisionShape3D.new()
			col.shape = display_mesh.create_trimesh_shape()
			_raycast_body.add_child(col)

			var be_tag: String = str(res.get("step_backend", ""))
			var p_str: String = " | %d/%d parça" % [int(opt_sum["visible_parts"]), _cad_parts.size()] if _cad_parts.size() > 1 else ""
			_cad_info_lbl.text = "CAD: %s%s | %d üçg | %d DC | %.2f×%.2f×%.2f m | Islak: %.2f L%s" % [
				config.cad_file_path.get_file(), p_str, int(opt_sum["visible_triangles"]),
				int(batched.get("draw_call_count", 1)),
				hull_aabb.size.x, hull_aabb.size.y, hull_aabb.size.z,
				_last_cad_volume_l, (" [%s]" % be_tag) if not be_tag.is_empty() else ""
			]
			loaded_cad = true
		else:
			_cad_info_lbl.text = "CAD Hata: %s" % str(res.get("error", "Bilinmeyen hata"))

	var is_builtin_glb: bool = false
	var embedded_thrusters: Array = []

	if not loaded_cad:
		_cad_parts.clear()
		_last_cad_path_loaded = ""
		if _parts_section != null:
			_parts_section.visible = false
		var def_res: Dictionary = BlueROV2Model.build_vehicle(config)
		var def_node: Node3D = def_res["node"] as Node3D
		_preview_root.add_child(def_node)
		hull_aabb = def_res["aabb"] as AABB
		_cad_hull_aabb = hull_aabb
		_update_position_spin_bounds(hull_aabb)
		var col_aabb: AABB = def_res.get("collision_aabb", hull_aabb) as AABB
		is_builtin_glb = bool(def_res.get("is_builtin_glb", false))
		var emb_v: Variant = def_res.get("embedded_thrusters", [])
		if emb_v is Array:
			embedded_thrusters = emb_v as Array
		_last_cad_volume_l = float(def_res.get("volume_liters", config.displaced_volume_liters))
		_last_cad_cob = config.cob_offset
		_last_cad_drag_areas = Vector3.ZERO
		var box_col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = col_aabb.size
		box_col.shape = bs
		box_col.position = col_aabb.get_center()
		_raycast_body.add_child(box_col)
		if config.cad_file_path.is_empty():
			var kind_lbl: String = "3B Blender %s Gövde" if is_builtin_glb else "Parametrik %s Şasi"
			_cad_info_lbl.text = (kind_lbl + " (%.2f×%.2f×%.2f m). Sol tıkla yüzeye motor/fener monte edebilirsiniz.") % [
				config.chassis_type.to_upper(), hull_aabb.size.x, hull_aabb.size.y, hull_aabb.size.z
			]

	# Thruster Previews + Dual Verification Arrows (Blue Blow Flow / Green Thrust) + M1..MN Badges
	_selected_visual_node = null
	var swap_glb_thr: bool = loaded_cad and bool(config.cad_optimization.get("replace_thrusters_with_glb", false))
	for i in range(config.thrusters.size()):
		var t: Dictionary = config.thrusters[i]
		var is_sel: bool = (selected_kind == "thruster" and selected_idx == i)
		var cad_prop_key: String = str(t.get("cad_propeller_part", ""))
		var is_cad_backed: bool = loaded_cad and (bool(t.get("from_cad_cluster", false)) or (not cad_prop_key.is_empty() and cad_prop_meshes.has(cad_prop_key)))
		var pod: Node3D
		var prop_n: Node3D = null
		var used_builtin: bool = false

		if is_builtin_glb and i < embedded_thrusters.size():
			var em: Dictionary = embedded_thrusters[i] as Dictionary
			var mount: Node3D = em.get("mount") as Node3D
			if mount != null and is_instance_valid(mount):
				var m_xf: Transform3D = ROVAssetLoader.local_transform_in(mount, _preview_root)
				var cfg_pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
				if m_xf.origin.distance_to(cfg_pos) <= 0.14:
					pod = Node3D.new()
					pod.position = m_xf.origin
					var tr_b: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
					pod.rotation_degrees = Vector3(float(tr_b[0]), float(tr_b[1]), float(tr_b[2]))
					pod.set_meta("is_thruster_overlay", true)
					pod.visible = (_active_tab_idx != WorkshopTab.BALANCE)
					prop_n = em.get("propeller") as Node3D
					used_builtin = true
				else:
					mount.visible = false

		if used_builtin:
			pass
		elif swap_glb_thr:
			var mdl_g: String = str(t.get("model", t.get("brand", "T200")))
			var diam_g: float = CADOptimizer.estimate_thruster_target_diameter(t, _cad_clusters) if is_cad_backed else -1.0
			var gres: Dictionary = ROVAssetLoader.build_standalone_thruster(mdl_g, diam_g)
			if bool(gres.get("ok", false)) and gres.get("pod") is Node3D:
				pod = gres["pod"] as Node3D
				var tp_g: Array = t.get("position", [0.0, 0.0, 0.0])
				var tr_g: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
				pod.position = Vector3(float(tp_g[0]), float(tp_g[1]), float(tp_g[2]))
				pod.rotation_degrees = Vector3(float(tr_g[0]), float(tr_g[1]), float(tr_g[2]))
				prop_n = gres.get("propeller") as Node3D
			else:
				var fb_res: Dictionary = BlueROV2Model.build_t200_pod(t, false)
				pod = fb_res["pod"] as Node3D
				prop_n = fb_res.get("propeller") as Node3D
		elif is_cad_backed:
			pod = Node3D.new()
			var tp: Array = t.get("position", [0.0, 0.0, 0.0])
			var tr: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
			pod.position = Vector3(float(tp[0]), float(tp[1]), float(tp[2]))
			pod.rotation_degrees = Vector3(float(tr[0]), float(tr[1]), float(tr[2]))
			prop_n = Node3D.new()
			pod.add_child(prop_n)
			if cad_prop_meshes.has(cad_prop_key):
				var pm_info: Dictionary = cad_prop_meshes[cad_prop_key]
				var pmi := MeshInstance3D.new()
				pmi.mesh = pm_info["mesh"] as ArrayMesh
				var inv_b: Basis = pod.basis.inverse()
				pmi.basis = inv_b
				pmi.position = inv_b * ((pm_info["pivot"] as Vector3) - pod.position)
				prop_n.add_child(pmi)
		else:
			var pod_res: Dictionary = BlueROV2Model.build_t200_pod(t, false)
			pod = pod_res["pod"] as Node3D
			prop_n = pod_res.get("propeller") as Node3D

		_workshop_prop_nodes.append(prop_n)
		_attach_thruster_verification_visuals(pod, i + 1, is_sel)
		if is_sel:
			_selected_visual_node = pod
		_preview_root.add_child(pod)

	for i in range(config.cameras.size()):
		var cam_d: Dictionary = config.cameras[i]
		var p_arr: Array = cam_d.get("position", [0.0, 0.0, -0.22])
		var cam_m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.045, 0.036, 0.045)
		cam_m.mesh = bm
		cam_m.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		cam_m.rotation_degrees = Vector3(float(cam_d.get("tilt_deg", -5.0)), 0.0, 0.0)
		var is_cam_sel: bool = (selected_kind == "camera" and selected_idx == i)
		cam_m.material_override = PBRMaterials.get_emissive_led(CockpitTheme.RED_BRIGHT if is_cam_sel else CockpitTheme.GREEN_BRIGHT, 1.4)
		if is_builtin_glb:
			cam_m.visible = is_cam_sel
		if is_cam_sel:
			_selected_visual_node = cam_m
		_preview_root.add_child(cam_m)

	for i in range(config.lights.size()):
		var ld: Dictionary = config.lights[i]
		var lp: Array = ld.get("position", [0.0, 0.0, -0.2])
		var lr: Array = ld.get("rotation_deg", [0.0, 0.0, 0.0])
		var lm := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.018; cm.bottom_radius = 0.024; cm.height = 0.04
		lm.mesh = cm
		lm.position = Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
		var pitch_r: float = deg_to_rad(float(lr[0]) if lr.size() > 0 else 0.0)
		var yaw_r: float = deg_to_rad(float(lr[1]) if lr.size() > 1 else 0.0)
		lm.basis = Basis.from_euler(Vector3(pitch_r, yaw_r, 0.0), EULER_ORDER_YXZ) * Basis(Vector3.RIGHT, PI * 0.5)
		var is_l_sel: bool = (selected_kind == "light" and selected_idx == i)
		lm.material_override = PBRMaterials.get_emissive_led(CockpitTheme.RED_BRIGHT if is_l_sel else Color(0.95, 1.0, 0.85), 1.8)
		if is_builtin_glb:
			lm.visible = is_l_sel
		if is_l_sel:
			_selected_visual_node = lm
		_preview_root.add_child(lm)

	_rebuild_markers_only()
	_rebuild_cad_orientation_axes(hull_aabb, loaded_cad)
	_sync_gizmo_transform()
	config_changed.emit(config)


func _rebuild_cad_orientation_axes(hull_aabb: AABB, show_axes: bool) -> void:
	if _orient_axes_root == null:
		return
	for ch in _orient_axes_root.get_children():
		ch.queue_free()
	_orient_axes_root.visible = show_axes and (_active_tab_idx == WorkshopTab.MECHANICS)
	if not show_axes:
		return
	var reach: float = clampf(maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)) * 0.72, 0.28, 1.4)
	var specs := [
		[Vector3.FORWARD, Color(1.0, 0.56, 0.12), Vector3(-90.0, 0.0, 0.0), "BURUN (-Z)"],
		[Vector3.UP, Color(0.20, 0.92, 0.48), Vector3(0.0, 0.0, 0.0), "ÜST (+Y)"],
		[Vector3.RIGHT, Color(0.24, 0.80, 1.0), Vector3(0.0, 0.0, -90.0), "SAĞ (+X)"],
	]
	for sp in specs:
		var dir_v: Vector3 = sp[0]
		var col: Color = sp[1]
		var rot_d: Vector3 = sp[2]
		var lbl_txt: String = str(sp[3])

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mat.render_priority = 11
		mat.albedo_color = col

		var shaft := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.0036
		cyl.bottom_radius = 0.0036
		cyl.height = reach
		shaft.mesh = cyl
		shaft.material_override = mat
		shaft.position = dir_v * (reach * 0.5)
		shaft.rotation_degrees = rot_d
		_orient_axes_root.add_child(shaft)

		var tip := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0008
		cone.bottom_radius = 0.0125
		cone.height = 0.034
		tip.mesh = cone
		tip.material_override = mat
		tip.position = dir_v * (reach + 0.016)
		tip.rotation_degrees = rot_d
		_orient_axes_root.add_child(tip)

		var l3 := Label3D.new()
		l3.text = lbl_txt
		l3.font_size = 24
		l3.pixel_size = 0.00072
		l3.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l3.no_depth_test = true
		l3.modulate = col
		l3.outline_size = 5
		l3.outline_modulate = Color(0.02, 0.04, 0.07, 0.92)
		l3.position = dir_v * (reach + 0.068)
		_orient_axes_root.add_child(l3)


func _rebuild_markers_only() -> void:
	for old in _preview_root.get_children():
		if old.name == "BalanceMarkers":
			old.queue_free()

	var grp := Node3D.new()
	grp.name = "BalanceMarkers"

	var sph := SphereMesh.new()
	sph.radius = 0.017; sph.height = 0.034

	var m_cog := PBRMaterials.get_emissive_led(CockpitTheme.RED_BRIGHT, 2.0).duplicate() as StandardMaterial3D
	m_cog.no_depth_test = true
	var sg := MeshInstance3D.new()
	sg.mesh = sph; sg.material_override = m_cog; sg.position = config.cog_offset
	grp.add_child(sg)

	var m_cob := PBRMaterials.get_emissive_led(CockpitTheme.GREEN_BRIGHT, 2.0).duplicate() as StandardMaterial3D
	m_cob.no_depth_test = true
	var sb := MeshInstance3D.new()
	sb.mesh = sph; sb.material_override = m_cob; sb.position = config.cob_offset
	grp.add_child(sb)

	var imm := ImmediateMesh.new()
	var line := MeshInstance3D.new()
	line.mesh = imm
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.no_depth_test = true
	lmat.albedo_color = CockpitTheme.GREEN_BRIGHT if config.cob_offset.y > config.cog_offset.y else CockpitTheme.RED_BRIGHT
	line.material_override = lmat
	imm.surface_begin(Mesh.PRIMITIVE_LINES)
	imm.surface_add_vertex(config.cog_offset)
	imm.surface_add_vertex(config.cob_offset)
	imm.surface_end()
	grp.add_child(line)
	_preview_root.add_child(grp)


func _update_position_spin_bounds(hull_aabb: AABB) -> void:
	var half_ext: float = maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)) * 0.5
	var next_bound: float = maxf(1.5, half_ext * 1.3)
	_pos_spin_bound = next_bound
	var prev_sup: bool = _suppress_ui_events
	_suppress_ui_events = true
	for sp in [_cog_x, _cog_y, _cog_z, _cob_x, _cob_y, _cob_z, _pos_x, _pos_y, _pos_z]:
		if sp != null:
			if not is_equal_approx(sp.min_value, -next_bound):
				sp.min_value = -next_bound
			if not is_equal_approx(sp.max_value, next_bound):
				sp.max_value = next_bound
	_suppress_ui_events = prev_sup


func _sync_ui_from_config() -> void:
	_suppress_ui_events = true
	_update_position_spin_bounds(_cad_hull_aabb)
	_design_name_edit.text = config.design_name
	var arch_map := {"open_frame": 0, "heavy_work": 1, "torpedo": 2, "catamaran": 3, "micro_sphere": 4}
	_chassis_opt.select(5 + ROVConfig.EXPEDITION.keys().find(config.variant_id) if ROVConfig.EXPEDITION.has(config.variant_id) else int(arch_map.get(config.chassis_type, 0)))
	_dim_x.value = config.hull_size_hint.x
	_dim_y.value = config.hull_size_hint.y
	_dim_z.value = config.hull_size_hint.z
	_zup_chk.button_pressed = config.z_up_to_y_up
	_center_chk.button_pressed = config.auto_center
	_grip_chk.button_pressed = (config.get_front_tool_id() != "none")
	_hull_color_btn.color = config.hull_color
	var has_cad_now: bool = not config.cad_file_path.is_empty()
	if _btn_reset_hull_col != null:
		_btn_reset_hull_col.visible = has_cad_now
	if _hull_pbr_row != null:
		_hull_pbr_row.visible = has_cad_now
	if _hull_pbr_opt != null and has_cad_now:
		var hf_id: String = str(config.cad_optimization.get("hull_pbr_finish", "auto"))
		if hf_id == "auto" and bool(config.cad_optimization.get("paint_hull_override", false)):
			hf_id = "hull_paint"
		for hi in range(_hull_pbr_opt.item_count):
			if str(_hull_pbr_opt.get_item_metadata(hi)) == hf_id:
				_hull_pbr_opt.select(hi)
				break
	if _cad_glb_swap_box != null:
		_cad_glb_swap_box.visible = has_cad_now
	if _chk_swap_thrusters != null:
		_chk_swap_thrusters.set_pressed_no_signal(bool(config.cad_optimization.get("replace_thrusters_with_glb", true)))
	if _chk_swap_enclosure != null:
		_chk_swap_enclosure.set_pressed_no_signal(bool(config.cad_optimization.get("replace_enclosure_with_glb", true)))
	if _chk_cad_pbr != null:
		_chk_cad_pbr.set_pressed_no_signal(bool(config.cad_optimization.get("enable_pbr_materials", true)))
	if _bow_axis_opt != null:
		var bow_axes := ["-Z", "+Z", "+X", "-X", "+Y", "-Y"]
		var bi: int = bow_axes.find(config.cad_bow_axis)
		_bow_axis_opt.select(bi if bi >= 0 else 0)
	if _up_axis_opt != null:
		var up_axes := ["+Y", "+Z", "-Z", "-Y", "+X", "-X"]
		var ui: int = up_axes.find(config.cad_up_axis)
		_up_axis_opt.select(ui if ui >= 0 else 0)

	if config.unit_scale <= 0.0: _scale_opt.select(0)
	elif is_equal_approx(config.unit_scale, 0.001): _scale_opt.select(1)
	elif is_equal_approx(config.unit_scale, 0.01): _scale_opt.select(2)
	else: _scale_opt.select(3)

	_mass_spin.value = config.dry_mass_kg
	_vol_spin.value = config.displaced_volume_liters
	_crush_spin.value = config.crush_depth_m
	_water_opt.select(0 if config.water_density > 1010.0 else 1)

	_cog_x.value = config.cog_offset.x; _cog_y.value = config.cog_offset.y; _cog_z.value = config.cog_offset.z
	_cob_x.value = config.cob_offset.x; _cob_y.value = config.cob_offset.y; _cob_z.value = config.cob_offset.z

	_comp_list.clear()
	for i in range(config.thrusters.size()):
		var t: Dictionary = config.thrusters[i]
		var flag: String = " [ARIZALI]" if bool(t.get("failed", false)) else ""
		var sd: String = "CW" if int(t.get("spin_dir", 1)) >= 0 else "CCW"
		var item_i: int = _comp_list.add_item("⚙ %s (%s %s)%s" % [str(t.get("name", "M")), str(t.get("model", "T200")), sd, flag])
		_comp_list.set_item_metadata(item_i, ["thruster", i])
	for i in range(config.cameras.size()):
		var item_i: int = _comp_list.add_item("📷 %s" % str(config.cameras[i].get("name", "Kamera")))
		_comp_list.set_item_metadata(item_i, ["camera", i])
	for i in range(config.lights.size()):
		var item_i: int = _comp_list.add_item("☀ %s" % str(config.lights[i].get("name", "Fener")))
		_comp_list.set_item_metadata(item_i, ["light", i])

	var found_idx: int = -1
	for i in range(_comp_list.item_count):
		var meta: Array = _comp_list.get_item_metadata(i)
		if str(meta[0]) == selected_kind and int(meta[1]) == selected_idx:
			found_idx = i
			break
	var is_balance_sel_valid: bool = (
		(selected_kind == "foam" and selected_idx >= 0 and selected_idx < config.foam_blocks.size())
		or (selected_kind == "ballast" and selected_idx >= 0 and selected_idx < config.ballast_weights.size())
	)
	if found_idx < 0 and not is_balance_sel_valid and _comp_list.item_count > 0:
		found_idx = 0
		var m0: Array = _comp_list.get_item_metadata(0)
		selected_kind = str(m0[0]); selected_idx = int(m0[1])
	if found_idx >= 0:
		_comp_list.select(found_idx)

	_populate_inspector_fields()
	_suppress_ui_events = false
	_refresh_engineering_report()
	if _balance_tab != null and _balance_tab.visible:
		_balance_tab.refresh_all()


func _populate_inspector_fields() -> void:
	_thruster_props_box.visible = (selected_kind == "thruster")
	if selected_kind == "thruster" and selected_idx < config.thrusters.size():
		var t: Dictionary = config.thrusters[selected_idx]
		var p: Array = t.get("position", [0, 0, 0])
		var r: Array = t.get("rotation_deg", [0, 0, 0])
		_pos_x.value = float(p[0]); _pos_y.value = float(p[1]); _pos_z.value = float(p[2])
		_rot_x.value = float(r[0]); _rot_y.value = float(r[1]); _rot_z.value = float(r[2])
		var mdl: String = str(t.get("model", "T200"))
		var m_map := ROVConfig.THRUSTER_LIBRARY.keys()
		_motor_preset_opt.select(maxi(m_map.find(mdl), 0))
		_spin_opt.select(0 if int(t.get("spin_dir", 1)) >= 0 else 1)
		_fwd_kgf.value = float(t.get("max_thrust_fwd_kgf", 5.25))
		_rev_kgf.value = float(t.get("max_thrust_rev_kgf", 4.10))
		_max_amp.value = float(t.get("max_current_a", 24.0))
		_rev_chk.button_pressed = bool(t.get("reversed", false))
		_fail_chk.button_pressed = bool(t.get("failed", false))
	elif selected_kind == "camera" and selected_idx < config.cameras.size():
		var c: Dictionary = config.cameras[selected_idx]
		var p: Array = c.get("position", [0, 0, 0])
		_pos_x.value = float(p[0]); _pos_y.value = float(p[1]); _pos_z.value = float(p[2])
		_rot_x.value = float(c.get("tilt_deg", -5.0)); _rot_y.value = 0.0; _rot_z.value = 0.0
	elif selected_kind == "light" and selected_idx < config.lights.size():
		var l: Dictionary = config.lights[selected_idx]
		var p: Array = l.get("position", [0, 0, 0])
		var r: Array = l.get("rotation_deg", [0, 0, 0])
		_pos_x.value = float(p[0]); _pos_y.value = float(p[1]); _pos_z.value = float(p[2])
		_rot_x.value = float(r[0]); _rot_y.value = float(r[1]); _rot_z.value = float(r[2])
	elif selected_kind == "foam" and selected_idx < config.foam_blocks.size():
		var fp: Array = config.foam_blocks[selected_idx].get("position", [0, 0.1, 0])
		_pos_x.value = float(fp[0]); _pos_y.value = float(fp[1]); _pos_z.value = float(fp[2])
		_rot_x.value = 0.0; _rot_y.value = 0.0; _rot_z.value = 0.0
	elif selected_kind == "ballast" and selected_idx < config.ballast_weights.size():
		var bp: Array = config.ballast_weights[selected_idx].get("position", [0, -0.09, 0])
		_pos_x.value = float(bp[0]); _pos_y.value = float(bp[1]); _pos_z.value = float(bp[2])
		_rot_x.value = 0.0; _rot_y.value = 0.0; _rot_z.value = 0.0


func _on_component_selected(list_idx: int) -> void:
	var meta: Array = _comp_list.get_item_metadata(list_idx)
	selected_kind = str(meta[0]); selected_idx = int(meta[1])
	_suppress_ui_events = true
	_populate_inspector_fields()
	_suppress_ui_events = false
	_rebuild_preview()


func _on_selected_transform_edited(_v: float) -> void:
	if _suppress_ui_events: return
	var p := [_pos_x.value, _pos_y.value, _pos_z.value]
	var r := [_rot_x.value, _rot_y.value, _rot_z.value]
	if selected_kind == "thruster" and selected_idx < config.thrusters.size():
		config.thrusters[selected_idx]["position"] = p
		config.thrusters[selected_idx]["rotation_deg"] = r
		var nb := Basis.from_euler(Vector3(deg_to_rad(r[0]), deg_to_rad(r[1]), deg_to_rad(r[2])), EULER_ORDER_YXZ)
		var nup: Vector3 = (nb * Vector3.UP).normalized()
		config.thrusters[selected_idx]["cad_mount_dir"] = [nup.x, nup.y, nup.z]
	elif selected_kind == "camera" and selected_idx < config.cameras.size():
		config.cameras[selected_idx]["position"] = p
		config.cameras[selected_idx]["tilt_deg"] = _rot_x.value
	elif selected_kind == "light" and selected_idx < config.lights.size():
		config.lights[selected_idx]["position"] = p
		config.lights[selected_idx]["rotation_deg"] = r
	elif selected_kind == "foam" and selected_idx < config.foam_blocks.size():
		config.foam_blocks[selected_idx]["position"] = p
		if config.use_modular_hydrostatics and not config.manual_hydrostatic_override:
			config.sync_assembly_hydrostatics()
	elif selected_kind == "ballast" and selected_idx < config.ballast_weights.size():
		config.ballast_weights[selected_idx]["position"] = p
		if config.use_modular_hydrostatics and not config.manual_hydrostatic_override:
			config.sync_assembly_hydrostatics()
	_rebuild_preview()
	_refresh_engineering_report()


func _on_selected_thruster_props_edited(_v: float) -> void:
	if _suppress_ui_events or selected_kind != "thruster" or selected_idx >= config.thrusters.size():
		return
	var t: Dictionary = config.thrusters[selected_idx]
	t["max_thrust_fwd_kgf"] = _fwd_kgf.value
	t["max_thrust_rev_kgf"] = _rev_kgf.value
	t["max_current_a"] = _max_amp.value
	t["spin_dir"] = 1 if _spin_opt.selected == 0 else -1
	t["reversed"] = _rev_chk.button_pressed
	t["failed"] = _fail_chk.button_pressed
	_rebuild_preview()
	_sync_ui_from_config()


func _delete_selected_component() -> void:
	if selected_kind == "thruster" and selected_idx < config.thrusters.size():
		config.thrusters.remove_at(selected_idx)
	elif selected_kind == "light" and selected_idx < config.lights.size():
		config.lights.remove_at(selected_idx)
	selected_idx = maxi(0, selected_idx - 1)
	_rebuild_preview()
	_sync_ui_from_config()


func _refresh_engineering_report() -> void:
	var hydro: Dictionary = config.analyze_hydrostatics()
	var auth: Dictionary = ThrusterMixer.compute_authority_report(config)

	var sev: String = str(hydro["severity"])
	var badge: String = "[color=#56e0a2]● DENGE & OTORİTE UYGUN[/color]"
	if sev == "WARN":
		badge = "[color=#f5c156]▲ UYARI MEVCUT[/color]"
	elif sev == "CRIT":
		badge = "[color=#ff8588]✖ KRİTİK TASARIM HATASI[/color]"

	var net_kgf: float = float(hydro["net_buoyancy_kgf"])
	var net_str: String = "+%.2f kgf (Yüzer)" % net_kgf if net_kgf >= 0.0 else "%.2f kgf (Batar)" % net_kgf
	var bg_cm: float = float(hydro["bg_y_m"]) * 100.0

	var txt: String = "%s  [DoF Rank: %d/6 | T/W: %.2f]\n" % [badge, int(auth["dof_rank"]), float(auth["thrust_to_weight"])]
	if config.manual_hydrostatic_override:
		txt += "[color=#f5c156]• [Manuel Değer Aktif — BOM/Parçalardan Hesapla ile sıfırlanır][/color]\n"
	txt += "• Net Yüzdürme: [b]%s[/b]  |  BG: [b]%.1f cm[/b] (K=%.1f N·m/rad)\n" % [net_str, bg_cm, float(hydro["righting_stiffness"])]
	txt += "• Statik Trim: Pitch %.1f°, Roll %.1f° | 30m Sıkışma: -%.2f kgf\n" % [
		float(hydro["static_pitch_deg"]), float(hydro["static_roll_deg"]), float(hydro["depth_loss_30m_kgf"])
	]
	txt += "• İtki: İleri [b]%.0f N[/b] | Yana [b]%.0f N[/b] | Dikey [b]%.0f N[/b] | Yaw [b]%.1f N·m[/b]\n" % [
		float(auth["surge_fwd_n"]), float(auth["sway_n"]), float(auth["heave_up_n"]), float(auth["yaw_nm"])
	]
	txt += "• Direnç (Quad): X=%.0f Y=%.0f Z=%.0f | Added-Mass: (%.1f, %.1f, %.1f) kg\n" % [
		config.drag_quad.x, config.drag_quad.y, config.drag_quad.z,
		config.added_mass_linear.x, config.added_mass_linear.y, config.added_mass_linear.z
	]

	var unact: PackedStringArray = auth["unactuated_axes"]
	if not unact.is_empty():
		txt += "[color=#ff8588]• Eksik Ekseni: %s[/color]\n" % ", ".join(unact)

	for w in hydro["warnings"]:
		txt += "• %s\n" % str(w)

	_report_rtl.text = txt


func _add_labeled_spin(parent: Control, label_txt: String, min_v: float, max_v: float, step_v: float, cb: Callable) -> SpinBox:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := Label.new()
	l.text = label_txt
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var sp := SpinBox.new()
	sp.min_value = min_v; sp.max_value = max_v; sp.step = step_v
	sp.value_changed.connect(func(v: float):
		if not _suppress_ui_events: cb.call(v)
	)
	row.add_child(sp)
	return sp


func _add_vec3_spins(parent: Control, min_v: float, max_v: float, step_v: float, cb: Callable) -> Array[SpinBox]:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var out: Array[SpinBox] = []
	for _i in range(3):
		var sp := SpinBox.new()
		sp.min_value = min_v; sp.max_value = max_v; sp.step = step_v
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.value_changed.connect(cb)
		row.add_child(sp)
		out.append(sp)
	return out


func _attach_thruster_verification_visuals(pod: Node3D, motor_num: int, is_sel: bool) -> void:
	var scale_f: float = 1.25 if is_sel else 0.85

	# 1) Selection Halo Ring (Crimson Red on active thruster)
	if is_sel:
		var sel_ring := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = 0.052; tor.outer_radius = 0.060
		sel_ring.mesh = tor
		sel_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		sel_ring.material_override = PBRMaterials.get_emissive_led(CockpitTheme.RED_BRIGHT, 2.2)
		pod.add_child(sel_ring)

	# 2) GREEN THRUST ARROW (Local -Z = direction +PWM pushes the vehicle!)
	var g_mat := StandardMaterial3D.new()
	g_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	g_mat.albedo_color = Color(0.08, 0.78, 0.40) if is_sel else Color(0.10, 0.65, 0.36, 0.88)
	var g_len: float = 0.11 * scale_f
	var g_shaft := MeshInstance3D.new()
	var g_cyl := CylinderMesh.new()
	g_cyl.top_radius = 0.0045; g_cyl.bottom_radius = 0.0045; g_cyl.height = g_len
	g_shaft.mesh = g_cyl
	g_shaft.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	g_shaft.position = Vector3(0.0, 0.0, -(0.045 + g_len * 0.5))
	g_shaft.material_override = g_mat
	pod.add_child(g_shaft)

	var g_tip := MeshInstance3D.new()
	var g_cone := CylinderMesh.new()
	g_cone.top_radius = 0.001; g_cone.bottom_radius = 0.013 * scale_f; g_cone.height = 0.028 * scale_f
	g_tip.mesh = g_cone
	g_tip.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	g_tip.position = Vector3(0.0, 0.0, -(0.045 + g_len + 0.014 * scale_f))
	g_tip.material_override = g_mat
	pod.add_child(g_tip)

	# 3) BLUE BLOW-FLOW ARROW (Local +Z = direction water jet is blown!)
	var b_mat := StandardMaterial3D.new()
	b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b_mat.albedo_color = Color(0.10, 0.52, 0.98) if is_sel else Color(0.16, 0.50, 0.88, 0.85)
	var b_len: float = 0.12 * scale_f
	var b_shaft := MeshInstance3D.new()
	var b_cyl := CylinderMesh.new()
	b_cyl.top_radius = 0.0045; b_cyl.bottom_radius = 0.0045; b_cyl.height = b_len
	b_shaft.mesh = b_cyl
	b_shaft.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	b_shaft.position = Vector3(0.0, 0.0, 0.045 + b_len * 0.5)
	b_shaft.material_override = b_mat
	pod.add_child(b_shaft)

	var b_tip := MeshInstance3D.new()
	var b_cone := CylinderMesh.new()
	b_cone.top_radius = 0.001; b_cone.bottom_radius = 0.014 * scale_f; b_cone.height = 0.030 * scale_f
	b_tip.mesh = b_cone
	b_tip.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	b_tip.position = Vector3(0.0, 0.0, 0.045 + b_len + 0.015 * scale_f)
	b_tip.material_override = b_mat
	pod.add_child(b_tip)

	# 4) Sleek Crisp 3D Motor Number Badge (M1..M12) floating cleanly above nozzle
	var lbl := Label3D.new()
	lbl.text = "M%d" % motor_num
	lbl.font_size = 34 if is_sel else 26
	lbl.pixel_size = 0.0011
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.render_priority = 16
	lbl.outline_size = 7
	lbl.outline_modulate = Color(0.02, 0.05, 0.09)
	lbl.modulate = CockpitTheme.OCEAN_GOLD_BRIGHT if is_sel else Color(0.84, 0.96, 1.0)
	lbl.position = Vector3(0.0, 0.068, 0.0)
	pod.add_child(lbl)


func show_virtual_stick_3d_vectors(net_force_godot_n: Vector3, net_torque_godot_nm: Vector3, motor_pwms: PackedFloat32Array) -> void:
	if _virtual_stick_overlay_3d == null:
		return
	for c in _virtual_stick_overlay_3d.get_children():
		c.queue_free()
	var f_mag: float = net_force_godot_n.length()
	var t_mag: float = net_torque_godot_nm.length()
	if f_mag < 0.05 and t_mag < 0.01:
		_virtual_stick_overlay_3d.visible = false
		return
	_virtual_stick_overlay_3d.visible = true

	# Bright Emerald 3D Net Force Arrow from CoG
	if f_mag >= 0.05:
		var dir_f: Vector3 = net_force_godot_n.normalized()
		var len_f: float = clampf(f_mag / 180.0, 0.12, 0.55)
		var f_pivot := Node3D.new()
		f_pivot.position = config.cog_offset
		var rot_d: Vector3 = CADOptimizer.thrust_dir_to_euler_deg(dir_f)
		f_pivot.rotation_degrees = rot_d
		var fm := StandardMaterial3D.new()
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.no_depth_test = true
		fm.albedo_color = Color(0.08, 0.90, 0.44)
		var sh := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.010; cyl.bottom_radius = 0.010; cyl.height = len_f
		sh.mesh = cyl; sh.rotation_degrees = Vector3(90, 0, 0); sh.position = Vector3(0, 0, -len_f * 0.5)
		sh.material_override = fm
		f_pivot.add_child(sh)
		var tip := MeshInstance3D.new()
		var con := CylinderMesh.new()
		con.top_radius = 0.001; con.bottom_radius = 0.026; con.height = 0.055
		tip.mesh = con; tip.rotation_degrees = Vector3(-90, 0, 0); tip.position = Vector3(0, 0, -(len_f + 0.027))
		tip.material_override = fm
		f_pivot.add_child(tip)
		_virtual_stick_overlay_3d.add_child(f_pivot)

	# Crimson 3D Net Torque Axis Indicator
	if t_mag >= 0.02:
		var dir_t: Vector3 = net_torque_godot_nm.normalized()
		var len_t: float = clampf(t_mag / 18.0, 0.10, 0.40)
		var t_pivot := Node3D.new()
		t_pivot.position = config.cog_offset + Vector3(0.0, 0.06, 0.0)
		t_pivot.rotation_degrees = CADOptimizer.thrust_dir_to_euler_deg(dir_t)
		var tm := StandardMaterial3D.new()
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tm.no_depth_test = true
		tm.albedo_color = CockpitTheme.RED_BRIGHT
		var tsh := MeshInstance3D.new()
		var tcyl := CylinderMesh.new()
		tcyl.top_radius = 0.007; tcyl.bottom_radius = 0.007; tcyl.height = len_t
		tsh.mesh = tcyl; tsh.rotation_degrees = Vector3(90, 0, 0); tsh.position = Vector3(0, 0, -len_t * 0.5)
		tsh.material_override = tm
		t_pivot.add_child(tsh)
		_virtual_stick_overlay_3d.add_child(t_pivot)

	# Spin propellers proportionally when virtual stick is active
	for i in range(mini(motor_pwms.size(), _workshop_prop_nodes.size())):
		var pn: Node3D = _workshop_prop_nodes[i]
		if is_instance_valid(pn):
			var u: float = clampf((motor_pwms[i] - 1500.0) / 400.0, -1.0, 1.0)
			if absf(u) > 0.02:
				pn.rotate_z(u * 0.45)


func toggle_pool_test() -> void:
	if _pool_test_active:
		stop_pool_test()
	else:
		start_pool_test()


func start_pool_test() -> void:
	if config == null or _preview_root == null:
		return
	if config.use_modular_hydrostatics and not config.manual_hydrostatic_override:
		config.sync_assembly_hydrostatics()
	_pool_test_active = true
	_pool_test_timer = 3.0
	_pool_vel = Vector3.ZERO
	_pool_ang_vel = Vector3.ZERO
	var bounds_y: Vector2 = _get_pool_vertical_bounds()
	_preview_root.position = Vector3(0.0, clampf(0.02, bounds_y.x, bounds_y.y), 0.0)
	_preview_root.rotation = Vector3.ZERO
	if _pool_stage != null:
		_pool_stage.visible = true
	if _pool_badge_lbl != null:
		_pool_badge_lbl.visible = true
		_pool_badge_lbl.text = "💧 3sn SANAL HAVUZ TESTİ (3.0s) — Başlatılıyor..."


func _get_pool_vertical_bounds() -> Vector2:
	var hull_hy: float = maxf(0.06, (_cad_hull_aabb.size.y if _cad_hull_aabb.size.y > 0.05 else config.hull_size_hint.y) * 0.5)
	var tank_floor_y: float = -0.48
	var min_y: float = tank_floor_y + hull_hy + 0.02
	var max_y: float = maxf(min_y + 0.05, 0.30)
	return Vector2(min_y, max_y)


func stop_pool_test() -> void:
	_pool_test_active = false
	_pool_test_timer = 0.0
	_pool_vel = Vector3.ZERO
	_pool_ang_vel = Vector3.ZERO
	if _preview_root != null and is_instance_valid(_preview_root):
		_preview_root.position = Vector3.ZERO
		_preview_root.rotation = Vector3.ZERO
	if _pool_stage != null:
		_pool_stage.visible = false
	if _pool_badge_lbl != null:
		_pool_badge_lbl.visible = false


func _step_pool_test(dt: float) -> void:
	if _pool_test_timer <= 0.0001:
		return
	_pool_test_timer = maxf(0.0, _pool_test_timer - dt)
	var m: float = maxf(0.5, config.dry_mass_kg)
	var added_lin: Vector3 = config.added_mass_linear
	var eff_m: float = m + (added_lin.x + added_lin.y + added_lin.z) / 3.0
	var b_rot: Basis = _preview_root.basis
	var pos_rov: Vector3 = _preview_root.position
	var world_cog: Vector3 = pos_rov + b_rot * config.cog_offset

	var force_w := Vector3(0.0, -m * ROVConfig.GRAVITY, 0.0)
	var torque_w := Vector3.ZERO
	var elems: Array[Dictionary] = config.assembly_elements
	var pool_waterline_y: float = 0.26
	var sub_avg: float = 0.0
	if not elems.is_empty():
		var v_sum: float = 0.0
		var s_sum: float = 0.0
		for el in elems:
			var vl: float = float(el.get("vol_l", 0.0))
			if vl <= 1e-6: continue
			var p_el_w: Vector3 = pos_rov + b_rot * (el.get("cob_pos", Vector3.ZERO) as Vector3)
			var h_e: float = maxf(0.04, (el.get("size", Vector3(0.1, 0.06, 0.1)) as Vector3).y)
			var sk: float = clampf((pool_waterline_y - p_el_w.y + h_e * 0.5) / h_e, 0.0, 1.0)
			s_sum += vl * sk
			v_sum += vl
			if sk > 0.001:
				var fb := Vector3(0.0, config.water_density * (vl * 0.001) * ROVConfig.GRAVITY * sk, 0.0)
				force_w += fb
				torque_w += (p_el_w - world_cog).cross(fb)
		sub_avg = clampf(s_sum / maxf(0.01, v_sum), 0.0, 1.0)
	else:
		var hull_h: float = maxf(0.12, config.hull_size_hint.y)
		sub_avg = clampf((pool_waterline_y - pos_rov.y + hull_h * 0.5) / hull_h, 0.0, 1.0)
		var fb := Vector3(0.0, config.water_density * (config.displaced_volume_liters * 0.001) * ROVConfig.GRAVITY * sub_avg, 0.0)
		force_w += fb
		torque_w += (b_rot * (config.cob_offset - config.cog_offset)).cross(fb)

	# Fluid drag
	force_w += -_pool_vel * (config.drag_linear.y * (0.2 + sub_avg) + 28.0 * _pool_vel.length())
	var ang_loc: Vector3 = b_rot.inverse() * _pool_ang_vel
	var da: Vector3 = config.drag_angular
	var t_damp_loc := Vector3(
		-ang_loc.x * (da.x * 1.4 + da.x * 2.2 * absf(ang_loc.x)),
		-ang_loc.y * (da.y * 1.4 + da.y * 2.2 * absf(ang_loc.y)),
		-ang_loc.z * (da.z * 1.4 + da.z * 2.2 * absf(ang_loc.z))
	)
	torque_w += b_rot * t_damp_loc

	var bounds_y: Vector2 = _get_pool_vertical_bounds()
	_pool_vel += (force_w / eff_m) * dt
	_preview_root.position = Vector3(
		clampf(pos_rov.x + _pool_vel.x * dt, -0.5, 0.5),
		clampf(pos_rov.y + _pool_vel.y * dt, bounds_y.x, bounds_y.y),
		clampf(pos_rov.z + _pool_vel.z * dt, -0.5, 0.5)
	)
	if _preview_root.position.y <= bounds_y.x or _preview_root.position.y >= bounds_y.y:
		_pool_vel.y *= 0.25

	var iner: Vector3 = (config.inertia_override if config.inertia_override.length_squared() > 1e-5 else Vector3(0.18, 0.22, 0.18)) + config.added_mass_angular
	var t_loc: Vector3 = b_rot.inverse() * torque_w
	var alpha_loc := Vector3(t_loc.x / maxf(0.04, iner.x), t_loc.y / maxf(0.04, iner.y), t_loc.z / maxf(0.04, iner.z))
	_pool_ang_vel += (b_rot * alpha_loc) * dt
	var ang_mag: float = _pool_ang_vel.length()
	if ang_mag > 1e-5:
		_preview_root.basis = Basis(_pool_ang_vel / ang_mag, ang_mag * dt) * b_rot

	var eu: Vector3 = _preview_root.basis.get_euler(EULER_ORDER_YXZ)
	if _pool_badge_lbl != null:
		var dir_lbl: String = "Yükseliyor ▲" if _pool_vel.y > 0.015 else ("Batıyor ▼" if _pool_vel.y < -0.015 else "Askıda ●")
		var t_lbl: String = "TAMAMLANDI" if _pool_test_timer <= 0.0001 else ("%.1fs" % _pool_test_timer)
		_pool_badge_lbl.text = "💧 3sn SANAL HAVUZ TESTİ (%s)  |  Pitch: %+.1f°  Roll: %+.1f°  |  %s (vy: %+.2f m/s)" % [
			t_lbl, rad_to_deg(eu.x), rad_to_deg(eu.z), dir_lbl, _pool_vel.y
		]
