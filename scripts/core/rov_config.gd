class_name ROVConfig
extends RefCounted

## Complete configuration & Fossen 6-DoF engineering parameters for ROVs and custom CAD vehicles.
## Coordinate convention (Godot 3D standard):
##   -Z = Forward (Bow / Burun)    +Z = Aft (Stern / Kıç)
##   +Y = Up (Üst)                 -Y = Down (Alt)
##   +X = Starboard (Sancak/Sağ)   -X = Port (İskele/Sol)

const GRAVITY: float = 9.80665

const THRUSTER_LIBRARY: Dictionary = {
	"T200": {"fwd_kgf": 5.25, "rev_kgf": 4.10, "max_a": 24.0, "exit_vel": 4.6, "mass_kg": 0.344, "vol_l": 0.184},
	"T500": {"fwd_kgf": 16.10, "rev_kgf": 12.20, "max_a": 48.0, "exit_vel": 6.4, "mass_kg": 0.945, "vol_l": 0.430},
	"M100": {"fwd_kgf": 2.35, "rev_kgf": 1.85, "max_a": 12.0, "exit_vel": 3.5, "mass_kg": 0.165, "vol_l": 0.090},
	"M200": {"fwd_kgf": 4.10, "rev_kgf": 3.10, "max_a": 18.0, "exit_vel": 3.9, "mass_kg": 0.310, "vol_l": 0.165},
	# Simulated reverse ratings retain the previous reverse/forward ratios.
	# Exit speed scales with sqrt(thrust) for each fixed nozzle area.
	# Retain the compact pod mass/displacement used in the stock chassis trim.
	"MITRAS": {"fwd_kgf": 3.00, "rev_kgf": 2.32, "max_a": 16.0, "exit_vel": 3.41, "mass_kg": 0.344, "vol_l": 0.184},
	"UTRAS": {"fwd_kgf": 11.00, "rev_kgf": 8.64, "max_a": 36.0, "exit_vel": 6.59, "mass_kg": 0.460, "vol_l": 0.215},
}

var design_name: String = "KOBRA-6 Taktik ROV (6× MITRAS)"
var variant_id: String = "bluerov2_std"
# Older garage designs still have the original two-pod tail and four tunnels.
var akin_quad: bool = false
var chassis_type: String = "open_frame" # open_frame | heavy_work | torpedo | catamaran | micro_sphere | cad
var cad_file_path: String = ""
var unit_scale: float = -1.0 # -1.0 = Auto (mm/cm/m), > 0.0 = manual factor
var detected_unit_scale: float = 1.0
var z_up_to_y_up: bool = false
var auto_center: bool = true
var cad_bow_axis: String = "-Z"
var cad_up_axis: String = "+Y"
var cad_optimization: Dictionary = {
	"hide_fasteners": true,
	"hide_motor_internals": true,
	"hide_enclosed_internals": true,
	"transparent_acrylic_tube": false,
	"simplified_collider": true,
	"replace_thrusters_with_glb": true,
	"replace_enclosure_with_glb": true,
	"enable_pbr_materials": true,
	"paint_hull_override": false,
	"hull_pbr_finish": "auto",
	"part_pbr_overrides": {},
	"part_overrides": {},
}
var cad_enclosures: Array[Dictionary] = []
var custom_design_path: String = ""
var saved_timestamp: int = 0
var thruster_clusters: Array[Dictionary] = []
var ardusub_software: Dictionary = {
	"mixer_mode": "auto_rpi", # "auto_rpi" | "custom_ardusub"
	"source_firmware": "",
	"source_param": "",
	"firmware_version": "",
	"board_name": "",
	"frame_config": -1,
	"frame_name": "",
	"servo_functions": {},
	"servo_reversed": {},
	"mot_directions": {},
	"motor_matrix_nx6": [],
	"imported_params": {},
}

# Tactical Black / Red / Green Livery (Zero blue default!)
var hull_color: Color = Color(0.76, 0.11, 0.14, 1.0)
var accent_color: Color = Color(0.10, 0.96, 0.46, 1.0)
var hull_size_hint: Vector3 = Vector3(0.338, 0.254, 0.457)

# Mass, Volume, Hydrostatics & Depth Rating
var dry_mass_kg: float = 11.5
var displaced_volume_liters: float = 11.45 # ~+0.24 kgf slight positive buoyancy in seawater
var water_density: float = 1025.0 # 1025 kg/m³ seawater, 1000 freshwater
var cog_offset: Vector3 = Vector3(0.0, -0.048, 0.0)
var cob_offset: Vector3 = Vector3(0.0, 0.054, 0.0)
var cod_offset: Vector3 = Vector3(0.0, 0.015, 0.0) # Center of Hydrodynamic Drag
var inertia_override: Vector3 = Vector3.ZERO # If > 0, exact CAD principal moments (kg·m²)
var crush_depth_m: float = 100.0
var foam_compressibility: float = 0.00038 # Volumetric fraction lost per meter depth

# Fossen 6-DoF Hydrodynamics: Linear + Quadratic Drag, Anisotropic Added Mass & Lift
var drag_linear: Vector3 = Vector3(11.5, 13.5, 6.8)   # N/(m/s) (X-Sway, Y-Heave, Z-Surge)
var drag_quad: Vector3 = Vector3(38.0, 46.0, 20.5)    # N/(m/s)² = 0.5 * rho * Cd * A
var drag_angular: Vector3 = Vector3(3.4, 2.7, 3.4)    # N·m/(rad/s) (Pitch, Yaw, Roll)
var added_mass_ratio: float = 0.35
var added_mass_linear: Vector3 = Vector3(5.6, 7.2, 3.2)   # X_udot, Y_vdot, Z_wdot (kg)
var added_mass_angular: Vector3 = Vector3(0.28, 0.24, 0.22) # K_pdot, M_qdot, N_rdot (kg·m²)
var lift_coeff: float = 14.0

# Equipment Modules (Bare-by-default modular system synced with `accessories`)
var has_gripper: bool = false
var has_sonar: bool = false
var has_dvl: bool = false

var use_modular_hydrostatics: bool = true
var manual_hydrostatic_override: bool = false
var auto_balance_on_equip: bool = false
var tether_type: String = "neutral" # See TetherSim.CABLES
var enclosure: Dictionary = {
	"id": "acrylic_4in",
	"label": "4\" Akrilik Tüp (100 m | BlueROV2 Std)",
	"material": "acrylic",
	"outer_volume_l": 3.06,
	"inner_air_volume_l": 2.43,
	"dry_mass_kg": 1.10,
	"crush_depth_m": 100.0,
	"thermal_k": 0.19,
	"length_m": 0.30,
	"inner_radius_m": 0.051,
	"position": [0.0, 0.012, 0.015],
}
var foam_blocks: Array[Dictionary] = []
var ballast_weights: Array[Dictionary] = []
var accessories: Dictionary = {
	"gripper_type": "none",
	"front_tool": "none", # none | newton | rope_cutter | cleaning_brush | lift_bag | thermal_probe | heavy_arm_5dof
	"has_sonar": false,
	"has_altimeter": false,
	"has_dvl": false,
	"has_lasers": false,
	"extra_battery": false,
	"aux_camera": {
		"enabled": false,
		"preset": "downward",
		"position": [0.0, -0.108, -0.02],
		"rotation_deg": [-90.0, 0.0, 0.0],
		"fov": 92.0,
	},
}
var battery: Dictionary = {
	"cells": 4,
	"capacity_ah": 18.0,
	"nominal_v": 14.8,
	"internal_resistance_ohm": 0.018,
}
var cad_base_mass_kg: float = -1.0
var cad_base_volume_l: float = -1.0
var cad_base_cog: Vector3 = Vector3.ZERO
var cad_base_cob: Vector3 = Vector3.ZERO
var assembly_elements: Array[Dictionary] = []
var last_assembly_solution: Dictionary = {}
var _solved_signature: Dictionary = {}

# Power & Umbilical Tether
var battery_capacity_ah: float = 18.0
var battery_voltage_nominal: float = 14.8
var tether_enabled: bool = true
var custom_tether_length_m: float = 0.0 # 0.0 = default, >0 = explicit length in meters

# Live Tunable ArduSub PID Gains
var pid_gains: Dictionary = {
	"att_p": 2.15,
	"att_i": 2.55,
	"att_d": 0.48,
	"yaw_p": 1.28,
	"yaw_d": 0.44,
	"depth_p": 1.38,
	"depth_i": 0.42,
	"depth_d": 0.92,
	"pos_p": 1.18,
	"pos_i": 0.44,
	"pos_d": 1.06,
}

# Components: Thrusters, Cameras, Lights
var thrusters: Array[Dictionary] = []
var cameras: Array[Dictionary] = []
var lights: Array[Dictionary] = []


static func create_default() -> ROVConfig:
	return create_bluerov2_standard()


static func create_bluerov2_standard() -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = "KOBRA-6 Taktik ROV (6× MITRAS)"
	cfg.variant_id = "bluerov2_std"
	cfg.chassis_type = "open_frame"
	cfg.hull_color = Color(0.76, 0.11, 0.14, 1.0)
	cfg.accent_color = Color(0.10, 0.96, 0.46, 1.0)
	cfg.hull_size_hint = Vector3(0.338, 0.254, 0.457)
	cfg.dry_mass_kg = 11.5
	cfg.displaced_volume_liters = 11.45
	cfg.cog_offset = Vector3(0.0, -0.048, 0.0)
	cfg.cob_offset = Vector3(0.0, 0.054, 0.0)
	cfg.cod_offset = Vector3(0.0, 0.014, 0.0)
	cfg.drag_linear = Vector3(14.5, 17.5, 9.2)
	cfg.drag_quad = Vector3(46.0, 56.0, 27.5)
	cfg.drag_angular = Vector3(3.8, 3.6, 3.8)
	cfg.added_mass_linear = Vector3(6.8, 8.6, 4.2)
	cfg.added_mass_angular = Vector3(0.28, 0.24, 0.22)
	cfg.lift_coeff = 14.0
	cfg.crush_depth_m = 100.0
	cfg.battery_capacity_ah = 18.0
	cfg.battery_voltage_nominal = 14.8
	cfg.apply_preset_vectored_6dof(cfg.hull_size_hint, "MITRAS")
	cfg.cameras = [
		{
			"name": "HD Gimbal Optik Kamera",
			"position": [0.0, 0.014, -0.175],
			"tilt_deg": -5.0,
			"fov": 96.0,
		}
	]
	cfg.lights = [
		{
			"name": "Sol Lumen LED",
			"position": [-0.115, 0.050, -0.220],
			"rotation_deg": [-6.0, 6.0, 0.0],
			"lumens": 1800.0,
			"range": 26.0,
			"angle_deg": 48.0,
			"enabled": true,
		},
		{
			"name": "Sağ Lumen LED",
			"position": [0.115, 0.050, -0.220],
			"rotation_deg": [-6.0, -6.0, 0.0],
			"lumens": 1800.0,
			"range": 26.0,
			"angle_deg": 48.0,
			"enabled": true,
		},
	]
	cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure("bluerov2_std")
	cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks("bluerov2_std", cfg.hull_size_hint)
	cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights("bluerov2_std", cfg.hull_size_hint)
	cfg.battery = HydrostaticAssemblySolver.build_default_battery("bluerov2_std")
	cfg.apply_equipment_kit("bare_2led")
	return cfg


