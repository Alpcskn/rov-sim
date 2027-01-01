class_name ROVVehicle
extends RigidBody3D

## Full Fossen 6-DoF RigidBody3D underwater ROV simulation vehicle.
## Physics Engine Features:
##   - Exact Archimedes buoyancy with depth foam compression & surface wave height coupling
##   - CoG vs CoB restoring/capsizing torque + payload arm torque
##   - Anisotropic 6-DoF Added Mass & Munk Moment / Coriolis-Centripetal matrix C_A(v_r)v_r
##   - Linear + Quadratic directional drag applied at Center of Drag (CoD) + AoA hydrodynamic lift
##   - T200/T500/M100 rotor dynamics: asymmetric lag, J-curve inflow loss, voltage sag scaling,
##     CW/CCW propeller reaction torque & ESC thermal model
##   - Seabed ground effect & thruster silt-cloud turbidity feedback
##   - Tether umbilical lug force + weathervane torque
##   - Ping360 scanning sonar (64-bin), forward bathymetric profiler (16-bin), 10 cm scaling lasers,
##     DVL velocity sensor, shadow-casting volumetric LEDs & 240-sample telemetry oscilloscope buffer

signal telemetry_updated(data: Dictionary)

const EquipmentBracket := preload("res://scripts/models/equipment_bracket.gd")
# Blender P1D_PiezoCenter is 46.2 mm from the flange with a 2 mm thickness.
const PING1D_FACE_OFFSET_M := 0.0472
const PING1D_DOWN_MIN_COS := 0.8660254 # Up to 30 degrees from the vertical.
const SONAR_BINS: int = 64
const SONAR_MAX_RANGE_M: float = 22.0
const SONAR_HALF_FOV_DEG: float = 60.0
const BATHY_BINS: int = 16
const HISTORY_MAX: int = 240

var config: ROVConfig = null
var mixer: ThrusterMixer = ThrusterMixer.new()
var controller: FlightController = FlightController.new()
var damage: DamageSystem = DamageSystem.new()

var water_current_world: Vector3 = Vector3.ZERO
var wave_surface_y: float = 0.0
var wave_amplitude_m: float = 0.14
var wave_time_s: float = 0.0
var water_temp_c: float = 15.0
var tether_link_lost := false
var thrust_world := Vector3.ZERO
var external_tether_force: Vector3 = Vector3.ZERO
var physics_active: bool = true
var world_border_bounds: AABB = AABB()

var _accel_local_filt: Vector3 = Vector3.ZERO
var _accel_world_filt: Vector3 = Vector3.ZERO
var spawn_grace_s: float = 1.0
var _spawn_grace_timer: float = 1.0
var _base_added_mass_kg: float = 0.0
var _thruster_wake_pairs: Array[Dictionary] = []
var last_cavitation_factor: float = 1.0
var last_wake_loss_pct: float = 0.0
var last_effective_water_density: float = 1025.0

var _hydro_elements: Array[Dictionary] = []
var _use_distributed_hydro: bool = false
var enclosure_temp_c: float = 20.0
var thruster_cutout_timers: PackedFloat32Array = PackedFloat32Array()
var thruster_vent_factors: PackedFloat32Array = PackedFloat32Array()
var last_min_vent_factor: float = 1.0
var last_esc_cutout_idx: int = -1
var brownout_active: bool = false
var battery_drain_scale: float = 1.0 # 1.0 / 4.0 / 8.0 from persistent player prefs
var battery_dead: bool = false
var bms_tier: int = 0 # 0=OK, 1=30..15% sag, 2=15..8% aux off, 3=8..1% tools locked + 40% limp-home, 4=0% dead
var _prev_bms_tier: int = 0
var _prev_imploded: bool = false
var _prev_pressure_warn: bool = false
var pending_audio_events: PackedStringArray = PackedStringArray()
var last_vert_saturated_sinking: bool = false
var last_pitch_uncontrolled: bool = false
var _runtime_events: Array[String] = []
var _prev_cutout_mask: PackedByteArray = PackedByteArray()

var sitl_pwm_override_active: bool = false
var sitl_pwm_cmds: PackedFloat32Array = PackedFloat32Array()
var _aux_camera: Camera3D = null

# Runtime vehicle state
var hull_aabb: AABB = AABB(Vector3(-0.18, -0.12, -0.24), Vector3(0.36, 0.24, 0.48))
var effective_hull_aabb: AABB = AABB(Vector3(-0.18, -0.12, -0.24), Vector3(0.36, 0.24, 0.48))
var thruster_cmds: PackedFloat32Array = PackedFloat32Array()
var thruster_actual: PackedFloat32Array = PackedFloat32Array()
var thruster_forces_n: PackedFloat32Array = PackedFloat32Array()
var thruster_currents_a: PackedFloat32Array = PackedFloat32Array()
var thruster_temps_c: PackedFloat32Array = PackedFloat32Array()
var _prop_spin_vel: PackedFloat32Array = PackedFloat32Array()

var pilot_surge: float = 0.0
var pilot_sway: float = 0.0
var pilot_heave: float = 0.0
var pilot_pitch: float = 0.0
var pilot_yaw: float = 0.0
var pilot_roll: float = 0.0
var pilot_gain: float = 0.50
var _gain_before_akin: float = -1.0

var light_level: float = 1.0 # 0.0 = off, 0.5 = mid, 1.0 = full
var lights_enabled: bool = true
var lasers_enabled: bool = true
var show_vectors: bool = false
var fpv_tilt_deg: float = -5.0

# Live underwater trim & ballast offsets
var extra_ballast_kg: float = 0.0
var cog_trim_z_m: float = 0.0

# QGC / Cockpit Motor Test & Baro Calibration
var motor_test_active: bool = false
var motor_test_index: int = -1
var motor_test_throttle: float = 0.0
var motor_test_timer: float = 0.0
var baro_depth_offset_m: float = 0.0

# Newton Subsea Gripper & Payload
var gripper_open: bool = true
var last_gripper_action_ok: bool = true
const RecoveryPayload := preload("res://scripts/physics/recovery_payload.gd")
var grabbed_item: Node3D = null
var carried_mass_kg: float = 0.0
var gripper_status_text: String = "Kıskaç: AÇIK"

# Sensors: Altimeter, Ping360 Sonar, Forward Bathymetry, Scaling Lasers, Collision & Silt
var altimeter_m: float = 0.0
var altimeter_valid: bool = false
var laser_range_m: float = -1.0
var max_thruster_load: float = 0.0
var max_esc_temp_c: float = 22.0
var sonar_range_m: float = SONAR_MAX_RANGE_M
var sonar_bins: PackedFloat32Array = PackedFloat32Array()
var bathy_profile: PackedFloat32Array = PackedFloat32Array()
var _sonar_cursor: int = 0
var _bathy_cursor: int = 0

var hull_health_pct: float = 100.0
var hull_warning_timer: float = 0.0
var last_impact_dv: float = 0.0
var silt_cloud_intensity: float = 0.0
var total_drag_n: float = 0.0
var total_thrust_n: float = 0.0
var _prev_lin_vel: Vector3 = Vector3.ZERO
var _last_local_vel: Vector3 = Vector3.ZERO

var total_current_a: float = 0.85
var battery_voltage: float = 14.8
var battery_mah_used: float = 0.0
var battery_percent: float = 100.0
var last_submergence: float = 1.0

# Oscilloscope / CSV flight telemetry history
var telemetry_history: Array[Dictionary] = []
var _hist_accum: float = 0.0
var _sim_clock: float = 0.0

# Scene child anchors
var _visual_root: Node3D
var _hull_container: Node3D
var _collision_shape: CollisionShape3D
var _extra_hull_colliders: Array[CollisionShape3D] = []
var _gripper_collision: CollisionShape3D
var _cad_propeller_meshes: Dictionary = {}
var _active_cad_clusters: Array[Dictionary] = []
var last_cad_draw_calls: int = 0
var last_cad_collider_count: int = 1
var last_cad_glb_thrusters_spawned: int = 0
var last_cad_glb_enclosures_spawned: int = 0
var _thruster_nodes: Array[Node3D] = []
var _propeller_nodes: Array[Node3D] = []
var _vector_arrows: Array[Node3D] = []
var _wash_particles: Array[GPUParticles3D] = []
var _spotlights: Array[SpotLight3D] = []
var _light_cones: Array[MeshInstance3D] = []
var _lamp_lenses: Array[MeshInstance3D] = []
var _camera_gimbal: Node3D = null
var _sonar_head: Node3D = null
var _jaw_left: Node3D = null
var _jaw_right: Node3D = null
var _grab_anchor: Node3D = null
var _grab_anchor_local: Vector3 = Vector3(0.0, -0.078, -0.325)
var _is_builtin_glb: bool = false
var _embedded_thrusters: Array[Dictionary] = []
var _embedded_flip_signs: PackedFloat32Array = PackedFloat32Array()
var _tool_rig: Dictionary = {}
var _equipment_mounts: Dictionary = {}
var _sonar_mount: Node3D = null
var _altimeter_mount: Node3D = null
var _vertical_return_m: float = -1.0
var _laser_tips: Array[Node3D] = []
var _altimeter_node: Node3D = null
var _cutter_blade: Node3D = null
var _brush_spinner: Node3D = null
var _release_latch: Node3D = null
var _probe_tip_node: Node3D = null
var _probe_tip_mat: StandardMaterial3D = null
var _tool_anim_player: AnimationPlayer = null
var _sonar_anim_player: AnimationPlayer = null
var _heavy_arm_anim_player: AnimationPlayer = null
const Manipulator := preload("res://scripts/physics/manipulator.gd")
var manipulator := Manipulator.new()
var _heavy_arm_deployed: bool = true
var _prev_gripper_open: bool = true
var _prev_brush_held: bool = false
var _prev_probe_held: bool = false
var _prev_latch_open: bool = false
var _prev_cut_held: bool = false
var _jaw_left_rest_rot: Vector3 = Vector3.ZERO
var _jaw_right_rest_rot: Vector3 = Vector3.ZERO
var _cutter_rest_rot: Vector3 = Vector3.ZERO
var _latch_rest_rot: Vector3 = Vector3.ZERO
var _active_tool_id: int = 0
var _tool_cut_timer: float = 0.0
var _tool_cut_held: bool = false
var _tool_brush_held: bool = false
var _tool_latch_open: bool = false
var _tool_probe_held: bool = false
var _valve_twist_timer: float = 0.0
var _brush_particles: GPUParticles3D = null
var _esc_smoke_particles: GPUParticles3D = null
var _implosion_particles: GPUParticles3D = null

var _fpv_pivot: Node3D
var _fpv_camera: Camera3D
var _laser_beams: Array[MeshInstance3D] = []
var _laser_dots: Array[MeshInstance3D] = []
var _silt_particles: GPUParticles3D
var _cog_marker: MeshInstance3D
var _cob_marker: MeshInstance3D
var _cod_marker: MeshInstance3D
var _tether_lug_local: Vector3 = Vector3(0.0, 0.04, 0.24)


func _ready() -> void:
	gravity_scale = 0.0
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	linear_damp = 0.0
	angular_damp = 0.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM

	var pm := PhysicsMaterial.new()
	pm.bounce = 0.08
	pm.friction = 0.55
	physics_material_override = pm

	sonar_bins.resize(SONAR_BINS)
	sonar_bins.fill(sonar_range_m)
	bathy_profile.resize(BATHY_BINS)
	bathy_profile.fill(5.0)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_hull_container = Node3D.new()
	_hull_container.name = "HullContainer"
	_visual_root.add_child(_hull_container)

	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "HullCollision"
	add_child(_collision_shape)

	_gripper_collision = CollisionShape3D.new()
	_gripper_collision.name = "GripperCollision"
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(0.09, 0.05, 0.11)
	_gripper_collision.shape = gbox
	_gripper_collision.position = Vector3(0.0, -0.078, -0.275)
	add_child(_gripper_collision)

	_fpv_pivot = Node3D.new()
	_fpv_pivot.name = "FPVPivot"
	_visual_root.add_child(_fpv_pivot)

	_fpv_camera = Camera3D.new()
	_fpv_camera.name = "FPVCamera"
	_fpv_camera.near = 0.04
	_fpv_camera.far = 160.0
	_fpv_camera.set_cull_mask_value(2, false) # Cull internal CameraGimbal lens/ring so it never clips FPV
	_fpv_pivot.add_child(_fpv_camera)

	_aux_camera = Camera3D.new()
	_aux_camera.name = "AuxFixedCamera"
	_aux_camera.near = 0.04
	_aux_camera.far = 160.0
	_aux_camera.set_cull_mask_value(3, false) # Cull AuxFixedCameraPod's own housing
	_visual_root.add_child(_aux_camera)

	_create_scaling_lasers()
	_create_silt_particles()
	_create_fx_particles()
	_create_balance_markers()

	if config == null:
		config = ROVConfig.create_default()
	rebuild_from_config(config)


func _create_scaling_lasers() -> void:
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.albedo_color = Color(0.14, 1.0, 0.44, 0.22)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD

	var dot_mat := StandardMaterial3D.new()
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.albedo_color = Color(0.25, 1.0, 0.48, 1.0)

	for lx in [-0.05, 0.05]:
		var beam := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.0009
		cyl.bottom_radius = 0.0009
		cyl.height = 1.0
		beam.mesh = cyl
		beam.material_override = beam_mat
		beam.position = Vector3(lx, -0.048, -0.75)
		beam.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fpv_pivot.add_child(beam)
		_laser_beams.append(beam)

		var dot := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.012
		sph.height = 0.024
		dot.mesh = sph
		dot.material_override = dot_mat
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot.visible = false
		_fpv_pivot.add_child(dot)
		_laser_dots.append(dot)


func _create_silt_particles() -> void:
	_silt_particles = GPUParticles3D.new()
	_silt_particles.name = "SeabedSiltKickup"
	_silt_particles.amount = 64
	_silt_particles.lifetime = 2.2
	_silt_particles.emitting = false
	_silt_particles.top_level = true

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pmat.emission_ring_radius = 0.48
	pmat.emission_ring_inner_radius = 0.08
	pmat.emission_ring_height = 0.06
	pmat.emission_ring_axis = Vector3.UP
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 76.0
	pmat.initial_velocity_min = 0.35
	pmat.initial_velocity_max = 1.15
	pmat.gravity = Vector3(0.0, -0.06, 0.0)
	pmat.damping_min = 1.1
	pmat.damping_max = 1.9
	_silt_particles.process_material = pmat

	var smesh := SphereMesh.new()
	smesh.radius = 0.056
	smesh.height = 0.112
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.46, 0.42, 0.32, 0.36)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smesh.material = smat
	_silt_particles.draw_pass_1 = smesh
	add_child(_silt_particles)


func _create_fx_particles() -> void:
	# 1) Cleaning brush front bubble/jet spray
	_brush_particles = GPUParticles3D.new()
	_brush_particles.name = "BrushJetBubbles"
	_brush_particles.amount = 32
	_brush_particles.lifetime = 0.65
	_brush_particles.emitting = false
	var bpm := ParticleProcessMaterial.new()
	bpm.direction = Vector3(0.0, 0.25, -1.0)
	bpm.spread = 38.0
	bpm.initial_velocity_min = 0.6
	bpm.initial_velocity_max = 1.6
	bpm.gravity = Vector3(0.0, 0.45, 0.0)
	_brush_particles.process_material = bpm
	var bsm := SphereMesh.new()
	bsm.radius = 0.015; bsm.height = 0.030
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.84, 0.96, 1.0, 0.68)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bsm.material = bmat
	_brush_particles.draw_pass_1 = bsm
	_brush_particles.position = Vector3(0.0, -0.08, -0.32)
	_visual_root.add_child(_brush_particles)

	# 2) ESC burn smoke/arc bubbles
	_esc_smoke_particles = GPUParticles3D.new()
	_esc_smoke_particles.name = "ESCBurnSmoke"
	_esc_smoke_particles.amount = 42
	_esc_smoke_particles.lifetime = 1.6
	_esc_smoke_particles.one_shot = true
	_esc_smoke_particles.explosiveness = 0.72
	_esc_smoke_particles.emitting = false
	var epm := ParticleProcessMaterial.new()
	epm.direction = Vector3(0.0, 1.0, 0.0)
	epm.spread = 52.0
	epm.initial_velocity_min = 0.35
	epm.initial_velocity_max = 1.25
	epm.gravity = Vector3(0.0, 0.45, 0.0)
	_esc_smoke_particles.process_material = epm
	var esm := SphereMesh.new()
	esm.radius = 0.028; esm.height = 0.056
	var emat := StandardMaterial3D.new()
	emat.albedo_color = Color(0.22, 0.16, 0.14, 0.72)
	emat.emission_enabled = true
	emat.emission = Color(1.0, 0.42, 0.12)
	emat.emission_energy_multiplier = 0.8
	emat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	esm.material = emat
	_esc_smoke_particles.draw_pass_1 = esm
	_visual_root.add_child(_esc_smoke_particles)

	# 3) Enclosure Implosion shock bubble burst
	_implosion_particles = GPUParticles3D.new()
	_implosion_particles.name = "ImplosionBurst"
	_implosion_particles.amount = 88
	_implosion_particles.lifetime = 2.0
	_implosion_particles.one_shot = true
	_implosion_particles.explosiveness = 0.95
	_implosion_particles.emitting = false
	var ipm := ParticleProcessMaterial.new()
	ipm.direction = Vector3(0.0, 1.0, 0.0)
	ipm.spread = 180.0
	ipm.initial_velocity_min = 1.2
	ipm.initial_velocity_max = 3.8
	ipm.gravity = Vector3(0.0, 1.2, 0.0)
	_implosion_particles.process_material = ipm
	var ism := SphereMesh.new()
	ism.radius = 0.042; ism.height = 0.084
	var imat := StandardMaterial3D.new()
	imat.albedo_color = Color(0.92, 0.97, 1.0, 0.82)
	imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ism.material = imat
	_implosion_particles.draw_pass_1 = ism
	_visual_root.add_child(_implosion_particles)


func is_tools_locked_by_bms() -> bool:
	return tether_link_lost or battery_dead or bms_tier >= 3 or damage.enclosure_imploded


func is_brush_spinning() -> bool:
	return _tool_brush_held and _active_tool_id == ROVToolManager.ToolType.CLEANING_BRUSH and not is_tools_locked_by_bms()


func pop_audio_events() -> PackedStringArray:
	var out: PackedStringArray = pending_audio_events.duplicate()
	pending_audio_events.clear()
	return out


func set_lasers_enabled(enabled: bool) -> void:
	if enabled and (battery_dead or bms_tier >= 2 or damage.enclosure_imploded):
		enabled = false
	if enabled and config != null and not config.has_lasers():
		enabled = false
	lasers_enabled = enabled
	for b in _laser_beams:
		if is_instance_valid(b):
			b.visible = enabled
	if not enabled:
		laser_range_m = -1.0
		for d in _laser_dots:
			if is_instance_valid(d):
				d.visible = false


func _create_balance_markers() -> void:
	# CoG = Crimson Red sphere, CoB = Phosphor Green sphere, CoD = Amber sphere (zero blue!)
	var mat_cog := PBRMaterials.get_emissive_led(Color(0.98, 0.18, 0.22), 1.8).duplicate() as StandardMaterial3D
	mat_cog.no_depth_test = true
	var sph := SphereMesh.new()
	sph.radius = 0.022
	sph.height = 0.044
	_cog_marker = MeshInstance3D.new()
	_cog_marker.mesh = sph
	_cog_marker.material_override = mat_cog
	_visual_root.add_child(_cog_marker)

	var mat_cob := PBRMaterials.get_emissive_led(Color(0.12, 0.98, 0.46), 1.8).duplicate() as StandardMaterial3D
	mat_cob.no_depth_test = true
	_cob_marker = MeshInstance3D.new()
	_cob_marker.mesh = sph
	_cob_marker.material_override = mat_cob
	_visual_root.add_child(_cob_marker)

	var mat_cod := PBRMaterials.get_emissive_led(Color(0.96, 0.68, 0.14), 1.5).duplicate() as StandardMaterial3D
	mat_cod.no_depth_test = true
	var sph_s := SphereMesh.new()
	sph_s.radius = 0.016
	sph_s.height = 0.032
	_cod_marker = MeshInstance3D.new()
	_cod_marker.mesh = sph_s
	_cod_marker.material_override = mat_cod
	_visual_root.add_child(_cod_marker)


