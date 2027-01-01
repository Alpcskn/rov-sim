class_name ROVBlueprintPreview
extends PanelContainer

## Live Cyan Holographic Blueprint / Wireframe Preview Card:
##   - Uses an isolated SubViewport (own_world_3d = true) so it NEVER conflicts with scene WorldEnvironment.
##   - Renders with UPDATE_ONCE (re-renders ONLY when vehicle/equipment changes -> ~0 FPS overhead!).
##   - Applies shaders/blueprint_wire.gdshader over ANY built-in GLB or custom STEP/OBJ/STL CAD ROV.

const BLUEPRINT_SHADER := preload("res://shaders/blueprint_wire.gdshader")

var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
var _cam: Camera3D = null
var _model_root: Node3D = null
var _grid_overlay: Control = null
var _wire_mat: ShaderMaterial = null
var _last_sig: String = ""
var _spin_yaw: float = -0.68
var _base_pitch: float = 0.34


func _init() -> void:
	custom_minimum_size = Vector2(210, 134)
	clip_contents = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.068, 0.115, 0.96)
	sb.border_color = Color(0.24, 0.56, 0.74, 0.90)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(2)
	add_theme_stylebox_override("panel", sb)


func _ready() -> void:
	_wire_mat = ShaderMaterial.new()
	_wire_mat.shader = BLUEPRINT_SHADER
	_wire_mat.set_shader_parameter("line_color", Color(0.36, 0.90, 1.0, 1.0))
	_wire_mat.set_shader_parameter("fill_color", Color(0.05, 0.25, 0.38, 0.38))

	_grid_overlay = Control.new()
	_grid_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grid_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid_overlay.draw.connect(_draw_blueprint_grid)
	add_child(_grid_overlay)

	_vp_container = SubViewportContainer.new()
	_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vp_container)

	_vp = SubViewport.new()
	_vp.size = Vector2i(360, 210)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp_container.add_child(_vp)

	_cam = Camera3D.new()
	_cam.fov = 28.0
	_cam.near = 0.05
	_cam.far = 40.0
	_vp.add_child(_cam)

	_model_root = Node3D.new()
	_model_root.name = "BlueprintModelRoot"
	_vp.add_child(_model_root)

	# Crisp thin border ticks drawn on top
	var top_frame := Control.new()
	top_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	top_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_frame.draw.connect(func():
		var r := Rect2(Vector2(2, 2), top_frame.size - Vector2(4, 4))
		CockpitTheme.draw_corner_brackets(top_frame, r, Color(0.42, 0.88, 1.0, 0.72), 10.0, 1.4)
	)
	add_child(top_frame)


func _draw_blueprint_grid() -> void:
	if _grid_overlay == null:
		return
	var sz: Vector2 = _grid_overlay.size
	var major := Color(0.18, 0.56, 0.74, 0.22)
	var minor := Color(0.16, 0.44, 0.62, 0.10)
	var step_sm: float = 12.0
	var x: float = 0.0
	var xi: int = 0
	while x < sz.x:
		_grid_overlay.draw_line(Vector2(x, 0.0), Vector2(x, sz.y), major if xi % 4 == 0 else minor, 1.0)
		x += step_sm
		xi += 1
	var y: float = 0.0
	var yi: int = 0
	while y < sz.y:
		_grid_overlay.draw_line(Vector2(0.0, y), Vector2(sz.x, y), major if yi % 4 == 0 else minor, 1.0)
		y += step_sm
		yi += 1
	# Subtle horizontal centerline & side ticks
	var cy: float = sz.y * 0.5
	_grid_overlay.draw_line(Vector2(8.0, cy), Vector2(22.0, cy), Color(0.36, 0.86, 1.0, 0.35), 1.0)
	_grid_overlay.draw_line(Vector2(sz.x - 22.0, cy), Vector2(sz.x - 8.0, cy), Color(0.36, 0.86, 1.0, 0.35), 1.0)


func update_for_config(cfg: ROVConfig, force: bool = false) -> void:
	if cfg == null or _model_root == null or _cam == null:
		return
	var sig: String = "%s|%s|%s|%d|%d|%d|%d|%.4f|%d|%s|%s" % [
		cfg.variant_id,
		cfg.cad_file_path,
		cfg.get_front_tool_id(),
		1 if cfg.has_sonar else 0,
		1 if cfg.has_dvl else 0,
		1 if cfg.has_altimeter() else 0,
		cfg.lights.size(),
		cfg.unit_scale,
		1 if cfg.z_up_to_y_up else 0,
		cfg.cad_bow_axis,
		cfg.cad_up_axis,
	]
	if not force and sig == _last_sig:
		return
	_last_sig = sig

	for ch in _model_root.get_children():
		ch.queue_free()

	var hull_aabb := AABB(Vector3(-0.22, -0.14, -0.26), Vector3(0.44, 0.28, 0.52))
	var built_node: Node3D = null

	if not cfg.cad_file_path.is_empty() and FileAccess.file_exists(cfg.cad_file_path):
		var cres: Dictionary = CADImporter.load_cad_file(
			cfg.cad_file_path, cfg.unit_scale, cfg.z_up_to_y_up, true, Color(0.32, 0.88, 1.0), cfg.cad_bow_axis, cfg.cad_up_axis
		)
		if bool(cres.get("ok", false)):
			var mi := MeshInstance3D.new()
			mi.mesh = cres.get("mesh") as Mesh
			if mi.mesh != null:
				built_node = mi
				var ca: Variant = cres.get("aabb", hull_aabb)
				if ca is AABB and (ca as AABB).size.length() > 0.05:
					hull_aabb = ca as AABB
	else:
		var bres: Dictionary = BlueROV2Model.build_vehicle(cfg)
		if bres.has("node") and bres["node"] is Node3D:
			built_node = bres["node"] as Node3D
			var ba: Variant = bres.get("aabb", hull_aabb)
			if ba is AABB and (ba as AABB).size.length() > 0.05:
				hull_aabb = ba as AABB

	if built_node != null:
		_model_root.add_child(built_node)
		_apply_wire_recursive(built_node)
		var center: Vector3 = hull_aabb.get_center()
		built_node.position = -center
		# Clamp crazy geometry scale gracefully inside preview
		var max_dim: float = maxf(0.18, maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)))
		if max_dim > 4.0:
			built_node.scale = Vector3.ONE * (0.65 / max_dim)
			max_dim = 0.65
		var dist: float = maxf(0.62, max_dim * 2.42)
		var cx: float = dist * cos(_base_pitch) * sin(_spin_yaw)
		var cy: float = dist * sin(_base_pitch)
		var cz: float = -dist * cos(_base_pitch) * cos(_spin_yaw)
		_cam.position = Vector3(cx, cy, cz)
		_cam.look_at(Vector3.ZERO, Vector3.UP)

	if _vp != null:
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _apply_wire_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = _wire_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif node is Light3D or node is GPUParticles3D:
		if node is Node3D:
			(node as Node3D).visible = false
	for ch in node.get_children():
		_apply_wire_recursive(ch)


func _exit_tree() -> void:
	if _model_root != null:
		for ch in _model_root.get_children():
			ch.queue_free()