static func create_bluerov2_heavy() -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = "ANAKONDA-8 Ağır İş ROV (8× MITRAS)"
	cfg.variant_id = "bluerov2_heavy"
	cfg.chassis_type = "heavy_work"
	cfg.hull_color = Color(0.14, 0.16, 0.15, 1.0)
	cfg.accent_color = Color(0.96, 0.16, 0.20, 1.0)
	cfg.hull_size_hint = Vector3(0.420, 0.254, 0.457)
	cfg.dry_mass_kg = 13.2
	cfg.displaced_volume_liters = 13.12
	cfg.cog_offset = Vector3(0.0, -0.050, 0.0)
	cfg.cob_offset = Vector3(0.0, 0.058, 0.0)
	cfg.cod_offset = Vector3(0.0, 0.015, 0.0)
	cfg.drag_linear = Vector3(16.5, 19.5, 10.5)
	cfg.drag_quad = Vector3(54.0, 66.0, 32.0)
	cfg.drag_angular = Vector3(4.2, 4.0, 4.2)
	cfg.added_mass_linear = Vector3(8.2, 10.2, 5.0)
	cfg.added_mass_angular = Vector3(0.36, 0.30, 0.28)
	cfg.lift_coeff = 18.0
	cfg.crush_depth_m = 150.0
	cfg.battery_capacity_ah = 22.0
	cfg.battery_voltage_nominal = 14.8
	cfg.apply_preset_heavy_8dof(cfg.hull_size_hint, "MITRAS")
	# Retain attitude authority with a heavy arm on the smaller jets.
	cfg.pid_gains["att_p"] = 2.85
	cfg.pid_gains["att_i"] = 3.45
	cfg.pid_gains["att_d"] = 0.63
	cfg.cameras = [
		{
			"name": "HD Gimbal Optik Kamera",
			"position": [0.0, 0.014, -0.175],
			"tilt_deg": -5.0,
			"fov": 96.0,
		}
	]
	cfg.lights = [
		{
			"name": "Sol Lumen LED",
			"position": [-0.115, 0.050, -0.220],
			"rotation_deg": [-6.0, 5.0, 0.0],
			"lumens": 1800.0,
			"range": 28.0,
			"angle_deg": 48.0,
			"enabled": true,
		},
		{
			"name": "Sağ Lumen LED",
			"position": [0.115, 0.050, -0.220],
			"rotation_deg": [-6.0, -5.0, 0.0],
			"lumens": 1800.0,
			"range": 28.0,
			"angle_deg": 48.0,
			"enabled": true,
		},
	]
	cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure("bluerov2_heavy")
	cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks("bluerov2_heavy", cfg.hull_size_hint)
	cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights("bluerov2_heavy", cfg.hull_size_hint)
	cfg.battery = HydrostaticAssemblySolver.build_default_battery("bluerov2_heavy")
	cfg.apply_equipment_kit("bare_2led")
	return cfg


static func create_torpedo_auv() -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = "ENGİN-X Torpido Hibrit (6× MITRAS)"
	cfg.variant_id = "torpedo_hybrid"
	cfg.chassis_type = "torpedo"
	cfg.hull_color = Color(0.10, 0.12, 0.11, 1.0)
	cfg.accent_color = Color(0.10, 0.98, 0.46, 1.0)
	cfg.hull_size_hint = Vector3(0.24, 0.24, 0.86)
	cfg.dry_mass_kg = 10.4
	cfg.displaced_volume_liters = 10.35
	cfg.cog_offset = Vector3(0.0, -0.036, 0.02)
	cfg.cob_offset = Vector3(0.0, 0.032, 0.02)
	cfg.cod_offset = Vector3(0.0, 0.005, 0.04)
	cfg.drag_linear = Vector3(17.5, 17.5, 4.6) # Ultra-low surge drag!
	cfg.drag_quad = Vector3(62.0, 62.0, 10.5)
	cfg.drag_angular = Vector3(4.2, 4.4, 1.8)
	cfg.added_mass_linear = Vector3(9.8, 9.8, 2.2) # Classic slender-body Lamb added mass (strong Munk moment!)
	cfg.added_mass_angular = Vector3(0.42, 0.42, 0.10)
	cfg.lift_coeff = 22.0
	cfg.crush_depth_m = 200.0
	cfg.has_gripper = false
	cfg.battery_capacity_ah = 20.0
	cfg.battery_voltage_nominal = 14.8
	cfg.thrusters = [
		make_thruster_from_preset("M1 Kıç-Sağ Ana İtki", Vector3(0.115, 0.0, 0.34), Vector3(0.0, 0.0, 0.0), "MITRAS", 1),
		make_thruster_from_preset("M2 Kıç-Sol Ana İtki", Vector3(-0.115, 0.0, 0.34), Vector3(0.0, 0.0, 0.0), "MITRAS", -1),
		make_thruster_from_preset("M3 Burun Yanal Tünel", Vector3(0.0, 0.0, -0.24), Vector3(0.0, -90.0, 0.0), "MITRAS", 1),
		make_thruster_from_preset("M4 Kıç Yanal Tünel", Vector3(0.0, 0.0, 0.22), Vector3(0.0, -90.0, 0.0), "MITRAS", -1),
		make_thruster_from_preset("M5 Ön Dikey Tünel", Vector3(0.0, 0.01, -0.18), Vector3(90.0, 0.0, 0.0), "MITRAS", 1),
		make_thruster_from_preset("M6 Arka Dikey Tünel", Vector3(0.0, 0.01, 0.16), Vector3(90.0, 0.0, 0.0), "MITRAS", -1),
	]
	cfg.cameras = [{"name": "Burun Optik Kubbe", "position": [0.0, 0.0, -0.42], "tilt_deg": -2.0, "fov": 100.0}]
	cfg.lights = [
		{"name": "Sol Torpido LED", "position": [-0.07, 0.04, -0.36], "rotation_deg": [-4.0, 4.0, 0.0], "lumens": 2000.0, "range": 30.0, "angle_deg": 42.0, "enabled": true},
		{"name": "Sağ Torpido LED", "position": [0.07, 0.04, -0.36], "rotation_deg": [-4.0, -4.0, 0.0], "lumens": 2000.0, "range": 30.0, "angle_deg": 42.0, "enabled": true},
	]
	cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure("torpedo_hybrid")
	cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks("torpedo_hybrid", cfg.hull_size_hint)
	cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights("torpedo_hybrid", cfg.hull_size_hint)
	cfg.battery = HydrostaticAssemblySolver.build_default_battery("torpedo_hybrid")
	cfg.apply_equipment_kit("bare_2led")
	return cfg


static func create_twin_catamaran() -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = "GOLYAT-8 Çift Gövde İş Sınıfı (8× UTRAS)"
	cfg.variant_id = "goliath_catamaran"
	cfg.chassis_type = "catamaran"
	cfg.hull_color = Color(0.72, 0.10, 0.12, 1.0)
	cfg.accent_color = Color(0.10, 0.96, 0.44, 1.0)
	cfg.hull_size_hint = Vector3(0.56, 0.34, 0.68)
	cfg.dry_mass_kg = 28.5
	cfg.displaced_volume_liters = 28.3
	cfg.cog_offset = Vector3(0.0, -0.072, 0.0)
	cfg.cob_offset = Vector3(0.0, 0.088, 0.0)
	cfg.cod_offset = Vector3(0.0, 0.022, 0.0)
	cfg.drag_linear = Vector3(28.0, 33.0, 17.5)
	cfg.drag_quad = Vector3(96.0, 114.0, 52.0)
	cfg.drag_angular = Vector3(8.2, 7.8, 8.4)
	cfg.added_mass_linear = Vector3(17.5, 22.0, 10.5)
	cfg.added_mass_angular = Vector3(0.95, 0.88, 0.82)
	cfg.lift_coeff = 24.0
	cfg.crush_depth_m = 300.0
	cfg.battery_capacity_ah = 40.0
	cfg.battery_voltage_nominal = 22.2 # 6S Industrial LiPo
	cfg.apply_preset_heavy_8dof(cfg.hull_size_hint, "UTRAS")
	cfg.cameras = [{"name": "Merkez Köprü HD Kamera", "position": [0.0, 0.02, -0.26], "tilt_deg": -6.0, "fov": 96.0}]
	cfg.lights = [
		{"name": "Sol Flood LED", "position": [-0.21, 0.08, -0.32], "rotation_deg": [-8.0, 8.0, 0.0], "lumens": 3000.0, "range": 34.0, "angle_deg": 52.0, "enabled": true},
		{"name": "Sağ Flood LED", "position": [0.21, 0.08, -0.32], "rotation_deg": [-8.0, -8.0, 0.0], "lumens": 3000.0, "range": 34.0, "angle_deg": 52.0, "enabled": true},
	]
	cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure("goliath_catamaran")
	cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks("goliath_catamaran", cfg.hull_size_hint)
	cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights("goliath_catamaran", cfg.hull_size_hint)
	cfg.battery = HydrostaticAssemblySolver.build_default_battery("goliath_catamaran")
	cfg.apply_equipment_kit("bare_2led")
	return cfg