func get_fpv_camera() -> Camera3D:
	return _fpv_camera


func get_aux_camera() -> Camera3D:
	if config != null and config.has_aux_camera():
		return _aux_camera
	return null


func pop_runtime_events() -> Array[String]:
	var out: Array[String] = _runtime_events.duplicate()
	_runtime_events.clear()
	return out


static func evaluate_lipo_cell_voltage(soc_01: float) -> float:
	var s: float = clampf(soc_01, 0.0, 1.0)
	var pts := [
		[0.00, 3.05],
		[0.10, 3.40],
		[0.20, 3.62],
		[0.50, 3.78],
		[0.80, 3.92],
		[1.00, 4.20],
	]
	for i in range(pts.size() - 1):
		var s0: float = float(pts[i][0])
		var s1: float = float(pts[i + 1][0])
		if s <= s1:
			var t: float = (s - s0) / maxf(1e-5, s1 - s0)
			return lerpf(float(pts[i][1]), float(pts[i + 1][1]), t)
	return 4.20


func adjust_fpv_tilt(delta_deg: float) -> void:
	fpv_tilt_deg = clampf(fpv_tilt_deg + delta_deg, -55.0, 45.0)
	if _fpv_pivot != null:
		_fpv_pivot.rotation_degrees = Vector3(fpv_tilt_deg, 0.0, 0.0)
	if _camera_gimbal != null and is_instance_valid(_camera_gimbal):
		_camera_gimbal.rotation_degrees = Vector3(fpv_tilt_deg, 0.0, 0.0)


func get_tether_lug_world() -> Vector3:
	return global_transform * _tether_lug_local


func set_markers_visible(v: bool) -> void:
	if _cog_marker != null:
		_cog_marker.visible = v
	if _cob_marker != null:
		_cob_marker.visible = v
	if _cod_marker != null:
		_cod_marker.visible = v


func set_vectors_visible(v: bool) -> void:
	show_vectors = v
	for arr in _vector_arrows:
		if is_instance_valid(arr):
			arr.visible = v


func cycle_light_level() -> void:
	if light_level > 0.8:
		light_level = 0.0
	elif light_level < 0.2:
		light_level = 0.5
	else:
		light_level = 1.0
	set_lights_enabled(light_level > 0.05)


func step_light_level(delta_step: float) -> void:
	light_level = clampf(snappedf(light_level + delta_step, 0.25), 0.0, 1.0)
	set_lights_enabled(light_level > 0.05)


func perform_full_maintenance() -> void:
	damage.repair_all()
	hull_health_pct = 100.0
	hull_warning_timer = 0.0
	battery_mah_used = 0.0
	battery_percent = 100.0
	battery_dead = false
	bms_tier = 0
	_prev_bms_tier = 0
	_prev_imploded = false
	_prev_pressure_warn = false
	if config != null:
		battery_voltage = config.battery_voltage_nominal
		for i in range(config.thrusters.size()):
			set_thruster_failed(i, false)
		mixer.rebuild(config)
	thruster_temps_c.fill(water_temp_c)
	enclosure_temp_c = water_temp_c
	max_esc_temp_c = water_temp_c
	thruster_cutout_timers.fill(0.0)
	_prev_cutout_mask.fill(0)
	last_esc_cutout_idx = -1
	controller.armed = true
	set_lights_enabled(lights_enabled)


func lose_tether_link() -> void:
	# No further pilot or ESC updates are allowed until the dive is restarted.
	tether_link_lost = true
	manipulator.leave()
	stop_motor_test()
	controller.armed = false
	pilot_surge = 0.0
	pilot_sway = 0.0
	pilot_heave = 0.0
	pilot_pitch = 0.0
	pilot_yaw = 0.0
	pilot_roll = 0.0
	thruster_cmds.fill(0.0)
	thruster_actual.fill(0.0)
	thruster_forces_n.fill(0.0)
	thruster_currents_a.fill(0.0)
	total_thrust_n = 0.0
	thrust_world = Vector3.ZERO
	external_tether_force = Vector3.ZERO
	physics_active = false
	freeze = true


func rearm_after_recovery() -> void:
	controller.armed = true
	battery_dead = false
	bms_tier = 0
	_prev_bms_tier = 0
	thruster_temps_c.fill(water_temp_c)
	enclosure_temp_c = water_temp_c
	max_esc_temp_c = water_temp_c
	thruster_cutout_timers.fill(0.0)
	_prev_cutout_mask.fill(0)
	last_esc_cutout_idx = -1
	_runtime_events.append("✔ Kurtarma sonrası araç hazır — ARM edildi (BMS ve ESC sıcaklıkları sıfırlandı).")


func get_effective_light_level() -> float:
	if not lights_enabled or bms_tier >= 2 or battery_dead or damage.enclosure_imploded:
		return 0.0
	if config == null or config.lights.is_empty():
		return 0.0
	var any_enabled: bool = false
	for lcfg in config.lights:
		if bool(lcfg.get("enabled", true)):
			any_enabled = true
			break
	return light_level if any_enabled else 0.0


func set_lights_enabled(enabled: bool) -> void:
	if enabled and (battery_dead or bms_tier >= 2 or damage.enclosure_imploded):
		enabled = false
	if enabled and config != null and config.lights.is_empty():
		enabled = false
	lights_enabled = enabled
	var lvl: float = light_level if enabled else 0.0
	if enabled and lvl <= 0.05 and (config == null or not config.lights.is_empty()):
		light_level = 1.0
		lvl = 1.0
	_update_headlamp_outputs(lvl)


func _update_headlamp_outputs(lvl: float) -> void:
	for idx in range(_spotlights.size()):
		var sl: SpotLight3D = _spotlights[idx]
		if is_instance_valid(sl):
			var cfg_on: bool = true
			var base_e: float = 5.4
			if idx < config.lights.size():
				cfg_on = bool(config.lights[idx].get("enabled", true))
				base_e = clampf(float(config.lights[idx].get("lumens", 1800.0)) / 310.0, 0.8, 18.0)
			var dmg_mul: float = damage.get_light_multiplier(idx, _sim_clock)
			var eff_l: float = lvl * dmg_mul
			sl.visible = lights_enabled and cfg_on and eff_l > 0.02
			sl.light_energy = base_e * eff_l
			if idx < _light_cones.size() and is_instance_valid(_light_cones[idx]):
				_light_cones[idx].visible = lights_enabled and cfg_on and eff_l > 0.08
				var cmat := _light_cones[idx].material_override as ShaderMaterial
				if cmat != null:
					cmat.set_shader_parameter("opacity", 0.14 * eff_l)
	for l_i in range(_lamp_lenses.size()):
		var lm: MeshInstance3D = _lamp_lenses[l_i]
		if is_instance_valid(lm) and lm.material_override is StandardMaterial3D:
			var sm := lm.material_override as StandardMaterial3D
			var l_cfg_on: bool = true
			if config != null and l_i < config.lights.size():
				l_cfg_on = bool(config.lights[l_i].get("enabled", true))
			var d_mul: float = damage.get_light_multiplier(l_i, _sim_clock)
			var b_mul: float = (0.72 + 0.20 * sin(_sim_clock * 43.0)) if brownout_active else 1.0
			sm.emission_energy_multiplier = 2.2 * lvl * d_mul * b_mul if (lights_enabled and l_cfg_on and d_mul > 0.01 and lvl > 0.01) else 0.0


func cycle_pilot_gain(step_dir: int = 1) -> float:
	var gains: Array[float] = [0.25, 0.50, 0.75, 1.00]
	var cur_idx: int = 2
	var best_d: float = 99.0
	for i in range(gains.size()):
		var d: float = absf(pilot_gain - gains[i])
		if d < best_d:
			best_d = d
			cur_idx = i
	var next_idx: int = clampi(cur_idx + step_dir, 0, gains.size() - 1)
	pilot_gain = gains[next_idx]
	return pilot_gain


func cycle_sonar_range() -> float:
	if sonar_range_m < 14.0:
		sonar_range_m = 22.0
	elif sonar_range_m < 30.0:
		sonar_range_m = 40.0
	else:
		sonar_range_m = 12.0
	sonar_bins.fill(sonar_range_m)
	return sonar_range_m


func set_motor_test(motor_idx: int, throttle_norm: float, duration_sec: float) -> bool:
	if config == null or motor_idx < 0 or motor_idx >= config.thrusters.size():
		return false
	if duration_sec <= 0.001 or absf(throttle_norm) <= 0.001:
		stop_motor_test()
		return true
	motor_test_active = true
	motor_test_index = motor_idx
	motor_test_throttle = clampf(throttle_norm, -1.0, 1.0)
	motor_test_timer = clampf(duration_sec, 0.05, 30.0)
	return true


func stop_motor_test() -> void:
	motor_test_active = false
	motor_test_index = -1
	motor_test_throttle = 0.0
	motor_test_timer = 0.0


func can_operate_gripper() -> bool:
	if is_tools_locked_by_bms() or battery_dead or damage.enclosure_imploded:
		return false
	if config == null:
		return false
	var ft: String = config.get_front_tool_id()
	var gt: String = config.get_gripper_type()
	if gt == "none" or ft == "none":
		return false
	if ft != "newton" and ft != "heavy_arm_5dof":
		return false
	return _active_tool_id == ROVToolManager.ToolType.GRIPPER


func _check_gripper_guard() -> bool:
	if is_tools_locked_by_bms() or battery_dead or damage.enclosure_imploded:
		last_gripper_action_ok = false
		gripper_status_text = "Kıskaç KİLİTLİ: BMS / Güç veya Hazne Arızası!"
		return false
	if config == null:
		last_gripper_action_ok = false
		return false
	var ft_chk: String = config.get_front_tool_id()
	var gt_chk: String = config.get_gripper_type()
	if gt_chk == "none" or ft_chk == "none":
		last_gripper_action_ok = false
		gripper_open = false
		gripper_status_text = "Kıskaç: TAKILI DEĞİL"
		return false
	if (ft_chk != "newton" and ft_chk != "heavy_arm_5dof") or _active_tool_id != ROVToolManager.ToolType.GRIPPER:
		last_gripper_action_ok = false
		gripper_status_text = "Kıskaç Pasif: Aktif ön alet %s" % ROVConfig.get_front_tool_display_name(ft_chk)
		return false
	last_gripper_action_ok = true
	return true


func set_gripper_open(want_open: bool, world: UnderwaterWorld) -> String:
	if not _check_gripper_guard():
		return gripper_status_text
	if want_open:
		if grabbed_item != null and is_instance_valid(grabbed_item):
			return toggle_gripper(world)
		gripper_open = true
		gripper_status_text = "Kıskaç: AÇIK"
		return gripper_status_text
	if grabbed_item != null and is_instance_valid(grabbed_item):
		return gripper_status_text
	if gripper_open:
		return toggle_gripper(world)
	return gripper_status_text


func has_articulated_arm() -> bool:
	return can_operate_gripper() and _heavy_arm_deployed and config.get_gripper_type() == "heavy_arm_5dof" \
		and is_instance_valid(_tool_rig.get("heavy_arm")) and is_instance_valid(_grab_anchor)


func toggle_arm_control() -> bool:
	if manipulator.active:
		manipulator.leave()
		return false
	if not has_articulated_arm() or not manipulator.bind(_tool_rig.heavy_arm, _heavy_arm_anim_player):
		return false
	manipulator.active = true
	pilot_surge = 0.0
	pilot_sway = 0.0
	pilot_heave = 0.0
	pilot_pitch = 0.0
	pilot_roll = 0.0
	pilot_yaw = 0.0
	return true


func _jaw_tip() -> Vector3:
	return _grab_anchor.global_position if is_instance_valid(_grab_anchor) else global_transform * _grab_anchor_local


func find_grip_target(world: UnderwaterWorld) -> Node3D:
	if world == null or not can_operate_gripper() or not _heavy_arm_deployed:
		return null
	var tip := _jaw_tip()
	var best: Node3D
	var best_dist := INF
	for node in world.interactables:
		if not is_instance_valid(node) or bool(node.get_meta("done", false)):
			continue
		var sample := node as RecoveryPayload
		var target: Vector3 = sample.grip_point() if sample != null else node.global_position
		var grip_basis := global_basis if manipulator.joints.is_empty() else _grab_anchor.global_basis.orthonormalized()
		var offset := grip_basis.inverse() * (target - tip)
		var d := offset.length()
		if d >= best_dist:
			continue
		if sample != null:
			if d > RecoveryPayload.MAX_GRIP_GAP or absf(offset.x) > 0.075 or absf(offset.z) > 0.105:
				continue
		elif node.has_meta("open_ocean_zone_id") and str(node.get_meta("kind", "")) == "grabbable":
			if d > 0.85:
				continue
		elif node.get_meta("kind", "") != "valve" or d > 0.8:
			continue
		# Start at the wrist so an arm poking through a wall cannot pick up the other side.
		var exclude: Array[RID] = [get_rid()]
		if node is CollisionObject3D:
			exclude.append(node.get_rid())
		var ray := PhysicsRayQueryParameters3D.create(global_position, tip, 1, exclude)
		var space := get_world_3d().direct_space_state
		if not manipulator.joints.is_empty():
			if not manipulator.path_clear(space, tip, exclude):
				continue
		elif not space.intersect_ray(ray).is_empty():
			continue
		ray.from = tip
		ray.to = target
		if d > 0.001 and not space.intersect_ray(ray).is_empty():
			continue
		best = node
		best_dist = d
	return best


func _release_payload(delivered: bool = false) -> void:
	if is_instance_valid(grabbed_item):
		if grabbed_item is RecoveryPayload:
			var lever := grabbed_item.global_position - global_position
			(grabbed_item as RecoveryPayload).release_load(linear_velocity + angular_velocity.cross(lever), delivered)
		else:
			var drop_world: Vector3 = _jaw_tip()
			var p_old: Node = grabbed_item.get_parent()
			if p_old != null:
				p_old.remove_child(grabbed_item)
			var safe_parent: Node = get_parent()
			if safe_parent != null:
				safe_parent.add_child(grabbed_item)
			grabbed_item.global_position = drop_world
			grabbed_item.global_rotation = Vector3.ZERO
			if grabbed_item.has_meta("col_shape"):
				var cs: CollisionShape3D = grabbed_item.get_meta("col_shape") as CollisionShape3D
				if cs != null and is_instance_valid(cs):
					cs.disabled = false
	grabbed_item = null
	carried_mass_kg = 0.0
	gripper_open = true


func toggle_gripper(world: UnderwaterWorld) -> String:
	if not _check_gripper_guard():
		return gripper_status_text
	if grabbed_item != null and is_instance_valid(grabbed_item):
		var item_ref: Node3D = grabbed_item
		var item_name: String = str(item_ref.get_meta("label", "Numune"))
		var recovered := world != null and world.try_register_basket_drop(item_ref)
		_release_payload(recovered)
		if recovered:
			gripper_status_text = "Teslim Edildi: %s!" % item_name
		else:
			gripper_status_text = "Bırakıldı: %s" % item_name
		return gripper_status_text

	gripper_open = not gripper_open
	if gripper_open:
		gripper_status_text = "Kıskaç: AÇIK"
		return gripper_status_text

	var best_item := find_grip_target(world)
	if best_item == null:
		gripper_status_text = "Kıskaç: KAPALI (Tutamak çenelerin dışında)"
		return gripper_status_text

	var kind: String = str(best_item.get_meta("kind", "grabbable"))
	if kind == "valve":
		var leak_idx: int = int(best_item.get_meta("leak_idx", -1))
		best_item.set_meta("done", true)
		best_item.rotate_z(PI * 0.75)
		if world != null and leak_idx >= 0:
			world.set_leak_inspected(leak_idx, true)
		gripper_open = true
		_valve_twist_timer = 0.65
		if config != null and config.get_gripper_type() == "heavy_arm_5dof":
			if manipulator.joints.is_empty():
				_play_anim_candidates(_heavy_arm_anim_player, ["valve_turn", "jaw_close"], true)
		else:
			_play_anim_candidates(_tool_anim_player, ["valve_grip_pulse", "close"], true)
		gripper_status_text = "Vana Kapatıldı! (#%d)" % (leak_idx + 1)
		return gripper_status_text

	if best_item is RecoveryPayload:
		grabbed_item = best_item
		(grabbed_item as RecoveryPayload).begin_grasp(self, _jaw_tip())
	else:
		if best_item.has_meta("col_shape"):
			var cs: CollisionShape3D = best_item.get_meta("col_shape") as CollisionShape3D
			if cs != null and is_instance_valid(cs):
				cs.disabled = true
		var p_item: Node = best_item.get_parent()
		if p_item != null:
			p_item.remove_child(best_item)
		if _grab_anchor != null and is_instance_valid(_grab_anchor):
			_grab_anchor.add_child(best_item)
		else:
			_visual_root.add_child(best_item)
		best_item.position = Vector3.ZERO
		best_item.rotation = Vector3.ZERO
		grabbed_item = best_item
	carried_mass_kg = float(best_item.get_meta("submerged_mass_kg", 1.2))
	var lbl: String = str(best_item.get_meta("label", "Numune"))
	gripper_status_text = "Taşınıyor: %s (+%.1f kg)" % [lbl, carried_mass_kg]
	return gripper_status_text


func _compute_effective_hull_aabb(raw_aabb: AABB) -> AABB:
	var sz: Vector3 = raw_aabb.size
	var pos: Vector3 = raw_aabb.position
	if not is_finite(sz.x) or not is_finite(sz.y) or not is_finite(sz.z) or sz.length() > 6.0 or sz.x <= 0.01 or sz.y <= 0.01 or sz.z <= 0.01:
		push_warning("ROVVehicle: anormal hull_aabb (%.2f×%.2f×%.2f m) — effective_hull_aabb güvenli sınıra alındı." % [sz.x, sz.y, sz.z])
		if config != null and config.hull_size_hint.length() <= 6.0 and config.hull_size_hint.x > 0.05 and config.hull_size_hint.y > 0.05 and config.hull_size_hint.z > 0.05:
			var hs: Vector3 = config.hull_size_hint
			return AABB(-hs * 0.5, hs)
		var cs := Vector3(
			clampf(sz.x if is_finite(sz.x) else 0.36, 0.12, 3.0),
			clampf(sz.y if is_finite(sz.y) else 0.24, 0.10, 2.5),
			clampf(sz.z if is_finite(sz.z) else 0.48, 0.14, 3.5)
		)
		var cp := Vector3(
			clampf(pos.x if is_finite(pos.x) else -cs.x * 0.5, -1.75, 0.25),
			clampf(pos.y if is_finite(pos.y) else -cs.y * 0.5, -1.5, 0.25),
			clampf(pos.z if is_finite(pos.z) else -cs.z * 0.5, -2.0, 0.25)
		)
		return AABB(cp, cs)
	return raw_aabb