static func create_micro_observer() -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = "MANTİS-4 Mikro Keşif Küresi (4x M100)"
	cfg.variant_id = "micro_observer"
	cfg.chassis_type = "micro_sphere"
	cfg.hull_color = Color(0.08, 0.52, 0.24, 1.0)
	cfg.accent_color = Color(0.98, 0.18, 0.22, 1.0)
	cfg.hull_size_hint = Vector3(0.24, 0.22, 0.26)
	cfg.dry_mass_kg = 4.6
	cfg.displaced_volume_liters = 4.58
	cfg.cog_offset = Vector3(0.0, -0.035, 0.0)
	cfg.cob_offset = Vector3(0.0, 0.040, 0.0)
	cfg.cod_offset = Vector3(0.0, 0.004, 0.0)
	cfg.drag_linear = Vector3(5.8, 6.2, 5.2)
	cfg.drag_quad = Vector3(16.0, 17.5, 14.2)
	cfg.drag_angular = Vector3(1.2, 1.3, 1.2)
	cfg.added_mass_linear = Vector3(2.4, 2.5, 2.3)
	cfg.added_mass_angular = Vector3(0.06, 0.06, 0.06)
	cfg.lift_coeff = 0.4
	cfg.crush_depth_m = 60.0
	cfg.has_gripper = false
	cfg.battery_capacity_ah = 10.0
	cfg.battery_voltage_nominal = 14.8
	cfg.apply_preset_observation_4motor(cfg.hull_size_hint)
	cfg.cameras = [{"name": "Küresel Optik Lens", "position": [0.0, 0.0, -0.12], "tilt_deg": -4.0, "fov": 104.0}]
	cfg.lights = [
		{"name": "Sol Mikro LED", "position": [-0.08, 0.04, -0.11], "rotation_deg": [-5.0, 8.0, 0.0], "lumens": 1200.0, "range": 20.0, "angle_deg": 52.0, "enabled": true},
		{"name": "Sağ Mikro LED", "position": [0.08, 0.04, -0.11], "rotation_deg": [-5.0, -8.0, 0.0], "lumens": 1200.0, "range": 20.0, "angle_deg": 52.0, "enabled": true},
	]
	cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure("micro_observer")
	cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks("micro_observer", cfg.hull_size_hint)
	cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights("micro_observer", cfg.hull_size_hint)
	cfg.battery = HydrostaticAssemblySolver.build_default_battery("micro_observer")
	cfg.apply_equipment_kit("bare_2led")
	return cfg


# Independent design IDs, shared hardpoints and hydrostatic templates.
const EXPEDITION = {
	"piko4": ["micro_observer", "PİKO-4 Kafes", Color("ff681c")],
	"marti6": ["bluerov2_std", "MARTI-6 Kıyı", Color("deebeb")],
	"akin6": ["torpedo_hybrid", "AKIN-6 Sprint", Color("ffc51a")],
	"atlas8": ["goliath_catamaran", "ATLAS-8 Derin Su", Color("119d9b")],
}

static func platform_for(id: String) -> String:
	return str(EXPEDITION[id][0]) if EXPEDITION.has(id) else id

func platform_id() -> String:
	return platform_for(variant_id)

static func create_by_variant(variant: String) -> ROVConfig:
	if EXPEDITION.has(variant):
		var cfg := create_by_variant(platform_for(variant))
		cfg.variant_id = variant
		cfg.design_name = EXPEDITION[variant][1]
		cfg.hull_color = EXPEDITION[variant][2]
		if variant == "akin6":
			cfg._fit_akin_quad()
		elif variant == "atlas8":
			cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure(variant)
			cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks(variant, cfg.hull_size_hint)
			cfg.crush_depth_m = 400.0
		cfg.sync_assembly_hydrostatics()
		return cfg
	match variant:
		"bluerov2_heavy":
			return create_bluerov2_heavy()
		"torpedo_hybrid":
			return create_torpedo_auv()
		"goliath_catamaran":
			return create_twin_catamaran()
		"micro_observer":
			return create_micro_observer()
		_:
			return create_bluerov2_standard()


func _fit_akin_quad() -> void:
	akin_quad = true
	# High-discharge 4S pack for the four simultaneous main loads.
	battery["internal_resistance_ohm"] = 0.008
	battery["current_limit_a"] = 200.0
	# The single MITRAS depth jet has less braking authority at cruise speed.
	pid_gains["depth_d"] = 1.45
	pid_gains["depth_p"] = 1.2
	pid_gains["depth_i"] = 0.30
	# Offset the heavier tail without adding external foam or covering either bow well.
	ballast_weights = [
		HydrostaticAssemblySolver.make_ballast_weight("w_kf", "Karina-Ön 1616g", Vector3(0, -0.063, -0.1815), 1.616),
		HydrostaticAssemblySolver.make_ballast_weight("w_km", "Karina-Orta 665g", Vector3(0, -0.102, -0.056), 0.665),
		HydrostaticAssemblySolver.make_ballast_weight("w_ka", "Karina-Arka 400g", Vector3(0, -0.102, 0.115), 0.40),
	]
	# Coordinates match the six rotor mounts in tools/blender/kesif/build.py.
	thrusters = [
		make_thruster_from_preset("M1 Kıç Üst Sağ", Vector3(0.129, 0.075, 0.390), Vector3.ZERO, "UTRAS", 1),
		make_thruster_from_preset("M2 Kıç Üst Sol", Vector3(-0.129, 0.075, 0.390), Vector3.ZERO, "UTRAS", -1),
		make_thruster_from_preset("M3 Kıç Alt Sağ", Vector3(0.129, -0.075, 0.390), Vector3.ZERO, "UTRAS", -1),
		make_thruster_from_preset("M4 Kıç Alt Sol", Vector3(-0.129, -0.075, 0.390), Vector3.ZERO, "UTRAS", 1),
		make_thruster_from_preset("M5 Burun Yön", Vector3(0.0, 0.0, -0.206), Vector3(0, -90, 0), "MITRAS", 1),
		make_thruster_from_preset("M6 Burun Derinlik", Vector3(0.0, 0.0, -0.102), Vector3(90, 0, 0), "MITRAS", -1),
	]


func duplicate_config() -> ROVConfig:
	return ROVConfig.from_dict(to_dict())


static func get_thruster_force_dir_local(t: Dictionary) -> Vector3:
	var rot_arr: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	var rx: float = float(rot_arr[0]) if rot_arr.size() > 0 else 0.0
	var ry: float = float(rot_arr[1]) if rot_arr.size() > 1 else 0.0
	var rz: float = float(rot_arr[2]) if rot_arr.size() > 2 else 0.0
	var b := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz)))
	var dir: Vector3 = (b * Vector3(0.0, 0.0, -1.0)).normalized()
	if bool(t.get("reversed", false)):
		dir = -dir
	return dir


static func get_thruster_pos_local(t: Dictionary) -> Vector3:
	var pos_arr: Array = t.get("position", [0.0, 0.0, 0.0])
	var px: float = float(pos_arr[0]) if pos_arr.size() > 0 else 0.0
	var py: float = float(pos_arr[1]) if pos_arr.size() > 1 else 0.0
	var pz: float = float(pos_arr[2]) if pos_arr.size() > 2 else 0.0
	return Vector3(px, py, pz)


static func make_thruster(
	t_name: String,
	pos: Vector3,
	rot_deg: Vector3,
	max_fwd_kgf: float = 5.25,
	max_rev_kgf: float = 4.10,
	max_amps: float = 24.0,
	reversed: bool = false,
	spin_dir: int = 1,
	model_name: String = "T200"
) -> Dictionary:
	var exit_v: float = 4.6
	if THRUSTER_LIBRARY.has(model_name):
		exit_v = float(THRUSTER_LIBRARY[model_name]["exit_vel"])
	return {
		"name": t_name,
		"model": model_name,
		"position": [pos.x, pos.y, pos.z],
		"rotation_deg": [rot_deg.x, rot_deg.y, rot_deg.z],
		"max_thrust_fwd_kgf": max_fwd_kgf,
		"max_thrust_rev_kgf": max_rev_kgf,
		"max_current_a": max_amps,
		"exit_vel_mps": exit_v,
		"spin_dir": 1 if spin_dir >= 0 else -1,
		"reversed": reversed,
		"failed": false,
	}


static func make_thruster_from_preset(t_name: String, pos: Vector3, rot_deg: Vector3, preset: String, spin_dir: int = 1) -> Dictionary:
	var spec: Dictionary = THRUSTER_LIBRARY.get(preset, THRUSTER_LIBRARY["T200"])
	return make_thruster(
		t_name, pos, rot_deg,
		float(spec["fwd_kgf"]), float(spec["rev_kgf"]), float(spec["max_a"]),
		false, spin_dir, preset
	)


func estimate_hydrodynamics_from_geometry(aabb: AABB, drag_areas: Vector3 = Vector3.ZERO) -> void:
	## Automatically computes Fossen quadratic drag, linear damping & Lamb ellipsoidal added mass from hull AABB / CAD areas.
	var sx: float = maxf(0.12, aabb.size.x)
	var sy: float = maxf(0.10, aabb.size.y)
	var sz: float = maxf(0.14, aabb.size.z)
	var ax: float = drag_areas.x if drag_areas.x > 0.005 else sy * sz * 0.68
	var ay: float = drag_areas.y if drag_areas.y > 0.005 else sx * sz * 0.72
	var az: float = drag_areas.z if drag_areas.z > 0.005 else sx * sy * 0.62

	var cd_x: float = 1.05
	var cd_y: float = 1.15
	var cd_z: float = 0.72 if sz > sx * 1.6 else 0.92
	var half_rho: float = 0.5 * water_density
	drag_quad = Vector3(
		clampf(half_rho * cd_x * ax, 6.0, 280.0),
		clampf(half_rho * cd_y * ay, 6.0, 320.0),
		clampf(half_rho * cd_z * az, 3.5, 220.0)
	)
	drag_linear = Vector3(
		clampf(drag_quad.x * 0.28, 3.0, 65.0),
		clampf(drag_quad.y * 0.28, 3.0, 75.0),
		clampf(drag_quad.z * 0.30, 2.0, 50.0)
	)
	var vol_m3: float = maxf(0.002, displaced_volume_liters * 0.001)
	var disp_m: float = water_density * vol_m3
	# Slender-body directional Lamb added mass approximation
	added_mass_linear = Vector3(
		disp_m * clampf(0.45 * (sz / maxf(0.1, sx)), 0.22, 1.15),
		disp_m * clampf(0.55 * (sz / maxf(0.1, sy)), 0.25, 1.25),
		disp_m * clampf(0.28 * (sx / maxf(0.1, sz)), 0.12, 0.75)
	)
	var r2_x: float = (sy * sy + sz * sz) / 12.0
	var r2_y: float = (sx * sx + sz * sz) / 12.0
	var r2_z: float = (sx * sx + sy * sy) / 12.0
	added_mass_angular = Vector3(disp_m * r2_x * 0.55, disp_m * r2_y * 0.50, disp_m * r2_z * 0.45)
	drag_angular = Vector3(
		clampf(drag_quad.y * sz * 0.18, 0.8, 22.0),
		clampf(drag_quad.x * sz * 0.15, 0.7, 18.0),
		clampf(drag_quad.y * sx * 0.18, 0.8, 22.0)
	)


const FRONT_TOOL_KEYS: Array[String] = [
	"none", "newton", "rope_cutter", "cleaning_brush", "lift_bag", "thermal_probe", "heavy_arm_5dof",
]


static func tool_enum_to_key(tool_enum: int) -> String:
	match tool_enum:
		ROVToolManager.ToolType.LIFT_BAG:
			return "lift_bag"
		ROVToolManager.ToolType.ROPE_CUTTER:
			return "rope_cutter"
		ROVToolManager.ToolType.CLEANING_BRUSH:
			return "cleaning_brush"
		ROVToolManager.ToolType.THERMAL_PROBE:
			return "thermal_probe"
		_:
			return "newton"


static func tool_key_to_enum(key: String) -> int:
	match key:
		"none":
			return ROVToolManager.ToolType.GRIPPER
		"lift_bag":
			return ROVToolManager.ToolType.LIFT_BAG
		"rope_cutter":
			return ROVToolManager.ToolType.ROPE_CUTTER
		"cleaning_brush":
			return ROVToolManager.ToolType.CLEANING_BRUSH
		"thermal_probe":
			return ROVToolManager.ToolType.THERMAL_PROBE
		"newton", "heavy_arm_5dof":
			return ROVToolManager.ToolType.GRIPPER
		_:
			return ROVToolManager.ToolType.GRIPPER


static func get_front_tool_display_name(tool_key: String) -> String:
	match tool_key:
		"none":
			return "Takılı Değil"
		"newton":
			return "Newton Kıskaç"
		"rope_cutter":
			return "Halat / Ağ Kesici"
		"cleaning_brush":
			return "Temizleme Fırçası"
		"lift_bag":
			return "Kaldırma Balonu (+22 kgf)"
		"thermal_probe":
			return "Sıcaklık / Radyasyon Probu"
		"heavy_arm_5dof":
			return "5-Eksen Ağır Kol"
		_:
			return "Takılı Değil"


static func get_kit_display_name(kit_id: String) -> String:
	match kit_id:
		"bare_2led":
			return "Çıplak Şasi (2 LED)"
		"inspection_kit":
			return "İnceleme Kiti (4 LED + Lazer + Altimetre)"
		"full_offshore_kit":
			return "Tam Offshore Kiti (Sonar + DVL + Kıskaç)"
		"custom":
			return "Özel Yapılandırma"
		_:
			return "Özel Yapılandırma"


func get_front_tool_id() -> String:
	var ft: String = str(accessories.get("front_tool", ""))
	if not ft.is_empty() and FRONT_TOOL_KEYS.has(ft):
		return ft
	var gt: String = str(accessories.get("gripper_type", "none"))
	return gt if FRONT_TOOL_KEYS.has(gt) else "none"


func set_front_tool(tool_key: String) -> void:
	var tk: String = tool_key if FRONT_TOOL_KEYS.has(tool_key) else "none"
	accessories["front_tool"] = tk
	if tk == "none":
		accessories["gripper_type"] = "none"
	elif tk == "heavy_arm_5dof":
		accessories["gripper_type"] = "heavy_arm_5dof"
	else:
		accessories["gripper_type"] = "newton"
	sync_legacy_accessory_flags()


func set_front_tool_enabled(enabled: bool) -> void:
	if enabled:
		if get_front_tool_id() == "none":
			set_front_tool("newton")
	else:
		set_front_tool("none")


func sync_legacy_accessory_flags() -> void:
	var ft: String = str(accessories.get("front_tool", ""))
	var gt: String = str(accessories.get("gripper_type", "none"))
	if ft.is_empty():
		ft = gt if FRONT_TOOL_KEYS.has(gt) else "none"
		accessories["front_tool"] = ft
	elif ft == "none" and gt != "none" and FRONT_TOOL_KEYS.has(gt):
		# Backward compatibility if external code wrote accessories["gripper_type"] directly
		ft = gt
		accessories["front_tool"] = ft
	elif ft != "none" and gt == "none":
		# Respect explicit disable (never overwrite "none" back to "newton")
		ft = "none"
		accessories["front_tool"] = "none"
	elif ft == "heavy_arm_5dof":
		accessories["gripper_type"] = "heavy_arm_5dof"
	has_gripper = (ft != "none")
	has_sonar = bool(accessories.get("has_sonar", false))
	has_dvl = bool(accessories.get("has_dvl", false))


func get_gripper_type() -> String:
	return str(accessories.get("gripper_type", "newton" if has_gripper else "none"))


func has_altimeter() -> bool:
	return bool(accessories.get("has_altimeter", false))


func has_lasers() -> bool:
	return bool(accessories.get("has_lasers", false))


func has_aux_camera() -> bool:
	var aux: Variant = accessories.get("aux_camera", {})
	return aux is Dictionary and bool((aux as Dictionary).get("enabled", false))


func get_enclosure_max_leak_kg(rho_override: float = -1.0) -> float:
	var rho: float = rho_override if rho_override > 100.0 else water_density
	var inner_l: float = float(enclosure.get("inner_air_volume_l", 2.43))
	return maxf(0.25, inner_l * 0.001 * rho)