func validate_launch_readiness() -> Dictionary:
	var warnings: PackedStringArray = []
	var critical: bool = false
	if config == null:
		return {"ok": false, "critical": true, "warnings": PackedStringArray(["Araç konfigürasyonu tanımlı değil!"])}
	if config.thrusters.is_empty():
		critical = true
		warnings.append("KRİTİK: Araçta hiç itici motor tanımlı değil!")
	var auth: Dictionary = ThrusterMixer.compute_authority_report(config)
	if int(auth.get("active_thrusters", 0)) == 0:
		critical = true
		warnings.append("KRİTİK: Aktif çalışan itici motor yok!")
	elif int(auth.get("dof_rank", 0)) < 3:
		critical = true
		warnings.append("KRİTİK: Motor matrisi yetersiz (DoF rank %d/6)." % int(auth.get("dof_rank", 0)))
	if str(config.ardusub_software.get("mixer_mode", "auto_rpi")) == "custom_ardusub" and (config.ardusub_software.get("motor_matrix_nx6", []) as Array).is_empty():
		critical = true
		warnings.append("KRİTİK: Özel ArduSub mikser seçili ancak motor matrisi boş!")
	var hydro: Dictionary = config.analyze_hydrostatics()
	if not bool(hydro.get("is_stable", true)):
		critical = true
		warnings.append("KRİTİK: CoB, CoG altında — araç suda alabora olur!")
	var net_kgf: float = float(hydro.get("net_buoyancy_kgf", 0.0))
	if net_kgf < -1.5:
		warnings.append("Araç ağır (%.2f kgf negatif yüzdürme) — dalışta hızla dibe çöker." % net_kgf)
		if net_kgf < -3.0:
			critical = true
	var sp_deg: float = float(hydro.get("static_pitch_deg", 0.0))
	if absf(sp_deg) > 25.0:
		warnings.append("Aşırı statik yunuslama eğimi (Pitch %.1f° > 25°)!" % sp_deg)
		if absf(sp_deg) > 35.0:
			critical = true
	if hull_aabb.size.length() > 6.0:
		critical = true
		warnings.append("KRİTİK: Anormal CAD boyutu (%.2f m > 6.0 m) — birim ölçeğini kontrol edin!" % hull_aabb.size.length())
	return {
		"ok": (not critical and warnings.is_empty()),
		"critical": critical,
		"warnings": warnings,
	}


func _resize_packed_float(arr: PackedFloat32Array, new_size: int, fill_val: float) -> PackedFloat32Array:
	var old_sz: int = arr.size()
	arr.resize(new_size)
	for i in range(old_sz, new_size):
		arr[i] = fill_val
	return arr


func _resize_packed_int(arr: PackedInt32Array, new_size: int, fill_val: int) -> PackedInt32Array:
	var old_sz: int = arr.size()
	arr.resize(new_size)
	for i in range(old_sz, new_size):
		arr[i] = fill_val
	return arr


func _resize_packed_byte(arr: PackedByteArray, new_size: int, fill_val: int) -> PackedByteArray:
	var old_sz: int = arr.size()
	arr.resize(new_size)
	for i in range(old_sz, new_size):
		arr[i] = fill_val
	return arr


func _custom_mount(key: String) -> Node3D:
	if EquipmentBracket.record(config.accessories, key).is_empty():
		return null
	return _equipment_mounts.get(key) as Node3D


func rebuild_from_config(new_cfg: ROVConfig, preserve_damage: bool = true) -> void:
	manipulator = Manipulator.new()
	config = new_cfg
	if config.use_modular_hydrostatics and not config.has_manual_hydrostatic_override():
		config.sync_assembly_hydrostatics()
	_hydro_elements = config.assembly_elements
	_use_distributed_hydro = config.use_modular_hydrostatics and not config.has_manual_hydrostatic_override() and not _hydro_elements.is_empty()
	_active_tool_id = ROVConfig.tool_key_to_enum(config.get_front_tool_id())

	# The cargo is owned by the site for RecoveryPayload; safely reparent legacy child items across model rebuild!
	var saved_legacy_grabbed: Node3D = null
	var saved_legacy_mass: float = 0.0
	var saved_legacy_xf: Transform3D = Transform3D.IDENTITY
	if is_instance_valid(grabbed_item) and not (grabbed_item is RecoveryPayload):
		saved_legacy_grabbed = grabbed_item
		saved_legacy_mass = carried_mass_kg
		saved_legacy_xf = saved_legacy_grabbed.global_transform
		var safe_p: Node = get_parent()
		if safe_p != null:
			saved_legacy_grabbed.reparent(safe_p, true)
		elif is_inside_tree():
			saved_legacy_grabbed.reparent(get_tree().root, true)
		else:
			var gp_old: Node = saved_legacy_grabbed.get_parent()
			if gp_old != null:
				gp_old.remove_child(saved_legacy_grabbed)
		grabbed_item = null
		carried_mass_kg = 0.0
	gripper_open = (config.get_gripper_type() != "none")
	gripper_status_text = "Kıskaç: AÇIK" if gripper_open else "Kıskaç: TAKILI DEĞİL"

	var saved_damage_initialized: bool = preserve_damage and not damage.thruster_efficiency.is_empty()
	var saved_temps: PackedFloat32Array = thruster_temps_c.duplicate() if saved_damage_initialized else PackedFloat32Array()
	var saved_cutouts: PackedFloat32Array = thruster_cutout_timers.duplicate() if saved_damage_initialized else PackedFloat32Array()
	var saved_cutout_mask: PackedByteArray = _prev_cutout_mask.duplicate() if saved_damage_initialized else PackedByteArray()
	var saved_encl_temp: float = enclosure_temp_c if saved_damage_initialized else water_temp_c

	for child in _hull_container.get_children():
		child.queue_free()
	for ec in _extra_hull_colliders:
		if is_instance_valid(ec):
			ec.queue_free()
	_extra_hull_colliders.clear()
	_cad_propeller_meshes.clear()
	_active_cad_clusters.clear()
	last_cad_draw_calls = 0
	last_cad_collider_count = 1
	last_cad_glb_thrusters_spawned = 0
	last_cad_glb_enclosures_spawned = 0
	for n in _thruster_nodes:
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			if not _is_builtin_glb or n.get_parent() == _visual_root:
				n.queue_free()
	for sl in _spotlights:
		if is_instance_valid(sl):
			sl.queue_free()
	for cn in _light_cones:
		if is_instance_valid(cn):
			cn.queue_free()
	_thruster_nodes.clear()
	_propeller_nodes.clear()
	_vector_arrows.clear()
	_wash_particles.clear()
	_spotlights.clear()
	_light_cones.clear()
	_lamp_lenses.clear()
	_embedded_thrusters.clear()
	_embedded_flip_signs.clear()
	_tool_rig.clear()
	_equipment_mounts.clear()
	_sonar_mount = null
	_altimeter_mount = null
	_vertical_return_m = -1.0
	altimeter_valid = false
	altimeter_m = -1.0
	_sonar_cursor = 0
	sonar_bins.fill(sonar_range_m)
	_laser_tips.clear()
	_is_builtin_glb = false
	_camera_gimbal = null
	_sonar_head = null
	_altimeter_node = null
	_jaw_left = null
	_jaw_right = null
	_grab_anchor = null
	_cutter_blade = null
	_brush_spinner = null
	_release_latch = null
	_probe_tip_node = null
	_probe_tip_mat = null
	_tool_anim_player = null
	_sonar_anim_player = null
	_heavy_arm_anim_player = null
	_heavy_arm_deployed = true
	_prev_gripper_open = true
	_prev_brush_held = false
	_prev_probe_held = false
	_prev_latch_open = false
	_prev_cut_held = false
	_tool_cut_timer = 0.0
	_tool_cut_held = false
	_tool_brush_held = false
	_tool_latch_open = false
	_tool_probe_held = false
	_valve_twist_timer = 0.0
	_collision_shape.position = Vector3.ZERO
	var _lamp_origins: Array = []
	var _lamp_mounted: Array = []
	var _aux_cam_lens: Node3D = null
	var _has_tether_anchor: bool = false
	var _tether_anchor_local_override: Vector3 = Vector3.ZERO

	var loaded_ok: bool = false
	if not config.cad_file_path.is_empty() and FileAccess.file_exists(config.cad_file_path):
		var res: Dictionary = CADImporter.load_cad_file(
			config.cad_file_path,
			config.unit_scale,
			config.z_up_to_y_up,
			config.auto_center,
			config.hull_color,
			config.cad_bow_axis,
			config.cad_up_axis
		)
		if bool(res.get("ok", false)):
			var raw_parts: Array[Dictionary] = []
			for rp in res.get("parts", []):
				if rp is Dictionary:
					raw_parts.append(rp as Dictionary)
			CADOptimizer.apply_visibility_policy(raw_parts, config.cad_optimization)

			var active_clusters: Array[Dictionary] = config.thruster_clusters
			if active_clusters.is_empty():
				for cl in res.get("thruster_clusters", []):
					if cl is Dictionary:
						active_clusters.append(cl as Dictionary)
			_active_cad_clusters = active_clusters

			var active_enclosures: Array[Dictionary] = config.cad_enclosures
			if active_enclosures.is_empty():
				for enc in res.get("detected_enclosures", []):
					if enc is Dictionary:
						active_enclosures.append(enc as Dictionary)

			var transparent_tube: bool = bool(config.cad_optimization.get("transparent_acrylic_tube", false))
			var pbr_opts: Dictionary = CADOptimizer.build_pbr_options(config, raw_parts.size(), active_clusters, active_enclosures)
			var batched: Dictionary = CADOptimizer.build_batched_hull_and_propellers(
				raw_parts, active_clusters, transparent_tube, config.hull_color, pbr_opts
			)
			var batched_mesh: ArrayMesh = batched["hull_mesh"] as ArrayMesh
			_cad_propeller_meshes = batched["propeller_meshes"] as Dictionary
			last_cad_draw_calls = int(batched.get("draw_call_count", 1))

			var mi := MeshInstance3D.new()
			mi.name = "ImportedCADHull"
			mi.mesh = batched_mesh if batched_mesh.get_surface_count() > 0 else (res["mesh"] as Mesh)
			_hull_container.add_child(mi)

			if bool(pbr_opts.get("replace_enclosure_with_glb", false)) and not active_enclosures.is_empty():
				var sp_encl: Array[Node3D] = CADOptimizer.spawn_glb_enclosures(_hull_container, active_enclosures, true)
				last_cad_glb_enclosures_spawned = sp_encl.size()
			hull_aabb = res["aabb"] as AABB

			# Compound Convex Colliders (3..10 shapes from exterior parts > 0.12 L so open tunnels stay open!)
			var use_compound: bool = bool(config.cad_optimization.get("simplified_collider", true))
			if use_compound and raw_parts.size() > 1:
				var shapes: Array[Shape3D] = CADOptimizer.build_compound_convex_shapes(raw_parts, hull_aabb, 10)
				_collision_shape.shape = shapes[0]
				last_cad_collider_count = shapes.size()
				for s_i in range(1, shapes.size()):
					var cs := CollisionShape3D.new()
					cs.name = "HullCompoundCol_%d" % s_i
					cs.shape = shapes[s_i]
					add_child(cs)
					_extra_hull_colliders.append(cs)
			else:
				_collision_shape.shape = res["collision_shape"] as Shape3D
				last_cad_collider_count = 1

			config.detected_unit_scale = float(res.get("detected_unit_scale", 1.0))
			config.hull_size_hint = hull_aabb.size
			if res.has("inertia_per_kg"):
				var ipk: Vector3 = res["inertia_per_kg"] as Vector3
				config.inertia_override = ipk * config.dry_mass_kg
			var cad_ov: Dictionary = BlueROV2Model.build_cad_modular_overlays(_hull_container, config)
			if cad_ov.has("sonar_head") and cad_ov["sonar_head"] != null:
				_sonar_head = cad_ov["sonar_head"] as Node3D
			if cad_ov.has("jaw_left") and cad_ov["jaw_left"] != null:
				_jaw_left = cad_ov["jaw_left"] as Node3D
			if cad_ov.has("jaw_right") and cad_ov["jaw_right"] != null:
				_jaw_right = cad_ov["jaw_right"] as Node3D
			if cad_ov.has("grab_anchor") and cad_ov["grab_anchor"] != null:
				_grab_anchor = cad_ov["grab_anchor"] as Node3D
			var ov_lenses: Variant = cad_ov.get("lamp_lenses", [])
			if ov_lenses is Array:
				for olm in ov_lenses:
					if olm is MeshInstance3D:
						_lamp_lenses.append(olm as MeshInstance3D)
			_capture_tool_rest_rotations()
			loaded_ok = true

	if not loaded_ok:
		var def_res: Dictionary = BlueROV2Model.build_vehicle(config)
		var def_node: Node3D = def_res["node"] as Node3D
		_hull_container.add_child(def_node)
		hull_aabb = def_res["aabb"] as AABB
		var col_aabb: AABB = def_res.get("collision_aabb", hull_aabb) as AABB
		_collision_shape.shape = def_res["collision_shape"] as Shape3D
		_collision_shape.position = col_aabb.get_center()
		_is_builtin_glb = bool(def_res.get("is_builtin_glb", false))
		_equipment_mounts = def_res.get("equipment_mounts", {})
		_sonar_mount = _custom_mount("sonar")
		_altimeter_mount = _custom_mount("altimeter")
		_camera_gimbal = def_res.get("camera_gimbal") as Node3D
		_sonar_head = def_res.get("sonar_head") as Node3D
		_altimeter_node = def_res.get("altimeter_node") as Node3D
		_jaw_left = def_res.get("jaw_left") as Node3D
		_jaw_right = def_res.get("jaw_right") as Node3D
		_grab_anchor = def_res.get("grab_anchor") as Node3D
		_cutter_blade = def_res.get("cutter_blade") as Node3D
		_brush_spinner = def_res.get("brush_spinner") as Node3D
		_release_latch = def_res.get("release_latch") as Node3D
		_probe_tip_node = def_res.get("probe_tip") as Node3D
		_tool_anim_player = def_res.get("tool_anim_player") as AnimationPlayer
		_sonar_anim_player = def_res.get("sonar_anim_player") as AnimationPlayer
		_heavy_arm_anim_player = def_res.get("heavy_arm_anim_player") as AnimationPlayer
		_prev_gripper_open = gripper_open
		if _heavy_arm_anim_player != null:
			_play_anim_candidates(_heavy_arm_anim_player, ["deploy"], true)
		_play_initial_tool_idle(_active_tool_id)
		_capture_tool_rest_rotations()
		var lenses_v: Variant = def_res.get("lamp_lenses", [])
		if lenses_v is Array:
			for lm in lenses_v:
				if lm is MeshInstance3D:
					_lamp_lenses.append(lm as MeshInstance3D)
				elif _is_builtin_glb:
					_lamp_lenses.append(null)
		if _is_builtin_glb:
			var emb_v: Variant = def_res.get("embedded_thrusters", [])
			if emb_v is Array:
				for em in emb_v:
					if em is Dictionary:
						_embedded_thrusters.append(em as Dictionary)
			var rig_v: Variant = def_res.get("tool_rig", {})
			if rig_v is Dictionary:
				_tool_rig = rig_v as Dictionary
			var tips_v: Variant = def_res.get("laser_tips", [])
			if tips_v is Array:
				for tp in tips_v:
					if tp is Node3D:
						_laser_tips.append(tp as Node3D)
			var lo_v: Variant = def_res.get("lamp_origins", [])
			if lo_v is Array:
				_lamp_origins = lo_v as Array
			var lm_v: Variant = def_res.get("lamp_mounted", [])
			if lm_v is Array:
				_lamp_mounted = lm_v as Array
			_aux_cam_lens = def_res.get("aux_cam_lens") as Node3D
			if def_res.has("tether_anchor_local"):
				_has_tether_anchor = true
				_tether_anchor_local_override = def_res["tether_anchor_local"] as Vector3
			if not _tool_rig.is_empty():
				set_active_front_tool(_active_tool_id)

	effective_hull_aabb = _compute_effective_hull_aabb(hull_aabb)

	# Keep scaling laser beams parented to _visual_root when driven by hull-mounted GLB laser tips, else _fpv_pivot
	var laser_parent: Node = _visual_root if (_is_builtin_glb and _laser_tips.size() >= 2) else _fpv_pivot
	var laser_xs := [-0.05, 0.05]
	for li_r in range(_laser_beams.size()):
		var lb: MeshInstance3D = _laser_beams[li_r]
		if is_instance_valid(lb):
			if lb.get_parent() != laser_parent:
				lb.reparent(laser_parent, false)
			if laser_parent == _fpv_pivot:
				lb.basis = Basis(Vector3.RIGHT, PI * 0.5)
				lb.scale = Vector3.ONE
				lb.position = Vector3(laser_xs[li_r] if li_r < 2 else 0.0, -0.048, -0.75)
	for li_d in range(_laser_dots.size()):
		var ld: MeshInstance3D = _laser_dots[li_d]
		if is_instance_valid(ld):
			if ld.get_parent() != laser_parent:
				ld.reparent(laser_parent, false)
			if laser_parent == _fpv_pivot:
				ld.basis = Basis.IDENTITY
				ld.scale = Vector3.ONE
				ld.position = Vector3(laser_xs[li_d] if li_d < 2 else 0.0, -0.048, -1.25)

	if not _is_builtin_glb and is_instance_valid(_grab_anchor) and config.get_gripper_type() == "heavy_arm_5dof":
		var modular := _grab_anchor.find_parent("ModularManipulator") as Node3D
		if modular != null:
			_tool_rig["heavy_arm"] = modular
			_heavy_arm_anim_player = ROVAssetLoader.find_anim_player(modular)
			_tool_anim_player = _heavy_arm_anim_player
			_play_anim_candidates(_heavy_arm_anim_player, ["deploy"], true)
			_play_initial_tool_idle(_active_tool_id)

	if _gripper_collision != null:
		_gripper_collision.disabled = loaded_ok or (config.get_gripper_type() == "none")

	if _grab_anchor != null and is_instance_valid(_grab_anchor):
		if _is_builtin_glb:
			_grab_anchor_local = ROVAssetLoader.local_transform_in(_grab_anchor, _visual_root).origin
			if _gripper_collision != null and _gripper_collision.shape is BoxShape3D:
				var gbox := _gripper_collision.shape as BoxShape3D
				var is_heavy_arm: bool = (config.get_gripper_type() == "heavy_arm_5dof")
				gbox.size = Vector3(0.14, 0.10, 0.30) if is_heavy_arm else Vector3(0.09, 0.05, 0.14)
				_gripper_collision.position = _grab_anchor_local + Vector3(0.0, 0.0, 0.12 if is_heavy_arm else 0.06)
		else:
			_grab_anchor_local = Vector3(0.0, -effective_hull_aabb.size.y * 0.30, -(effective_hull_aabb.size.z * 0.5 + 0.085))
	if _has_tether_anchor:
		_tether_lug_local = _tether_anchor_local_override
	else:
		_tether_lug_local = Vector3(0.0, 0.0, effective_hull_aabb.position.z + effective_hull_aabb.size.z)

	if is_instance_valid(grabbed_item) and grabbed_item is RecoveryPayload:
		if can_operate_gripper():
			(grabbed_item as RecoveryPayload).begin_grasp(self, _jaw_tip())
			gripper_open = false
			gripper_status_text = "Taşınıyor: %s (+%.1f kg)" % [str(grabbed_item.get_meta("label", "Numune")), carried_mass_kg]
		else:
			_release_payload()
			gripper_open = false
			gripper_status_text = "Bırakıldı (Ön alet değişti)"
	elif saved_legacy_grabbed != null and is_instance_valid(saved_legacy_grabbed):
		if can_operate_gripper():
			var target_anchor: Node3D = _grab_anchor if is_instance_valid(_grab_anchor) else _visual_root
			if saved_legacy_grabbed.get_parent() != null:
				saved_legacy_grabbed.get_parent().remove_child(saved_legacy_grabbed)
			target_anchor.add_child(saved_legacy_grabbed)
			saved_legacy_grabbed.position = Vector3.ZERO
			saved_legacy_grabbed.rotation = Vector3.ZERO
			grabbed_item = saved_legacy_grabbed
			carried_mass_kg = saved_legacy_mass
			gripper_open = false
			gripper_status_text = "Taşınıyor: %s (+%.1f kg)" % [str(saved_legacy_grabbed.get_meta("label", "Numune")), carried_mass_kg]
		else:
			if saved_legacy_grabbed.get_parent() == null and get_parent() != null:
				get_parent().add_child(saved_legacy_grabbed)
			saved_legacy_grabbed.global_transform = saved_legacy_xf
			if saved_legacy_grabbed.has_meta("col_shape"):
				var cs_rel: CollisionShape3D = saved_legacy_grabbed.get_meta("col_shape") as CollisionShape3D
				if cs_rel != null and is_instance_valid(cs_rel):
					cs_rel.disabled = false
			gripper_open = false
			gripper_status_text = "Bırakıldı (Ön alet değişti)"

	_apply_mass_properties()

	_cog_marker.position = get_effective_cog()
	_cob_marker.position = config.cob_offset
	_cod_marker.position = config.cod_offset
	set_markers_visible(show_vectors)

	var n_t: int = config.thrusters.size()
	thruster_cmds.resize(n_t)
	thruster_actual.resize(n_t)
	thruster_forces_n.resize(n_t)
	thruster_currents_a.resize(n_t)
	thruster_vent_factors.resize(n_t)
	_prop_spin_vel.resize(n_t)
	thruster_cmds.fill(0.0)
	thruster_actual.fill(0.0)
	thrust_world = Vector3.ZERO
	thruster_forces_n.fill(0.0)
	thruster_currents_a.fill(0.0)
	thruster_vent_factors.fill(1.0)
	_prop_spin_vel.fill(0.0)
	if saved_damage_initialized:
		thruster_temps_c = _resize_packed_float(saved_temps, n_t, water_temp_c)
		thruster_cutout_timers = _resize_packed_float(saved_cutouts, n_t, 0.0)
		_prev_cutout_mask = _resize_packed_byte(saved_cutout_mask, n_t, 0)
		enclosure_temp_c = saved_encl_temp
	else:
		thruster_temps_c.resize(n_t)
		thruster_cutout_timers.resize(n_t)
		_prev_cutout_mask.resize(n_t)
		thruster_temps_c.fill(water_temp_c)
		thruster_cutout_timers.fill(0.0)
		_prev_cutout_mask.fill(0)
		enclosure_temp_c = water_temp_c
		last_esc_cutout_idx = -1

	for i in range(n_t):
		_spawn_thruster_visual(config.thrusters[i], i)

	# FPV Camera
	if _is_builtin_glb and _camera_gimbal != null and is_instance_valid(_camera_gimbal):
		var gim_loc: Vector3 = ROVAssetLoader.local_transform_in(_camera_gimbal, _visual_root).origin
		var dome_z: float = float(ROVAssetLoader.FPV_PIVOT_Z.get(config.platform_id(), gim_loc.z - 0.065))
		_fpv_pivot.position = Vector3(gim_loc.x, gim_loc.y - 0.004, dome_z)
		_fpv_camera.position = Vector3.ZERO
		if config.cameras.size() > 0:
			var cam_g: Dictionary = config.cameras[0]
			fpv_tilt_deg = float(cam_g.get("tilt_deg", -5.0))
			_fpv_camera.fov = clampf(float(cam_g.get("fov", 96.0)), 45.0, 125.0)
		else:
			fpv_tilt_deg = -4.0
	elif config.cameras.size() > 0:
		var cam_d: Dictionary = config.cameras[0]
		var cpos: Array = cam_d.get("position", [0.0, 0.014, -0.175])
		_fpv_pivot.position = Vector3(float(cpos[0]), float(cpos[1]), float(cpos[2]))
		_fpv_camera.position = Vector3.ZERO
		fpv_tilt_deg = float(cam_d.get("tilt_deg", -5.0))
		_fpv_camera.fov = clampf(float(cam_d.get("fov", 96.0)), 45.0, 125.0)
	else:
		_fpv_pivot.position = Vector3(0.0, 0.014, effective_hull_aabb.position.z)
		_fpv_camera.position = Vector3.ZERO
		fpv_tilt_deg = -5.0
	adjust_fpv_tilt(0.0)

	if _aux_camera != null:
		var aux_d: Variant = config.accessories.get("aux_camera", {})
		if aux_d is Dictionary and bool((aux_d as Dictionary).get("enabled", false)):
			var ad := aux_d as Dictionary
			_aux_camera.fov = clampf(float(ad.get("fov", 92.0)), 45.0, 125.0)
			if _is_builtin_glb and _aux_cam_lens != null and is_instance_valid(_aux_cam_lens):
				# Stock GLB slots are inverted. A user mount must retain its chosen roll.
				var lens_xf: Transform3D = ROVAssetLoader.local_transform_in(_aux_cam_lens, _visual_root)
				var fwd_local: Vector3 = (-lens_xf.basis.z).normalized()
				var up_hint: Vector3 = Vector3.FORWARD if absf(fwd_local.y) > 0.96 else Vector3.UP
				_aux_camera.position = lens_xf.origin + fwd_local * 0.008
				_aux_camera.basis = lens_xf.basis.orthonormalized() if _custom_mount("camera") != null else Basis.looking_at(fwd_local, up_hint)
			else:
				var ap: Array = ad.get("position", [0.0, -0.108, -0.02])
				var ar: Array = ad.get("rotation_deg", [-90.0, 0.0, 0.0])
				_aux_camera.position = Vector3(float(ap[0]), float(ap[1]), float(ap[2]))
				_aux_camera.rotation_degrees = Vector3(float(ar[0]), float(ar[1]), float(ar[2]))
		else:
			_aux_camera.position = Vector3(0.0, -0.108, -0.02)
			_aux_camera.rotation_degrees = Vector3(-90.0, 0.0, 0.0)

	# Shadow-casting SpotLights + Volumetric Underwater Light Cones
	var cone_mesh: ArrayMesh = ProceduralMeshes.build_volumetric_cone(0.020, 1.55, 6.8, 18)
	for l_i in range(config.lights.size()):
		var l_dict: Dictionary = config.lights[l_i]
		if _is_builtin_glb and l_i < _lamp_mounted.size() and (not bool(_lamp_mounted[l_i]) or (l_i < _lamp_origins.size() and _lamp_origins[l_i] == null)):
			_spotlights.append(null)
			_light_cones.append(null)
			continue
		var sl := SpotLight3D.new()
		if _is_builtin_glb and l_i < _lamp_origins.size() and _lamp_origins[l_i] is Transform3D:
			sl.transform = _lamp_origins[l_i] as Transform3D
		else:
			var lp: Array = l_dict.get("position", [0.0, 0.05, -0.22])
			var lr: Array = l_dict.get("rotation_deg", [-6.0, 0.0, 0.0])
			sl.position = Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
			sl.rotation_degrees = Vector3(float(lr[0]), float(lr[1]), float(lr[2]))
		sl.light_energy = clampf(float(l_dict.get("lumens", 1800.0)) / 310.0, 0.8, 18.0)
		sl.spot_range = clampf(float(l_dict.get("range", 26.0)), 4.0, 50.0)
		sl.spot_angle = clampf(float(l_dict.get("angle_deg", 48.0)), 14.0, 80.0)
		sl.light_color = Color(0.96, 0.99, 0.94) # Crisp neutral subsea LED (not icy blue!)
		sl.light_volumetric_fog_energy = 3.4
		sl.shadow_enabled = (l_i < 2)
		sl.shadow_bias = 0.04
		_visual_root.add_child(sl)
		_spotlights.append(sl)

		var cone := MeshInstance3D.new()
		cone.mesh = cone_mesh
		cone.material_override = PBRMaterials.get_volumetric_beam_mat(Color(0.86, 0.96, 0.88, 1.0), 0.14, 0.55)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sl.add_child(cone)
		_light_cones.append(cone)

	if saved_damage_initialized:
		var nt_dmg: int = maxi(1, config.thrusters.size())
		var nl_dmg: int = maxi(2, config.lights.size())
		damage.light_states = _resize_packed_int(damage.light_states, nl_dmg, 2)
		damage.thruster_efficiency = _resize_packed_float(damage.thruster_efficiency, nt_dmg, 1.0)
		damage.thruster_fouled = _resize_packed_byte(damage.thruster_fouled, nt_dmg, 0)
		damage.esc_burned = _resize_packed_byte(damage.esc_burned, nt_dmg, 0)
		damage.esc_thermal_stress = _resize_packed_float(damage.esc_thermal_stress, nt_dmg, 0.0)
		for ti_b in range(mini(config.thrusters.size(), damage.esc_burned.size())):
			if damage.esc_burned[ti_b] == 1:
				config.thrusters[ti_b]["failed"] = true
	else:
		damage.reset_for_config(config.thrusters.size(), config.lights.size())
		hull_health_pct = 100.0
		hull_warning_timer = 0.0
	set_lights_enabled(lights_enabled and not config.lights.is_empty())
	set_lasers_enabled(lasers_enabled and config.has_lasers())

	mixer.rebuild(config)
	# Preserve the pilot's gain across kit changes and restore it on vehicle swaps.
	if mixer.akin_steering and _gain_before_akin < 0.0:
		_gain_before_akin = pilot_gain
		pilot_gain = 1.0
	elif not mixer.akin_steering and _gain_before_akin >= 0.0:
		pilot_gain = _gain_before_akin
		_gain_before_akin = -1.0
	_thruster_wake_pairs = compute_wake_pairs(config.thrusters)
	if battery_dead or damage.enclosure_imploded:
		battery_voltage = 0.0
	else:
		var cells_n: int = maxi(3, int(config.battery.get("cells", 4)))
		battery_voltage = float(cells_n) * evaluate_lipo_cell_voltage(battery_percent * 0.01)