func _build_kit_lights(kit_id: String, hx: float, hy: float, hz: float) -> Array[Dictionary]:
	var base_lum: float = 1800.0
	var base_rng: float = 26.0
	var base_ang: float = 48.0
	var lx: float = hx * 0.68
	var ly: float = hy * 0.39
	var lz: float = -hz * 0.96
	var l_pitch: float = -6.0
	var l_yaw: float = 6.0
	match platform_id():
		"bluerov2_heavy":
			base_lum = 1800.0; base_rng = 28.0; base_ang = 48.0; l_yaw = 5.0
		"torpedo_hybrid":
			base_lum = 2000.0; base_rng = 30.0; base_ang = 42.0
			lx = 0.07; ly = 0.04; lz = -0.36; l_pitch = -4.0; l_yaw = 4.0
		"goliath_catamaran":
			base_lum = 3000.0; base_rng = 34.0; base_ang = 52.0
			lx = 0.21; ly = 0.08; lz = -0.32; l_pitch = -8.0; l_yaw = 8.0
		"micro_observer":
			base_lum = 1200.0; base_rng = 20.0; base_ang = 52.0
			lx = 0.08; ly = 0.04; lz = -0.11; l_pitch = -5.0; l_yaw = 8.0

	match kit_id:
		"inspection_kit":
			return [
				{"name": "Ön-Sol LED", "position": [-lx, ly, lz], "rotation_deg": [l_pitch, l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
				{"name": "Ön-Sağ LED", "position": [lx, ly, lz], "rotation_deg": [l_pitch, -l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
				{"name": "Alt-Sol LED", "position": [-hx * 0.52, -hy * 0.78, -0.04], "rotation_deg": [-85.0, 0.0, 0.0], "lumens": base_lum, "range": maxf(18.0, base_rng - 4.0), "angle_deg": 56.0, "enabled": true},
				{"name": "Alt-Sağ LED", "position": [hx * 0.52, -hy * 0.78, -0.04], "rotation_deg": [-85.0, 0.0, 0.0], "lumens": base_lum, "range": maxf(18.0, base_rng - 4.0), "angle_deg": 56.0, "enabled": true},
			]
		"full_offshore_kit":
			return [
				{"name": "Ön-Sol LED", "position": [-lx, ly, lz], "rotation_deg": [l_pitch, l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
				{"name": "Ön-Sağ LED", "position": [lx, ly, lz], "rotation_deg": [l_pitch, -l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
				{"name": "Yan-Sol LED", "position": [-hx * 0.92, hy * 0.36, -hz * 0.88], "rotation_deg": [-8.0, 14.0, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": maxf(base_ang, 50.0), "enabled": true},
				{"name": "Yan-Sağ LED", "position": [hx * 0.92, hy * 0.36, -hz * 0.88], "rotation_deg": [-8.0, -14.0, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": maxf(base_ang, 50.0), "enabled": true},
			]
		_:
			return [
				{"name": "Sol Lumen LED", "position": [-lx, ly, lz], "rotation_deg": [l_pitch, l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
				{"name": "Sağ Lumen LED", "position": [lx, ly, lz], "rotation_deg": [l_pitch, -l_yaw, 0.0], "lumens": base_lum, "range": base_rng, "angle_deg": base_ang, "enabled": true},
			]


# The vehicle design owns its mounts. No separate profile or global layout.
func apply_mount_layout(records: Dictionary) -> void:
	var old: Dictionary = accessories.get("mount_layout", {})
	for id in ["lasers", "sonar", "altimeter"]:
		if records.has(id) or old.has(id):
			accessories["has_" + id] = records.has(id)
	if records.has("camera"):
		var cam: Dictionary = records.camera
		accessories["aux_camera"] = {
			"enabled":true, "preset":"custom", "fov":accessories.get("aux_camera", {}).get("fov",92.0),
			"position":cam.position.duplicate(), "rotation_deg":cam.rotation_deg.duplicate()
		}
	elif old.has("camera"):
		accessories["aux_camera"] = {"enabled":false}
	var extra := {}
	for i in range(2,lights.size()):
		var ld := lights[i]
		var key := str(ld.get("mount_id","led_%d" % (i-2)))
		if not old.has(key):
			ld["mount_id"] = key
			extra[key] = ld
	lights.resize(mini(2, lights.size()))
	for i in 4:
		var key := "led_%d" % i
		if records.has(key):
			var rec: Dictionary = records[key]
			lights.append({"mount_id":key,"name":"Ek LED %d" % (i+1),"enabled":true,
				"position":rec.position.duplicate(),"rotation_deg":rec.rotation_deg.duplicate(),
				"lumens":1350.0,"range":22.0,"angle_deg":48.0})
		elif extra.has(key):
			lights.append(extra[key])
	if records.is_empty():
		accessories.erase("mount_layout")
	else:
		accessories["mount_layout"] = records.duplicate(true)
	sync_legacy_accessory_flags()


func apply_equipment_kit(kit_id: String, defer_balance: bool = false) -> void:
	if accessories.get("mount_layout",{}).has("camera"):
		accessories.erase("aux_camera")
	accessories.erase("mount_layout")
	var aux_cfg: Dictionary = (accessories.get("aux_camera", {}) as Dictionary).duplicate(true)
	if aux_cfg.is_empty():
		aux_cfg = {
			"enabled": false, "preset": "downward",
			"position": [0.0, -0.108, -0.02], "rotation_deg": [-90.0, 0.0, 0.0], "fov": 92.0,
		}
	var is_micro: bool = (platform_id() == "micro_observer")
	var hx: float = maxf(0.08, hull_size_hint.x * 0.5)
	var hy: float = maxf(0.06, hull_size_hint.y * 0.5)
	var hz: float = maxf(0.11, hull_size_hint.z * 0.5)

	match kit_id:
		"inspection_kit":
			accessories["gripper_type"] = "none"
			accessories["front_tool"] = "none"
			accessories["has_sonar"] = false
			accessories["has_altimeter"] = true
			accessories["has_dvl"] = false
			accessories["has_lasers"] = true
			accessories["extra_battery"] = false
			aux_cfg["enabled"] = true
			aux_cfg["preset"] = "downward"
			aux_cfg["position"] = [0.0, -hy * 0.85, -0.02]
			aux_cfg["rotation_deg"] = [-90.0, 0.0, 0.0]
			lights = _build_kit_lights("inspection_kit", hx, hy, hz)
		"full_offshore_kit":
			var ft_k: String = "newton" if not is_micro else "none"
			accessories["gripper_type"] = ft_k
			accessories["front_tool"] = ft_k
			accessories["has_sonar"] = true
			accessories["has_altimeter"] = true
			accessories["has_dvl"] = true
			accessories["has_lasers"] = true
			accessories["extra_battery"] = false
			aux_cfg["enabled"] = true
			aux_cfg["preset"] = "rear_tether"
			aux_cfg["position"] = [0.0, hy * 0.32, hz * 0.98]
			aux_cfg["rotation_deg"] = [-12.0, 180.0, 0.0]
			lights = _build_kit_lights("full_offshore_kit", hx, hy, hz)
		_: # "bare_2led" default bare chassis + 2 front LEDs
			accessories["gripper_type"] = "none"
			accessories["front_tool"] = "none"
			accessories["has_sonar"] = false
			accessories["has_altimeter"] = false
			accessories["has_dvl"] = false
			accessories["has_lasers"] = false
			accessories["extra_battery"] = false
			aux_cfg["enabled"] = false
			lights = _build_kit_lights("bare_2led", hx, hy, hz)
	accessories["aux_camera"] = aux_cfg
	sync_legacy_accessory_flags()
	if use_modular_hydrostatics and not manual_hydrostatic_override:
		if auto_balance_on_equip and not defer_balance:
			HydrostaticAssemblySolver.auto_balance_config(self, 0.16, water_density)
		else:
			sync_assembly_hydrostatics()


func get_equipment_kit_id() -> String:
	if not accessories.get("mount_layout",{}).is_empty():
		return "custom"
	if has_sonar and has_dvl and has_lasers():
		return "full_offshore_kit"
	if has_altimeter() and has_lasers() and not has_sonar and not has_dvl:
		return "inspection_kit"
	if not has_sonar and not has_dvl and not has_altimeter() and not has_lasers() and not has_gripper:
		return "bare_2led"
	return "custom"


func has_manual_hydrostatic_override() -> bool:
	if manual_hydrostatic_override:
		return true
	if _solved_signature.is_empty():
		return false
	if absf(dry_mass_kg - float(_solved_signature.get("dry_mass_kg", dry_mass_kg))) > 0.02:
		return true
	if absf(displaced_volume_liters - float(_solved_signature.get("displaced_volume_liters", displaced_volume_liters))) > 0.02:
		return true
	if cog_offset.distance_to(_solved_signature.get("cog_offset", cog_offset) as Vector3) > 0.002:
		return true
	if cob_offset.distance_to(_solved_signature.get("cob_offset", cob_offset) as Vector3) > 0.002:
		return true
	return false


func sync_assembly_hydrostatics(water_density_override: float = -1.0) -> Dictionary:
	sync_legacy_accessory_flags()
	var sol: Dictionary = HydrostaticAssemblySolver.solve(self, water_density_override)
	dry_mass_kg = float(sol["dry_mass_kg"])
	displaced_volume_liters = float(sol["displaced_volume_liters"])
	cog_offset = sol["cog_offset"] as Vector3
	cob_offset = sol["cob_offset"] as Vector3
	cod_offset = sol["cod_offset"] as Vector3
	inertia_override = sol["inertia_dry"] as Vector3
	added_mass_linear = sol["added_mass_linear"] as Vector3
	added_mass_angular = sol["added_mass_angular"] as Vector3
	drag_linear = sol["drag_linear"] as Vector3
	drag_quad = sol["drag_quad"] as Vector3
	drag_angular = sol["drag_angular"] as Vector3
	foam_compressibility = float(sol["foam_compressibility"])
	crush_depth_m = float(sol["crush_depth_m"])
	battery_capacity_ah = float(sol["battery_capacity_ah"])
	battery_voltage_nominal = float(sol["battery_nominal_v"])
	assembly_elements = sol["elements"] as Array[Dictionary]
	last_assembly_solution = sol
	_solved_signature = {
		"dry_mass_kg": dry_mass_kg,
		"displaced_volume_liters": displaced_volume_liters,
		"cog_offset": cog_offset,
		"cob_offset": cob_offset,
	}
	return sol


func estimate_mass_budget_from_components() -> Dictionary:
	## Computes realistic BOM mass & buoyancy CoG/CoB from chassis + placed thrusters/cameras/lights.
	var sx: float = hull_size_hint.x
	var sy: float = hull_size_hint.y
	var sz: float = hull_size_hint.z
	var bom_warning: String = ""
	var max_dim: float = maxf(sx, maxf(sy, sz))
	if not is_finite(sx) or not is_finite(sy) or not is_finite(sz) or sx <= 0.01 or sy <= 0.01 or sz <= 0.01:
		bom_warning = "Geçersiz gövde boyutları tespit edildi (%.2f×%.2f×%.2f m) — güvenlik sınırları uygulandı." % [sx, sy, sz]
		push_warning("ROVConfig BOM: " + bom_warning)
		sx = clampf(sx if is_finite(sx) else 0.34, 0.10, 3.0)
		sy = clampf(sy if is_finite(sy) else 0.25, 0.08, 3.0)
		sz = clampf(sz if is_finite(sz) else 0.46, 0.12, 3.0)
	elif max_dim > 3.0:
		bom_warning = "Şüpheli gövde boyutu (max %.2f m > 3.0 m)! Birim ölçeğini (mm/cm/m) kontrol edin." % max_dim
		push_warning("ROVConfig BOM: " + bom_warning)
		sx = clampf(sx, 0.10, 3.0)
		sy = clampf(sy, 0.08, 3.0)
		sz = clampf(sz, 0.12, 3.0)
	var hull_vol_m3: float = sx * sy * sz
	if not is_finite(hull_vol_m3) or hull_vol_m3 <= 0.0:
		hull_vol_m3 = 0.02
	var base_hull_mass: float = maxf(2.0, hull_vol_m3 * 200.0)
	var base_hull_vol_l: float = maxf(2.0, hull_vol_m3 * 265.0)
	var total_m: float = base_hull_mass
	var total_vol: float = base_hull_vol_l
	var cog_num: Vector3 = Vector3(0.0, -sy * 0.19, 0.0) * base_hull_mass
	var cob_num: Vector3 = Vector3(0.0, sy * 0.21, 0.0) * base_hull_vol_l

	for t in thrusters:
		var mdl: String = str(t.get("model", "T200"))
		var spec: Dictionary = THRUSTER_LIBRARY.get(mdl, THRUSTER_LIBRARY["T200"])
		var tm: float = float(spec["mass_kg"])
		var tv: float = float(spec["vol_l"])
		var p: Vector3 = get_thruster_pos_local(t)
		total_m += tm
		total_vol += tv
		cog_num += p * tm
		cob_num += p * tv

	for c in cameras:
		var cp: Array = c.get("position", [0.0, 0.0, -0.18])
		var p := Vector3(float(cp[0]), float(cp[1]), float(cp[2]))
		total_m += 0.28
		total_vol += 0.24
		cog_num += p * 0.28
		cob_num += p * 0.24

	for l in lights:
		var lp: Array = l.get("position", [0.0, 0.05, -0.20])
		var p := Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
		total_m += 0.14
		total_vol += 0.08
		cog_num += p * 0.14
		cob_num += p * 0.08

	if has_gripper:
		var gp := Vector3(0.0, -sy * 0.30, -sz * 0.45)
		total_m += 0.36
		total_vol += 0.18
		cog_num += gp * 0.36
		cob_num += gp * 0.18

	# Balance slight +0.22 kgf positive buoyancy
	var target_vol: float = (total_m + 0.22) / (water_density * 0.001)
	if total_vol < target_vol:
		var extra_foam: float = target_vol - total_vol
		total_vol += extra_foam
		cob_num += Vector3(0.0, sy * 0.36, 0.0) * extra_foam

	return {
		"dry_mass_kg": snappedf(total_m, 0.05),
		"displaced_volume_liters": snappedf(total_vol, 0.05),
		"cog_offset": cog_num / maxf(0.1, total_m),
		"cob_offset": cob_num / maxf(0.1, total_vol),
		"sanity_ok": bom_warning.is_empty(),
		"warning": bom_warning,
	}


func add_default_camera_and_lights(hull_size: Vector3) -> void:
	var hx: float = max(0.10, hull_size.x * 0.5)
	var hy: float = max(0.08, hull_size.y * 0.5)
	var hz: float = max(0.14, hull_size.z * 0.5)
	cameras = [
		{
			"name": "Ana FPV Kamera",
			"position": [0.0, hy * 0.15, -hz * 0.92],
			"tilt_deg": -5.0,
			"fov": 92.0,
		}
	]
	lights = [
		{
			"name": "Sol Fener",
			"position": [-hx * 0.72, hy * 0.25, -hz * 0.88],
			"rotation_deg": [-6.0, 8.0, 0.0],
			"lumens": 1800.0,
			"range": 24.0,
			"angle_deg": 46.0,
			"enabled": true,
		},
		{
			"name": "Sağ Fener",
			"position": [hx * 0.72, hy * 0.25, -hz * 0.88],
			"rotation_deg": [-6.0, -8.0, 0.0],
			"lumens": 1800.0,
			"range": 24.0,
			"angle_deg": 46.0,
			"enabled": true,
		}
	]


func apply_preset_vectored_6dof(hull_size: Vector3, motor_preset: String = "T200") -> void:
	hull_size_hint = hull_size
	var x_off: float = max(0.12, hull_size.x * 0.44)
	var z_off: float = max(0.14, hull_size.z * 0.36)
	var y_v: float = max(0.05, hull_size.y * 0.28)
	var x_v: float = max(0.09, hull_size.x * 0.28)
	thrusters = [
		make_thruster_from_preset("M1 Ön-Sağ Vektör", Vector3(x_off, 0.018, -z_off), Vector3(0.0, 45.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M2 Ön-Sol Vektör", Vector3(-x_off, 0.018, -z_off), Vector3(0.0, -45.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M3 Arka-Sağ Vektör", Vector3(x_off, 0.018, z_off), Vector3(0.0, -45.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M4 Arka-Sol Vektör", Vector3(-x_off, 0.018, z_off), Vector3(0.0, 45.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M5 Sağ Dikey", Vector3(x_v, y_v, 0.0), Vector3(90.0, 0.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M6 Sol Dikey", Vector3(-x_v, y_v, 0.0), Vector3(90.0, 0.0, 0.0), motor_preset, -1),
	]


func apply_preset_heavy_8dof(hull_size: Vector3, motor_preset: String = "T200") -> void:
	hull_size_hint = hull_size
	var x_off: float = max(0.12, hull_size.x * 0.44)
	var z_off: float = max(0.14, hull_size.z * 0.36)
	var x_v: float = max(0.10, hull_size.x * 0.30)
	var z_v: float = max(0.12, hull_size.z * 0.28)
	var y_v: float = max(0.05, hull_size.y * 0.28)
	thrusters = [
		make_thruster_from_preset("M1 Ön-Sağ Vektör", Vector3(x_off, 0.005, -z_off), Vector3(0.0, 45.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M2 Ön-Sol Vektör", Vector3(-x_off, 0.005, -z_off), Vector3(0.0, -45.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M3 Arka-Sağ Vektör", Vector3(x_off, 0.005, z_off), Vector3(0.0, -45.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M4 Arka-Sol Vektör", Vector3(-x_off, 0.005, z_off), Vector3(0.0, 45.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M5 Ön-Sağ Dikey", Vector3(x_v, y_v, -z_v), Vector3(90.0, 0.0, 0.0), motor_preset, 1),
		make_thruster_from_preset("M6 Ön-Sol Dikey", Vector3(-x_v, y_v, -z_v), Vector3(90.0, 0.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M7 Arka-Sağ Dikey", Vector3(x_v, y_v, z_v), Vector3(90.0, 0.0, 0.0), motor_preset, -1),
		make_thruster_from_preset("M8 Arka-Sol Dikey", Vector3(-x_v, y_v, z_v), Vector3(90.0, 0.0, 0.0), motor_preset, 1),
	]


func apply_preset_observation_4motor(hull_size: Vector3) -> void:
	hull_size_hint = hull_size
	var x_off: float = max(0.10, hull_size.x * 0.46)
	var z_rear: float = max(0.10, hull_size.z * 0.34)
	var y_v: float = max(0.04, hull_size.y * 0.28)
	thrusters = [
		make_thruster_from_preset("M1 Sağ İleri", Vector3(x_off, 0.024, z_rear), Vector3(0.0, 0.0, 0.0), "M100", 1),
		make_thruster_from_preset("M2 Sol İleri", Vector3(-x_off, 0.024, z_rear), Vector3(0.0, 0.0, 0.0), "M100", -1),
		make_thruster_from_preset("M3 Sağ Dikey", Vector3(x_off * 0.78, y_v, 0.0), Vector3(90.0, 0.0, 0.0), "M100", 1),
		make_thruster_from_preset("M4 Sol Dikey", Vector3(-x_off * 0.78, y_v, 0.0), Vector3(90.0, 0.0, 0.0), "M100", -1),
	]


func analyze_hydrostatics() -> Dictionary:
	var displaced_mass_kg: float = water_density * (displaced_volume_liters * 0.001)
	var weight_n: float = dry_mass_kg * GRAVITY
	var buoyancy_n: float = displaced_mass_kg * GRAVITY
	var net_buoyancy_n: float = buoyancy_n - weight_n
	var net_buoyancy_kgf: float = net_buoyancy_n / GRAVITY

	var bg: Vector3 = cob_offset - cog_offset
	var bg_y: float = bg.y
	var is_stable: bool = bg_y > 0.002

	var denom: float = max(0.001, absf(bg_y))
	var static_pitch_deg: float = rad_to_deg(atan2(-bg.z, denom))
	var static_roll_deg: float = rad_to_deg(atan2(bg.x, denom))
	if bg_y <= 0.0:
		static_pitch_deg = 180.0 - static_pitch_deg if static_pitch_deg >= 0.0 else -180.0 - static_pitch_deg

	# Metacentric righting stiffness K_phi = B * BG_y (N·m/rad)
	var righting_stiffness_nm_rad: float = buoyancy_n * bg_y
	# Neutral buoyancy depth due to foam compression
	var depth_loss_kgf_at_30m: float = (buoyancy_n * foam_compressibility * 30.0) / GRAVITY

	var warnings: PackedStringArray = []
	var severity: String = "OK"

	if not is_stable:
		severity = "CRIT"
		warnings.append("KRİTİK: Yüzdürme merkezi (CoB), ağırlık merkezinin (CoG) altında! Araç suda alabora olur.")
	elif bg_y < 0.025:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Düşük doğrultma momenti (BG=%.1f cm). Dalga/itki altında yalpalama artabilir." % (bg_y * 100.0))

	if net_buoyancy_kgf < -0.5:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Araç ağır (%.2f kgf negatif yüzdürme). Güç kesilirse dibe çöker; sentetik köpük ekleyin." % net_buoyancy_kgf)
	elif net_buoyancy_kgf > 1.2:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Aşırı pozitif yüzdürme (+%.2f kgf). Dalışta dikey motorlar sürekli akım çeker; kurşun balast ekleyin." % net_buoyancy_kgf)

	if absf(static_pitch_deg) > 6.0 and is_stable:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Statik yunuslama eğimi (Pitch) yüksek: %.1f°. CoG/CoB Z eksenini hizalayın." % static_pitch_deg)

	if absf(static_roll_deg) > 5.0 and is_stable:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Statik yalpa eğimi (Roll) yüksek: %.1f°. CoG/CoB X eksenini ortalayın." % static_roll_deg)

	# CW / CCW propeller reaction torque check
	var spin_sum: int = 0
	for t in thrusters:
		if not bool(t.get("failed", false)):
			spin_sum += int(t.get("spin_dir", 1))
	if thrusters.size() >= 2 and abs(spin_sum) >= 2:
		if severity == "OK":
			severity = "WARN"
		warnings.append("Pervane dönüş yönleri dengesiz (CW/CCW farkı=%d). Karşı-tork savrulması oluşabilir." % spin_sum)

	if thrusters.size() == 0:
		severity = "CRIT"
		warnings.append("Hiç itici motor tanımlı değil!")

	if warnings.is_empty():
		warnings.append("Mükemmel hidrostatik denge: Hafif pozitif yüzdürme, güçlü doğrultma kolu ve dengeli pervane torku.")

	return {
		"displaced_mass_kg": displaced_mass_kg,
		"weight_n": weight_n,
		"buoyancy_n": buoyancy_n,
		"net_buoyancy_n": net_buoyancy_n,
		"net_buoyancy_kgf": net_buoyancy_kgf,
		"bg_vector": bg,
		"bg_y_m": bg_y,
		"righting_stiffness": righting_stiffness_nm_rad,
		"depth_loss_30m_kgf": depth_loss_kgf_at_30m,
		"is_stable": is_stable,
		"static_pitch_deg": static_pitch_deg,
		"static_roll_deg": static_roll_deg,
		"severity": severity,
		"warnings": warnings,
	}


func to_dict() -> Dictionary:
	# Strip non-JSON-serializable AABB values from thruster_clusters if present
	var clean_clusters: Array[Dictionary] = []
	for cl in thruster_clusters:
		var cpy: Dictionary = {}
		for k in cl.keys():
			if not (cl[k] is AABB):
				cpy[k] = cl[k]
		clean_clusters.append(cpy)

	var clean_enclosures: Array[Dictionary] = []
	for enc in cad_enclosures:
		var ecpy: Dictionary = {}
		for ek in enc.keys():
			if not (enc[ek] is AABB):
				ecpy[ek] = enc[ek]
		clean_enclosures.append(ecpy)

	return {
		"format": "rovlab_v3",
		"motor_catalog": 2,
		"design_name": design_name,
		"variant_id": variant_id,
		"akin_quad": akin_quad,
		"chassis_type": chassis_type,
		"cad_file_path": cad_file_path,
		"custom_design_path": custom_design_path,
		"saved_timestamp": saved_timestamp,
		"unit_scale": unit_scale,
		"detected_unit_scale": detected_unit_scale,
		"z_up_to_y_up": z_up_to_y_up,
		"auto_center": auto_center,
		"cad_orientation": {
			"bow_axis": cad_bow_axis,
			"up_axis": cad_up_axis,
		},
		"cad_optimization": cad_optimization.duplicate(true),
		"cad_enclosures": clean_enclosures,
		"thruster_clusters": clean_clusters,
		"ardusub_software": ardusub_software.duplicate(true),
		"hull_color": [hull_color.r, hull_color.g, hull_color.b, hull_color.a],
		"accent_color": [accent_color.r, accent_color.g, accent_color.b, accent_color.a],
		"hull_size_hint": [hull_size_hint.x, hull_size_hint.y, hull_size_hint.z],
		"dry_mass_kg": dry_mass_kg,
		"displaced_volume_liters": displaced_volume_liters,
		"water_density": water_density,
		"cog_offset": [cog_offset.x, cog_offset.y, cog_offset.z],
		"cob_offset": [cob_offset.x, cob_offset.y, cob_offset.z],
		"cod_offset": [cod_offset.x, cod_offset.y, cod_offset.z],
		"inertia_override": [inertia_override.x, inertia_override.y, inertia_override.z],
		"crush_depth_m": crush_depth_m,
		"foam_compressibility": foam_compressibility,
		"drag_linear": [drag_linear.x, drag_linear.y, drag_linear.z],
		"drag_quad": [drag_quad.x, drag_quad.y, drag_quad.z],
		"drag_angular": [drag_angular.x, drag_angular.y, drag_angular.z],
		"added_mass_ratio": added_mass_ratio,
		"added_mass_linear": [added_mass_linear.x, added_mass_linear.y, added_mass_linear.z],
		"added_mass_angular": [added_mass_angular.x, added_mass_angular.y, added_mass_angular.z],
		"lift_coeff": lift_coeff,
		"has_gripper": has_gripper,
		"has_sonar": has_sonar,
		"has_dvl": has_dvl,
		"use_modular_hydrostatics": use_modular_hydrostatics,
		"manual_hydrostatic_override": manual_hydrostatic_override,
		"auto_balance_on_equip": auto_balance_on_equip,
		"tether_type": tether_type,
		"enclosure": enclosure.duplicate(true),
		"foam_blocks": foam_blocks.duplicate(true),
		"ballast_weights": ballast_weights.duplicate(true),
		"accessories": accessories.duplicate(true),
		"battery": battery.duplicate(true),
		"cad_base_mass_kg": cad_base_mass_kg,
		"cad_base_volume_l": cad_base_volume_l,
		"cad_base_cog": [cad_base_cog.x, cad_base_cog.y, cad_base_cog.z],
		"cad_base_cob": [cad_base_cob.x, cad_base_cob.y, cad_base_cob.z],
		"battery_capacity_ah": battery_capacity_ah,
		"battery_voltage_nominal": battery_voltage_nominal,
		"tether_enabled": tether_enabled,
		"custom_tether_length_m": custom_tether_length_m,
		"pid_gains": pid_gains.duplicate(true),
		"thrusters": thrusters.duplicate(true),
		"cameras": cameras.duplicate(true),
		"lights": lights.duplicate(true),
	}


static func _arr_to_vec3(v: Variant, fallback: Vector3) -> Vector3:
	if v is Array:
		var a: Array = v
		if a.size() >= 3:
			return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _arr_to_col(v: Variant, fallback: Color) -> Color:
	if v is Array:
		var ca: Array = v
		if ca.size() >= 3:
			var alpha: float = float(ca[3]) if ca.size() >= 4 else 1.0
			return Color(float(ca[0]), float(ca[1]), float(ca[2]), alpha)
	return fallback


# Only recognize complete legacy factory layouts. Never replace a user-positioned
# motor, custom thrust value or CAD design with a different hardware family.
func _upgrade_stock_motors() -> void:
	var platform := platform_id()
	if not cad_file_path.is_empty() or manual_hydrostatic_override or akin_quad:
		return
	if platform not in ["bluerov2_std","bluerov2_heavy","torpedo_hybrid","goliath_catamaran"]:
		return
	var stock := create_by_variant(platform)
	if stock.thrusters.size() != thrusters.size():
		return
	var old_model := "T500" if platform == "goliath_catamaran" else "T200"
	for i in thrusters.size():
		var t := thrusters[i]
		var ref := stock.thrusters[i]
		if t.get("model") != old_model or t.get("name") != ref["name"]:
			return
		if not get_thruster_pos_local(t).is_equal_approx(get_thruster_pos_local(ref)) or not get_thruster_force_dir_local(t).is_equal_approx(get_thruster_force_dir_local(ref)):
			return
		var expected := [16.1,12.2,48.0] if old_model == "T500" else [5.25,4.10,24.0]
		if platform == "torpedo_hybrid" and i>=2:
			expected = [3.7,3.2,16.0] if i<4 else [4.2,3.6,18.0]
		if not _matches_motor_rating(t, expected):
			return
	for i in thrusters.size():
		_apply_motor_rating(thrusters[i], stock.thrusters[i]["model"])
	if design_name.ends_with("x "+old_model+")"):
		design_name = stock.design_name
	if old_model != "T500":
		return
	battery["current_limit_a"] = stock.battery["current_limit_a"]
	var original := [800,1000,850,800,1000,850]
	if ballast_weights.size() != original.size():
		return
	for i in original.size():
		var w := ballast_weights[i]
		var ref := stock.ballast_weights[i]
		if w.get("id") != ref["id"] or not is_equal_approx(float(w.get("mass_kg",0.0))*1000.0, original[i]):
			return
		if not _arr_to_vec3(w.get("position"),Vector3.ZERO).is_equal_approx(_arr_to_vec3(ref["position"],Vector3.ZERO)):
			return
	for i in original.size():
		ballast_weights[i]["mass_kg"] = stock.ballast_weights[i]["mass_kg"]
		ballast_weights[i]["label"] = stock.ballast_weights[i]["label"]


static func _matches_motor_rating(t: Dictionary, rating: Array) -> bool:
	return (is_equal_approx(float(t.get("max_thrust_fwd_kgf",0)),rating[0])
		and is_equal_approx(float(t.get("max_thrust_rev_kgf",0)),rating[1])
		and is_equal_approx(float(t.get("max_current_a",0)),rating[2]))


static func _apply_motor_rating(t: Dictionary, model: String) -> void:
	var spec: Dictionary = THRUSTER_LIBRARY[model]
	t["model"] = model
	t["max_thrust_fwd_kgf"] = spec["fwd_kgf"]
	t["max_thrust_rev_kgf"] = spec["rev_kgf"]
	t["max_current_a"] = spec["max_a"]
	t["exit_vel_mps"] = spec["exit_vel"]


static func from_dict(d: Dictionary) -> ROVConfig:
	var cfg := ROVConfig.new()
	cfg.design_name = str(d.get("design_name", cfg.design_name))
	cfg.variant_id = str(d.get("variant_id", "bluerov2_std"))
	cfg.akin_quad = cfg.variant_id == "akin6" and bool(d.get("akin_quad", false))
	cfg.chassis_type = str(d.get("chassis_type", "heavy_work" if cfg.variant_id == "bluerov2_heavy" else "open_frame"))
	cfg.cad_file_path = str(d.get("cad_file_path", ""))
	cfg.custom_design_path = str(d.get("custom_design_path", ""))
	cfg.saved_timestamp = int(d.get("saved_timestamp", 0))
	cfg.unit_scale = float(d.get("unit_scale", -1.0))
	cfg.detected_unit_scale = float(d.get("detected_unit_scale", 1.0))
	cfg.z_up_to_y_up = bool(d.get("z_up_to_y_up", false))
	cfg.auto_center = bool(d.get("auto_center", true))

	var orient_v: Variant = d.get("cad_orientation", null)
	if orient_v is Dictionary:
		var od: Dictionary = orient_v
		cfg.cad_bow_axis = str(od.get("bow_axis", "-Z"))
		cfg.cad_up_axis = str(od.get("up_axis", "+Y"))

	var opt_v: Variant = d.get("cad_optimization", null)
	if opt_v is Dictionary:
		var opt_d := opt_v as Dictionary
		cfg.cad_optimization.merge(opt_d.duplicate(true), true)
		# Preserve legacy v3 .rov.json visual mode when older files lack explicit v4 GLB-swap keys
		if not opt_d.is_empty():
			if not opt_d.has("replace_thrusters_with_glb"):
				cfg.cad_optimization["replace_thrusters_with_glb"] = false
			if not opt_d.has("replace_enclosure_with_glb"):
				cfg.cad_optimization["replace_enclosure_with_glb"] = false

	cfg.cad_enclosures.clear()
	var ce_v: Variant = d.get("cad_enclosures", [])
	if ce_v is Array:
		for item in ce_v:
			if item is Dictionary:
				cfg.cad_enclosures.append((item as Dictionary).duplicate(true))

	cfg.thruster_clusters.clear()
	var cl_v: Variant = d.get("thruster_clusters", [])
	if cl_v is Array:
		for item in cl_v:
			if item is Dictionary:
				cfg.thruster_clusters.append((item as Dictionary).duplicate(true))

	var sw_v: Variant = d.get("ardusub_software", null)
	if sw_v is Dictionary:
		cfg.ardusub_software.merge((sw_v as Dictionary).duplicate(true), true)

	cfg.hull_color = _arr_to_col(d.get("hull_color", null), cfg.hull_color)
	cfg.accent_color = _arr_to_col(d.get("accent_color", null), cfg.accent_color)
	cfg.hull_size_hint = _arr_to_vec3(d.get("hull_size_hint", null), cfg.hull_size_hint)
	cfg.dry_mass_kg = max(0.5, float(d.get("dry_mass_kg", cfg.dry_mass_kg)))
	cfg.displaced_volume_liters = max(0.2, float(d.get("displaced_volume_liters", cfg.displaced_volume_liters)))
	cfg.water_density = max(500.0, float(d.get("water_density", cfg.water_density)))
	cfg.cog_offset = _arr_to_vec3(d.get("cog_offset", null), cfg.cog_offset)
	cfg.cob_offset = _arr_to_vec3(d.get("cob_offset", null), cfg.cob_offset)
	cfg.cod_offset = _arr_to_vec3(d.get("cod_offset", null), cfg.cod_offset)
	cfg.inertia_override = _arr_to_vec3(d.get("inertia_override", null), Vector3.ZERO)
	cfg.crush_depth_m = max(15.0, float(d.get("crush_depth_m", cfg.crush_depth_m)))
	cfg.foam_compressibility = clampf(float(d.get("foam_compressibility", cfg.foam_compressibility)), 0.0, 0.005)

	cfg.drag_linear = _arr_to_vec3(d.get("drag_linear", null), cfg.drag_linear)
	cfg.drag_quad = _arr_to_vec3(d.get("drag_quad", null), cfg.drag_quad)
	cfg.drag_angular = _arr_to_vec3(d.get("drag_angular", null), cfg.drag_angular)
	cfg.added_mass_ratio = clampf(float(d.get("added_mass_ratio", cfg.added_mass_ratio)), 0.0, 2.0)
	cfg.added_mass_linear = _arr_to_vec3(d.get("added_mass_linear", null), cfg.added_mass_linear)
	cfg.added_mass_angular = _arr_to_vec3(d.get("added_mass_angular", null), cfg.added_mass_angular)
	cfg.lift_coeff = clampf(float(d.get("lift_coeff", cfg.lift_coeff)), 0.0, 120.0)
	cfg.has_gripper = bool(d.get("has_gripper", false))
	cfg.has_sonar = bool(d.get("has_sonar", false))
	cfg.has_dvl = bool(d.get("has_dvl", false))
	var has_mod_key: bool = d.has("foam_blocks") or d.has("enclosure")
	cfg.use_modular_hydrostatics = bool(d.get("use_modular_hydrostatics", has_mod_key))
	cfg.manual_hydrostatic_override = bool(d.get("manual_hydrostatic_override", false))
	cfg.auto_balance_on_equip = bool(d.get("auto_balance_on_equip", false))
	cfg.tether_type = str(d.get("tether_type", "neutral"))

	var encl_v: Variant = d.get("enclosure", null)
	if encl_v is Dictionary and not (encl_v as Dictionary).is_empty():
		cfg.enclosure = (encl_v as Dictionary).duplicate(true)
	else:
		cfg.enclosure = HydrostaticAssemblySolver.build_default_enclosure(cfg.variant_id)

	cfg.foam_blocks.clear()
	var fb_v: Variant = d.get("foam_blocks", null)
	if fb_v is Array:
		for item in fb_v:
			if item is Dictionary:
				cfg.foam_blocks.append((item as Dictionary).duplicate(true))
	elif has_mod_key:
		cfg.foam_blocks = HydrostaticAssemblySolver.build_default_foam_blocks(cfg.variant_id, cfg.hull_size_hint)

	cfg.ballast_weights.clear()
	var bw_v: Variant = d.get("ballast_weights", null)
	if bw_v is Array:
		for item in bw_v:
			if item is Dictionary:
				cfg.ballast_weights.append((item as Dictionary).duplicate(true))
	elif has_mod_key:
		cfg.ballast_weights = HydrostaticAssemblySolver.build_default_ballast_weights(cfg.variant_id, cfg.hull_size_hint)

	var acc_v: Variant = d.get("accessories", null)
	if acc_v is Dictionary and not (acc_v as Dictionary).is_empty():
		var ad := (acc_v as Dictionary).duplicate(true)
		cfg.accessories.merge(ad.duplicate(true), true)
		if not ad.has("front_tool"):
			cfg.accessories["front_tool"] = str(ad.get("gripper_type", "none"))
		else:
			var ft_raw: String = str(ad.get("front_tool", "none"))
			if ft_raw == "none":
				cfg.accessories["gripper_type"] = "none"
				cfg.has_gripper = false
			elif not ad.has("gripper_type"):
				cfg.accessories["gripper_type"] = "heavy_arm_5dof" if ft_raw == "heavy_arm_5dof" else "newton"
	else:
		var gt_m: String = "newton" if cfg.has_gripper else "none"
		cfg.accessories["gripper_type"] = gt_m
		cfg.accessories["front_tool"] = gt_m
		cfg.accessories["has_sonar"] = cfg.has_sonar
		cfg.accessories["has_dvl"] = cfg.has_dvl
		cfg.accessories["has_altimeter"] = not has_mod_key
		cfg.accessories["has_lasers"] = not has_mod_key
	cfg.sync_legacy_accessory_flags()

	var bat_v: Variant = d.get("battery", null)
	if bat_v is Dictionary and not (bat_v as Dictionary).is_empty():
		cfg.battery.merge((bat_v as Dictionary).duplicate(true), true)
	else:
		cfg.battery = HydrostaticAssemblySolver.build_default_battery(cfg.variant_id)

	cfg.cad_base_mass_kg = float(d.get("cad_base_mass_kg", -1.0))
	cfg.cad_base_volume_l = float(d.get("cad_base_volume_l", -1.0))
	cfg.cad_base_cog = _arr_to_vec3(d.get("cad_base_cog", null), cfg.cog_offset)
	cfg.cad_base_cob = _arr_to_vec3(d.get("cad_base_cob", null), cfg.cob_offset)

	cfg.battery_capacity_ah = max(1.0, float(d.get("battery_capacity_ah", cfg.battery_capacity_ah)))
	cfg.battery_voltage_nominal = max(6.0, float(d.get("battery_voltage_nominal", cfg.battery_voltage_nominal)))
	cfg.tether_enabled = bool(d.get("tether_enabled", true))
	cfg.custom_tether_length_m = maxf(0.0, float(d.get("custom_tether_length_m", 0.0)))

	var pid_raw: Variant = d.get("pid_gains", null)
	if pid_raw is Dictionary:
		cfg.pid_gains.merge(pid_raw as Dictionary, true)

	cfg.thrusters.clear()
	var th_raw: Variant = d.get("thrusters", [])
	if th_raw is Array:
		for item in th_raw:
			if item is Dictionary:
				cfg.thrusters.append((item as Dictionary).duplicate(true))

	if int(d.get("motor_catalog", 1)) < 2:
		cfg._upgrade_stock_motors()
		for t in cfg.thrusters:
			if t.get("model") == "MITRAS" and _matches_motor_rating(t,[6.2,4.8,28.0]):
				_apply_motor_rating(t, "MITRAS")
			elif t.get("model") == "UTRAS" and _matches_motor_rating(t,[5.6,4.4,26.0]):
				_apply_motor_rating(t, "UTRAS")
		if cfg.akin_quad and is_equal_approx(float(cfg.battery.get("current_limit_a",0)),150.0):
			cfg.battery["current_limit_a"] = 200.0
			cfg.battery["internal_resistance_ohm"] = 0.008

	cfg.cameras.clear()
	var cam_raw: Variant = d.get("cameras", [])
	if cam_raw is Array:
		for item in cam_raw:
			if item is Dictionary:
				cfg.cameras.append((item as Dictionary).duplicate(true))

	cfg.lights.clear()
	var lgt_raw: Variant = d.get("lights", [])
	if lgt_raw is Array:
		for item in lgt_raw:
			if item is Dictionary:
				cfg.lights.append((item as Dictionary).duplicate(true))

	if cfg.cameras.is_empty() and cfg.lights.is_empty():
		cfg.add_default_camera_and_lights(cfg.hull_size_hint)

	if not cfg.manual_hydrostatic_override and cfg.use_modular_hydrostatics:
		cfg.sync_assembly_hydrostatics()

	return cfg


func save_to_file(path: String) -> Error:
	var dir_path: String = path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t"))
	f.close()
	return OK


static func load_from_file(path: String) -> ROVConfig:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return ROVConfig.from_dict(parsed as Dictionary)
	return null


static func sanitize_design_slug(raw_name: String) -> String:
	var s: String = raw_name.strip_edges().to_lower()
	var tr_map := {
		"ç": "c", "ğ": "g", "ı": "i", "İ": "i", "ö": "o", "ş": "s", "ü": "u",
		"Ç": "c", "Ğ": "g", "Ö": "o", "Ş": "s", "Ü": "u",
	}
	for k in tr_map.keys():
		s = s.replace(k, str(tr_map[k]))
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		var code: int = ch.unicode_at(0)
		if (code >= 97 and code <= 122) or (code >= 48 and code <= 57):
			out += ch
		elif ch == " " or ch == "-" or ch == "_" or ch == ".":
			if not out.ends_with("_") and not out.is_empty():
				out += "_"
	out = out.trim_suffix("_")
	if out.is_empty():
		out = "custom_rov"
	return out.left(48)


static func save_custom_vehicle_to_library(cfg: ROVConfig) -> String:
	## Persists a custom/CAD vehicle permanently into user://designs/<slug>.rov.json
	## so it remains selectable alongside built-in ROVs across sessions.
	if cfg == null:
		return ""
	var target_path: String = cfg.custom_design_path
	if target_path.is_empty() or not target_path.begins_with("user://designs/"):
		var slug: String = sanitize_design_slug(cfg.design_name)
		target_path = "user://designs/%s.rov.json" % slug
	cfg.custom_design_path = target_path
	cfg.saved_timestamp = int(Time.get_unix_time_from_system())
	var err: Error = cfg.save_to_file(target_path)
	return target_path if err == OK else ""


static func delete_garage_design(path: String) -> bool:
	if path.is_empty() or not path.begins_with("user://designs/"):
		return false
	var abs_p: String = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_p):
		return false
	return DirAccess.remove_absolute(abs_p) == OK


static func discover_garage_designs() -> Array[Dictionary]:
	## Scans user://designs/ and res://designs/ for saved .rov.json custom vehicles ("Araç Garajım").
	## Sorted newest-first so the most recently added custom vehicle appears at the top!
	var out: Array[Dictionary] = []
	var seen_paths: Dictionary = {}
	for root_dir in ["user://designs", "res://designs"]:
		var abs_dir: String = ProjectSettings.globalize_path(root_dir)
		if not DirAccess.dir_exists_absolute(abs_dir):
			continue
		var da := DirAccess.open(root_dir)
		if da == null:
			continue
		da.list_dir_begin()
		var fname: String = da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir() and fname.to_lower().ends_with(".rov.json"):
				var full_p: String = root_dir.path_join(fname)
				var abs_p: String = ProjectSettings.globalize_path(full_p)
				if not seen_paths.has(abs_p):
					seen_paths[abs_p] = true
					var cfg: ROVConfig = load_from_file(full_p)
					if cfg != null:
						cfg.custom_design_path = full_p
						var has_sw: bool = not (cfg.ardusub_software.get("motor_matrix_nx6", []) as Array).is_empty()
						var ts_val: int = cfg.saved_timestamp if cfg.saved_timestamp > 0 else int(FileAccess.get_modified_time(abs_p))
						out.append({
							"path": full_p,
							"design_name": cfg.design_name,
							"thruster_count": cfg.thrusters.size(),
							"dry_mass_kg": cfg.dry_mass_kg,
							"has_cad": not cfg.cad_file_path.is_empty(),
							"cad_file_path": cfg.cad_file_path,
							"has_ardusub": has_sw,
							"mixer_mode": str(cfg.ardusub_software.get("mixer_mode", "auto_rpi")),
							"saved_timestamp": ts_val,
							"deletable": full_p.begins_with("user://designs/"),
							"config": cfg,
						})
			fname = da.get_next()
		da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("saved_timestamp", 0)) > int(b.get("saved_timestamp", 0))
	)
	return out