static func compute_wake_pairs(thrusters: Array[Dictionary]) -> Array[Dictionary]:
	## Precomputes upstream->downstream thruster jet wake shadowing pairs.
	var pairs: Array[Dictionary] = []
	var n: int = thrusters.size()
	for i in range(n):
		var pos_i: Vector3 = ROVConfig.get_thruster_pos_local(thrusters[i])
		var blow_i: Vector3 = -ROVConfig.get_thruster_force_dir_local(thrusters[i])
		for j in range(n):
			if i == j:
				continue
			var pos_j: Vector3 = ROVConfig.get_thruster_pos_local(thrusters[j])
			var delta: Vector3 = pos_j - pos_i
			var d: float = delta.length()
			if d <= 0.05 or d >= 0.45:
				continue
			var dir_ij: Vector3 = delta / d
			var align_fwd: float = blow_i.dot(dir_ij)
			var align_rev: float = (-blow_i).dot(dir_ij)
			if align_fwd > 0.86 or align_rev > 0.86:
				pairs.append({
					"src": i,
					"dst": j,
					"sign": 1.0 if align_fwd > 0.86 else -1.0,
					"strength": clampf((1.0 - d / 0.45) * 0.28, 0.05, 0.24),
				})
	return pairs


static func compute_wake_efficiency(thruster_idx: int, wake_pairs: Array[Dictionary], actuations: PackedFloat32Array) -> float:
	var wake_pen: float = 0.0
	for wp in wake_pairs:
		if int(wp["dst"]) == thruster_idx:
			var src_i: int = int(wp["src"])
			if src_i >= 0 and src_i < actuations.size():
				var src_drive: float = actuations[src_i] * float(wp["sign"])
				if src_drive > 0.25:
					wake_pen += float(wp["strength"]) * clampf((src_drive - 0.25) / 0.75, 0.0, 1.0)
	return clampf(1.0 - wake_pen, 0.65, 1.0)


func get_effective_mass_kg() -> float:
	return max(0.5, config.dry_mass_kg + extra_ballast_kg + damage.leak_water_kg)


func get_effective_cog() -> Vector3:
	return config.cog_offset + Vector3(0.0, 0.0, cog_trim_z_m)


func refresh_hydrostatics_live() -> void:
	if config == null:
		return
	_hydro_elements = config.assembly_elements
	_use_distributed_hydro = config.use_modular_hydrostatics and not config.has_manual_hydrostatic_override() and not _hydro_elements.is_empty()
	_apply_mass_properties()


func _apply_mass_properties() -> void:
	var dry: float = get_effective_mass_kg()
	_base_added_mass_kg = minf(config.added_mass_linear.x, minf(config.added_mass_linear.y, config.added_mass_linear.z))
	var eff_mass: float = max(0.5, dry + _base_added_mass_kg)
	mass = eff_mass
	center_of_mass = get_effective_cog()

	var r_max: float = minf(1.8, maxf(0.25, effective_hull_aabb.size.length() * 0.65))
	var i_cap: float = maxf(4.0, dry * r_max * r_max)
	var raw_i: Vector3
	if config.inertia_override.length_squared() > 1e-6:
		raw_i = config.inertia_override + config.added_mass_angular
	else:
		var sx: float = max(0.15, effective_hull_aabb.size.x)
		var sy: float = max(0.12, effective_hull_aabb.size.y)
		var sz: float = max(0.18, effective_hull_aabb.size.z)
		raw_i = Vector3(
			(1.0 / 12.0) * dry * (sy * sy + sz * sz) * 1.25 + config.added_mass_angular.x,
			(1.0 / 12.0) * dry * (sx * sx + sz * sz) * 1.25 + config.added_mass_angular.y,
			(1.0 / 12.0) * dry * (sx * sx + sy * sy) * 1.25 + config.added_mass_angular.z
		)
	inertia = Vector3(
		clampf(raw_i.x, 0.015, i_cap),
		clampf(raw_i.y, 0.015, i_cap),
		clampf(raw_i.z, 0.015, i_cap)
	)


func _spawn_thruster_visual(t: Dictionary, idx: int = -1) -> void:
	if _is_builtin_glb and idx >= 0 and idx < _embedded_thrusters.size():
		var em: Dictionary = _embedded_thrusters[idx]
		var mount: Node3D = em.get("mount") as Node3D
		if mount != null and is_instance_valid(mount):
			var mount_xf: Transform3D = ROVAssetLoader.local_transform_in(mount, _visual_root)
			var cfg_pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
			# Stock Blender Mount_M* differs by up to 0.091 m (MANTIS-4 M3/M4) from legacy rov_config;
			# keep embedded GLB pod unless user explicitly dragged it > 0.14 m away in Workshop.
			if mount_xf.origin.distance_to(cfg_pos) <= 0.14:
				var cfg_dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
				var flip_sign: float = -1.0 if (-mount_xf.basis.z).dot(cfg_dir) < 0.0 else 1.0

				var arrow_g := Node3D.new()
				arrow_g.name = "ThrustArrow"
				arrow_g.visible = show_vectors
				if flip_sign < 0.0:
					arrow_g.rotation_degrees.y = 180.0
				var am_g := MeshInstance3D.new()
				var ac_g := CylinderMesh.new()
				ac_g.top_radius = 0.004; ac_g.bottom_radius = 0.004; ac_g.height = 0.14
				am_g.mesh = ac_g
				am_g.rotation_degrees = Vector3(90.0, 0.0, 0.0)
				am_g.position = Vector3(0.0, 0.0, -0.09)
				am_g.material_override = PBRMaterials.get_emissive_led(Color(0.14, 0.96, 0.48), 1.6)
				arrow_g.add_child(am_g)
				mount.add_child(arrow_g)

				var wash_g := GPUParticles3D.new()
				wash_g.name = "JetWash"
				wash_g.amount = 14
				wash_g.lifetime = 0.55
				wash_g.emitting = false
				wash_g.position = Vector3(0.0, 0.0, 0.045 * flip_sign)
				if flip_sign < 0.0:
					wash_g.rotation_degrees.y = 180.0
				var wpm_g := ParticleProcessMaterial.new()
				wpm_g.direction = Vector3(0.0, 0.0, 1.0)
				wpm_g.spread = 18.0
				wpm_g.initial_velocity_min = 0.9
				wpm_g.initial_velocity_max = 1.9
				wpm_g.gravity = Vector3(0.0, 0.25, 0.0)
				wash_g.process_material = wpm_g
				var wsph_g := SphereMesh.new()
				wsph_g.radius = 0.005; wsph_g.height = 0.010
				wash_g.draw_pass_1 = wsph_g
				mount.add_child(wash_g)

				_thruster_nodes.append(mount)
				_propeller_nodes.append(em.get("propeller") as Node3D)
				_vector_arrows.append(arrow_g)
				_wash_particles.append(wash_g)
				_embedded_flip_signs.append(flip_sign)
				return
			else:
				mount.visible = false

	var cad_prop_key: String = str(t.get("cad_propeller_part", ""))
	var is_cad_backed: bool = bool(t.get("from_cad_cluster", false)) or (not cad_prop_key.is_empty() and _cad_propeller_meshes.has(cad_prop_key))
	var swap_glb_thrusters: bool = (not config.cad_file_path.is_empty()) and bool(config.cad_optimization.get("replace_thrusters_with_glb", false))

	if swap_glb_thrusters:
		var mdl: String = str(t.get("model", t.get("brand", "T200")))
		var tgt_diam: float = CADOptimizer.estimate_thruster_target_diameter(t, _active_cad_clusters) if is_cad_backed else -1.0
		var gres: Dictionary = ROVAssetLoader.build_standalone_thruster(mdl, tgt_diam)
		if bool(gres.get("ok", false)) and gres.get("pod") is Node3D:
			var gpod: Node3D = gres["pod"] as Node3D
			gpod.name = "SwappedGLBThruster_%d_%s" % [idx + 1, mdl]
			var gp_arr: Array = t.get("position", [0.0, 0.0, 0.0])
			var gr_arr: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
			gpod.position = Vector3(float(gp_arr[0]), float(gp_arr[1]), float(gp_arr[2]))
			gpod.rotation_degrees = Vector3(float(gr_arr[0]), float(gr_arr[1]), float(gr_arr[2]))
			var gprop: Node3D = gres.get("propeller") as Node3D
			var gflip: float = float(gres.get("flip_sign", 1.0))

			var garrow := Node3D.new()
			garrow.name = "ThrustArrow"
			garrow.visible = show_vectors
			var gam := MeshInstance3D.new()
			var gac := CylinderMesh.new()
			gac.top_radius = 0.004; gac.bottom_radius = 0.004; gac.height = 0.14
			gam.mesh = gac
			gam.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			gam.position = Vector3(0.0, 0.0, -0.09)
			gam.material_override = PBRMaterials.get_emissive_led(Color(0.14, 0.96, 0.48), 1.6)
			garrow.add_child(gam)
			gpod.add_child(garrow)

			var gwash := GPUParticles3D.new()
			gwash.name = "JetWash"
			gwash.amount = 14
			gwash.lifetime = 0.55
			gwash.emitting = false
			gwash.position = Vector3(0.0, 0.0, 0.045)
			var gwpm := ParticleProcessMaterial.new()
			gwpm.direction = Vector3(0.0, 0.0, 1.0)
			gwpm.spread = 18.0
			gwpm.initial_velocity_min = 0.9
			gwpm.initial_velocity_max = 1.9
			gwpm.gravity = Vector3(0.0, 0.25, 0.0)
			gwash.process_material = gwpm
			var gwsph := SphereMesh.new()
			gwsph.radius = 0.006; gwsph.height = 0.012
			gwash.draw_pass_1 = gwsph
			gpod.add_child(gwash)

			_visual_root.add_child(gpod)
			_thruster_nodes.append(gpod)
			_propeller_nodes.append(gprop)
			_vector_arrows.append(garrow)
			_wash_particles.append(gwash)
			_embedded_flip_signs.append(gflip)
			last_cad_glb_thrusters_spawned += 1
			return

	if is_cad_backed and not config.cad_file_path.is_empty():
		# Do NOT spawn a duplicate artificial T200 shroud over the user's real CAD nozzle!
		# Mount the user's extracted CAD propeller mesh inside a pivot aligned with the true thrust axis.
		var pod := Node3D.new()
		pod.name = "CADThruster_%s" % str(t.get("name", "M"))
		var p_arr: Array = t.get("position", [0.0, 0.0, 0.0])
		var r_arr: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
		pod.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		pod.rotation_degrees = Vector3(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]))

		var prop_pivot := Node3D.new()
		prop_pivot.name = "CADPropPivot"
		pod.add_child(prop_pivot)

		if _cad_propeller_meshes.has(cad_prop_key):
			var pm_info: Dictionary = _cad_propeller_meshes[cad_prop_key]
			var pmi := MeshInstance3D.new()
			pmi.name = "CADPropellerMesh"
			pmi.mesh = pm_info["mesh"] as ArrayMesh
			# Transform vertices (centered at cluster pivot in ROV hull space) into pod local space
			# so prop_pivot.rotate_z(...) spins cleanly around the thruster's exact axis!
			var inv_b: Basis = pod.basis.inverse()
			pmi.basis = inv_b
			var delta_piv: Vector3 = (pm_info["pivot"] as Vector3) - pod.position
			pmi.position = inv_b * delta_piv
			prop_pivot.add_child(pmi)

		# Thrust vector arrow (local -Z = thrust direction)
		var arrow := Node3D.new()
		arrow.visible = show_vectors
		var am := MeshInstance3D.new()
		var ac := CylinderMesh.new()
		ac.top_radius = 0.004; ac.bottom_radius = 0.004; ac.height = 0.14
		am.mesh = ac
		am.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		am.position = Vector3(0.0, 0.0, -0.09)
		am.material_override = PBRMaterials.get_emissive_led(Color(0.14, 0.96, 0.48), 1.6)
		arrow.add_child(am)
		pod.add_child(arrow)

		# Underwater jet wash bubbles (blown along local +Z, opposite thrust!)
		var wash := GPUParticles3D.new()
		wash.amount = 14
		wash.lifetime = 0.55
		wash.emitting = false
		wash.position = Vector3(0.0, 0.0, 0.04)
		var wpm := ParticleProcessMaterial.new()
		wpm.direction = Vector3(0.0, 0.0, 1.0)
		wpm.spread = 18.0
		wpm.initial_velocity_min = 0.9
		wpm.initial_velocity_max = 1.9
		wpm.gravity = Vector3(0.0, 0.25, 0.0)
		wash.process_material = wpm
		var wsph := SphereMesh.new()
		wsph.radius = 0.006; wsph.height = 0.012
		wash.draw_pass_1 = wsph
		pod.add_child(wash)

		_visual_root.add_child(pod)
		_thruster_nodes.append(pod)
		_propeller_nodes.append(prop_pivot)
		_vector_arrows.append(arrow)
		_wash_particles.append(wash)
		_embedded_flip_signs.append(1.0)
		return

	var res: Dictionary = BlueROV2Model.build_t200_pod(t, show_vectors)
	var pod: Node3D = res["pod"] as Node3D
	_visual_root.add_child(pod)
	_thruster_nodes.append(pod)
	_propeller_nodes.append(res["propeller"] as Node3D)
	_vector_arrows.append(res["arrow"] as Node3D)
	_wash_particles.append(res["wash"] as GPUParticles3D)
	_embedded_flip_signs.append(1.0)


func _capture_tool_rest_rotations() -> void:
	_jaw_left_rest_rot = _jaw_left.rotation_degrees if (_jaw_left != null and is_instance_valid(_jaw_left)) else Vector3.ZERO
	_jaw_right_rest_rot = _jaw_right.rotation_degrees if (_jaw_right != null and is_instance_valid(_jaw_right)) else Vector3.ZERO
	_cutter_rest_rot = _cutter_blade.rotation_degrees if (_cutter_blade != null and is_instance_valid(_cutter_blade)) else Vector3.ZERO
	_latch_rest_rot = _release_latch.rotation_degrees if (_release_latch != null and is_instance_valid(_release_latch)) else Vector3.ZERO
	_probe_tip_mat = null
	if _probe_tip_node != null and is_instance_valid(_probe_tip_node):
		var mi: MeshInstance3D = _probe_tip_node as MeshInstance3D
		if mi == null:
			for ch in _probe_tip_node.get_children():
				if ch is MeshInstance3D:
					mi = ch as MeshInstance3D
					break
		if mi != null:
			var pmat := StandardMaterial3D.new()
			pmat.albedo_color = Color(0.95, 0.56, 0.14)
			pmat.emission_enabled = true
			pmat.emission = Color(1.0, 0.60, 0.16)
			pmat.emission_energy_multiplier = 0.2
			mi.material_override = pmat
			_probe_tip_mat = pmat


static func resolve_anim_clip(ap: AnimationPlayer, candidates: PackedStringArray) -> String:
	if ap == null or not is_instance_valid(ap):
		return ""
	for cand in candidates:
		if ap.has_animation(cand):
			return cand
	return ""


func _play_anim_candidates(ap: AnimationPlayer, candidates: PackedStringArray, force_restart: bool = false) -> bool:
	var clip: String = resolve_anim_clip(ap, candidates)
	if clip.is_empty():
		return false
	if force_restart or ap.current_animation != clip or not ap.is_playing():
		ap.play(clip)
	return true


func _play_tool_clip(clip_name: String, force_restart: bool = false) -> bool:
	var cands: PackedStringArray = [clip_name]
	match clip_name:
		"spin_loop":
			cands = ["spin_loop", "spin"]
		"cut_loop":
			cands = ["cut_loop", "cut"]
		"scan_loop":
			cands = ["scan_loop", "scan"]
		"close":
			cands = ["close", "jaw_close"]
		"open":
			cands = ["open", "jaw_open"]
		"valve_grip_pulse":
			cands = ["valve_grip_pulse", "valve_turn", "close"]
	return _play_anim_candidates(_tool_anim_player, cands, force_restart)


func _play_initial_tool_idle(tool_id: int) -> void:
	if tool_id == ROVToolManager.ToolType.GRIPPER and _heavy_arm_anim_player != null and is_instance_valid(_heavy_arm_anim_player) and _tool_anim_player == _heavy_arm_anim_player:
		var dep_clip: String = resolve_anim_clip(_heavy_arm_anim_player, ["deploy"])
		if not dep_clip.is_empty() and _heavy_arm_anim_player.is_playing() and _heavy_arm_anim_player.current_animation == dep_clip:
			var open_clip: String = resolve_anim_clip(_heavy_arm_anim_player, ["jaw_open", "idle_open", "open"])
			if not open_clip.is_empty() and _heavy_arm_anim_player.get_queue().is_empty():
				_heavy_arm_anim_player.queue(open_clip)
			return
	match tool_id:
		ROVToolManager.ToolType.GRIPPER:
			_play_anim_candidates(_tool_anim_player, ["idle_open", "open", "jaw_open"])
		ROVToolManager.ToolType.LIFT_BAG:
			_play_anim_candidates(_tool_anim_player, ["idle_packed", "reset_packed"])
		ROVToolManager.ToolType.ROPE_CUTTER:
			_play_anim_candidates(_tool_anim_player, ["idle_open"])
		ROVToolManager.ToolType.CLEANING_BRUSH:
			_play_anim_candidates(_tool_anim_player, ["idle"])
		ROVToolManager.ToolType.THERMAL_PROBE:
			_play_anim_candidates(_tool_anim_player, ["idle_stowed"])


func set_heavy_arm_deployed(deployed: bool) -> bool:
	if not deployed and is_instance_valid(grabbed_item):
		return false
	if _heavy_arm_anim_player == null or not is_instance_valid(_heavy_arm_anim_player):
		return false
	var started := _play_anim_candidates(_heavy_arm_anim_player, ["deploy"] if deployed else ["stow"], true)
	if started:
		manipulator = Manipulator.new()
		_heavy_arm_deployed = deployed
	return started


func set_active_front_tool(tool_id: int) -> void:
	if not manipulator.joints.is_empty():
		if tool_id == _active_tool_id:
			return
		manipulator = Manipulator.new()
	if is_instance_valid(grabbed_item) and tool_id > 0:
		_release_payload()
	_active_tool_id = 0 if tool_id < 0 else posmod(tool_id, ROVAssetLoader.TOOL_GLBS.size())
	if not _is_builtin_glb or _tool_rig.is_empty():
		return
	var refs: Dictionary = ROVAssetLoader.set_active_front_tool(_tool_rig, _active_tool_id, _hull_container)
	_jaw_left = refs.get("jaw_left") as Node3D
	_jaw_right = refs.get("jaw_right") as Node3D
	_grab_anchor = refs.get("grab_anchor") as Node3D
	_cutter_blade = refs.get("cutter_blade") as Node3D
	_brush_spinner = refs.get("brush_spinner") as Node3D
	_release_latch = refs.get("release_latch") as Node3D
	_probe_tip_node = refs.get("probe_tip") as Node3D
	_tool_anim_player = refs.get("anim_player") as AnimationPlayer
	_capture_tool_rest_rotations()
	_tool_cut_timer = 0.0
	_tool_cut_held = false
	_tool_brush_held = false
	_tool_latch_open = false
	_tool_probe_held = false
	_prev_cut_held = false
	_prev_brush_held = false
	_prev_latch_open = false
	_prev_probe_held = false
	_prev_gripper_open = gripper_open
	_valve_twist_timer = 0.0
	_play_initial_tool_idle(_active_tool_id)
	if _grab_anchor != null and is_instance_valid(_grab_anchor):
		_grab_anchor_local = ROVAssetLoader.local_transform_in(_grab_anchor, _visual_root).origin


func trigger_cutter_snap() -> void:
	if _tool_cut_timer <= 0.02:
		_tool_cut_timer = 0.53
		_play_anim_candidates(_tool_anim_player, ["cut_snap", "cut"], true)


func trigger_tool_animation(tool_id: int, active_progress: float = 0.0, delta: float = 0.0, is_held: bool = false) -> void:
	var dt_c: float = maxf(delta, 0.016)
	var eff_held: bool = is_held or active_progress > 0.0
	_tool_brush_held = (tool_id == ROVToolManager.ToolType.CLEANING_BRUSH) and eff_held and not is_tools_locked_by_bms()
	_tool_cut_held = (tool_id == ROVToolManager.ToolType.ROPE_CUTTER) and eff_held and not is_tools_locked_by_bms()
	_tool_latch_open = (tool_id == ROVToolManager.ToolType.LIFT_BAG) and (eff_held or active_progress > 0.15) and not is_tools_locked_by_bms()
	_tool_probe_held = (tool_id == ROVToolManager.ToolType.THERMAL_PROBE) and (eff_held or active_progress > 0.02) and not is_tools_locked_by_bms()

	if _brush_particles != null and is_instance_valid(_brush_particles):
		_brush_particles.emitting = _tool_brush_held
		if _brush_spinner != null and is_instance_valid(_brush_spinner):
			_brush_particles.position = ROVAssetLoader.local_transform_in(_brush_spinner, _visual_root).origin

	if not _is_builtin_glb:
		return
	match tool_id:
		ROVToolManager.ToolType.ROPE_CUTTER:
			if _tool_cut_held:
				if not _prev_cut_held and _tool_cut_timer <= 0.0:
					_tool_cut_timer = 0.53
					_play_anim_candidates(_tool_anim_player, ["cut_snap", "cut"], true)
				elif _prev_cut_held:
					_play_anim_candidates(_tool_anim_player, ["cut_loop", "cut"])
			elif _prev_cut_held and _tool_cut_timer <= 0.0:
				_play_anim_candidates(_tool_anim_player, ["idle_open"])
			_prev_cut_held = _tool_cut_held
		ROVToolManager.ToolType.LIFT_BAG:
			if _tool_latch_open:
				if active_progress > 0.05:
					_play_anim_candidates(_tool_anim_player, ["deploy_bag", "inflate"])
				elif not _prev_latch_open:
					_play_anim_candidates(_tool_anim_player, ["latch_open"], true)
			elif _prev_latch_open:
				_play_anim_candidates(_tool_anim_player, ["reset_packed", "idle_packed"], true)
			_prev_latch_open = _tool_latch_open
		ROVToolManager.ToolType.CLEANING_BRUSH:
			if _tool_brush_held:
				var played_brush: bool = _play_anim_candidates(_tool_anim_player, ["spin_loop", "spin"])
				if _brush_spinner != null and is_instance_valid(_brush_spinner):
					if not played_brush:
						_brush_spinner.rotate_z(dt_c * 32.0)
			elif _prev_brush_held:
				_play_anim_candidates(_tool_anim_player, ["idle"], true)
			_prev_brush_held = _tool_brush_held
		ROVToolManager.ToolType.THERMAL_PROBE:
			if _tool_probe_held and not _prev_probe_held:
				_play_anim_candidates(_tool_anim_player, ["probe_extend"], true)
			elif not _tool_probe_held and _prev_probe_held:
				_play_anim_candidates(_tool_anim_player, ["probe_retract", "idle_stowed"], true)
			_prev_probe_held = _tool_probe_held


func set_thruster_failed(idx: int, failed: bool) -> void:
	if idx < 0 or idx >= config.thrusters.size():
		return
	config.thrusters[idx]["failed"] = failed
	mixer.rebuild(config)
	if _is_builtin_glb and idx < _embedded_thrusters.size():
		var sh: MeshInstance3D = _embedded_thrusters[idx].get("shroud") as MeshInstance3D
		if sh != null and is_instance_valid(sh):
			sh.material_override = PBRMaterials.get_emissive_led(Color(0.95, 0.14, 0.16), 1.4) if failed else null
			return
	if idx < _thruster_nodes.size() and is_instance_valid(_thruster_nodes[idx]):
		var pod: Node3D = _thruster_nodes[idx]
		var shroud := pod.get_node_or_null("ShroudMesh") as MeshInstance3D
		if shroud != null:
			shroud.material_override = PBRMaterials.get_emissive_led(Color(0.95, 0.14, 0.16), 1.4) if failed else PBRMaterials.get_carbon_fiber(Color(0.14, 0.15, 0.15), 5.0)


func reset_pose(pos: Vector3, yaw_deg: float = 0.0) -> void:
	var old_tip := _jaw_tip() if (is_instance_valid(grabbed_item) and grabbed_item is RecoveryPayload) else Vector3.ZERO
	manipulator.leave()
	if not manipulator.joints.is_empty():
		manipulator.apply_pose(Manipulator.HOME)
	global_position = pos
	global_rotation = Vector3(0.0, deg_to_rad(yaw_deg), 0.0)
	force_update_transform()
	if is_instance_valid(grabbed_item) and grabbed_item is RecoveryPayload:
		grabbed_item.global_position += _jaw_tip() - old_tip
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_lin_vel = Vector3.ZERO
	_accel_local_filt = Vector3.ZERO
	_accel_world_filt = Vector3.ZERO
	_spawn_grace_timer = spawn_grace_s
	_prop_spin_vel.fill(0.0)
	last_cavitation_factor = 1.0
	last_wake_loss_pct = 0.0
	hull_health_pct = 100.0
	hull_warning_timer = 0.0
	last_impact_dv = 0.0
	silt_cloud_intensity = 0.0
	thruster_cmds.fill(0.0)
	thruster_actual.fill(0.0)
	thrust_world = Vector3.ZERO
	thruster_forces_n.fill(0.0)
	thruster_currents_a.fill(0.0)
	thruster_temps_c.fill(water_temp_c)
	thruster_cutout_timers.fill(0.0)
	thruster_vent_factors.fill(1.0)
	_prev_cutout_mask.fill(0)
	enclosure_temp_c = water_temp_c
	last_esc_cutout_idx = -1
	last_min_vent_factor = 1.0
	brownout_active = false
	battery_dead = false
	bms_tier = 0
	_prev_bms_tier = 0
	_prev_imploded = false
	_prev_pressure_warn = false
	pending_audio_events.clear()
	_tool_cut_timer = 0.0
	_valve_twist_timer = 0.0
	last_vert_saturated_sinking = false
	telemetry_history.clear()
	_vertical_return_m = -1.0
	controller.reset_targets(maxf(0.0, -pos.y), deg_to_rad(yaw_deg), pos, maxf(1.0, bottom_clearance_m(pos)))


func _process(delta: float) -> void:
	_sim_clock += delta
	if hull_warning_timer > 0.0:
		hull_warning_timer = maxf(0.0, hull_warning_timer - delta)

	var sonar_active: bool = physics_active and bms_tier < 2 and not battery_dead and not damage.enclosure_imploded
	if _sonar_anim_player != null and is_instance_valid(_sonar_anim_player):
		var sc_clip: String = resolve_anim_clip(_sonar_anim_player, ["scan_loop", "scan"])
		if not sc_clip.is_empty():
			if sonar_active:
				if _sonar_anim_player.current_animation != sc_clip or not _sonar_anim_player.is_playing():
					_sonar_anim_player.play(sc_clip)
			elif _sonar_anim_player.is_playing():
				_sonar_anim_player.pause()
	elif _sonar_head != null and is_instance_valid(_sonar_head) and sonar_active:
		_sonar_head.rotate_y(delta * 2.8)

	# Gripper jaws: prefer Blender NLA AnimationPlayer clips when available, else procedural rest_rot fallback
	if _active_tool_id == ROVToolManager.ToolType.GRIPPER:
		if _valve_twist_timer > 0.0:
			_valve_twist_timer = maxf(0.0, _valve_twist_timer - delta)
		if not manipulator.joints.is_empty():
			var spread := 22.0 if gripper_open and _valve_twist_timer <= 0.0 else 2.0
			_jaw_left.rotation_degrees.y = move_toward(_jaw_left.rotation_degrees.y, spread, 72.0 * delta)
			_jaw_right.rotation_degrees.y = -_jaw_left.rotation_degrees.y
		elif gripper_open != _prev_gripper_open:
			_prev_gripper_open = gripper_open
			if _valve_twist_timer <= 0.0:
				var g_cands: PackedStringArray = ["open", "jaw_open"] if gripper_open else ["close", "jaw_close"]
				_play_anim_candidates(_tool_anim_player, g_cands, true)
		var has_jaw_nla: bool = not resolve_anim_clip(_tool_anim_player, ["open", "close", "jaw_open", "jaw_close"]).is_empty()
		if manipulator.joints.is_empty() and not has_jaw_nla and _jaw_left != null and _jaw_right != null and is_instance_valid(_jaw_left) and is_instance_valid(_jaw_right):
			var close_ang: float = 0.0
			var twist_z: float = 0.0
			if _valve_twist_timer > 0.0:
				var u_vt: float = 1.0 - (_valve_twist_timer / 0.65)
				close_ang = -18.0 if u_vt < 0.78 else lerpf(-18.0, 0.0, (u_vt - 0.78) / 0.22)
				twist_z = sin(clampf((u_vt - 0.15) / 0.62, 0.0, 1.0) * PI) * 32.0
			else:
				close_ang = 0.0 if gripper_open else -18.0
			_jaw_left.rotation_degrees.y = lerpf(_jaw_left.rotation_degrees.y, _jaw_left_rest_rot.y + close_ang, clampf(delta * 14.0, 0.0, 1.0))
			_jaw_right.rotation_degrees.y = lerpf(_jaw_right.rotation_degrees.y, _jaw_right_rest_rot.y - close_ang, clampf(delta * 14.0, 0.0, 1.0))
			_jaw_left.rotation_degrees.z = _jaw_left_rest_rot.z + twist_z
			_jaw_right.rotation_degrees.z = _jaw_right_rest_rot.z + twist_z

	# Rope cutter completes full close->open cycle (NLA driven when present, procedural fallback otherwise)
	var has_cut_nla: bool = not resolve_anim_clip(_tool_anim_player, ["cut_snap", "cut"]).is_empty()
	if _tool_cut_timer > 0.0:
		_tool_cut_timer = maxf(0.0, _tool_cut_timer - delta)
		if not has_cut_nla and _cutter_blade != null and is_instance_valid(_cutter_blade):
			var phase: float = sin((_tool_cut_timer / 0.53) * PI)
			_cutter_blade.rotation_degrees.y = _cutter_rest_rot.y - phase * 36.0
	elif not has_cut_nla and _cutter_blade != null and is_instance_valid(_cutter_blade):
		_cutter_blade.rotation_degrees.y = lerpf(_cutter_blade.rotation_degrees.y, _cutter_rest_rot.y, clampf(delta * 14.0, 0.0, 1.0))

	# Lift bag latch opens even in empty water when [F] held (NLA driven when present)
	var has_latch_nla: bool = not resolve_anim_clip(_tool_anim_player, ["latch_open", "deploy_bag"]).is_empty()
	if not has_latch_nla and _release_latch != null and is_instance_valid(_release_latch):
		var latch_target: float = _latch_rest_rot.x + (48.0 if _tool_latch_open else 0.0)
		_release_latch.rotation_degrees.x = lerpf(_release_latch.rotation_degrees.x, latch_target, clampf(delta * 12.0, 0.0, 1.0))

	# Thermal probe tip glows brightly while active/held
	if _probe_tip_mat != null:
		var glow_target: float = (2.6 + 0.9 * sin(_sim_clock * 14.0)) if _tool_probe_held else 0.25
		_probe_tip_mat.emission_energy_multiplier = lerpf(_probe_tip_mat.emission_energy_multiplier, glow_target, clampf(delta * 10.0, 0.0, 1.0))

	var peak_load: float = 0.0
	for i in range(_propeller_nodes.size()):
		if i >= thruster_actual.size():
			break
		var prop: Node3D = _propeller_nodes[i]
		var u: float = thruster_actual[i]
		var spin_s: float = float(int(config.thrusters[i].get("spin_dir", 1))) if i < config.thrusters.size() else 1.0
		var flip_s: float = _embedded_flip_signs[i] if i < _embedded_flip_signs.size() else 1.0
		var is_burned: bool = damage.is_esc_burned(i)
		var is_fouled: bool = i < damage.thruster_fouled.size() and damage.thruster_fouled[i] == 1
		var eff: float = damage.get_thruster_efficiency(i)
		var can_spin_motor: bool = not battery_dead and not damage.enclosure_imploded and not is_burned and not is_fouled and eff > 0.05
		var spin_active: bool = (controller.armed or (motor_test_active and i == motor_test_index)) and can_spin_motor
		peak_load = maxf(peak_load, absf(u) if spin_active else 0.0)
		var target_spin: float = (1.0 + absf(u) * 36.0) * (1.0 if u >= 0.0 else -1.0) * spin_s * flip_s if spin_active else 0.0
		var cur_spin: float = target_spin
		if i < _prop_spin_vel.size():
			cur_spin = lerpf(_prop_spin_vel[i], target_spin, clampf(delta * (18.0 if spin_active else 10.0), 0.0, 1.0))
			if not spin_active and absf(cur_spin) < 0.05:
				cur_spin = 0.0
			_prop_spin_vel[i] = cur_spin
		if is_instance_valid(prop) and absf(cur_spin) > 0.0:
			prop.rotate_z(cur_spin * delta)
		if i < _vector_arrows.size() and is_instance_valid(_vector_arrows[i]):
			_vector_arrows[i].scale = Vector3(1.0, 1.0, 0.45 + absf(u) * 1.15)
		if i < _wash_particles.size() and is_instance_valid(_wash_particles[i]):
			_wash_particles[i].emitting = physics_active and spin_active and last_submergence > 0.4 and absf(u) > 0.22
	max_thruster_load = peak_load

	# Seabed silt plume intensity & particle emission (use true physical floor height even when Ping1D is unmounted!)
	var phys_alt_m: float = bottom_clearance_m(global_position, 0.05)
	var near_bottom: bool = physics_active and last_submergence > 0.5 and phys_alt_m < 1.35 and peak_load > 0.22
	var target_silt: float = clampf((1.35 - phys_alt_m) / 1.25 * peak_load, 0.0, 1.0) if near_bottom else 0.0
	silt_cloud_intensity = lerpf(silt_cloud_intensity, target_silt, clampf(delta * (1.8 if target_silt > silt_cloud_intensity else 0.55), 0.0, 1.0))

	if _silt_particles != null and is_instance_valid(_silt_particles):
		_silt_particles.emitting = near_bottom
		if near_bottom:
			_silt_particles.global_position = global_position + Vector3(0.0, -phys_alt_m + 0.06, 0.0)

	if _cog_marker != null:
		_cog_marker.position = get_effective_cog()
	if _cod_marker != null:
		_cod_marker.position = config.cod_offset


func _physics_process(delta: float) -> void:
	if not physics_active:
		return
	if manipulator.active:
		if has_articulated_arm():
			manipulator.step(delta, self, _grab_anchor, grabbed_item as RecoveryPayload)
		else:
			manipulator.leave()
	if is_instance_valid(grabbed_item) and grabbed_item is RecoveryPayload:
		if not (grabbed_item as RecoveryPayload).follow_jaws(_jaw_tip(), delta):
			_release_payload()
			gripper_status_text = "Yük engelde takıldı, tutamak kaydı."
	_update_sensors(delta)


# The Ping1D displays slant range. A side wall or overhead hit cannot be used
# as height above the bed by the altitude controller or the silt simulation.
func bottom_clearance_m(at_position: Vector3, min_height: float = 0.1) -> float:
	var measured := _vertical_return_m if is_instance_valid(_altimeter_mount) else altimeter_m
	if altimeter_valid and measured >= 0.0:
		return measured
	return maxf(min_height, at_position.y - UnderwaterWorld.get_seabed_height(at_position.x, at_position.z))


func sonar_contact_frame() -> Transform3D:
	if not is_instance_valid(_sonar_mount):
		return global_transform
	# Only the transducer spins. Its fixed mount defines the fan's zero bearing.
	var axes := _sonar_mount.global_basis.orthonormalized()
	var center := _sonar_head.global_position if is_instance_valid(_sonar_head) else _sonar_mount.global_position + axes.y * 0.052
	return Transform3D(axes, center)


func _update_sensors(_delta: float) -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var excl: Array[RID] = [get_rid()]

	# 1) Ping1D slant range, measured from the active face of its piezo.
	if config != null and config.has_altimeter() and not battery_dead and not damage.enclosure_imploded:
		var alt_origin: Vector3 = global_position + Vector3(0.0, -effective_hull_aabb.size.y * 0.52, 0.0)
		var alt_dir := Vector3.DOWN
		if is_instance_valid(_altimeter_mount):
			alt_dir = -_altimeter_mount.global_basis.y.normalized()
			alt_origin = _altimeter_mount.global_position + alt_dir * PING1D_FACE_OFFSET_M
		elif _altimeter_node != null and is_instance_valid(_altimeter_node):
			alt_origin = _altimeter_node.global_position + Vector3(0.0, -0.05, 0.0)
		var q_alt := PhysicsRayQueryParameters3D.create(alt_origin, alt_origin + alt_dir * 48.0, 1, excl)
		var hit_alt: Dictionary = space.intersect_ray(q_alt)
		altimeter_valid = true
		altimeter_m = 48.0 if hit_alt.is_empty() else alt_origin.distance_to(hit_alt["position"] as Vector3)
		_vertical_return_m = -1.0
		if is_instance_valid(_altimeter_mount) and not hit_alt.is_empty():
			var normal: Vector3 = hit_alt["normal"]
			var down_cos := alt_dir.dot(Vector3.DOWN)
			if down_cos >= PING1D_DOWN_MIN_COS and normal.dot(Vector3.UP) >= 0.5:
				_vertical_return_m = altimeter_m * down_cos
	else:
		altimeter_valid = false
		altimeter_m = -1.0

	# 2) Ping360 Polar Scanning Sonar (active ONLY when Ping360 Sonar is mounted!)
	var b: Basis = global_transform.basis
	var fwd_flat: Vector3 = Vector3(-b.z.x, 0.0, -b.z.z)
	if fwd_flat.length_squared() < 1e-4:
		fwd_flat = Vector3(0.0, 0.0, -1.0)
	fwd_flat = fwd_flat.normalized()
	var sonar_origin: Vector3 = _sonar_head.global_position if is_instance_valid(_sonar_head) else global_position + Vector3.UP * 0.06
	var sonar_up := Vector3.UP
	var sonar_fwd := fwd_flat
	if is_instance_valid(_sonar_mount):
		var frame := sonar_contact_frame()
		sonar_origin = frame.origin
		sonar_up = frame.basis.y
		sonar_fwd = -frame.basis.z

	if (config == null or config.has_sonar) and bms_tier < 2 and not battery_dead and not damage.enclosure_imploded:
		for _step in range(8):
			var frac: float = float(_sonar_cursor) / float(SONAR_BINS - 1)
			var ang_rad: float = deg_to_rad(lerpf(-SONAR_HALF_FOV_DEG, SONAR_HALF_FOV_DEG, frac))
			var ray_dir: Vector3 = Basis(sonar_up, -ang_rad) * sonar_fwd
			var q_s := PhysicsRayQueryParameters3D.create(sonar_origin, sonar_origin + ray_dir * sonar_range_m, 1, excl)
			var hit_s: Dictionary = space.intersect_ray(q_s)
			sonar_bins[_sonar_cursor] = sonar_range_m if hit_s.is_empty() else sonar_origin.distance_to(hit_s["position"] as Vector3)
			_sonar_cursor = (_sonar_cursor + 1) % SONAR_BINS
	else:
		sonar_bins.fill(sonar_range_m)

	# 3) Forward Bathymetric Seafloor Profiler (16 forward samples, 0m..15m ahead)
	for _bs in range(2):
		var ahead_d: float = float(_bathy_cursor) * 1.0
		var sample_xz: Vector3 = global_position + fwd_flat * ahead_d
		var floor_y: float = UnderwaterWorld.get_seabed_height(sample_xz.x, sample_xz.z)
		bathy_profile[_bathy_cursor] = maxf(0.0, global_position.y - floor_y)
		_bathy_cursor = (_bathy_cursor + 1) % BATHY_BINS

	# Update flickering / burned-out headlamps in real time (BMS Tier 2+ / dead forces OFF!)
	var bms_dark: bool = battery_dead or bms_tier >= 2 or damage.enclosure_imploded
	if bms_dark:
		_update_headlamp_outputs(0.0)
	elif lights_enabled:
		_update_headlamp_outputs(light_level)

	# 4) Dual Parallel 10 cm Green Scaling Lasers
	if lasers_enabled and not bms_dark and _is_builtin_glb and _laser_tips.size() >= 2:
		var best_laser_d: float = 999.0
		for li in range(2):
			var tip: Node3D = _laser_tips[li]
			if not is_instance_valid(tip):
				continue
			var orig_l: Vector3 = tip.global_position
			var fwd_dir: Vector3 = (-tip.global_transform.basis.z).normalized()
			var q_l := PhysicsRayQueryParameters3D.create(orig_l, orig_l + fwd_dir * 16.0, 1, excl)
			var hit_l: Dictionary = space.intersect_ray(q_l)
			var beam_len: float = 16.0
			var hit_found: bool = false
			if not hit_l.is_empty():
				beam_len = clampf(orig_l.distance_to(hit_l["position"] as Vector3), 0.05, 16.0)
				hit_found = true
				best_laser_d = minf(best_laser_d, beam_len)
			var tip_loc: Vector3 = _visual_root.to_local(orig_l)
			var dir_loc: Vector3 = (_visual_root.global_transform.basis.inverse() * fwd_dir).normalized()
			var up_h: Vector3 = Vector3.RIGHT if absf(dir_loc.y) > 0.96 else Vector3.UP
			var b_basis: Basis = Basis.looking_at(dir_loc, up_h)
			if li < _laser_beams.size() and is_instance_valid(_laser_beams[li]):
				_laser_beams[li].visible = true
				_laser_beams[li].basis = b_basis * Basis(Vector3.RIGHT, PI * 0.5)
				_laser_beams[li].scale = Vector3(1.0, beam_len, 1.0)
				_laser_beams[li].position = tip_loc + dir_loc * (beam_len * 0.5)
			if li < _laser_dots.size() and is_instance_valid(_laser_dots[li]):
				_laser_dots[li].visible = hit_found
				if hit_found:
					_laser_dots[li].position = tip_loc + dir_loc * beam_len
		laser_range_m = best_laser_d if best_laser_d < 900.0 else -1.0
	elif lasers_enabled and not bms_dark and _fpv_pivot != null:
		var piv_xf: Transform3D = _fpv_pivot.global_transform
		var fwd_dir: Vector3 = -piv_xf.basis.z.normalized()
		var best_laser_d: float = 999.0
		var offsets: Array[float] = [-0.05, 0.05]
		var laser_start_z: float = 0.26
		for li in range(2):
			var orig_l: Vector3 = piv_xf * Vector3(offsets[li], -0.048, -laser_start_z)
			var q_l := PhysicsRayQueryParameters3D.create(orig_l, orig_l + fwd_dir * 16.0, 1, excl)
			var hit_l: Dictionary = space.intersect_ray(q_l)
			var beam_len: float = 16.0
			var hit_found: bool = false
			if not hit_l.is_empty():
				beam_len = clampf(orig_l.distance_to(hit_l["position"] as Vector3), 0.05, 16.0)
				hit_found = true
				best_laser_d = minf(best_laser_d, beam_len + laser_start_z)
			if li < _laser_beams.size() and is_instance_valid(_laser_beams[li]):
				_laser_beams[li].visible = true
				_laser_beams[li].basis = Basis(Vector3.RIGHT, PI * 0.5)
				_laser_beams[li].scale = Vector3(1.0, beam_len, 1.0)
				_laser_beams[li].position = Vector3(offsets[li], -0.048, -laser_start_z - beam_len * 0.5)
			if li < _laser_dots.size() and is_instance_valid(_laser_dots[li]):
				_laser_dots[li].visible = hit_found
				if hit_found:
					_laser_dots[li].position = Vector3(offsets[li], -0.048, -laser_start_z - beam_len)
		laser_range_m = best_laser_d if best_laser_d < 900.0 else -1.0
	else:
		laser_range_m = -1.0
		if bms_dark:
			for lb in _laser_beams:
				if is_instance_valid(lb): lb.visible = false
			for ld in _laser_dots:
				if is_instance_valid(ld): ld.visible = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not physics_active or config == null:
		return

	var dt: float = max(0.0005, state.step)
	var eff_cog: Vector3 = get_effective_cog()
	var eff_dry_mass: float = get_effective_mass_kg()
	center_of_mass = eff_cog

	# Collision impact detector & Regional DamageSystem
	if _spawn_grace_timer > 0.0:
		_spawn_grace_timer = maxf(0.0, _spawn_grace_timer - dt)
	var delta_v: Vector3 = state.linear_velocity - _prev_lin_vel
	var dv: float = delta_v.length()
	var contact_count: int = state.get_contact_count()
	var has_contact: bool = contact_count > 0
	_prev_lin_vel = state.linear_velocity
	last_impact_dv = 0.0
	if dv > 1.5 and has_contact and _spawn_grace_timer <= 0.0:
		var best_i: int = 0
		var best_imp: float = -1.0
		for ci in range(contact_count):
			var imp_mag: float = state.get_contact_impulse(ci).length()
			if imp_mag > best_imp:
				best_imp = imp_mag
				best_i = ci
		last_impact_dv = dv
		hull_health_pct = maxf(5.0, hull_health_pct - dv * 3.8)
		hull_warning_timer = 2.6
		var c_local: Vector3 = state.transform.affine_inverse() * state.get_contact_local_position(best_i)
		damage.process_impact(dv, c_local, config.thrusters)
		# Sync completely jammed motors (eff <= 0.01) into mixer so RPI compensates automatically!
		var need_rebuild_m: bool = false
		for ti in range(config.thrusters.size()):
			if damage.get_thruster_efficiency(ti) <= 0.01 and not bool(config.thrusters[ti].get("failed", false)):
				config.thrusters[ti]["failed"] = true
				need_rebuild_m = true
		if need_rebuild_m:
			mixer.rebuild(config)

	var xform: Transform3D = state.transform
	var b: Basis = xform.basis
	var b_inv: Basis = b.inverse()
	var world_cog: Vector3 = xform * eff_cog
	var world_cob: Vector3 = xform * config.cob_offset
	var world_cod: Vector3 = xform * config.cod_offset

	if not has_contact and dv <= 1.2:
		var raw_accel_world: Vector3 = delta_v / dt
		var a_alpha: float = clampf(dt / (0.045 + dt), 0.0, 1.0)
		_accel_world_filt = _accel_world_filt.lerp(raw_accel_world, a_alpha)
		_accel_local_filt = _accel_local_filt.lerp(b_inv * raw_accel_world, a_alpha)
	else:
		_accel_world_filt = Vector3.ZERO
		_accel_local_filt = Vector3.ZERO

	# 1) Dry Mass + Live Ballast Weight (at CoG)
	var weight_force := Vector3(0.0, -eff_dry_mass * ROVConfig.GRAVITY, 0.0)
	state.apply_central_force(weight_force)

	# Carried Gripper Payload Weight + Forward Nose-Pitching Arm Torque
	if carried_mass_kg > 0.0:
		var payload_force := Vector3(0.0, -carried_mass_kg * ROVConfig.GRAVITY, 0.0)
		state.apply_central_force(payload_force)
		var payload_world: Vector3 = xform * _grab_anchor_local
		state.apply_torque((payload_world - world_cog).cross(payload_force))

	# 2) Archimedes Buoyancy with Thermocline/Depth Density, Distributed Elements, FSE & Wave Slope
	var hull_h: float = max(0.12, effective_hull_aabb.size.y)
	var depth_m: float = wave_surface_y - xform.origin.y
	var depth_pos: float = maxf(0.0, depth_m)
	var foam_comp: float = clampf(1.0 - depth_pos * config.foam_compressibility, 0.75, 1.0)
	var rho_eff: float = config.water_density * clampf(
		1.0 + depth_pos * 0.00012 - maxf(0.0, water_temp_c - 18.0) * 0.00028,
		0.96, 1.025
	)
	last_effective_water_density = rho_eff
	var displaced_mass_kg: float = rho_eff * (config.displaced_volume_liters * 0.001) * foam_comp

	var submergence: float = clampf((depth_m + hull_h * 0.5) / hull_h, 0.0, 1.0)
	var total_buoy_force_n: float = 0.0
	if _use_distributed_hydro and not _hydro_elements.is_empty():
		var vol_weighted_sub: float = 0.0
		var vol_sum: float = 0.0
		for el in _hydro_elements:
			var v_l: float = float(el.get("vol_l", 0.0))
			if v_l <= 1e-6:
				continue
			var el_cob_loc: Vector3 = el.get("cob_pos", Vector3.ZERO) as Vector3
			var el_sz: Vector3 = el.get("size", Vector3(0.1, 0.06, 0.1)) as Vector3
			var h_e: float = maxf(0.03, el_sz.y)
			var c_e: float = clampf(1.0 - float(el.get("compressibility", 0.0)) * depth_pos, 0.75, 1.0)
			var p_el_w: Vector3 = xform * el_cob_loc
			var w_y_e: float = UnderwaterWorld.get_wave_height(p_el_w.x, p_el_w.z, wave_time_s, wave_amplitude_m) if wave_amplitude_m > 0.005 else wave_surface_y
			var sub_k: float = clampf((w_y_e - p_el_w.y + h_e * 0.5) / h_e, 0.0, 1.0)
			vol_weighted_sub += v_l * sub_k
			vol_sum += v_l
			if sub_k > 0.001:
				var f_k_mag: float = rho_eff * (v_l * 0.001) * c_e * ROVConfig.GRAVITY * sub_k
				var f_k := Vector3(0.0, f_k_mag, 0.0)
				total_buoy_force_n += f_k_mag
				state.apply_central_force(f_k)
				state.apply_torque((p_el_w - world_cog).cross(f_k))
		submergence = clampf(vol_weighted_sub / maxf(0.01, vol_sum), 0.0, 1.0)
	elif xform.origin.y > wave_surface_y - hull_h * 1.35 and wave_amplitude_m > 0.005:
		var sub_sum: float = 0.0
		var oct_f_mag: float = (displaced_mass_kg * ROVConfig.GRAVITY) / 8.0
		var sx_o: float = maxf(0.15, effective_hull_aabb.size.x) * 0.34
		var sy_o: float = hull_h * 0.28
		var sz_o: float = maxf(0.18, effective_hull_aabb.size.z) * 0.34
		for ox in [-sx_o, sx_o]:
			for oy in [-sy_o, sy_o]:
				for oz in [-sz_o, sz_o]:
					var p_oct_w: Vector3 = xform * (config.cob_offset + Vector3(ox, oy, oz))
					var w_y: float = UnderwaterWorld.get_wave_height(p_oct_w.x, p_oct_w.z, wave_time_s, wave_amplitude_m)
					var sub_k: float = clampf((w_y - p_oct_w.y + hull_h * 0.25) / (hull_h * 0.5), 0.0, 1.0)
					sub_sum += sub_k
					if sub_k > 0.001:
						var f_k := Vector3(0.0, oct_f_mag * sub_k, 0.0)
						total_buoy_force_n += f_k.y
						state.apply_central_force(f_k)
						state.apply_torque((p_oct_w - world_cog).cross(f_k))
		submergence = clampf(sub_sum / 8.0, 0.0, 1.0)
	else:
		var buoy_force := Vector3(0.0, displaced_mass_kg * ROVConfig.GRAVITY * submergence, 0.0)
		total_buoy_force_n = buoy_force.y
		state.apply_central_force(buoy_force)
		state.apply_torque((world_cob - world_cog).cross(buoy_force))
	last_submergence = submergence

	# Crush Depth Hydrostatic Pressure Damage Check, Creak Warning, Pressure-Proportional Leak & Implosion
	damage.step(dt, depth_pos, config.crush_depth_m, config.get_enclosure_max_leak_kg(rho_eff))
	if damage.pressure_warning_active and not _prev_pressure_warn:
		pending_audio_events.append("pressure_creak")
	_prev_pressure_warn = damage.pressure_warning_active
	if damage.enclosure_imploded and not _prev_imploded:
		_prev_imploded = true
		controller.armed = false
		lights_enabled = false
		lasers_enabled = false
		altimeter_valid = false
		altimeter_m = -1.0
		pending_audio_events.append("implosion")
		if _implosion_particles != null and is_instance_valid(_implosion_particles):
			_implosion_particles.restart()
			_implosion_particles.emitting = true
		# Shatter acrylic dome crack visually by setting max scratch + disabling lights/lasers
		_update_headlamp_outputs(0.0)
		for lb_i in _laser_beams:
			if is_instance_valid(lb_i): lb_i.visible = false
		for ld_i in _laser_dots:
			if is_instance_valid(ld_i): ld_i.visible = false
	if damage.leak_water_kg > 0.02 and submergence > 0.2:
		var encl_f: Dictionary = config.enclosure
		var inner_l_f: float = float(encl_f.get("inner_air_volume_l", 2.43))
		var max_w_f: float = maxf(0.1, inner_l_f * 0.001 * rho_eff)
		var fill_f: float = clampf(damage.leak_water_kg / max_w_f, 0.0, 1.0)
		if fill_f > 0.05 and fill_f < 0.90:
			var l_tube_f: float = float(encl_f.get("length_m", 0.30))
			var r_in_f: float = float(encl_f.get("inner_radius_m", 0.051))
			var chord_f: float = maxf(0.0, 1.0 - pow(2.0 * fill_f - 1.0, 2.0))
			var w_su_f: float = 2.0 * r_in_f * sqrt(chord_f)
			var v_disp_f: float = maxf(0.001, config.displaced_volume_liters * 0.001)
			var fse_loss_roll_m: float = ((1.0 / 12.0) * l_tube_f * pow(w_su_f, 3.0)) / v_disp_f
			var fse_loss_pitch_m: float = ((1.0 / 12.0) * w_su_f * pow(l_tube_f, 3.0)) / v_disp_f
			var eu_fse: Vector3 = b.get_euler(EULER_ORDER_YXZ)
			var tau_fse_local := Vector3(
				sin(eu_fse.x) * fse_loss_pitch_m,
				0.0,
				sin(eu_fse.z) * fse_loss_roll_m
			) * total_buoy_force_n
			state.apply_torque((b * tau_fse_local).limit_length(8.0))

	# World border soft push-back & out-of-bounds / below-floor safety failsafe
	if world_border_bounds.size.length_squared() > 1.0:
		var b_min: Vector3 = world_border_bounds.position
		var b_max: Vector3 = world_border_bounds.position + world_border_bounds.size
		var p_cur: Vector3 = state.transform.origin
		var push_f := Vector3.ZERO
		var soft_margin: float = 1.25
		if p_cur.x < b_min.x + soft_margin:
			push_f.x += (b_min.x + soft_margin - p_cur.x) * eff_dry_mass * 8.0
		elif p_cur.x > b_max.x - soft_margin:
			push_f.x -= (p_cur.x - (b_max.x - soft_margin)) * eff_dry_mass * 8.0
		if p_cur.z < b_min.z + soft_margin:
			push_f.z += (b_min.z + soft_margin - p_cur.z) * eff_dry_mass * 8.0
		elif p_cur.z > b_max.z - soft_margin:
			push_f.z -= (p_cur.z - (b_max.z - soft_margin)) * eff_dry_mass * 8.0
		if push_f.length_squared() > 1e-4:
			state.apply_central_force(push_f.limit_length(120.0))

		# Hard clamp if tunneled outside bounds or below local seabed / safety floor
		var min_allowed_y: float = b_min.y - 0.25
		if b_min.y < -1.0:
			var hull_bot_clr: float = maxf(0.14, effective_hull_aabb.size.y * 0.5)
			if _collision_shape != null and _collision_shape.shape is BoxShape3D and hull_aabb.size.length() <= 6.0:
				hull_bot_clr = maxf(0.14, ((_collision_shape.shape as BoxShape3D).size.y * 0.5) - _collision_shape.position.y)
			var local_seabed_y: float = UnderwaterWorld.get_seabed_height(p_cur.x, p_cur.z)
			min_allowed_y = maxf(min_allowed_y, local_seabed_y + hull_bot_clr - 0.04)
		var clamped_p := Vector3(
			clampf(p_cur.x, b_min.x + 0.15, b_max.x - 0.15),
			maxf(p_cur.y, min_allowed_y),
			clampf(p_cur.z, b_min.z + 0.15, b_max.z - 0.15)
		)
		if p_cur.distance_to(clamped_p) > 0.35 or p_cur.y < min_allowed_y - 0.02:
			var xf_fix: Transform3D = state.transform
			xf_fix.origin = clamped_p
			state.transform = xf_fix
			var lv: Vector3 = state.linear_velocity
			if p_cur.x < b_min.x and lv.x < 0.0: lv.x = 0.0
			if p_cur.x > b_max.x and lv.x > 0.0: lv.x = 0.0
			if p_cur.z < b_min.z and lv.z < 0.0: lv.z = 0.0
			if p_cur.z > b_max.z and lv.z > 0.0: lv.z = 0.0
			if p_cur.y < min_allowed_y and lv.y < 0.0: lv.y = 0.0
			state.linear_velocity = lv
	if depth_pos > config.crush_depth_m:
		var over_m: float = depth_pos - config.crush_depth_m
		hull_health_pct = maxf(0.0, hull_health_pct - over_m * 0.45 * dt)
		hull_warning_timer = maxf(hull_warning_timer, 0.5)

	# 3) Fossen 6-DoF Hydrodynamics:
	#    a) Anisotropic Linear + Quadratic Drag applied at Center of Drag (CoD)
	#    b) Hydrodynamic Added-Mass Coriolis & Munk Destabilizing Moment C_A(v_r) v_r
	#    c) Hydrodynamic Angle-of-Attack Planing Lift
	var rel_vel_world: Vector3 = state.linear_velocity - (water_current_world * submergence)
	var rel_vel_local: Vector3 = b_inv * rel_vel_world
	_last_local_vel = b_inv * state.linear_velocity
	var ang_vel_local: Vector3 = b_inv * state.angular_velocity
	var drag_factor: float = 0.06 + 0.94 * submergence

	var drag_local := Vector3.ZERO
	for axis_i in range(3):
		var v: float = rel_vel_local[axis_i]
		var dl: float = config.drag_linear[axis_i] * drag_factor
		var dq: float = config.drag_quad[axis_i] * drag_factor
		var f_axis: float = -v * (dl + dq * absf(v))
		var max_f: float = (0.78 * mass * absf(v)) / dt
		drag_local[axis_i] = clampf(f_axis, -max_f, max_f)

	# Hydrodynamic Angle-of-Attack Lift (forward velocity * vertical inflow on hull fairing)
	# Moving forward (-Z) while pitched nose-up (rel_vel_local.y < 0) produces upward (+Y) lift!
	var lift_y: float = clampf(-absf(rel_vel_local.z) * rel_vel_local.y * config.lift_coeff * 0.10 * submergence, -25.0, 25.0)
	var hydro_force_world: Vector3 = b * (drag_local + Vector3(0.0, lift_y, 0.0))
	total_drag_n = drag_local.length()
	state.apply_central_force(hydro_force_world)
	# Drag center offset torque (CoD != CoG induces real pitch/roll trim under flow!)
	var cod_torque: Vector3 = (world_cod - world_cog).cross(b * drag_local)
	state.apply_torque(cod_torque.limit_length(18.0))

	# Added-Mass Coriolis Force, Viscous-Damped Munk Moment & Aft-Hull Hydrodynamic Pitch/Yaw Stabilization
	# Note: Pure inviscid potential-flow Munk moment (-v x M_A v) assumes zero wake separation & zero fins,
	# which causes bluff ROVs to pitch-flip above ~0.8 m/s. Real bluff-body separated wakes & torpedo stern
	# fins attenuate inviscid Munk by >85% and add mild restoring weathervane stability during forward cruise!
	if submergence > 0.25:
		var ma_v := Vector3(
			config.added_mass_linear.x * rel_vel_local.x,
			config.added_mass_linear.y * rel_vel_local.y,
			config.added_mass_linear.z * rel_vel_local.z
		) * submergence
		var ma_w := Vector3(
			config.added_mass_angular.x * ang_vel_local.x,
			config.added_mass_angular.y * ang_vel_local.y,
			config.added_mass_angular.z * ang_vel_local.z
		) * submergence
		var f_coriolis_local: Vector3 = -ang_vel_local.cross(ma_v)
		var t_munk_local: Vector3 = (-rel_vel_local.cross(ma_v)) * 0.055 - (ang_vel_local.cross(ma_w)) * 0.35
		# Aft-frame / stern-fin hydrodynamic weathervane damping during forward/reverse transit (zero when hovering!)
		var spd_fwd: float = absf(rel_vel_local.z)
		var stab_pitch_k: float = (1.65 if config.chassis_type == "torpedo" else 0.95) * submergence
		var stab_yaw_k: float = (0.85 if config.chassis_type == "torpedo" else 0.18) * submergence
		var t_fin_local := Vector3(
			spd_fwd * rel_vel_local.y * stab_pitch_k,
			-spd_fwd * rel_vel_local.x * stab_yaw_k,
			0.0
		)
		state.apply_central_force((b * f_coriolis_local).limit_length(45.0))
		state.apply_torque((b * (t_munk_local + t_fin_local)).limit_length(16.0))

		# Anisotropic excess directional added-mass inertial coupling: -(M_A_axis - M_A_base) * a_filt
		if not has_contact:
			var excess_ma := Vector3(
				maxf(0.0, config.added_mass_linear.x - _base_added_mass_kg),
				maxf(0.0, config.added_mass_linear.y - _base_added_mass_kg),
				maxf(0.0, config.added_mass_linear.z - _base_added_mass_kg)
			) * submergence
			var f_am_excess := Vector3(
				-excess_ma.x * _accel_local_filt.x,
				-excess_ma.y * _accel_local_filt.y,
				-excess_ma.z * _accel_local_filt.z
			).limit_length(85.0)
			if f_am_excess.length_squared() > 1e-6:
				state.apply_central_force(b * f_am_excess)

	# Waterplane heave / pitch / roll damping in y ∈ [-0.25, +0.22 m] air-water transition band
	# Prevents surface somersaulting/bouncing so ROV can float stably with upper deck ~15-20 cm proud!
	var surf_rel_y: float = xform.origin.y - wave_surface_y
	if surf_rel_y >= -0.25 and surf_rel_y <= 0.22:
		var band_t: float = 1.0 - absf((surf_rel_y + 0.015) / 0.24)
		var wp_band: float = clampf(band_t, 0.20, 1.0)
		var wp_heave_d: float = clampf(-state.linear_velocity.y * eff_dry_mass * 2.8 * wp_band, -60.0, 60.0)
		state.apply_central_force(Vector3(0.0, wp_heave_d, 0.0))
		var wp_att_local := Vector3(
			-ang_vel_local.x * inertia.x * 4.6 * wp_band,
			0.0,
			-ang_vel_local.z * inertia.z * 4.6 * wp_band
		)
		state.apply_torque((b * wp_att_local).limit_length(12.0))

	# Rotational Damping: Distributed Part-Wise ||r_k||^3 Hydrodynamic Damping + Base Skin Friction
	var ang_drag_local := Vector3.ZERO
	var use_dist_rot: bool = _use_distributed_hydro and not _hydro_elements.is_empty()
	for axis_i in range(3):
		var w: float = ang_vel_local[axis_i]
		# Yaw (axis 1) carries strong frame/duct rotational drag; keep Roll/Pitch base small so ||r_k||^3 dominates
		var base_scale: float = (0.55 if axis_i == 1 else 0.07) if use_dist_rot else 1.0
		var ca: float = config.drag_angular[axis_i] * drag_factor * base_scale
		if use_dist_rot:
			ang_drag_local[axis_i] = -w * (ca * 0.55 + ca * 1.45 * absf(w))
		else:
			ang_drag_local[axis_i] = -w * (ca * 1.5 + ca * 2.5 * absf(w))

	if _use_distributed_hydro and not _hydro_elements.is_empty() and submergence > 0.02:
		var tau_dist_local := Vector3.ZERO
		for el in _hydro_elements:
			if bool(el.get("exclude_rot_drag", false)):
				continue
			var sz_e: Vector3 = el.get("size", Vector3.ZERO) as Vector3
			if sz_e.length_squared() < 1e-5:
				continue
			var r_k: Vector3 = (el.get("pos", Vector3.ZERO) as Vector3) - eff_cog
			if r_k.length_squared() < 1e-5:
				continue
			var area_mean: float = (sz_e.x * sz_e.y + sz_e.y * sz_e.z + sz_e.x * sz_e.z) / 3.0
			var cd_e: float = float(el.get("cd", 1.05))
			var v_rot_k: Vector3 = ang_vel_local.cross(r_k)
			var f_rot_k: Vector3 = -v_rot_k * (0.5 * rho_eff * cd_e * area_mean * (0.04 + v_rot_k.length() + rel_vel_local.length() * 0.12) * submergence * 0.30)
			tau_dist_local += r_k.cross(f_rot_k)
		ang_drag_local += tau_dist_local

	for axis_i in range(3):
		var w_c: float = ang_vel_local[axis_i]
		var max_t: float = (0.78 * inertia[axis_i] * absf(w_c)) / dt
		ang_drag_local[axis_i] = clampf(ang_drag_local[axis_i], -max_t, max_t)
	state.apply_torque(b * ang_drag_local)

	# 4) Tether Umbilical Drag & Tension Force + Attachment-Lug Weathervaning Torque
	if config.tether_enabled and external_tether_force.length_squared() > 1e-6:
		state.apply_central_force(external_tether_force)
		var lug_world: Vector3 = xform * _tether_lug_local
		var lug_tau: Vector3 = (lug_world - world_cog).cross(external_tether_force)
		state.apply_torque(lug_tau.limit_length(28.0))

	# 5) ArduSub 8-Mode Flight Controller (respects actual mixer Roll/Pitch authority!) or SITL PWM Override
	var can_pitch_ctrl: bool = mixer.has_pitch_authority()
	var can_roll_ctrl: bool = mixer.has_roll_authority()
	var eff_alt_for_ctrl: float = bottom_clearance_m(xform.origin)
	var is_manual_mode: bool = (controller.mode == FlightController.Mode.MANUAL)
	var g_eff: float = clampf(pilot_gain, 0.15, 1.0)
	var high_g_t: float = clampf((g_eff - 0.75) / 0.25, 0.0, 1.0)
	var surge_auth: float = 1.0 if is_manual_mode else lerpf(0.98, 0.82, high_g_t)
	var sway_auth: float = 1.0 if is_manual_mode else lerpf(0.86, 0.72, high_g_t)
	var heave_auth: float = 1.0 if is_manual_mode else lerpf(0.86, 0.78, high_g_t)
	var att_auth: float = 1.0 if is_manual_mode else clampf(0.38 + g_eff * 0.42, 0.40, 0.80)
	# A/D and Q/E share the bow steering input. Hold modes can still correct drift.
	var steering := mixer.akin_steering
	if steering:
		# Keep reverse for backing off obstacles. Stern-first at sprint power
		# makes the swept stabilizers pitch the hull over in the reverse flow.
		surge_auth = 0.28 if pilot_surge < 0.0 else 1.0
		heave_auth = 1.0 + 0.65 * (1.0 - absf(pilot_heave))
	var ctrl: Dictionary = controller.compute_control(
		dt,
		pilot_surge * g_eff * surge_auth,
		0.0 if steering else pilot_sway * g_eff * sway_auth,
		pilot_heave * g_eff * heave_auth,
		pilot_pitch * att_auth,
		(clampf(pilot_yaw + pilot_sway, -1.0, 1.0) if steering else pilot_yaw) * g_eff,
		0.0 if steering else pilot_roll * att_auth,
		b,
		state.angular_velocity,
		state.linear_velocity,
		depth_pos,
		config,
		xform.origin,
		extra_ballast_kg + carried_mass_kg,
		eff_alt_for_ctrl,
		can_pitch_ctrl,
		can_roll_ctrl,
		submergence,
		steering
	)

	if sitl_pwm_override_active and sitl_pwm_cmds.size() == config.thrusters.size():
		thruster_cmds = sitl_pwm_cmds.duplicate()
	else:
		thruster_cmds = mixer.allocate_6dof(
			float(ctrl["surge"]),
			float(ctrl["sway"]),
			float(ctrl["heave"]),
			float(ctrl["pitch"]),
			float(ctrl["yaw"]),
			float(ctrl["roll"])
		)

	var euler_pre: Vector3 = b.get_euler(EULER_ORDER_YXZ)
	last_pitch_uncontrolled = (not can_pitch_ctrl) and (controller.mode != FlightController.Mode.MANUAL) and (absf(rad_to_deg(euler_pre.x)) > 6.5)
	last_vert_saturated_sinking = (controller.mode == FlightController.Mode.DEPTH_HOLD or controller.mode == FlightController.Mode.POS_HOLD) and float(ctrl["heave"]) > 0.85 and state.linear_velocity.y < -0.10

	# 6) Realistic Thruster Physics: Asymmetric Rotor + Water-Column Lag, Surface Ventilation,
	#    4S/6S LiPo S-Curve Voltage Sag, Enclosure-Based ESC Cooling & 105°C Cutout
	var alpha_up: float = clampf(dt / (0.072 + dt), 0.0, 1.0)
	var alpha_dn: float = clampf(dt / (0.115 + dt), 0.0, 1.0)
	var alpha_cut: float = clampf(dt / (0.045 + dt), 0.0, 1.0)
	var encl_mat_s: String = str(config.enclosure.get("material", "acrylic"))
	var mat_cool_mul: float = 3.8 if encl_mat_s == "aluminum" else 1.0
	var nom_v: float = maxf(6.0, float(config.battery.get("nominal_v", config.battery_voltage_nominal)))
	# Sync live SOC before evaluating 4-Tier BMS so load-shedding responds with zero frame lag
	var cap_mah_pre: float = maxf(100.0, config.battery_capacity_ah * 1000.0)
	battery_percent = clampf((1.0 - battery_mah_used / cap_mah_pre) * 100.0, 0.0, 100.0)
	# 4-Tier BMS Load-Shedding (0.40 floor REMOVED -> battery hits true 0.0 V!)
	var next_bms: int = 0
	if battery_dead or battery_percent <= 0.01:
		next_bms = 4
		battery_dead = true
		battery_voltage = 0.0
		controller.armed = false
		altimeter_valid = false
		altimeter_m = -1.0
	elif battery_percent <= 8.0:
		next_bms = 3
	elif battery_percent <= 15.0:
		next_bms = 2
	elif battery_percent <= 30.0:
		next_bms = 1
	bms_tier = next_bms
	if bms_tier != _prev_bms_tier:
		_prev_bms_tier = bms_tier
		match bms_tier:
			1: _runtime_events.append("⚡ BMS Kademe 1 (%%%d): Düşük pil — itki gücü düşüyor!" % int(roundf(battery_percent)))
			2:
				lights_enabled = false
				lasers_enabled = false
				laser_range_m = -1.0
				_update_headlamp_outputs(0.0)
				for lb_b2 in _laser_beams:
					if is_instance_valid(lb_b2): lb_b2.visible = false
				for ld_b2 in _laser_dots:
					if is_instance_valid(ld_b2): ld_b2.visible = false
				_runtime_events.append("⚡ BMS Kademe 2 (%%%d): LED fenerler, lazer ve Ping360 Sonar kapatıldı!" % int(roundf(battery_percent)))
			3:
				lights_enabled = false
				lasers_enabled = false
				laser_range_m = -1.0
				_update_headlamp_outputs(0.0)
				for lb_b3 in _laser_beams:
					if is_instance_valid(lb_b3): lb_b3.visible = false
				for ld_b3 in _laser_dots:
					if is_instance_valid(ld_b3): ld_b3.visible = false
				_runtime_events.append("⚡ BMS Kademe 3 (%%%d): Ön görev aletleri kilitli — Limp-Home %%%d itki tavanı!" % [int(roundf(battery_percent)), 40])
			4:
				lights_enabled = false
				lasers_enabled = false
				laser_range_m = -1.0
				_update_headlamp_outputs(0.0)
				for lb_b4 in _laser_beams:
					if is_instance_valid(lb_b4): lb_b4.visible = false
				for ld_b4 in _laser_dots:
					if is_instance_valid(ld_b4): ld_b4.visible = false
				_runtime_events.append("NO SIGNAL — BATARYA TÜKENDİ (0.0 V)!")
				pending_audio_events.append("electric_arc")

	var sum_amps: float = 0.85
	if lights_enabled and bms_tier < 2 and not battery_dead and not damage.enclosure_imploded:
		for li_a in range(mini(_spotlights.size(), config.lights.size())):
			if is_instance_valid(_spotlights[li_a]) and bool(config.lights[li_a].get("enabled", true)):
				sum_amps += 1.25 * light_level

	var volt_ratio: float = clampf(battery_voltage / nom_v, 0.0, 1.20)
	var volt_thrust_scale: float = 0.0 if (battery_dead or damage.enclosure_imploded) else pow(volt_ratio, 1.65)
	if bms_tier == 1:
		volt_thrust_scale *= lerpf(0.72, 0.96, clampf((battery_percent - 15.0) / 15.0, 0.0, 1.0))
	elif bms_tier == 2:
		volt_thrust_scale *= 0.62
	elif bms_tier == 3:
		volt_thrust_scale *= 0.55
	var limp_home_cap: float = 0.40 if bms_tier == 3 else (0.0 if bms_tier >= 4 else 1.0)
	var flow_speed: float = rel_vel_local.length()
	var sum_thrust_mag: float = 0.0
	var peak_temp: float = water_temp_c
	var min_cav_factor: float = 1.0
	var min_vent_factor: float = 1.0
	var max_wake_loss: float = 0.0
	var active_cutout_idx: int = -1
	if motor_test_active:
		motor_test_timer -= dt
		if motor_test_timer <= 0.0:
			stop_motor_test()

	var total_heat_to_encl: float = 0.0
	thrust_world = Vector3.ZERO
	var sys_dead: bool = tether_link_lost or battery_dead or damage.enclosure_imploded
	for i in range(config.thrusters.size()):
		var t: Dictionary = config.thrusters[i]
		var eff_blade: float = damage.get_thruster_efficiency(i)
		var is_burned: bool = damage.is_esc_burned(i)
		var is_failed: bool = bool(t.get("failed", false)) or eff_blade <= 0.01 or is_burned
		var target_u: float = 0.0
		if not is_failed and not sys_dead:
			if motor_test_active:
				target_u = motor_test_throttle if i == motor_test_index else 0.0
			elif sitl_pwm_override_active or controller.armed:
				target_u = clampf(thruster_cmds[i], -limp_home_cap, limp_home_cap)

		# Progressive ESC Thermal Stress & PERMANENT Burnout (repaired ONLY via [H] at Dock!)
		var esc_t: float = thruster_temps_c[i] if i < thruster_temps_c.size() else water_temp_c
		if is_burned:
			target_u = 0.0
			active_cutout_idx = i
		elif esc_t >= 118.0:
			if damage.burn_esc(i, esc_t):
				set_thruster_failed(i, true)
				pending_audio_events.append("electric_arc")
				if _esc_smoke_particles != null and is_instance_valid(_esc_smoke_particles):
					_esc_smoke_particles.position = ROVConfig.get_thruster_pos_local(t)
					_esc_smoke_particles.restart()
					_esc_smoke_particles.emitting = true
				_runtime_events.append("🔥 ESC #%d KALICI YANDI (%.0f°C)! TMS Bakım [H] gerekir!" % [i + 1, esc_t])
			target_u = 0.0
			active_cutout_idx = i
		elif esc_t >= 102.0:
			target_u = clampf(target_u, -0.75, 0.75)
			if i < damage.esc_thermal_stress.size():
				damage.esc_thermal_stress[i] = minf(1.0, damage.esc_thermal_stress[i] + dt / 6.0)
				if damage.esc_thermal_stress[i] >= 1.0:
					if damage.burn_esc(i, esc_t):
						set_thruster_failed(i, true)
						pending_audio_events.append("electric_arc")
						if _esc_smoke_particles != null and is_instance_valid(_esc_smoke_particles):
							_esc_smoke_particles.position = ROVConfig.get_thruster_pos_local(t)
							_esc_smoke_particles.restart()
							_esc_smoke_particles.emitting = true
						_runtime_events.append("🔥 ESC #%d TERMAL STRESLE YANDI (%.0f°C)!" % [i + 1, esc_t])
					target_u = 0.0
					active_cutout_idx = i
		elif esc_t >= 85.0:
			target_u = clampf(target_u, -0.75, 0.75)
		else:
			if i < damage.esc_thermal_stress.size():
				damage.esc_thermal_stress[i] = maxf(0.0, damage.esc_thermal_stress[i] - dt * 0.08)

		var in_cutout: bool = is_failed or sys_dead or (active_cutout_idx == i)
		var a_lag: float = alpha_cut if in_cutout else (alpha_up if absf(target_u) >= absf(thruster_actual[i]) else alpha_dn)
		var u: float = lerpf(thruster_actual[i], target_u, a_lag)
		thruster_actual[i] = u

		var max_fwd_n: float = float(t.get("max_thrust_fwd_kgf", 5.25)) * ROVConfig.GRAVITY
		var max_rev_n: float = float(t.get("max_thrust_rev_kgf", 4.10)) * ROVConfig.GRAVITY
		var max_amp: float = float(t.get("max_current_a", 24.0))
		var exit_vel: float = maxf(2.0, float(t.get("exit_vel_mps", 4.6)))
		var spin_dir: float = float(int(t.get("spin_dir", 1)))

		var dir_local: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var pos_local: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var p_world: Vector3 = xform * pos_local

		# Smooth Per-Thruster 3D Water Depth -> Surface Ventilation (preserves <0.45 warning & prevents jitter!)
		var w_y_t: float = UnderwaterWorld.get_wave_height(p_world.x, p_world.z, wave_time_s, wave_amplitude_m) if wave_amplitude_m > 0.005 else wave_surface_y
		var thruster_depth_m: float = w_y_t - p_world.y
		var t_sub_i: float = clampf((thruster_depth_m + 0.02) / 0.14, 0.0, 1.0)
		var t_smooth: float = t_sub_i * t_sub_i * (3.0 - 2.0 * t_sub_i)
		var vent_factor: float = pow(t_smooth, 1.35)
		if i < thruster_vent_factors.size():
			thruster_vent_factors[i] = vent_factor
		if absf(u) > 0.15:
			min_vent_factor = minf(min_vent_factor, vent_factor)

		# Advance-velocity J-curve loss + Cross-flow nozzle inlet loss
		var v_par: float = rel_vel_local.dot(dir_local)
		var v_axial: float = v_par * (1.0 if u >= 0.0 else -1.0)
		var j_factor: float = clampf(1.0 - 0.52 * (v_axial / exit_vel), 0.30, 1.28)
		var v_perp_vec: Vector3 = rel_vel_local - dir_local * v_par
		var v_perp: float = v_perp_vec.length()
		var cross_eff: float = clampf(1.0 - 0.14 * pow(v_perp / exit_vel, 2.0), 0.72, 1.0)

		# Shallow-water cavitation thrust ceiling (< 1.35m depth at > 78% throttle)
		var cav_factor: float = 1.0
		if thruster_depth_m >= 0.09 and depth_pos < 1.35 and absf(u) > 0.78:
			var cav_depth_t: float = clampf(depth_pos / 1.35, 0.0, 1.0)
			var cav_over: float = clampf((absf(u) - 0.78) / 0.22, 0.0, 1.0)
			cav_factor = lerpf(1.0 - 0.14 * cav_over, 1.0, cav_depth_t)
		min_cav_factor = minf(min_cav_factor, cav_factor)

		# Thruster-to-thruster upstream wake shadowing loss
		var wake_eff: float = compute_wake_efficiency(i, _thruster_wake_pairs, thruster_actual)
		max_wake_loss = maxf(max_wake_loss, 1.0 - wake_eff)

		# Subtle seabed ground-effect cushion for vertical downward jet near seafloor
		var ground_boost: float = 1.0
		if eff_alt_for_ctrl < 0.65 and dir_local.y > 0.65 and u > 0.05:
			ground_boost = 1.0 + (0.65 - eff_alt_for_ctrl) * 0.22

		var mag: float = absf(u)
		var curve: float = 0.32 * mag + 0.68 * (mag * mag)
		var f_mag_n: float = (max_fwd_n if u >= 0.0 else -max_rev_n) * curve * vent_factor * volt_thrust_scale * j_factor * cross_eff * cav_factor * wake_eff * ground_boost * eff_blade
		thruster_forces_n[i] = f_mag_n
		sum_thrust_mag += absf(f_mag_n)

		# Duct cross-flow momentum drag when translating rapidly across active nozzles
		if v_perp > 0.15 and mag > 0.08 and vent_factor > 0.1:
			var f_mom_local: Vector3 = (-v_perp_vec * (0.45 * mag * vent_factor)).limit_length(8.0)
			state.apply_central_force(b * f_mom_local)

		# Chipped propeller draws extra current & vibrates asymmetrically!
		var dmg_amp_mul: float = 1.28 if (eff_blade > 0.05 and eff_blade < 0.90) else 1.0
		var amp: float = max_amp * pow(mag, 1.85) * (0.85 + 0.15 / maxf(0.5, j_factor)) * dmg_amp_mul
		thruster_currents_a[i] = amp
		sum_amps += amp

		# ESC/Motor thermal update normalized by rated current + flow-speed cooling multiplier
		var rated_a: float = maxf(10.0, float(t.get("max_current_a", 24.0)))
		var lr: float = absf(amp) / rated_a
		var heat_rate: float = (lr * lr) * 6.35
		total_heat_to_encl += heat_rate
		var sink_temp: float = lerpf(enclosure_temp_c, water_temp_c, 0.35 * mat_cool_mul / 2.8)
		var cooling_mult: float = 1.0 + 0.35 * flow_speed
		var cool_rate: float = (esc_t - sink_temp) * 0.028 * mat_cool_mul * cooling_mult
		esc_t = clampf(esc_t + (heat_rate - cool_rate) * dt, water_temp_c, 120.0)
		if i < thruster_temps_c.size():
			thruster_temps_c[i] = esc_t
		peak_temp = maxf(peak_temp, esc_t)

		if absf(f_mag_n) > 1e-4:
			var f_world: Vector3 = b * (dir_local * f_mag_n)
			thrust_world += f_world
			state.apply_central_force(f_world)
			state.apply_torque((p_world - world_cog).cross(f_world))
			# Propeller hydrodynamic counter-torque around thrust axis (CW vs CCW)
			var react_tau: Vector3 = (b * dir_local) * (spin_dir * f_mag_n * 0.011)
			state.apply_torque(react_tau)
			# High-frequency damaged blade imbalance vibration torque
			if eff_blade > 0.05 and eff_blade < 0.90:
				var vib: float = sin(_sim_clock * 56.0 + float(i) * 1.9) * mag * 0.55
				state.apply_torque(b * Vector3(vib, vib * 0.4, -vib * 0.7))

	var encl_cool: float = (enclosure_temp_c - water_temp_c) * (0.018 * mat_cool_mul * (1.0 + flow_speed * 0.7))
	enclosure_temp_c = clampf(enclosure_temp_c + (total_heat_to_encl * 0.045 - encl_cool) * dt, water_temp_c, 92.0)

	total_thrust_n = sum_thrust_mag
	max_esc_temp_c = peak_temp
	last_esc_cutout_idx = active_cutout_idx
	last_cavitation_factor = min_cav_factor
	last_min_vent_factor = min_vent_factor
	last_wake_loss_pct = max_wake_loss * 100.0
	total_current_a = 0.0 if (battery_dead or damage.enclosure_imploded) else sum_amps
	if not battery_dead and not damage.enclosure_imploded:
		battery_mah_used += (sum_amps * 1000.0 * dt * battery_drain_scale) / 3600.0
	var cap_mah: float = max(100.0, config.battery_capacity_ah * 1000.0)
	battery_percent = clampf((1.0 - battery_mah_used / cap_mah) * 100.0, 0.0, 100.0)
	var soc_01: float = battery_percent * 0.01
	var cells_cnt: int = maxi(3, int(config.battery.get("cells", 4)))
	var v_ocv: float = float(cells_cnt) * evaluate_lipo_cell_voltage(soc_01)
	var r_pack: float = float(config.battery.get("internal_resistance_ohm", 0.018))
	if bool(config.accessories.get("extra_battery", false)):
		r_pack *= 0.55
	var r_eff: float = r_pack * (1.0 + 1.4 * clampf((0.22 - soc_01) / 0.22, 0.0, 1.0))
	if battery_percent <= 0.01 or battery_dead:
		battery_dead = true
		battery_voltage = 0.0
		bms_tier = 4
		brownout_active = true
	else:
		battery_voltage = maxf(0.0, v_ocv - sum_amps * r_eff)
		var current_limit := float(config.battery.get("current_limit_a", 100.0))
		brownout_active = (sum_amps > current_limit) or (battery_voltage < float(cells_cnt) * 3.18) or (bms_tier >= 1)

	var euler: Vector3 = b.get_euler(EULER_ORDER_YXZ)
	var heading_deg: float = fposmod(-rad_to_deg(euler.y), 360.0)
	var tel: Dictionary = {
		"time_s": _sim_clock,
		"depth_m": depth_pos,
		"altimeter_m": altimeter_m,
		"altimeter_valid": altimeter_valid,
		"effective_light_level": get_effective_light_level(),
		"has_altimeter": config.has_altimeter(),
		"has_sonar": config.has_sonar,
		"has_dvl": config.has_dvl,
		"has_lasers": config.has_lasers(),
		"has_gripper": config.get_gripper_type() != "none",
		"has_lights": not config.lights.is_empty(),
		"laser_range_m": laser_range_m,
		"lasers_enabled": lasers_enabled,
		"max_thruster_load": max_thruster_load,
		"max_esc_temp_c": max_esc_temp_c,
		"enclosure_temp_c": enclosure_temp_c,
		"esc_cutout_idx": last_esc_cutout_idx,
		"min_vent_factor": last_min_vent_factor,
		"vert_saturated_sinking": last_vert_saturated_sinking,
		"pitch_uncontrolled": last_pitch_uncontrolled,
		"brownout_active": brownout_active,
		"bms_tier": bms_tier,
		"battery_dead": battery_dead,
		"tools_locked": is_tools_locked_by_bms(),
		"esc_burned_count": damage.get_burned_esc_count(),
		"enclosure_imploded": damage.enclosure_imploded,
		"pressure_warning": damage.pressure_warning_active,
		"total_thrust_n": total_thrust_n,
		"total_drag_n": total_drag_n,
		"velocity_local": _last_local_vel,
		"speed_mps": state.linear_velocity.length(),
		"heading_deg": heading_deg,
		"pitch_deg": rad_to_deg(euler.x),
		"roll_deg": rad_to_deg(euler.z),
		"armed": controller.armed,
		"mode": controller.mode,
		"mode_name": FlightController.get_mode_name(controller.mode),
		"pilot_gain": pilot_gain,
		"target_depth_m": controller.target_depth_m,
		"target_altitude_m": controller.target_altitude_m,
		"current_a": total_current_a,
		"voltage_v": battery_voltage,
		"power_w": total_current_a * battery_voltage,
		"battery_pct": battery_percent,
		"mah_used": battery_mah_used,
		"submergence": submergence,
		"fpv_tilt_deg": fpv_tilt_deg,
		"gripper_open": gripper_open,
		"gripper_status": gripper_status_text,
		"carried_mass_kg": carried_mass_kg,
		"hull_health_pct": hull_health_pct,
		"hull_warning": hull_warning_timer > 0.0 or damage.leak_detected,
		"impact_flash": clampf(hull_warning_timer / 2.6, 0.0, 1.0),
		"dome_scratch_level": damage.dome_scratch_level,
		"leak_detected": damage.leak_detected,
		"leak_water_kg": damage.leak_water_kg,
		"damaged_thrusters": damage.get_damaged_thruster_count(),
		"fouled_thrusters": damage.get_fouled_thruster_count(),
		"damage_event": damage.last_damage_event if damage.damage_event_timer > 0.0 else "",
		"silt_cloud": silt_cloud_intensity,
		"crush_depth_m": config.crush_depth_m,
		"sonar_range_m": sonar_range_m,
		"cavitation_factor": last_cavitation_factor,
		"wake_loss_pct": last_wake_loss_pct,
		"water_density_eff": last_effective_water_density,
	}

	# Record 15 Hz ring buffer for live oscilloscope & CSV export
	_hist_accum += dt
	if _hist_accum >= 0.066:
		_hist_accum = 0.0
		telemetry_history.append({
			"t": _sim_clock,
			"depth": depth_pos,
			"target_depth": controller.target_depth_m,
			"speed": state.linear_velocity.length(),
			"pitch": rad_to_deg(euler.x),
			"roll": rad_to_deg(euler.z),
			"power_w": total_current_a * battery_voltage,
			"thrust_n": total_thrust_n,
			"drag_n": total_drag_n,
			"temp_c": max_esc_temp_c,
		})
		if telemetry_history.size() > HISTORY_MAX:
			telemetry_history.pop_front()

	telemetry_updated.emit(tel)
