class_name OpenOceanLandmarks
extends Node3D

## Hand-Crafted Maritime World, Landmarks, Living Ships, Sunken Wreck & Buoy Slalom Track:
##   1) Ana Liman & Marina (West Quay, East Marina Pier, South Quay, Gantry Crane,
##      Warehouse/Control Tower, Containers, 8 Night-Aware Harbor Lamps, Red/Green Entrance Beacons,
##      3 Moored Bobbing Boats & Submerged Pier Valve Shelf)
##   2) 3 Sculpted Islands (Fener Adası +22 m w/ Rotating Lighthouse Beam, Kuzey Kayalık +15 m,
##      Batı Tepe +28 m) + 2 Distant Sea-Stacks (+16.5 m, +19 m)
##   3) MV Anatolia (34 m Anchored Freighter w/ Underwater Clearance) & Animated Coastal Patrol Boat
##   4) SS Marmara Batığı (22 m Sunken Wreck w/ True Open Drivable Cargo Hold Interior)
##   5) Dubalı Yarış & Slalom Pisti (8 Wave-Bobbing Gate Pairs, ~409 m Loop, Live Lap Timing)

const PBRMat := preload("res://scripts/visuals/pbr_materials.gd")
const ProcMesh := preload("res://scripts/visuals/procedural_meshes.gd")
const OceanStreamer := preload("res://scripts/world/open_ocean_streamer.gd")
const OOAssets := preload("res://scripts/world/open_ocean_asset_loader.gd")

signal slalom_gate_passed(gate_idx: int, total_gates: int, lap_time_s: float, lap_completed: bool, best_lap_s: float)
signal slalom_buoy_grazed(gate_idx: int, penalty_s: float)
signal slalom_split_recorded(gate_idx: int, total_gates: int, split_time_s: float, delta_s: float, vessel_id: String, vessel_best_s: float)

const SLALOM_GATE_WIDTH_M: float = 7.2
const SLALOM_BUOY_GRAZE_RADIUS_M: float = 1.25
const SLALOM_BUOY_GRAZE_PENALTY_S: float = 1.5
const SLALOM_BUOY_GRAZE_COOLDOWN_S: float = 2.5
const HARBOR_SERVICE_ZONE_GLOBAL := Vector3(-9.0, 0.0, -5.0)
const HARBOR_SERVICE_RADIUS_M: float = 14.0
const FREIGHTER_POS_XZ := Vector2(115.0, -155.0)
const FREIGHTER_YAW_DEG: float = 35.0
const WRECK_POS_XZ := Vector2(-42.0, -195.0)
const WRECK_YAW_DEG: float = 22.0
const WRECK_ROLL_DEG: float = 8.0

const ISLAND_DEFS: Array[Dictionary] = [
	{
		"id": "island_main",
		"label": "Fener Adası",
		"center": Vector2(-135.0, -145.0),
		"radius": 52.0,
		"peak": 22.0,
		"pines": 36,
		"boulders": 18,
		"is_stack": false,
		"seed": 1103,
	},
	{
		"id": "island_north",
		"label": "Kuzey Kayalık Adası",
		"center": Vector2(165.0, -240.0),
		"radius": 34.0,
		"peak": 15.0,
		"pines": 18,
		"boulders": 14,
		"is_stack": false,
		"seed": 2207,
	},
	{
		"id": "island_west",
		"label": "Batı Tepe Adası",
		"center": Vector2(-280.0, 95.0),
		"radius": 66.0,
		"peak": 28.0,
		"pines": 48,
		"boulders": 24,
		"is_stack": false,
		"seed": 3313,
	},
	{
		"id": "stack_east",
		"label": "Doğu Deniz Kayası",
		"center": Vector2(250.0, -60.0),
		"radius": 14.0,
		"peak": 16.5,
		"pines": 0,
		"boulders": 6,
		"is_stack": true,
		"seed": 4421,
	},
	{
		"id": "stack_north",
		"label": "Kuzey Sivri Kayası",
		"center": Vector2(40.0, -340.0),
		"radius": 16.0,
		"peak": 19.0,
		"pines": 0,
		"boulders": 7,
		"is_stack": true,
		"seed": 5527,
	},
]

# Smooth ~409 m coastal slalom loop in clear East-Northeast water
const SLALOM_CENTERS: Array[Vector2] = [
	Vector2(46.0, -36.0),
	Vector2(82.0, -68.0),
	Vector2(122.0, -70.0),
	Vector2(152.0, -28.0),
	Vector2(148.0, 28.0),
	Vector2(114.0, 68.0),
	Vector2(66.0, 72.0),
	Vector2(46.0, 22.0),
]

# Smooth closed Catmull-Rom waypoints around the bay keeping >20 m clear of all islands/harbor/slalom/ship/stacks
const PATROL_WAYPOINTS: Array[Vector2] = [
	Vector2(-25.0, -75.0),
	Vector2(45.0, -108.0),
	Vector2(185.0, -110.0),
	Vector2(226.0, -175.0),
	Vector2(220.0, -286.0),
	Vector2(125.0, -314.0),
	Vector2(-115.0, -268.0),
	Vector2(-220.0, -185.0),
	Vector2(-206.0, -72.0),
	Vector2(-132.0, -52.0),
]

var _world_seed: int = 42026
var _origin_shift: Vector2 = Vector2.ZERO
var _world_root: Node3D = null
var _loaded_blender_assets: Dictionary = {}

var _night_01: float = 0.0
var _fog_01: float = 0.0

# Dynamic animated references
var _harbor_lamp_lights: Array[OmniLight3D] = []
var _harbor_lamp_mats: Array[StandardMaterial3D] = []
var _window_mats: Array[StandardMaterial3D] = []
var _blink_red_mats: Array[StandardMaterial3D] = []
var _blink_green_mats: Array[StandardMaterial3D] = []
var _blink_red_lights: Array[OmniLight3D] = []
var _blink_green_lights: Array[OmniLight3D] = []

var _lighthouse_pivot: Node3D = null
var _lighthouse_spot: SpotLight3D = null
var _lighthouse_beam_mats: Array[ShaderMaterial] = []
var _lighthouse_lens_mat: StandardMaterial3D = null

var _moored_boats: Array[Dictionary] = []
var _freighter_node: Node3D = null
var _freighter_radar_bar: Node3D = null
var _ship_cabin_lights: Array[OmniLight3D] = []
var _wreck_node: Node3D = null
var _wreck_buoy: Node3D = null
var _wreck_shaft_mats: Array[ShaderMaterial] = []
var _wreck_guide_mats: Array[StandardMaterial3D] = []
var _wreck_interior_global: Vector3 = Vector3(-42.0, -17.8, -195.0)
var _harbor_mission_global: Vector3 = Vector3(-11.0, -6.2, 5.0)
var _island_cove_global: Vector3 = Vector3(-90.0, -10.5, -104.0)

# Harbor Service Berth animated markers
var _service_berth_ring: Node3D = null
var _service_berth_ring_mat: StandardMaterial3D = null
var _service_buoy_node: Node3D = null
var _service_beacon_mat: StandardMaterial3D = null
var _service_beacon_light: OmniLight3D = null

# Island shoreline surf foam collars
var _shore_foam_nodes: Array[Node3D] = []
var _shore_foam_mat: StandardMaterial3D = null

var _patrol_node: Node3D = null
var _patrol_beacon_pivot: Node3D = null
var _patrol_wake_mat: StandardMaterial3D = null
var _patrol_u: float = 0.0
var _patrol_pos_global: Vector3 = Vector3(-25.0, 0.0, -75.0)
var _patrol_yaw_rad: float = 0.0
var _patrol_samples: Array[Vector2] = []

# Slalom race track & competition state
var _slalom_gates: Array[Dictionary] = []
var _slalom_active_ring: Node3D = null
var _slalom_chevron_node: Node3D = null
var _slalom_chevron_mat: StandardMaterial3D = null
var _slalom_pylon_flags: Array[Node3D] = []
var _slalom_active_halo_mat: StandardMaterial3D = null
var _slalom_active_strobe_lights: Array[OmniLight3D] = []

var gate_idx: int = 0
var lap_time_s: float = 0.0
var last_lap_s: float = 0.0
var best_lap_s: float = 0.0
var laps_completed: int = 0
var _lap_running: bool = false
var _lap_raw_time_s: float = 0.0
var _slalom_penalty_s: float = 0.0
var _slalom_buoy_grazes: int = 0
var _pre_start_graze_age_s: float = 0.0
var _last_split_delta_s: float = 0.0
var _has_split_delta: bool = false
var _lap_complete_flash_s: float = 0.0
var _last_sim_time: float = 0.0
var _active_vessel_id: String = "kemi_utras"
var _vessel_best_laps: Dictionary = {}
var _vessel_best_splits: Dictionary = {}
var _current_lap_splits: Array[float] = []
var _has_prev_vessel_pos: bool = false
var _prev_vessel_global: Vector3 = Vector3.ZERO
var _gate_cooldown_s: float = 0.0

# Cached procedural meshes/materials unique to landmarks
var _island_mat: StandardMaterial3D = null
var _stack_mat: StandardMaterial3D = null
var _pine_mesh: ArrayMesh = null
var _cypress_mesh: ArrayMesh = null
var _scrub_mesh: ArrayMesh = null
var _pine_mat: StandardMaterial3D = null
var _scrub_mat: StandardMaterial3D = null
var _slalom_chevron_mesh: ArrayMesh = null


static func _wave_h(x: float, z: float, t_sec: float, amp: float) -> float:
	# Mirrors UnderwaterWorld.get_wave_height & water_surface.gdshader without circular preload
	var t: float = t_sec * 1.05
	var w1: float = sin(x * 0.32 + z * 0.14 + t * 1.15) * 0.55
	var w2: float = cos(z * 0.27 - x * 0.18 + t * 0.92) * 0.35
	var w3: float = sin((x - z) * 0.62 + t * 1.65) * 0.16
	return (w1 + w2 + w3) * amp


func setup(seed_val: int) -> void:
	clear_all()
	_world_seed = seed_val if seed_val != 0 else 42026
	_origin_shift = Vector2.ZERO

	_world_root = Node3D.new()
	_world_root.name = "MaritimeWorldRoot"
	add_child(_world_root)

	_ensure_landmark_assets()
	_build_patrol_lane_samples()

	_build_harbor_and_marina()
	_build_islands_and_stacks()
	_build_lighthouse()
	_build_mv_anatolia_freighter()
	_build_patrol_boat()
	_build_ss_marmara_wreck()
	_build_slalom_track()

	set_night_factor(_night_01, _fog_01)


func clear_all() -> void:
	if _world_root != null and is_instance_valid(_world_root):
		if _world_root.get_parent() == self:
			remove_child(_world_root)
		_world_root.queue_free()
	_world_root = null
	_loaded_blender_assets.clear()

	_harbor_lamp_lights.clear()
	_harbor_lamp_mats.clear()
	_window_mats.clear()
	_blink_red_mats.clear()
	_blink_green_mats.clear()
	_blink_red_lights.clear()
	_blink_green_lights.clear()
	_lighthouse_pivot = null
	_lighthouse_spot = null
	_lighthouse_beam_mats.clear()
	_lighthouse_lens_mat = null
	_moored_boats.clear()
	_freighter_node = null
	_freighter_radar_bar = null
	_ship_cabin_lights.clear()
	_wreck_node = null
	_wreck_buoy = null
	_wreck_shaft_mats.clear()
	_wreck_guide_mats.clear()
	_service_berth_ring = null
	_service_berth_ring_mat = null
	_service_buoy_node = null
	_service_beacon_mat = null
	_service_beacon_light = null
	_shore_foam_nodes.clear()
	_patrol_node = null
	_patrol_beacon_pivot = null
	_patrol_wake_mat = null
	_patrol_samples.clear()
	_slalom_gates.clear()
	_slalom_active_ring = null
	_slalom_chevron_node = null
	_slalom_chevron_mat = null
	_slalom_pylon_flags.clear()
	_slalom_active_halo_mat = null
	_slalom_active_strobe_lights.clear()

	gate_idx = 0
	lap_time_s = 0.0
	last_lap_s = 0.0
	best_lap_s = 0.0
	laps_completed = 0
	_lap_running = false
	_lap_raw_time_s = 0.0
	_slalom_penalty_s = 0.0
	_slalom_buoy_grazes = 0
	_pre_start_graze_age_s = 0.0
	_last_split_delta_s = 0.0
	_has_split_delta = false
	_lap_complete_flash_s = 0.0
	_last_sim_time = 0.0
	_vessel_best_laps.clear()
	_vessel_best_splits.clear()
	_current_lap_splits.clear()
	_has_prev_vessel_pos = false
	_gate_cooldown_s = 0.0
	_origin_shift = Vector2.ZERO


func apply_origin_shift(shift_xz: Vector3) -> void:
	var sxz := Vector3(shift_xz.x, 0.0, shift_xz.z)
	if sxz.length_squared() < 1e-8:
		return
	_origin_shift += Vector2(sxz.x, sxz.z)
	if _world_root != null and is_instance_valid(_world_root):
		_world_root.position -= sxz


func set_night_factor(night_01: float, fog_01: float) -> void:
	_night_01 = clampf(night_01, 0.0, 1.0)
	_fog_01 = clampf(fog_01, 0.0, 1.0)
	var glow: float = clampf(maxf(_night_01, _fog_01 * 0.72), 0.0, 1.0)

	var lamp_e: float = lerpf(0.18, 5.2, glow)
	var lamp_em: float = lerpf(0.45, 3.8, glow)
	for l in _harbor_lamp_lights:
		if is_instance_valid(l):
			l.light_energy = lamp_e
			l.visible = (glow > 0.02)
	for m in _harbor_lamp_mats:
		if m != null:
			m.emission_energy_multiplier = lamp_em

	var win_em: float = lerpf(0.18, 2.5, _night_01)
	for wm in _window_mats:
		if wm != null:
			wm.emission_energy_multiplier = win_em

	if _lighthouse_spot != null and is_instance_valid(_lighthouse_spot):
		_lighthouse_spot.light_energy = lerpf(0.8, 18.0, glow)
		_lighthouse_spot.spot_range = lerpf(95.0, 195.0, glow)
	var beam_op: float = lerpf(0.055, 0.25, glow)
	for bm in _lighthouse_beam_mats:
		if bm != null:
			bm.set_shader_parameter("opacity", beam_op)
	if _lighthouse_lens_mat != null:
		_lighthouse_lens_mat.emission_energy_multiplier = lerpf(2.5, 8.5, glow)

	# MV Anatolia warm night bridge cabin glow
	var ship_cab_e: float = lerpf(0.15, 2.8, glow)
	for scl in _ship_cabin_lights:
		if is_instance_valid(scl):
			scl.light_energy = ship_cab_e
			scl.visible = (glow > 0.04)

	# SS Marmara sunlit breach shafts (strong sun shafts by day, subtle moonlight/bioluminescent shaft at night)
	var shaft_op: float = lerpf(0.24, 0.08, _night_01) * lerpf(1.0, 0.72, _fog_01)
	for sm in _wreck_shaft_mats:
		if sm != null:
			sm.set_shader_parameter("opacity", shaft_op)

	# Shore surf collar dims naturally at night so it never glows unnaturally
	if _shore_foam_mat != null:
		var day_albedo: float = lerpf(0.95, 0.42, _night_01)
		_shore_foam_mat.albedo_color = Color(day_albedo, day_albedo * 1.02, minf(1.0, day_albedo * 1.05), lerpf(0.70, 0.44, _night_01))


func step(delta: float, sim_time: float, wave_amp: float, vessel_pos: Vector3) -> void:
	if _world_root == null or not is_instance_valid(_world_root):
		return

	var dt: float = maxf(0.0, delta)
	_last_sim_time = sim_time
	var ox: float = _origin_shift.x
	var oz: float = _origin_shift.y

	# 1) Blink harbor entrance beacons (red port slow double-ish pulse, green starboard offset)
	var red_on: bool = fmod(sim_time, 1.8) < 0.72
	var green_on: bool = fmod(sim_time + 0.9, 1.8) < 0.72
	for rm in _blink_red_mats:
		if rm != null:
			rm.emission_energy_multiplier = 4.6 if red_on else 0.5
	for gm in _blink_green_mats:
		if gm != null:
			gm.emission_energy_multiplier = 4.6 if green_on else 0.5
	for rl in _blink_red_lights:
		if is_instance_valid(rl):
			rl.light_energy = (3.4 if red_on else 0.15) * lerpf(0.45, 1.2, maxf(_night_01, _fog_01))
	for gl in _blink_green_lights:
		if is_instance_valid(gl):
			gl.light_energy = (3.4 if green_on else 0.15) * lerpf(0.45, 1.2, maxf(_night_01, _fog_01))

	# 2) Rotate lighthouse Fresnel beacon & volumetric cones
	if _lighthouse_pivot != null and is_instance_valid(_lighthouse_pivot):
		_lighthouse_pivot.rotation.y = sim_time * 0.65

	# 3) Gently bob & sway the 3 moored marina boats
	for bd in _moored_boats:
		var bn: Node3D = bd.get("node") as Node3D
		if bn == null or not is_instance_valid(bn):
			continue
		var gxz: Vector2 = bd["global_xz"] as Vector2
		var phase: float = float(bd["phase"])
		var base_yaw: float = float(bd["yaw"])
		var wy: float = _wave_h(gxz.x - ox, gxz.y - oz, sim_time, wave_amp)
		bn.position = Vector3(gxz.x, wy + float(bd.get("draft_y", 0.05)), gxz.y)
		bn.rotation = Vector3(
			sin(sim_time * 1.15 + phase) * (0.025 + wave_amp * 0.09),
			base_yaw + sin(sim_time * 0.42 + phase) * 0.03,
			cos(sim_time * 0.96 + phase * 1.3) * (0.035 + wave_amp * 0.11)
		)

	# 4) Subtle anchor heave/roll + rotating radar bar on MV Anatolia
	if _freighter_node != null and is_instance_valid(_freighter_node):
		var fy: float = _wave_h(FREIGHTER_POS_XZ.x - ox, FREIGHTER_POS_XZ.y - oz, sim_time, wave_amp * 0.35)
		_freighter_node.position = Vector3(FREIGHTER_POS_XZ.x, fy, FREIGHTER_POS_XZ.y)
		_freighter_node.rotation = Vector3(
			sin(sim_time * 0.42) * 0.008,
			deg_to_rad(FREIGHTER_YAW_DEG),
			cos(sim_time * 0.36) * 0.015
		)
	if _freighter_radar_bar != null and is_instance_valid(_freighter_radar_bar):
		_freighter_radar_bar.rotation.y = sim_time * 2.2

	# 5) Bob SS Marmara overhead salvage buoy & shimmer interior guide strips
	if _wreck_buoy != null and is_instance_valid(_wreck_buoy):
		var wby: float = _wave_h(WRECK_POS_XZ.x - ox, WRECK_POS_XZ.y - oz, sim_time, wave_amp)
		_wreck_buoy.position = Vector3(WRECK_POS_XZ.x, wby, WRECK_POS_XZ.y)
		_wreck_buoy.rotation = Vector3(sin(sim_time * 1.4) * 0.08, sim_time * 0.25, cos(sim_time * 1.2) * 0.08)
	var guide_pulse: float = 0.78 + 0.22 * sin(sim_time * 2.1)
	for gm_w in _wreck_guide_mats:
		if gm_w != null:
			gm_w.emission_energy_multiplier = 2.0 * guide_pulse

	# 5b) Animate Harbor Service Berth glowing ring, shore-power beacon & mooring buoy
	var srv_pulse: float = 0.65 + 0.35 * sin(sim_time * 3.2)
	if _service_berth_ring != null and is_instance_valid(_service_berth_ring):
		var swy: float = _wave_h(HARBOR_SERVICE_ZONE_GLOBAL.x - ox, HARBOR_SERVICE_ZONE_GLOBAL.z - oz, sim_time, wave_amp * 0.6)
		_service_berth_ring.position = Vector3(HARBOR_SERVICE_ZONE_GLOBAL.x, swy + 0.05, HARBOR_SERVICE_ZONE_GLOBAL.z)
		_service_berth_ring.rotation.y = sim_time * 0.28
	if _service_berth_ring_mat != null:
		_service_berth_ring_mat.albedo_color.a = 0.13 + 0.08 * srv_pulse
		_service_berth_ring_mat.emission_energy_multiplier = 0.42 + 0.42 * srv_pulse
	if _service_buoy_node != null and is_instance_valid(_service_buoy_node):
		var sbx: float = -12.6
		var sbz: float = HARBOR_SERVICE_ZONE_GLOBAL.z
		var sbwy: float = _wave_h(sbx - ox, sbz - oz, sim_time, wave_amp * 0.75)
		_service_buoy_node.position = Vector3(sbx, sbwy, sbz)
		_service_buoy_node.rotation = Vector3(sin(sim_time * 1.5) * 0.07, sim_time * 0.2, cos(sim_time * 1.2) * 0.07)
	if _service_beacon_mat != null:
		_service_beacon_mat.emission_energy_multiplier = 1.8 + 2.4 * srv_pulse
	if _service_beacon_light != null and is_instance_valid(_service_beacon_light):
		_service_beacon_light.light_energy = (1.0 + 1.8 * srv_pulse) * lerpf(0.55, 1.35, maxf(_night_01, _fog_01))

	# 5c) Gentle breathing surf collar motion on island shorelines
	var surf_y: float = 0.04 + sin(sim_time * 1.35) * minf(0.06, wave_amp * 0.18)
	var surf_sc: float = 1.0 + sin(sim_time * 1.15) * 0.008
	for sfn in _shore_foam_nodes:
		if is_instance_valid(sfn):
			sfn.position.y = surf_y
			sfn.scale = Vector3(surf_sc, 1.0, surf_sc)

	# 6) Animate Coastal Patrol Boat along smooth closed loop
	_step_patrol_boat(dt, sim_time, wave_amp, ox, oz)

	# 7) Bob slalom race buoys, highlight active next gate, check grazes & track splits/laps
	_step_slalom_track(dt, sim_time, wave_amp, vessel_pos, ox, oz)


func get_landmark_pos(id: String) -> Vector3:
	var shift := Vector3(_origin_shift.x, 0.0, _origin_shift.y)
	match id:
		"harbor_mission":
			return _harbor_mission_global - shift
		"harbor_service":
			return HARBOR_SERVICE_ZONE_GLOBAL - shift
		"island_cove":
			return _island_cove_global - shift
		"freighter_hull":
			return Vector3(FREIGHTER_POS_XZ.x, -3.8, FREIGHTER_POS_XZ.y) - shift
		"freighter":
			return Vector3(FREIGHTER_POS_XZ.x, 0.0, FREIGHTER_POS_XZ.y) - shift
		"wreck_interior":
			return _wreck_interior_global - shift
		"wreck":
			return Vector3(WRECK_POS_XZ.x, OceanStreamer.sample_seabed_height(WRECK_POS_XZ.x, WRECK_POS_XZ.y, _world_seed), WRECK_POS_XZ.y) - shift
		"slalom_start":
			return Vector3(SLALOM_CENTERS[0].x, 0.0, SLALOM_CENTERS[0].y) - shift
		"lighthouse":
			return Vector3(-135.0, 20.20 if bool(_loaded_blender_assets.get("lighthouse", false)) else 22.0, -145.0) - shift
		"island_main":
			return Vector3(-135.0, 0.0, -145.0) - shift
		"island_north":
			return Vector3(165.0, 0.0, -240.0) - shift
		"island_west":
			return Vector3(-280.0, 0.0, 95.0) - shift
		"patrol":
			return _patrol_pos_global - shift
		_:
			return -shift


func get_loaded_blender_asset_keys() -> PackedStringArray:
	var keys: PackedStringArray = PackedStringArray()
	for k in _loaded_blender_assets.keys():
		if bool(_loaded_blender_assets[k]):
			keys.append(str(k))
	keys.sort()
	return keys


func get_island_height(local_x: float, local_z: float) -> float:
	var gx: float = local_x + _origin_shift.x
	var gz: float = local_z + _origin_shift.y
	var h: float = _eval_all_islands_height_global(gx, gz)
	return h if h > 0.0 else -999.0


func get_radar_landmarks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var shift := Vector3(_origin_shift.x, 0.0, _origin_shift.y)

	out.append({
		"id": "harbor",
		"kind": "harbor",
		"label": "Ana Liman",
		"pos": Vector3(-1.0, 0.0, 4.0) - shift,
		"radius_m": 34.0,
		"yaw_rad": 0.0,
	})

	for idef in ISLAND_DEFS:
		if bool(idef.get("is_stack", false)):
			continue
		var c: Vector2 = idef["center"] as Vector2
		out.append({
			"id": str(idef["id"]),
			"kind": "island",
			"label": str(idef["label"]),
			"pos": Vector3(c.x, 0.0, c.y) - shift,
			"radius_m": float(idef["radius"]),
			"yaw_rad": 0.0,
		})

	out.append({
		"id": "mv_anatolia",
		"kind": "ship",
		"label": "MV Anatolia",
		"pos": Vector3(FREIGHTER_POS_XZ.x, 0.0, FREIGHTER_POS_XZ.y) - shift,
		"radius_m": 17.0,
		"yaw_rad": deg_to_rad(FREIGHTER_YAW_DEG),
	})

	out.append({
		"id": "ss_marmara",
		"kind": "wreck",
		"label": "SS Marmara Batığı",
		"pos": Vector3(WRECK_POS_XZ.x, _wreck_interior_global.y, WRECK_POS_XZ.y) - shift,
		"radius_m": 12.0,
		"yaw_rad": deg_to_rad(WRECK_YAW_DEG),
	})

	out.append({
		"id": "patrol_boat",
		"kind": "patrol",
		"label": "Sahil Devriye",
		"pos": _patrol_pos_global - shift,
		"radius_m": 5.0,
		"yaw_rad": _patrol_yaw_rad,
	})

	for gi in range(_slalom_gates.size()):
		var gd: Dictionary = _slalom_gates[gi]
		var gc: Vector2 = gd["center"] as Vector2
		out.append({
			"id": "slalom_gate_%d" % gi,
			"kind": "slalom_gate",
			"label": "Pist #%d" % (gi + 1),
			"pos": Vector3(gc.x, 0.0, gc.y) - shift,
			"radius_m": SLALOM_GATE_WIDTH_M * 0.5,
			"yaw_rad": float(gd["yaw"]),
			"gate_idx": gi,
			"active": (gi == gate_idx),
		})

	return out


func get_harbor_service_zone_world() -> Vector3:
	return HARBOR_SERVICE_ZONE_GLOBAL - Vector3(_origin_shift.x, 0.0, _origin_shift.y)


func get_harbor_service_radius_m() -> float:
	return HARBOR_SERVICE_RADIUS_M


func is_in_harbor_service_zone(world_pos: Vector3) -> bool:
	var z_world: Vector3 = get_harbor_service_zone_world()
	if world_pos.y < -8.0:
		return false
	var dx: float = world_pos.x - z_world.x
	var dz: float = world_pos.z - z_world.z
	return (dx * dx + dz * dz) <= (HARBOR_SERVICE_RADIUS_M * HARBOR_SERVICE_RADIUS_M)


func set_active_vessel_id(vid: String) -> void:
	var clean_id: String = vid.strip_edges()
	if clean_id.is_empty():
		clean_id = "kemi_utras"
	_active_vessel_id = clean_id
	best_lap_s = get_vessel_best_lap(_active_vessel_id)


func get_vessel_best_lap(vid: String = "") -> float:
	var key: String = _active_vessel_id if vid.strip_edges().is_empty() else vid.strip_edges()
	return float(_vessel_best_laps.get(key, 0.0))


func load_vessel_records(records: Dictionary) -> void:
	if records.is_empty():
		return
	var lap_src: Dictionary = records
	if records.has("best_laps") and records["best_laps"] is Dictionary:
		lap_src = records["best_laps"] as Dictionary
	for k in lap_src.keys():
		var val: Variant = lap_src[k]
		if val is float or val is int:
			var fval: float = float(val)
			if is_finite(fval) and fval > 0.0:
				_vessel_best_laps[str(k)] = fval
	if records.has("best_splits") and records["best_splits"] is Dictionary:
		var sp_src: Dictionary = records["best_splits"] as Dictionary
		for sk in sp_src.keys():
			var sv: Variant = sp_src[sk]
			if sv is Array:
				var arr_f: Array[float] = []
				for item in (sv as Array):
					if item is float or item is int:
						arr_f.append(float(item))
				if not arr_f.is_empty():
					_vessel_best_splits[str(sk)] = arr_f
	best_lap_s = get_vessel_best_lap(_active_vessel_id)


func get_all_vessel_records() -> Dictionary:
	return _vessel_best_laps.duplicate(true)


func update_slalom(delta: float, vessel_pos: Vector3) -> void:
	var dt: float = maxf(0.0, delta)
	_last_sim_time += dt
	_step_slalom_track(dt, _last_sim_time, 0.25, vessel_pos, _origin_shift.x, _origin_shift.y)


func get_slalom_state(vessel_pos: Vector3 = Vector3.ZERO) -> Dictionary:
	return get_slalom_hud_info(vessel_pos)


func get_slalom_hud_info(vessel_pos: Vector3 = Vector3.ZERO) -> Dictionary:
	var total: int = _slalom_gates.size()
	var v_best: float = get_vessel_best_lap(_active_vessel_id)
	if total == 0:
		return {
			"active": false,
			"gate_idx": 0,
			"next_gate": 0,
			"total_gates": 0,
			"gate_total": 0,
			"lap_time_s": 0.0,
			"last_lap_s": last_lap_s,
			"best_lap_s": best_lap_s,
			"laps_completed": laps_completed,
			"next_gate_pos": Vector3.ZERO,
			"next_gate_dist_m": 0.0,
			"next_gate_bearing_deg": 0.0,
			"gate_width_m": SLALOM_GATE_WIDTH_M,
			"last_split_delta_s": _last_split_delta_s,
			"has_split_delta": _has_split_delta,
			"vessel_id": _active_vessel_id,
			"vessel_best_lap_s": v_best,
			"buoy_grazes": _slalom_buoy_grazes,
			"penalty_s": _slalom_penalty_s,
		}
	var cur_i: int = clampi(gate_idx, 0, total - 1)
	var gd: Dictionary = _slalom_gates[cur_i]
	var gc: Vector2 = gd["center"] as Vector2
	var gate_local := Vector3(gc.x - _origin_shift.x, 0.0, gc.y - _origin_shift.y)
	var dx: float = gate_local.x - vessel_pos.x
	var dz: float = gate_local.z - vessel_pos.z
	var dist_m: float = sqrt(dx * dx + dz * dz)
	var bearing_deg: float = fposmod(rad_to_deg(atan2(dx, -dz)), 360.0)
	return {
		"active": _lap_running,
		"gate_idx": gate_idx,
		"next_gate": gate_idx,
		"total_gates": total,
		"gate_total": total,
		"lap_time_s": lap_time_s,
		"last_lap_s": last_lap_s,
		"best_lap_s": best_lap_s,
		"laps_completed": laps_completed,
		"next_gate_pos": gate_local,
		"next_gate_dist_m": dist_m,
		"next_gate_bearing_deg": bearing_deg,
		"gate_width_m": SLALOM_GATE_WIDTH_M,
		"last_split_delta_s": _last_split_delta_s,
		"has_split_delta": _has_split_delta,
		"vessel_id": _active_vessel_id,
		"vessel_best_lap_s": v_best,
		"buoy_grazes": _slalom_buoy_grazes,
		"penalty_s": _slalom_penalty_s,
	}


func get_echosounder_obstacle_height(wx: float, wz: float, seabed_y: float) -> Dictionary:
	## Live echosounder bathymetry & underwater obstacle profile query in shifted world XZ.
	## Returns {"top_y": float, "label": String, "is_object": bool} with top_y >= seabed_y.
	var best_y: float = seabed_y
	var best_label: String = ""
	var is_obj: bool = false

	# Resolve permanent world coordinates robustly across floating-origin shifts (in-tree or headless)
	var root_offset := Vector3(-_origin_shift.x, 0.0, -_origin_shift.y)
	if _world_root != null and is_instance_valid(_world_root) and _world_root.is_inside_tree():
		root_offset = _world_root.global_position
	var gx: float = wx - root_offset.x
	var gz: float = wz - root_offset.z

	# 1) MV Anatolia anchored freighter hull keel (~ -3.8 m draft inside hull footprint)
	var f_pos := Vector3(FREIGHTER_POS_XZ.x + root_offset.x, 0.0, FREIGHTER_POS_XZ.y + root_offset.z)
	if _freighter_node != null and is_instance_valid(_freighter_node) and _freighter_node.is_inside_tree():
		f_pos = _freighter_node.global_position
	var f_local: Vector3 = Basis(Vector3.UP, -deg_to_rad(FREIGHTER_YAW_DEG)) * Vector3(wx - f_pos.x, 0.0, wz - f_pos.z)
	if absf(f_local.z) <= 17.5:
		var bow_taper: float = 1.0 if f_local.z > -10.5 else clampf((17.5 + f_local.z) / 7.0, 0.12, 1.0)
		var half_w: float = 4.0 * bow_taper
		if absf(f_local.x) <= half_w:
			var chine_t: float = clampf(absf(f_local.x) / maxf(0.4, half_w), 0.0, 1.0)
			var keel_y: float = lerpf(-3.8, -2.7, chine_t * chine_t)
			if keel_y > best_y:
				best_y = keel_y
				best_label = "MV ANATOLIA KARİNA"
				is_obj = true

	# 2) SS Marmara sunken wreck hull (seabed + ~5.5 m cargo hold roof / coaming, higher at aft bridge)
	var w_pos := Vector3(WRECK_POS_XZ.x + root_offset.x, seabed_y, WRECK_POS_XZ.y + root_offset.z)
	if _wreck_node != null and is_instance_valid(_wreck_node) and _wreck_node.is_inside_tree():
		w_pos = _wreck_node.global_position
	var w_local: Vector3 = Basis(Vector3.UP, -deg_to_rad(WRECK_YAW_DEG)) * Vector3(wx - w_pos.x, 0.0, wz - w_pos.z)
	if absf(w_local.x) <= 3.8 and w_local.z >= -13.5 and w_local.z <= 11.8:
		var edge_t: float = smoothstep(2.9, 3.8, absf(w_local.x))
		var wreck_h: float = lerpf(5.5, 3.8, edge_t)
		if w_local.z >= 5.0 and w_local.z <= 9.8 and absf(w_local.x) <= 2.6:
			wreck_h = 7.6
		elif w_local.z < -11.0:
			wreck_h = 3.8
		var wreck_top_y: float = seabed_y + wreck_h
		if wreck_top_y > best_y:
			best_y = wreck_top_y
			best_label = "SS MARMARA ENKAZ"
			is_obj = true

	# 3) Islands, sea-stacks & submerged reef shoaling slopes
	var isl_h: float = _eval_all_islands_height_global(gx, gz)
	if isl_h > seabed_y + 0.35:
		var reef_y: float = minf(isl_h, 0.0) if seabed_y < -0.5 else isl_h
		if reef_y > best_y:
			best_y = reef_y
			best_label = "SIĞ RESİF"
			is_obj = true
	# Kuzey Kayalık limestone arch underwater pillars
	var arch_d2: float = (gx - 156.0) * (gx - 156.0) + (gz + 206.0) * (gz + 206.0)
	if arch_d2 < 64.0:
		var arch_y: float = lerpf(0.0, seabed_y, clampf(sqrt(arch_d2) / 8.0, 0.0, 1.0))
		if arch_y > best_y:
			best_y = arch_y
			best_label = "SIĞ RESİF"
			is_obj = true

	# 4) Ana Liman concrete breakwater, quay walls, entrance dolphins & submerged pier shelf
	var in_west_quay: bool = (gx >= -32.5 and gx <= -13.6 and gz >= -24.5 and gz <= 28.5)
	var in_east_pier: bool = (gx >= 13.6 and gx <= 30.5 and gz >= -18.5 and gz <= 28.5)
	var in_south_quay: bool = (gx >= -32.5 and gx <= 30.5 and gz >= 21.6 and gz <= 32.5)
	var d_port_dolph: float = Vector2(gx + 13.0, gz + 24.0).length()
	var d_stbd_dolph: float = Vector2(gx - 13.0, gz + 24.0).length()
	if in_west_quay or in_east_pier or in_south_quay or d_port_dolph <= 1.4 or d_stbd_dolph <= 1.4:
		if 0.0 > best_y:
			best_y = 0.0
			best_label = "LİMAN RIHTIM"
			is_obj = true
	else:
		# Submerged West Quay intake valve shelf (top y = -6.2 m)
		if gx >= -13.9 and gx <= -9.7 and gz >= 2.1 and gz <= 7.9:
			if -6.2 > best_y:
				best_y = -6.2
				best_label = "LİMAN RIHTIM"
				is_obj = true
		# Quay timber pilings & rock apron toe immediately along inner walls
		var near_w_piling: bool = (gx > -13.6 and gx <= -12.8 and gz >= -22.0 and gz <= 22.0)
		var near_e_piling: bool = (gx >= 12.8 and gx < 13.6 and gz >= -18.0 and gz <= 22.0)
		var near_s_piling: bool = (gx >= -13.6 and gx <= 13.6 and gz >= 20.8 and gz < 21.6)
		if near_w_piling or near_e_piling or near_s_piling:
			if -2.4 > best_y:
				best_y = -2.4
				best_label = "LİMAN RIHTIM"
				is_obj = true

	return {
		"top_y": best_y,
		"label": best_label,
		"is_object": is_obj,
	}


# --- Shared Procedural Assets ---

func _ensure_landmark_assets() -> void:
	if _island_mat == null:
		# Procedural geological NoiseTexture2D normal, roughness & subtle mineral color grain
		var fn_nrm := FastNoiseLite.new()
		fn_nrm.seed = 613
		fn_nrm.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn_nrm.frequency = 0.048
		fn_nrm.fractal_type = FastNoiseLite.FRACTAL_FBM
		fn_nrm.fractal_octaves = 4
		var rock_nrm := NoiseTexture2D.new()
		rock_nrm.width = 256
		rock_nrm.height = 256
		rock_nrm.seamless = true
		rock_nrm.as_normal_map = true
		rock_nrm.bump_strength = 6.2
		rock_nrm.noise = fn_nrm

		var fn_rgh := FastNoiseLite.new()
		fn_rgh.seed = 919
		fn_rgh.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn_rgh.frequency = 0.06
		var rock_rgh := NoiseTexture2D.new()
		rock_rgh.width = 192
		rock_rgh.height = 192
		rock_rgh.seamless = true
		rock_rgh.noise = fn_rgh

		var fn_alb := FastNoiseLite.new()
		fn_alb.seed = 401
		fn_alb.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn_alb.frequency = 0.055
		fn_alb.fractal_octaves = 4
		var alb_grad := Gradient.new()
		alb_grad.set_color(0, Color(0.78, 0.76, 0.72))
		alb_grad.set_color(1, Color(1.0, 0.99, 0.95))
		var rock_alb := NoiseTexture2D.new()
		rock_alb.width = 256
		rock_alb.height = 256
		rock_alb.seamless = true
		rock_alb.color_ramp = alb_grad
		rock_alb.noise = fn_alb

		_island_mat = StandardMaterial3D.new()
		_island_mat.vertex_color_use_as_albedo = true
		_island_mat.albedo_color = Color(1.0, 1.0, 1.0)
		_island_mat.albedo_texture = rock_alb
		_island_mat.normal_enabled = true
		_island_mat.normal_texture = rock_nrm
		_island_mat.normal_scale = 1.15
		_island_mat.roughness = 0.90
		_island_mat.roughness_texture = rock_rgh
		_island_mat.metallic = 0.02
		_island_mat.uv1_triplanar = true
		_island_mat.uv1_scale = Vector3(0.14, 0.14, 0.14)

	if _stack_mat == null:
		var fn_sn := FastNoiseLite.new()
		fn_sn.seed = 733
		fn_sn.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn_sn.frequency = 0.075
		fn_sn.fractal_octaves = 3
		var stack_nrm := NoiseTexture2D.new()
		stack_nrm.width = 256
		stack_nrm.height = 256
		stack_nrm.seamless = true
		stack_nrm.as_normal_map = true
		stack_nrm.bump_strength = 8.0
		stack_nrm.noise = fn_sn

		var fn_sa := FastNoiseLite.new()
		fn_sa.seed = 827
		fn_sa.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn_sa.frequency = 0.065
		fn_sa.fractal_octaves = 4
		var sa_grad := Gradient.new()
		sa_grad.set_color(0, Color(0.70, 0.69, 0.67))
		sa_grad.set_color(1, Color(1.0, 0.98, 0.94))
		var stack_alb := NoiseTexture2D.new()
		stack_alb.width = 256
		stack_alb.height = 256
		stack_alb.seamless = true
		stack_alb.color_ramp = sa_grad
		stack_alb.noise = fn_sa

		_stack_mat = StandardMaterial3D.new()
		_stack_mat.vertex_color_use_as_albedo = true
		_stack_mat.albedo_color = Color(1.0, 1.0, 1.0)
		_stack_mat.albedo_texture = stack_alb
		_stack_mat.normal_enabled = true
		_stack_mat.normal_texture = stack_nrm
		_stack_mat.normal_scale = 1.45
		_stack_mat.roughness = 0.92
		_stack_mat.metallic = 0.03
		_stack_mat.uv1_triplanar = true
		_stack_mat.uv1_scale = Vector3(0.16, 0.24, 0.16)

	if _shore_foam_mat == null:
		var fn_foam := FastNoiseLite.new()
		fn_foam.seed = 1237
		fn_foam.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn_foam.frequency = 0.11
		var foam_grad := Gradient.new()
		foam_grad.set_color(0, Color(0.82, 0.92, 0.96, 0.55))
		foam_grad.set_color(1, Color(1.0, 1.0, 1.0, 1.0))
		var foam_tex := NoiseTexture2D.new()
		foam_tex.width = 128
		foam_tex.height = 128
		foam_tex.seamless = true
		foam_tex.color_ramp = foam_grad
		foam_tex.noise = fn_foam

		_shore_foam_mat = StandardMaterial3D.new()
		_shore_foam_mat.vertex_color_use_as_albedo = true
		_shore_foam_mat.albedo_color = Color(0.95, 0.98, 1.0, 0.70)
		_shore_foam_mat.albedo_texture = foam_tex
		_shore_foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shore_foam_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_shore_foam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_shore_foam_mat.roughness = 0.42
		_shore_foam_mat.metallic = 0.0
		_shore_foam_mat.uv1_triplanar = true
		_shore_foam_mat.uv1_scale = Vector3(0.28, 0.28, 0.28)

	if _pine_mesh == null:
		_pine_mesh = _build_coastal_pine_mesh()
	if _cypress_mesh == null:
		_cypress_mesh = _build_coastal_cypress_mesh()
	if _scrub_mesh == null:
		_scrub_mesh = ProcMesh.build_organic_boulder(1.0, 137, 0.52)
	if _pine_mat == null:
		_pine_mat = StandardMaterial3D.new()
		_pine_mat.vertex_color_use_as_albedo = true
		_pine_mat.roughness = 0.86
		_pine_mat.metallic = 0.0
	if _scrub_mat == null:
		_scrub_mat = PBRMat.get_rock_material(Color(0.24, 0.38, 0.20), 1.4)
		_scrub_mat.roughness = 0.92
	if _slalom_chevron_mesh == null:
		_slalom_chevron_mesh = _build_slalom_chevron_mesh()


func _build_coastal_pine_mesh() -> ArrayMesh:
	# Aegean / Mediterranean stone umbrella pine (broad layered upper canopy + tapered trunk)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_col := Color(0.35, 0.23, 0.14)
	var pine_dark := Color(0.11, 0.29, 0.14)
	var pine_mid := Color(0.17, 0.40, 0.18)
	var pine_tip := Color(0.25, 0.49, 0.22)

	_append_cone_vc(st, Vector3(0.0, 0.0, 0.0), 0.27, 0.17, 3.0, 6, trunk_col, trunk_col)
	_append_cone_vc(st, Vector3(0.0, 2.4, 0.0), 2.35, 1.35, 1.5, 9, pine_dark, pine_mid)
	_append_cone_vc(st, Vector3(0.12, 3.55, -0.08), 2.05, 0.65, 1.45, 9, pine_mid, pine_tip)
	_append_cone_vc(st, Vector3(-0.08, 4.65, 0.06), 1.35, 0.12, 1.15, 8, pine_mid, pine_tip)

	st.generate_normals()
	return st.commit()


func _build_coastal_cypress_mesh() -> ArrayMesh:
	# Slender columnar Mediterranean coastal cypress cluster
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk_col := Color(0.30, 0.20, 0.12)
	var cyp_dark := Color(0.08, 0.23, 0.12)
	var cyp_mid := Color(0.12, 0.31, 0.15)
	var cyp_tip := Color(0.18, 0.39, 0.18)

	_append_cone_vc(st, Vector3(0.0, 0.0, 0.0), 0.20, 0.12, 1.4, 6, trunk_col, trunk_col)
	_append_cone_vc(st, Vector3(0.0, 1.0, 0.0), 1.12, 0.78, 2.3, 8, cyp_dark, cyp_mid)
	_append_cone_vc(st, Vector3(0.0, 3.0, 0.0), 0.86, 0.42, 2.5, 8, cyp_mid, cyp_tip)
	_append_cone_vc(st, Vector3(0.0, 5.2, 0.0), 0.48, 0.03, 2.2, 7, cyp_mid, cyp_tip)

	st.generate_normals()
	return st.commit()


func _build_slalom_chevron_mesh() -> ArrayMesh:
	# Sleek low-profile 3D directional V-chevron (~1.12 m wide, pointing forward along -Z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_h: float = 0.055
	# 6-point chevron polygon in XZ (CCW from above, tip at -Z)
	var poly: Array[Vector2] = [
		Vector2(0.0, -0.44),    # 0: nose tip
		Vector2(0.56, 0.26),    # 1: starboard outer wing
		Vector2(0.38, 0.42),    # 2: starboard inner tail
		Vector2(0.0, -0.05),    # 3: center notch
		Vector2(-0.38, 0.42),   # 4: port inner tail
		Vector2(-0.56, 0.26),   # 5: port outer wing
	]
	var tris: Array[Vector3i] = [
		Vector3i(0, 1, 3),
		Vector3i(1, 2, 3),
		Vector3i(0, 3, 5),
		Vector3i(5, 3, 4),
	]
	# Top & bottom faces
	for tri in tris:
		var a: Vector2 = poly[tri.x]
		var b: Vector2 = poly[tri.y]
		var c: Vector2 = poly[tri.z]
		st.add_vertex(Vector3(a.x, half_h, a.y))
		st.add_vertex(Vector3(b.x, half_h, b.y))
		st.add_vertex(Vector3(c.x, half_h, c.y))

		st.add_vertex(Vector3(a.x, -half_h, a.y))
		st.add_vertex(Vector3(c.x, -half_h, c.y))
		st.add_vertex(Vector3(b.x, -half_h, b.y))
	# Perimeter side walls
	var pn: int = poly.size()
	for i in range(pn):
		var p0: Vector2 = poly[i]
		var p1: Vector2 = poly[(i + 1) % pn]
		var t0 := Vector3(p0.x, half_h, p0.y)
		var t1 := Vector3(p1.x, half_h, p1.y)
		var b0 := Vector3(p0.x, -half_h, p0.y)
		var b1 := Vector3(p1.x, -half_h, p1.y)
		st.add_vertex(t0); st.add_vertex(b0); st.add_vertex(b1)
		st.add_vertex(t0); st.add_vertex(b1); st.add_vertex(t1)

	st.generate_normals()
	return st.commit()


func _append_cone_vc(
	st: SurfaceTool,
	base_pos: Vector3,
	r_bot: float,
	r_top: float,
	h: float,
	segs: int,
	col_bot: Color,
	col_top: Color
) -> void:
	for i in range(segs):
		var a0: float = float(i) * TAU / float(segs)
		var a1: float = float(i + 1) * TAU / float(segs)
		var b0 := base_pos + Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := base_pos + Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := base_pos + Vector3(cos(a0) * r_top, h, sin(a0) * r_top)
		var t1 := base_pos + Vector3(cos(a1) * r_top, h, sin(a1) * r_top)

		st.set_color(col_bot); st.add_vertex(b0)
		st.set_color(col_bot); st.add_vertex(b1)
		st.set_color(col_top); st.add_vertex(t1)

		st.set_color(col_bot); st.add_vertex(b0)
		st.set_color(col_top); st.add_vertex(t1)
		st.set_color(col_top); st.add_vertex(t0)

		# Close bottom cap
		st.set_color(col_bot.darkened(0.2)); st.add_vertex(base_pos)
		st.set_color(col_bot.darkened(0.2)); st.add_vertex(b1)
		st.set_color(col_bot.darkened(0.2)); st.add_vertex(b0)


# --- 1) Ana Liman & Marina ---

func _build_harbor_and_marina() -> void:
	var harbor := Node3D.new()
	harbor.name = "AnaLiman"
	_world_root.add_child(harbor)

	_harbor_mission_global = Vector3(-11.2, -6.2, 5.0)
	var curb_mat := PBRMat.get_hazard_stripe(Color(0.95, 0.78, 0.12), Color(0.10, 0.11, 0.12), 1.8)
	var steel_mat := PBRMat.get_brushed_metal(Color(0.26, 0.30, 0.34), 0.80, 0.34, 1.5)
	var yellow_mat := PBRMat.get_syntactic_foam(Color(0.96, 0.72, 0.08), 1.5)
	var blue_trim := PBRMat.get_syntactic_foam(Color(0.14, 0.38, 0.66), 1.5)
	var white_wall := PBRMat.get_concrete(Color(0.84, 0.85, 0.82), 0.32)

	var harbor_glb: Node3D = OOAssets.instantiate_glb("ana_liman")
	if harbor_glb != null:
		_loaded_blender_assets["ana_liman"] = true
		harbor_glb.name = "AnaLimanBlender"
		harbor.add_child(harbor_glb)

		# Bind night-lit harbor windows (15 meshes across warehouse, control tower, crane cab & east office)
		for wm in OOAssets.bind_emissive_mats_by_prefixes(harbor_glb, PackedStringArray(["HarborWin_"]), Color(1.0, 0.85, 0.52), 0.18):
			_window_mats.append(wm)

		# Bind 8 night-aware harbor lamp globes & attach matching OmniLight3Ds right under each lamp head
		for globe_nd in OOAssets.find_all_prefixes(harbor_glb, PackedStringArray(["HarborLampGlobe_"])):
			var lmat := OOAssets.make_emissive_override_for_node(globe_nd, Color(1.0, 0.90, 0.68), Color(1.0, 0.84, 0.52), 0.45, true)
			_harbor_lamp_mats.append(lmat)
			var ol := OmniLight3D.new()
			ol.position = globe_nd.position - Vector3(0.0, 0.25, 0.0)
			ol.light_color = Color(1.0, 0.85, 0.56)
			ol.light_energy = 0.18
			ol.omni_range = 20.0
			ol.shadow_enabled = false
			var gp: Node = globe_nd.get_parent()
			if gp != null:
				gp.add_child(ol)
			else:
				harbor.add_child(ol)
			_harbor_lamp_lights.append(ol)

		# Bind blinking Port (Red) & Starboard (Green) entrance beacon lenses + OmniLight3Ds
		var port_lens: Node3D = OOAssets.find_exact(harbor_glb, "BeaconLens_Port")
		if port_lens != null:
			var r_mat := OOAssets.make_emissive_override_for_node(port_lens, Color(1.0, 0.22, 0.14), Color(1.0, 0.22, 0.14), 4.2, true)
			_blink_red_mats.append(r_mat)
			var rl := OmniLight3D.new()
			rl.position = port_lens.position + Vector3(0.0, 0.15, 0.0)
			rl.light_color = Color(1.0, 0.22, 0.14)
			rl.light_energy = 2.6
			rl.omni_range = 20.0
			rl.shadow_enabled = false
			if port_lens.get_parent() != null:
				port_lens.get_parent().add_child(rl)
			_blink_red_lights.append(rl)

		var stbd_lens: Node3D = OOAssets.find_exact(harbor_glb, "BeaconLens_Stbd")
		if stbd_lens != null:
			var g_mat := OOAssets.make_emissive_override_for_node(stbd_lens, Color(0.18, 0.98, 0.44), Color(0.18, 0.98, 0.44), 4.2, true)
			_blink_green_mats.append(g_mat)
			var gl := OmniLight3D.new()
			gl.position = stbd_lens.position + Vector3(0.0, 0.15, 0.0)
			gl.light_color = Color(0.18, 0.98, 0.44)
			gl.light_energy = 2.6
			gl.omni_range = 20.0
			gl.shadow_enabled = false
			if stbd_lens.get_parent() != null:
				stbd_lens.get_parent().add_child(gl)
			_blink_green_lights.append(gl)

		# Bind Shore-Power Cabinet cyan-green status beacon dome + OmniLight3D
		var srv_dome: Node3D = OOAssets.find_exact(harbor_glb, "ServiceBeaconDome")
		if srv_dome != null:
			_service_beacon_mat = OOAssets.make_emissive_override_for_node(srv_dome, Color(0.18, 1.0, 0.76), Color(0.14, 0.98, 0.74), 3.2, true)
			_service_beacon_light = OmniLight3D.new()
			_service_beacon_light.position = srv_dome.position + Vector3(0.35, 0.20, 0.0)
			_service_beacon_light.light_color = Color(0.20, 1.0, 0.78)
			_service_beacon_light.light_energy = 1.8
			_service_beacon_light.omni_range = 14.0
			_service_beacon_light.shadow_enabled = false
			if srv_dome.get_parent() != null:
				srv_dome.get_parent().add_child(_service_beacon_light)

		# Keep exact invisible StaticBody3D colliders for quays, parapet, submerged valve shelf, buildings & dolphins
		_add_collider_box(harbor, "WestQuay", Vector3(-23.0, -10.025, 2.0), Vector3(18.0, 21.95, 52.0))
		_add_collider_box(harbor, "WestParapet", Vector3(-31.2, 1.32, 2.0), Vector3(1.6, 0.74, 52.0))
		_add_collider_box(harbor, "EastMarinaPier", Vector3(22.0, -10.075, 5.0), Vector3(16.0, 21.85, 46.0))
		_add_collider_box(harbor, "SouthBackQuay", Vector3(-1.0, -10.025, 27.0), Vector3(62.0, 21.95, 10.0))
		_add_collider_box(harbor, "HarborValveShelf", Vector3(-11.8, -13.6, 5.0), Vector3(4.2, 14.8, 5.8))
		_add_collider_box(harbor, "WarehouseBodyCol", Vector3(-23.5, 0.95 + 3.2 * 0.62, 14.5), Vector3(11.0, 6.4, 16.5) * 0.62)
		_add_collider_box(harbor, "EastOfficeBodyCol", Vector3(22.5, 0.85 + 1.9 * 0.62, 12.5), Vector3(6.4, 3.8, 8.8) * 0.62)
		for bx_pos in [Vector3(-13.0, 0.0, -24.0), Vector3(13.0, 0.0, -24.0)]:
			var sb_d := StaticBody3D.new()
			sb_d.name = "BeaconDolphinCol"
			sb_d.position = bx_pos
			sb_d.collision_layer = 1
			sb_d.collision_mask = 1
			var cs_d := CollisionShape3D.new()
			var csh_d := CylinderShape3D.new()
			csh_d.radius = 0.98
			csh_d.height = 22.0
			cs_d.shape = csh_d
			cs_d.position = Vector3(0.0, -9.95, 0.0)
			sb_d.add_child(cs_d)
			harbor.add_child(sb_d)

		# 3 Moored Bobbing Boats inside marina (each uses its own Blender GLB)
		_build_moored_boat(harbor, "MooredFishingBoat", Vector2(11.6, -7.8), 0.0, 4.2, 1.55, Color(0.16, 0.42, 0.72), Color(0.92, 0.94, 0.96), 0.4)
		_build_moored_boat(harbor, "MooredSarRib", Vector2(11.8, 9.2), 0.0, 3.6, 1.40, Color(0.96, 0.36, 0.08), Color(0.18, 0.20, 0.22), 1.9)
		_build_moored_boat(harbor, "MooredHarborTug", Vector2(-5.5, 18.6), PI * 0.5, 4.8, 1.95, Color(0.32, 0.36, 0.40), Color(0.84, 0.22, 0.16), 3.4)

		# Service Berth water ring, Blender service mooring buoy & crisp Turkish berth signage
		_build_harbor_service_dock(harbor, curb_mat, steel_mat, yellow_mat, white_wall, blue_trim, true)
		return

	var conc_mat := PBRMat.get_concrete(Color(0.62, 0.64, 0.62), 0.25)
	var conc_dark := PBRMat.get_concrete(Color(0.42, 0.44, 0.43), 0.28)
	var timber_mat := PBRMat.get_rock_material(Color(0.32, 0.23, 0.15), 0.6)
	var rubber_mat := PBRMat.get_carbon_fiber(Color(0.08, 0.08, 0.09), 2.0)

	# Concrete L-shaped West Quay & Breakwater (x: -32..-14, z: -24..+28, marina deck y=+0.95 down to -21.0)
	_add_solid_box(harbor, "WestQuay", Vector3(-23.0, -10.025, 2.0), Vector3(18.0, 21.95, 52.0), conc_mat)
	# Outer west storm parapet wall
	_add_solid_box(harbor, "WestParapet", Vector3(-31.2, 1.32, 2.0), Vector3(1.6, 0.74, 52.0), conc_dark)
	# Inner safety hazard curb
	_add_visual_box(harbor, "WestCurb", Vector3(-14.22, 1.00, 2.0), Vector3(0.44, 0.14, 52.0), curb_mat)

	# East Marina Pier (x: +14..+30, z: -18..+28, floating/low deck y=+0.85 down to -21.0)
	_add_solid_box(harbor, "EastMarinaPier", Vector3(22.0, -10.075, 5.0), Vector3(16.0, 21.85, 46.0), conc_mat)
	_add_visual_box(harbor, "EastCurb", Vector3(14.22, 0.90, 5.0), Vector3(0.44, 0.14, 46.0), curb_mat)

	# South Back Quay (x: -32..+30, z: +22..+32, deck y=+0.95 down to -21.0)
	_add_solid_box(harbor, "SouthBackQuay", Vector3(-1.0, -10.025, 27.0), Vector3(62.0, 21.95, 10.0), conc_mat)
	_add_visual_box(harbor, "SouthCurb", Vector3(-1.0, 1.00, 22.22), Vector3(28.0, 0.14, 0.44), curb_mat)

	# Timber pilings, rubber fenders & bollards scaled cleanly for small-boat/USV marina
	var piling_cyl := CylinderMesh.new()
	piling_cyl.top_radius = 0.15
	piling_cyl.bottom_radius = 0.18
	piling_cyl.height = 22.4
	piling_cyl.radial_segments = 10

	var fender_box := BoxMesh.new()
	fender_box.size = Vector3(0.22, 0.85, 0.72)

	var bollard_cyl := CylinderMesh.new()
	bollard_cyl.top_radius = 0.09
	bollard_cyl.bottom_radius = 0.13
	bollard_cyl.height = 0.30

	for z_val in [-20.0, -12.0, -4.0, 4.0, 12.0, 20.0]:
		# West edge
		_add_mesh_inst(harbor, piling_cyl, Vector3(-13.84, -9.95, z_val), timber_mat)
		_add_mesh_inst(harbor, fender_box, Vector3(-13.90, 0.42, z_val + 2.5), rubber_mat)
		_add_mesh_inst(harbor, bollard_cyl, Vector3(-14.55, 1.10, z_val), steel_mat)
		if z_val >= -16.0:
			# East edge
			_add_mesh_inst(harbor, piling_cyl, Vector3(13.84, -10.05, z_val), timber_mat)
			_add_mesh_inst(harbor, fender_box, Vector3(13.90, 0.36, z_val + 2.0), rubber_mat)
			_add_mesh_inst(harbor, bollard_cyl, Vector3(14.55, 1.00, z_val), steel_mat)

	# South edge bollards & fenders
	for x_val in [-8.0, 0.0, 8.0]:
		_add_mesh_inst(harbor, fender_box, Vector3(x_val, 0.42, 21.90), rubber_mat, Vector3(0.0, PI * 0.5, 0.0))
		_add_mesh_inst(harbor, bollard_cyl, Vector3(x_val + 2.5, 1.10, 22.55), steel_mat)

	# Submerged Harbor Intake Manifold Shelf for `harbor_mission` (west inner wall, top at y = -6.2)
	var shelf_pos := Vector3(-11.8, -13.6, 5.0)
	_add_solid_box(harbor, "HarborValveShelf", shelf_pos, Vector3(4.2, 14.8, 5.8), conc_dark)
	_harbor_mission_global = Vector3(-11.2, -6.2, 5.0)
	# Vertical yellow marker strip down the quay wall pointing players straight to the submerged valves!
	_add_visual_box(harbor, "HarborDiveGuide", Vector3(-13.90, -2.5, 5.0), Vector3(0.14, 6.8, 0.32), yellow_mat)

	# Harbor Cargo Gantry Crane on West Quay (-23, 0.95, -6) — cohesive small-research-port scale
	_build_gantry_crane(harbor, Vector3(-23.0, 0.95, -6.0), yellow_mat, steel_mat)

	# Maritime Warehouse & Harbor Control Building on West/South Quay (-23.5, 0.95, +14.5)
	_build_harbor_warehouse(harbor, Vector3(-23.5, 0.95, 14.5), white_wall, blue_trim, steel_mat, conc_dark)

	# East Pier Harbor Office & Fuel Tank (+22.5, 0.85, +12.5)
	_build_east_harbor_office(harbor, Vector3(22.5, 0.85, 12.5), white_wall, blue_trim, steel_mat)

	# Stacked Colorful Shipping Containers (seated cleanly on +0.95 / +0.85 m quays)
	_add_shipping_container(harbor, Vector3(-24.5, 0.95, -18.0), 0.0, Color(0.88, 0.36, 0.12))
	_add_shipping_container(harbor, Vector3(-24.5, 2.40, -18.0), 0.0, Color(0.12, 0.44, 0.68))
	_add_shipping_container(harbor, Vector3(-22.4, 0.95, -18.0), 0.0, Color(0.12, 0.56, 0.52))
	_add_shipping_container(harbor, Vector3(-25.5, 0.95, 4.0), 0.0, Color(0.76, 0.18, 0.16))
	_add_shipping_container(harbor, Vector3(23.5, 0.85, -6.0), 0.0, Color(0.14, 0.42, 0.68))
	_add_shipping_container(harbor, Vector3(23.5, 2.30, -6.0), 0.0, Color(0.92, 0.42, 0.12))
	_add_shipping_container(harbor, Vector3(23.5, 0.85, 1.2), 0.0, Color(0.16, 0.58, 0.50))
	_add_shipping_container(harbor, Vector3(12.0, 0.95, 27.2), PI * 0.5, Color(0.78, 0.22, 0.18))
	_add_shipping_container(harbor, Vector3(6.8, 0.95, 27.2), PI * 0.5, Color(0.90, 0.58, 0.12))

	# 8 Harbor Lamp Posts (4 West, 3 East, 1 South)
	var lamp_positions: Array[Vector3] = [
		Vector3(-15.2, 0.95, -19.0),
		Vector3(-15.2, 0.95, -8.0),
		Vector3(-15.2, 0.95, 5.0),
		Vector3(-15.2, 0.95, 18.0),
		Vector3(15.2, 0.85, -14.0),
		Vector3(15.2, 0.85, 1.0),
		Vector3(15.2, 0.85, 17.0),
		Vector3(0.0, 0.95, 23.2),
	]
	for li in range(lamp_positions.size()):
		var lp: Vector3 = lamp_positions[li]
		var arm_dir: float = 1.0 if lp.x < -1.0 else (-1.0 if lp.x > 1.0 else 0.0)
		var arm_vec := Vector3(arm_dir, 0.0, -1.0 if absf(arm_dir) < 0.1 else 0.0)
		_build_harbor_lamp_post(harbor, lp, arm_vec, steel_mat)

	# Channel Entrance Beacon Towers: Port Red (-13, -24) & Starboard Green (+13, -24)
	_build_entrance_beacon_tower(harbor, Vector3(-13.0, 0.0, -24.0), true, conc_dark, steel_mat)
	_build_entrance_beacon_tower(harbor, Vector3(13.0, 0.0, -24.0), false, conc_dark, steel_mat)

	# 3 Moored Bobbing Boats inside marina (cohesive coastal tender scale)
	_build_moored_boat(harbor, "MooredFishingBoat", Vector2(11.6, -7.8), 0.0, 4.2, 1.55, Color(0.16, 0.42, 0.72), Color(0.92, 0.94, 0.96), 0.4)
	_build_moored_boat(harbor, "MooredSarRib", Vector2(11.8, 9.2), 0.0, 3.6, 1.40, Color(0.96, 0.36, 0.08), Color(0.18, 0.20, 0.22), 1.9)
	_build_moored_boat(harbor, "MooredHarborTug", Vector2(-5.5, 18.6), PI * 0.5, 4.8, 1.95, Color(0.32, 0.36, 0.40), Color(0.84, 0.22, 0.16), 3.4)

	# Harbor Service & Recharge Berth Zone (Paket C) on clear West Quay water-side apron (z = -10.5..+0.5)
	_build_harbor_service_dock(harbor, curb_mat, steel_mat, yellow_mat, white_wall, blue_trim)


func _build_harbor_service_dock(
	harbor: Node3D,
	curb_mat: Material,
	steel_mat: Material,
	yellow_mat: Material,
	white_mat: Material,
	blue_mat: Material,
	using_blender_harbor: bool = false
) -> void:
	var srv := Node3D.new()
	srv.name = "HarborServiceBerth"
	harbor.add_child(srv)

	var pad_mat := PBRMat.get_concrete(Color(0.22, 0.26, 0.29), 0.45)
	var orange_mat := PBRMat.get_syntactic_foam(Color(0.98, 0.34, 0.08), 2.0)

	# 1) Painted yellow-black "SERVİS / ŞARJ İSKELESİ" berth apron pad & signboard
	#    (Blender oo_ana_liman.glb already bakes crisp Hbr_ServiceApron + Hbr_SignService PBR textures!)
	var z_c: float = HARBOR_SERVICE_ZONE_GLOBAL.z # -5.0
	if not using_blender_harbor:
		_add_visual_box(srv, "ServiceApronDeck", Vector3(-15.7, 0.962, z_c), Vector3(3.1, 0.03, 10.4), pad_mat)
		_add_visual_box(srv, "ServiceBorderN", Vector3(-15.7, 0.975, z_c - 5.15), Vector3(3.2, 0.03, 0.32), curb_mat)
		_add_visual_box(srv, "ServiceBorderS", Vector3(-15.7, 0.975, z_c + 5.15), Vector3(3.2, 0.03, 0.32), curb_mat)
		_add_visual_box(srv, "ServiceBorderW", Vector3(-17.25, 0.975, z_c), Vector3(0.32, 0.03, 10.6), curb_mat)
		_add_visual_box(srv, "ServiceBorderE", Vector3(-14.22, 0.985, z_c), Vector3(0.46, 0.05, 10.6), curb_mat)

		var deck_lbl := Label3D.new()
		deck_lbl.name = "ServiceApronStencil"
		deck_lbl.text = "⚡ SERVİS / ŞARJ İSKELESİ"
		deck_lbl.font_size = 64
		deck_lbl.pixel_size = 0.0085
		deck_lbl.position = Vector3(-15.65, 1.02, z_c)
		deck_lbl.rotation_degrees = Vector3(-90.0, 90.0, 0.0)
		deck_lbl.modulate = Color(1.0, 0.86, 0.24)
		deck_lbl.outline_modulate = Color(0.05, 0.07, 0.09)
		deck_lbl.outline_size = 10
		srv.add_child(deck_lbl)

		_add_visual_box(srv, "SignPostL", Vector3(-16.9, 1.85, z_c - 1.5), Vector3(0.08, 1.8, 0.08), steel_mat)
		_add_visual_box(srv, "SignPostR", Vector3(-16.9, 1.85, z_c + 1.5), Vector3(0.08, 1.8, 0.08), steel_mat)
		_add_visual_box(srv, "SignBoard", Vector3(-16.9, 2.35, z_c), Vector3(0.10, 0.78, 3.3), blue_mat)
		var sign_lbl := Label3D.new()
		sign_lbl.name = "ServiceBerthSign"
		sign_lbl.text = "⚡ SERVİS / ŞARJ İSKELESİ\nBATARYA • ONARIM • İKMAL"
		sign_lbl.font_size = 44
		sign_lbl.pixel_size = 0.0068
		sign_lbl.position = Vector3(-16.79, 2.36, z_c)
		sign_lbl.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		sign_lbl.modulate = Color(0.68, 1.0, 0.92)
		sign_lbl.outline_modulate = Color(0.04, 0.10, 0.14)
		sign_lbl.outline_size = 8
		srv.add_child(sign_lbl)

	if not using_blender_harbor:
		# 2) Marine Shore-Power Bollard Cabinet with glowing cyan-green status beacon
		var cab := Node3D.new()
		cab.name = "ShorePowerCabinet"
		cab.position = Vector3(-14.85, 0.95, z_c)
		srv.add_child(cab)
		_add_visual_box(cab, "PedestalBase", Vector3(0.0, 0.12, 0.0), Vector3(0.62, 0.24, 0.56), steel_mat)
		_add_visual_box(cab, "CabinetBody", Vector3(0.0, 0.74, 0.0), Vector3(0.50, 1.02, 0.44), white_mat)
		_add_visual_box(cab, "CabinetDoorStripe", Vector3(0.26, 0.78, 0.0), Vector3(0.04, 0.22, 0.36), blue_mat)
		_add_visual_box(cab, "CabinetCap", Vector3(0.0, 1.30, 0.0), Vector3(0.56, 0.12, 0.50), steel_mat)
		var reel_tor := TorusMesh.new()
		reel_tor.inner_radius = 0.11
		reel_tor.outer_radius = 0.19
		var reel_mi := _add_mesh_inst(cab, reel_tor, Vector3(0.0, 0.68, 0.28), yellow_mat)
		reel_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		_service_beacon_mat = StandardMaterial3D.new()
		_service_beacon_mat.albedo_color = Color(0.18, 1.0, 0.76)
		_service_beacon_mat.emission_enabled = true
		_service_beacon_mat.emission = Color(0.14, 0.98, 0.74)
		_service_beacon_mat.emission_energy_multiplier = 3.2
		_service_beacon_mat.roughness = 0.12
		var b_cyl := CylinderMesh.new()
		b_cyl.top_radius = 0.10
		b_cyl.bottom_radius = 0.11
		b_cyl.height = 0.24
		var b_mi := _add_mesh_inst(cab, b_cyl, Vector3(0.0, 1.48, 0.0), _service_beacon_mat)
		b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_service_beacon_light = OmniLight3D.new()
		_service_beacon_light.position = Vector3(0.35, 1.68, 0.0)
		_service_beacon_light.light_color = Color(0.20, 1.0, 0.78)
		_service_beacon_light.light_energy = 1.8
		_service_beacon_light.omni_range = 14.0
		_service_beacon_light.shadow_enabled = false
		cab.add_child(_service_beacon_light)

		# 3) Sleek Marine Hydraulic Service Davit Crane at north end of service berth (-15.2, 0.95, -9.2)
		var davit := Node3D.new()
		davit.name = "ServiceDavitCrane"
		davit.position = Vector3(-15.2, 0.95, z_c - 4.2)
		srv.add_child(davit)
		var d_ped := CylinderMesh.new()
		d_ped.top_radius = 0.22
		d_ped.bottom_radius = 0.28
		d_ped.height = 2.65
		_add_mesh_inst(davit, d_ped, Vector3(0.0, 1.325, 0.0), yellow_mat)
		var d_col := CylinderMesh.new()
		d_col.top_radius = 0.34
		d_col.bottom_radius = 0.36
		d_col.height = 0.24
		_add_mesh_inst(davit, d_col, Vector3(0.0, 0.12, 0.0), steel_mat)
		var jib := _add_visual_box(davit, "DavitJib", Vector3(1.55, 3.35, 0.0), Vector3(3.6, 0.22, 0.22), yellow_mat)
		jib.rotation.z = 0.36
		var ram := CylinderMesh.new()
		ram.top_radius = 0.06
		ram.bottom_radius = 0.075
		ram.height = 1.95
		var ram_mi := _add_mesh_inst(davit, ram, Vector3(0.75, 2.25, 0.0), steel_mat)
		ram_mi.rotation.z = -0.68
		var cable := CylinderMesh.new()
		cable.top_radius = 0.02
		cable.bottom_radius = 0.02
		cable.height = 1.55
		_add_mesh_inst(davit, cable, Vector3(3.05, 3.15, 0.0), steel_mat)
		_add_visual_box(davit, "DavitHookBlock", Vector3(3.05, 2.32, 0.0), Vector3(0.24, 0.28, 0.18), curb_mat)

		# 4) Safety Life-Ring Racks (West Service Berth + East Marina Pier)
		for lr_spec in [
			[Vector3(-14.68, 0.95, z_c + 3.4), 0.0],
			[Vector3(14.68, 0.85, -3.0), PI],
		]:
			var lr := Node3D.new()
			lr.name = "SafetyLifeRingRack"
			lr.position = lr_spec[0] as Vector3
			lr.rotation.y = float(lr_spec[1])
			srv.add_child(lr)
			var lpost := CylinderMesh.new()
			lpost.top_radius = 0.04
			lpost.bottom_radius = 0.045
			lpost.height = 1.45
			_add_mesh_inst(lr, lpost, Vector3(0.0, 0.725, 0.0), steel_mat)
			_add_visual_box(lr, "RackBack", Vector3(0.05, 1.05, 0.0), Vector3(0.05, 0.52, 0.52), white_mat)
			var ring_m := TorusMesh.new()
			ring_m.inner_radius = 0.19
			ring_m.outer_radius = 0.30
			var ring_mi := _add_mesh_inst(lr, ring_m, Vector3(0.12, 1.05, 0.0), orange_mat)
			ring_mi.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			for band_ang in [0.0, PI * 0.5, PI, PI * 1.5]:
				var b_mi_r := _add_visual_box(lr, "RingBand", Vector3(0.12, 1.05 + cos(band_ang) * 0.245, sin(band_ang) * 0.245), Vector3(0.12, 0.08, 0.08), white_mat)
				b_mi_r.rotation.x = band_ang
	elif _service_beacon_mat == null:
		_service_beacon_mat = StandardMaterial3D.new()
		_service_beacon_mat.albedo_color = Color(0.18, 1.0, 0.76)
		_service_beacon_mat.emission_enabled = true
		_service_beacon_mat.emission = Color(0.14, 0.98, 0.74)
		_service_beacon_mat.emission_energy_multiplier = 3.2
		_service_beacon_mat.roughness = 0.12

	# 5) Subtle, thin low-profile floating berth marker ring on water at Service Zone (ZERO collider!)
	_service_berth_ring = Node3D.new()
	_service_berth_ring.name = "HarborServiceBerthRing"
	_service_berth_ring.position = Vector3(HARBOR_SERVICE_ZONE_GLOBAL.x, 0.04, HARBOR_SERVICE_ZONE_GLOBAL.z)
	srv.add_child(_service_berth_ring)

	_service_berth_ring_mat = StandardMaterial3D.new()
	_service_berth_ring_mat.albedo_color = Color(0.14, 0.88, 0.72, 0.16)
	_service_berth_ring_mat.emission_enabled = true
	_service_berth_ring_mat.emission = Color(0.12, 0.82, 0.68)
	_service_berth_ring_mat.emission_energy_multiplier = 0.55
	_service_berth_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_service_berth_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_service_berth_ring_mat.roughness = 0.35

	var berth_tor := TorusMesh.new()
	berth_tor.inner_radius = 1.72
	berth_tor.outer_radius = 1.78
	berth_tor.rings = 36
	var bt_mi := _add_mesh_inst(_service_berth_ring, berth_tor, Vector3.ZERO, _service_berth_ring_mat)
	bt_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	for ci in range(4):
		var a: float = float(ci) * PI * 0.5
		var pip := _add_visual_box(_service_berth_ring, "BerthPip", Vector3(cos(a) * 1.75, 0.02, sin(a) * 1.75), Vector3(0.08, 0.03, 0.24), _service_berth_ring_mat)
		pip.rotation.y = -a + PI * 0.5
		pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 6) Compact floating service mooring pickup buoy tucked neatly near West Quay fenders (ZERO collider!)
	_service_buoy_node = Node3D.new()
	_service_buoy_node.name = "ServiceMooringBuoy"
	_service_buoy_node.position = Vector3(-12.6, 0.0, z_c)
	srv.add_child(_service_buoy_node)
	var sb_glb: Node3D = OOAssets.instantiate_glb("service_buoy")
	if sb_glb != null:
		_loaded_blender_assets["service_buoy"] = true
		sb_glb.name = "ServiceBuoyBlender"
		_service_buoy_node.add_child(sb_glb)
		var sb_beacon: Node3D = OOAssets.find_exact(sb_glb, "ServiceBuoyBeacon")
		if sb_beacon != null and _service_beacon_mat != null:
			var sb_stack: Array[Node] = [sb_beacon]
			while not sb_stack.is_empty():
				var cur_n: Node = sb_stack.pop_back()
				if cur_n is MeshInstance3D:
					var cmi := cur_n as MeshInstance3D
					cmi.material_override = _service_beacon_mat
					cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for ch in cur_n.get_children():
					sb_stack.append(ch)
	else:
		var sb_body := SphereMesh.new()
		sb_body.radius = 0.28
		sb_body.height = 0.52
		_add_mesh_inst(_service_buoy_node, sb_body, Vector3(0.0, 0.02, 0.0), white_mat)
		var sb_col := TorusMesh.new()
		sb_col.inner_radius = 0.24
		sb_col.outer_radius = 0.31
		_add_mesh_inst(_service_buoy_node, sb_col, Vector3(0.0, 0.05, 0.0), blue_mat)
		var sb_mast := CylinderMesh.new()
		sb_mast.top_radius = 0.025
		sb_mast.bottom_radius = 0.035
		sb_mast.height = 0.55
		_add_mesh_inst(_service_buoy_node, sb_mast, Vector3(0.0, 0.48, 0.0), steel_mat)
		var sb_top := SphereMesh.new()
		sb_top.radius = 0.075
		sb_top.height = 0.15
		var sb_lmi := _add_mesh_inst(_service_buoy_node, sb_top, Vector3(0.0, 0.78, 0.0), _service_beacon_mat)
		sb_lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_gantry_crane(parent: Node3D, base_pos: Vector3, yellow_mat: Material, steel_mat: Material) -> void:
	var crane := Node3D.new()
	crane.name = "HarborGantryCrane"
	crane.position = base_pos
	crane.scale = Vector3.ONE * 0.58
	parent.add_child(crane)

	# 4 angled steel lattice legs
	var leg_offsets: Array[Vector2] = [Vector2(-3.2, -3.0), Vector2(3.2, -3.0), Vector2(-3.2, 3.0), Vector2(3.2, 3.0)]
	for lo in leg_offsets:
		var leg := _add_visual_box(crane, "Leg", Vector3(lo.x * 0.85, 5.8, lo.y * 0.85), Vector3(0.55, 11.8, 0.55), yellow_mat)
		leg.rotation = Vector3(-lo.y * 0.025, 0.0, lo.x * 0.025)

	# Horizontal portal cross-beams
	_add_visual_box(crane, "PortalBeamF", Vector3(0.0, 5.2, -2.5), Vector3(5.6, 0.45, 0.45), yellow_mat)
	_add_visual_box(crane, "PortalBeamB", Vector3(0.0, 5.2, 2.5), Vector3(5.6, 0.45, 0.45), yellow_mat)
	_add_visual_box(crane, "PortalBeamL", Vector3(-2.7, 5.2, 0.0), Vector3(0.45, 0.45, 5.4), yellow_mat)
	_add_visual_box(crane, "PortalBeamR", Vector3(2.7, 5.2, 0.0), Vector3(0.45, 0.45, 5.4), yellow_mat)

	# Elevated machine house cab
	_add_visual_box(crane, "CraneCab", Vector3(-1.4, 11.4, 0.0), Vector3(4.2, 2.2, 3.4), yellow_mat)
	var win_mat := _make_window_mat(Color(1.0, 0.82, 0.48))
	_add_visual_box(crane, "CraneCabWin", Vector3(0.75, 11.4, 0.0), Vector3(0.14, 1.1, 2.2), win_mat)

	# Horizontal boom cantilevered east over quay edge (+X)
	_add_visual_box(crane, "CraneBoom", Vector3(3.6, 10.6, 0.0), Vector3(17.5, 0.72, 1.6), yellow_mat)
	_add_visual_box(crane, "CraneBoomBack", Vector3(-4.2, 10.6, 0.0), Vector3(4.8, 0.72, 1.6), yellow_mat)

	# A-frame apex mast & tension stay rods
	_add_visual_box(crane, "ApexL", Vector3(-1.2, 14.2, -1.0), Vector3(0.36, 4.8, 0.36), yellow_mat)
	_add_visual_box(crane, "ApexR", Vector3(-1.2, 14.2, 1.0), Vector3(0.36, 4.8, 0.36), yellow_mat)
	_add_visual_box(crane, "ApexTop", Vector3(-1.2, 16.5, 0.0), Vector3(0.5, 0.5, 2.5), steel_mat)

	var stay_f := _add_visual_box(crane, "StayFwd", Vector3(5.2, 13.5, 0.0), Vector3(13.8, 0.14, 0.14), steel_mat)
	stay_f.rotation.z = -0.44
	var stay_b := _add_visual_box(crane, "StayBack", Vector3(-3.8, 13.5, 0.0), Vector3(7.6, 0.14, 0.14), steel_mat)
	stay_b.rotation.z = 0.88

	# Hoist trolley + cables + hook spreader
	_add_visual_box(crane, "Trolley", Vector3(7.4, 10.0, 0.0), Vector3(1.5, 0.55, 1.8), steel_mat)
	_add_visual_box(crane, "CableL", Vector3(7.4, 7.6, -0.5), Vector3(0.08, 4.6, 0.08), steel_mat)
	_add_visual_box(crane, "CableR", Vector3(7.4, 7.6, 0.5), Vector3(0.08, 4.6, 0.08), steel_mat)
	_add_visual_box(crane, "Spreader", Vector3(7.4, 5.2, 0.0), Vector3(1.2, 0.42, 1.8), yellow_mat)


func _build_harbor_warehouse(
	parent: Node3D,
	base_pos: Vector3,
	wall_mat: Material,
	trim_mat: Material,
	steel_mat: Material,
	dark_mat: Material
) -> void:
	var bldg := Node3D.new()
	bldg.name = "MaritimeWarehouse"
	bldg.position = base_pos
	bldg.scale = Vector3.ONE * 0.62
	parent.add_child(bldg)

	# Main warehouse body + collider
	_add_solid_box(bldg, "WarehouseBody", Vector3(0.0, 3.2, 0.0), Vector3(11.0, 6.4, 16.5), wall_mat)
	# Corrugated roof overhang + blue maritime fascia trim
	_add_visual_box(bldg, "WarehouseRoof", Vector3(0.0, 6.65, 0.0), Vector3(11.8, 0.55, 17.4), dark_mat)
	_add_visual_box(bldg, "WarehouseTrim", Vector3(0.0, 6.05, 0.0), Vector3(11.2, 0.65, 16.7), trim_mat)
	# Roll-up cargo bay doors on east face (+X)
	for dz in [-4.5, 0.5, 5.2]:
		_add_visual_box(bldg, "BayDoor", Vector3(5.55, 1.9, dz), Vector3(0.16, 3.8, 3.2), steel_mat)

	# Upper Control Tower cab on NE corner
	_add_visual_box(bldg, "ControlTower", Vector3(2.8, 8.2, -5.0), Vector3(4.8, 2.8, 5.2), wall_mat)
	_add_visual_box(bldg, "ControlRoof", Vector3(2.8, 9.8, -5.0), Vector3(5.6, 0.42, 6.0), trim_mat)
	var win_mat := _make_window_mat(Color(1.0, 0.85, 0.52))
	_add_visual_box(bldg, "CtrlWinE", Vector3(5.26, 8.4, -5.0), Vector3(0.14, 1.25, 4.4), win_mat)
	_add_visual_box(bldg, "CtrlWinN", Vector3(2.8, 8.4, -7.66), Vector3(4.2, 1.25, 0.14), win_mat)
	_add_visual_box(bldg, "CtrlWinW", Vector3(0.34, 8.4, -5.0), Vector3(0.14, 1.25, 4.4), win_mat)
	# Ground-floor office windows
	_add_visual_box(bldg, "OfficeWinN", Vector3(0.0, 4.3, -8.32), Vector3(6.8, 1.1, 0.14), win_mat)

	# Roof comms antenna mast + red aviation light
	var mast_cyl := CylinderMesh.new()
	mast_cyl.top_radius = 0.06
	mast_cyl.bottom_radius = 0.14
	mast_cyl.height = 5.4
	_add_mesh_inst(bldg, mast_cyl, Vector3(2.8, 12.6, -5.0), steel_mat)
	var cross_arm := _add_visual_box(bldg, "AntBar", Vector3(2.8, 13.8, -5.0), Vector3(2.6, 0.12, 0.12), steel_mat)
	cross_arm.rotation.y = 0.4
	var avi_mat := StandardMaterial3D.new()
	avi_mat.albedo_color = Color(1.0, 0.16, 0.12)
	avi_mat.emission_enabled = true
	avi_mat.emission = Color(1.0, 0.16, 0.12)
	avi_mat.emission_energy_multiplier = 3.5
	var avi_sph := SphereMesh.new()
	avi_sph.radius = 0.18
	avi_sph.height = 0.36
	_add_mesh_inst(bldg, avi_sph, Vector3(2.8, 15.4, -5.0), avi_mat)
	_blink_red_mats.append(avi_mat)


func _build_east_harbor_office(parent: Node3D, base_pos: Vector3, wall_mat: Material, trim_mat: Material, steel_mat: Material) -> void:
	var office := Node3D.new()
	office.name = "EastHarborOffice"
	office.position = base_pos
	office.scale = Vector3.ONE * 0.62
	parent.add_child(office)
	_add_solid_box(office, "OfficeBody", Vector3(0.0, 1.9, 0.0), Vector3(6.4, 3.8, 8.8), wall_mat)
	_add_visual_box(office, "OfficeRoof", Vector3(0.0, 3.95, 0.0), Vector3(7.0, 0.38, 9.4), trim_mat)
	var win_mat := _make_window_mat(Color(1.0, 0.84, 0.56))
	_add_visual_box(office, "OfficeWinW", Vector3(-3.26, 2.2, 0.0), Vector3(0.14, 1.2, 5.2), win_mat)
	_add_visual_box(office, "OfficeWinN", Vector3(0.0, 2.2, -4.46), Vector3(4.0, 1.2, 0.14), win_mat)
	# Cylindrical marine fuel tank beside office
	var tank := CylinderMesh.new()
	tank.top_radius = 1.35
	tank.bottom_radius = 1.35
	tank.height = 3.6
	tank.radial_segments = 16
	_add_mesh_inst(office, tank, Vector3(0.2, 1.8, 6.8), steel_mat)


func _add_shipping_container(parent: Node3D, base_pos: Vector3, yaw_rad: float, tint: Color) -> void:
	var c := Node3D.new()
	c.position = base_pos
	c.rotation.y = yaw_rad
	c.scale = Vector3.ONE * 0.58
	parent.add_child(c)
	var mat := PBRMat.get_rusted_marine_steel(tint, 0.7)
	_add_solid_box(c, "Container", Vector3(0.0, 1.25, 0.0), Vector3(2.44, 2.50, 6.06), mat)
	# Raised structural corner posts for crisp silhouette
	var frame_mat := mat.duplicate() as StandardMaterial3D
	frame_mat.albedo_color = tint.darkened(0.25)
	_add_visual_box(c, "TrimF", Vector3(0.0, 1.25, -3.02), Vector3(2.50, 2.54, 0.12), frame_mat)
	_add_visual_box(c, "TrimB", Vector3(0.0, 1.25, 3.02), Vector3(2.50, 2.54, 0.12), frame_mat)


func _build_harbor_lamp_post(parent: Node3D, base_pos: Vector3, arm_dir: Vector3, steel_mat: Material) -> void:
	var post := Node3D.new()
	post.name = "HarborLampPost"
	post.position = base_pos
	parent.add_child(post)

	var pole := CylinderMesh.new()
	pole.top_radius = 0.06
	pole.bottom_radius = 0.10
	pole.height = 3.4
	_add_mesh_inst(post, pole, Vector3(0.0, 1.7, 0.0), steel_mat)

	var adir: Vector3 = arm_dir.normalized() if arm_dir.length_squared() > 0.01 else Vector3(1.0, 0.0, 0.0)
	var arm := _add_visual_box(post, "Arm", Vector3(adir.x * 0.48, 3.35, adir.z * 0.48), Vector3(1.05 if absf(adir.x) > 0.5 else 0.12, 0.11, 1.05 if absf(adir.z) > 0.5 else 0.12), steel_mat)
	arm.name = "LampArm"

	var globe_mat := StandardMaterial3D.new()
	globe_mat.albedo_color = Color(1.0, 0.90, 0.68)
	globe_mat.emission_enabled = true
	globe_mat.emission = Color(1.0, 0.84, 0.52)
	globe_mat.emission_energy_multiplier = 0.45
	globe_mat.roughness = 0.15

	var g_pos := Vector3(adir.x * 0.92, 3.22, adir.z * 0.92)
	var g_sph := SphereMesh.new()
	g_sph.radius = 0.16
	g_sph.height = 0.32
	var g_mi := _add_mesh_inst(post, g_sph, g_pos, globe_mat)
	g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var ol := OmniLight3D.new()
	ol.position = g_pos - Vector3(0.0, 0.25, 0.0)
	ol.light_color = Color(1.0, 0.85, 0.56)
	ol.light_energy = 0.18
	ol.omni_range = 20.0
	ol.shadow_enabled = false
	post.add_child(ol)

	_harbor_lamp_mats.append(globe_mat)
	_harbor_lamp_lights.append(ol)


func _build_entrance_beacon_tower(parent: Node3D, base_xz: Vector3, is_port_red: bool, conc_mat: Material, steel_mat: Material) -> void:
	var t := Node3D.new()
	t.name = "PortBeaconTower" if is_port_red else "StarboardBeaconTower"
	t.position = base_xz
	parent.add_child(t)

	var col: Color = Color(0.88, 0.16, 0.14) if is_port_red else Color(0.12, 0.68, 0.34)
	var body_mat := PBRMat.get_syntactic_foam(col, 2.0)
	var white_mat := PBRMat.get_syntactic_foam(Color(0.92, 0.94, 0.96), 2.0)

	# Concrete piling dolphin base extending into seabed (marina-scaled)
	var plinth := CylinderMesh.new()
	plinth.top_radius = 0.92
	plinth.bottom_radius = 1.15
	plinth.height = 22.0
	plinth.radial_segments = 14
	_add_mesh_inst(t, plinth, Vector3(0.0, -9.95, 0.0), conc_mat)

	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 1
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = 0.98
	csh.height = 22.0
	cs.shape = csh
	cs.position = Vector3(0.0, -9.95, 0.0)
	sb.add_child(cs)
	t.add_child(sb)

	# Sleek marina beacon tower (~3.6 m top light)
	var tower := CylinderMesh.new()
	tower.top_radius = 0.36
	tower.bottom_radius = 0.56
	tower.height = 2.6
	tower.radial_segments = 14
	_add_mesh_inst(t, tower, Vector3(0.0, 2.35, 0.0), body_mat)

	var band := CylinderMesh.new()
	band.top_radius = 0.46
	band.bottom_radius = 0.51
	band.height = 0.55
	band.radial_segments = 14
	_add_mesh_inst(t, band, Vector3(0.0, 2.25, 0.0), white_mat)

	var gallery := CylinderMesh.new()
	gallery.top_radius = 0.62
	gallery.bottom_radius = 0.56
	gallery.height = 0.16
	gallery.radial_segments = 14
	_add_mesh_inst(t, gallery, Vector3(0.0, 3.68, 0.0), steel_mat)

	var led_col: Color = Color(1.0, 0.22, 0.14) if is_port_red else Color(0.18, 0.98, 0.44)
	var led_mat := StandardMaterial3D.new()
	led_mat.albedo_color = led_col
	led_mat.emission_enabled = true
	led_mat.emission = led_col
	led_mat.emission_energy_multiplier = 4.2

	var globe := SphereMesh.new()
	globe.radius = 0.24
	globe.height = 0.48
	var gmi := _add_mesh_inst(t, globe, Vector3(0.0, 4.02, 0.0), led_mat)
	gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var ol := OmniLight3D.new()
	ol.position = Vector3(0.0, 4.15, 0.0)
	ol.light_color = led_col
	ol.light_energy = 2.6
	ol.omni_range = 20.0
	ol.shadow_enabled = false
	t.add_child(ol)

	if is_port_red:
		_blink_red_mats.append(led_mat)
		_blink_red_lights.append(ol)
	else:
		_blink_green_mats.append(led_mat)
		_blink_green_lights.append(ol)


func _build_moored_boat(
	parent: Node3D,
	boat_name: String,
	gxz: Vector2,
	yaw_rad: float,
	length_m: float,
	beam_m: float,
	hull_col: Color,
	cabin_col: Color,
	phase: float
) -> void:
	var b := Node3D.new()
	b.name = boat_name
	b.position = Vector3(gxz.x, 0.05, gxz.y)
	b.rotation.y = yaw_rad
	parent.add_child(b)

	var glb_key: String = ""
	if boat_name == "MooredFishingBoat":
		glb_key = "moored_fishing"
	elif boat_name == "MooredSarRib":
		glb_key = "moored_sar_rib"
	elif boat_name == "MooredHarborTug":
		glb_key = "moored_tug"

	var boat_glb: Node3D = OOAssets.instantiate_glb(glb_key) if not glb_key.is_empty() else null
	var draft_y: float = 0.04
	if boat_glb != null:
		_loaded_blender_assets[glb_key] = true
		boat_glb.name = "BlenderBoat_%s" % glb_key
		b.add_child(boat_glb)
		for wm in OOAssets.bind_emissive_mats_by_prefixes(boat_glb, PackedStringArray(["ShipWin_"]), Color(1.0, 0.86, 0.56), 0.18):
			_window_mats.append(wm)
		draft_y = 0.0
	else:
		var hull_mat := PBRMat.get_syntactic_foam(hull_col, 2.0)
		var cab_mat := PBRMat.get_syntactic_foam(cabin_col, 2.0)
		var dark_mat := PBRMat.get_carbon_fiber(Color(0.10, 0.12, 0.14), 2.5)
		var steel_mat := PBRMat.get_brushed_metal(Color(0.45, 0.48, 0.52), 0.78, 0.30)

		var hull_mi := MeshInstance3D.new()
		var h_scale: float = clampf(length_m / 6.2, 0.55, 1.15)
		hull_mi.mesh = ProcMesh.build_shipwreck_hull(length_m, beam_m, 1.10 * h_scale)
		hull_mi.position = Vector3(0.0, 0.22 * h_scale, 0.0)
		hull_mi.material_override = hull_mat
		b.add_child(hull_mi)

		var cab_l: float = length_m * 0.34
		var cab_h: float = 1.18 * h_scale
		_add_visual_box(b, "Cabin", Vector3(0.0, 0.52 * h_scale + cab_h * 0.5, -length_m * 0.06), Vector3(beam_m * 0.68, cab_h, cab_l), cab_mat)
		var win_mat := _make_window_mat(Color(1.0, 0.86, 0.56))
		_add_visual_box(b, "Windshield", Vector3(0.0, 0.52 * h_scale + cab_h * 0.65, -length_m * 0.06 - cab_l * 0.51), Vector3(beam_m * 0.56, 0.44 * h_scale, 0.08), win_mat)
		_add_visual_box(b, "DeckTrim", Vector3(0.0, 0.68 * h_scale, 0.0), Vector3(beam_m * 0.88, 0.12 * h_scale, length_m * 0.76), dark_mat)

		var mast := CylinderMesh.new()
		mast.top_radius = 0.035 * h_scale
		mast.bottom_radius = 0.05 * h_scale
		mast.height = 1.35 * h_scale
		_add_mesh_inst(b, mast, Vector3(0.0, 0.52 * h_scale + cab_h + 0.68 * h_scale, -length_m * 0.08), steel_mat)

	# Hull collider so players bump realistically off moored boats
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(beam_m * 0.92, 1.5, length_m * 0.90)
	cs.shape = bx
	cs.position = Vector3(0.0, 0.45, 0.0)
	sb.add_child(cs)
	b.add_child(sb)

	_moored_boats.append({
		"node": b,
		"global_xz": gxz,
		"yaw": yaw_rad,
		"phase": phase,
		"draft_y": draft_y,
	})


# --- 2) Sculpted Islands, Coastal Pines, Sea-Stacks & Lighthouse ---

func _eval_single_island_height(gx: float, gz: float, idef: Dictionary) -> float:
	var c: Vector2 = idef["center"] as Vector2
	var rad: float = float(idef["radius"])
	var peak: float = float(idef["peak"])
	var is_stack: bool = bool(idef.get("is_stack", false))
	var s_seed: int = int(idef.get("seed", 101))

	var dx: float = gx - c.x
	var dz: float = gz - c.y
	var r: float = sqrt(dx * dx + dz * dz)
	if r > rad * 1.48:
		return -999.0

	var ang: float = atan2(dz, dx)
	var ph: float = float(s_seed) * 0.173

	# Organic coastal silhouette modulation (fades cleanly to 0 at peak r=0)
	var edge_w: float = smoothstep(0.14, 0.56, r / rad)
	var lobe: float = (sin(ang * 3.0 + ph) * 0.11 + cos(ang * 5.0 - ph * 1.3) * 0.06) * edge_w
	if is_stack:
		lobe = (sin(ang * 4.0 + ph) * 0.18 + cos(ang * 7.0 + ph) * 0.10) * edge_w

	var r_eff: float = r / maxf(0.55, 1.0 + lobe)
	var u: float = clampf(r_eff / rad, 0.0, 1.45)

	var h: float = 0.0
	if u <= 1.0:
		var cv: float = cos(u * PI * 0.5)
		var exp_p: float = 0.85 if is_stack else 1.25
		h = peak * pow(maxf(0.0, cv), exp_p)
	else:
		var st: float = (u - 1.0) / 0.45
		h = -19.5 * (st * st * (3.0 - 2.0 * st))

	# Gentle natural hillside ripples (zero right at center so peaks hit exact target!)
	var ripple: float = (sin(dx * 0.11 + ph) * cos(dz * 0.11 - ph) * 1.4 + sin((dx + dz) * 0.21) * 0.65)
	if is_stack:
		ripple *= 1.65
	h += ripple * smoothstep(0.10, 0.42, r / rad) * (1.0 - smoothstep(0.85, 1.25, u))

	# Fener Adası SE calm rocky cove indentation toward (-90, -108)
	if str(idef["id"]) == "island_main":
		var cove_d2: float = (dx - 39.0) * (dx - 39.0) + (dz - 31.0) * (dz - 31.0)
		if cove_d2 < 900.0:
			h -= 5.8 * exp(-cove_d2 / 260.0)

	# Batı Tepe Adası secondary sweeping twin hill
	if str(idef["id"]) == "island_west":
		var d2_sh: float = (dx + 25.0) * (dx + 25.0) + (dz - 22.0) * (dz - 22.0)
		if d2_sh < 1800.0:
			var sh_h: float = 19.5 * exp(-d2_sh / 680.0)
			h = maxf(h, sh_h)

	return h


func _eval_all_islands_height_global(gx: float, gz: float) -> float:
	var best_h: float = -999.0
	for idef in ISLAND_DEFS:
		var h: float = _eval_single_island_height(gx, gz, idef)
		if h > best_h:
			best_h = h
	return best_h


func _build_islands_and_stacks() -> void:
	var islands_root := Node3D.new()
	islands_root.name = "IslandsAndStacks"
	_world_root.add_child(islands_root)

	for idef in ISLAND_DEFS:
		_build_single_island(islands_root, idef)

	# Fener Adası stone landing pier (collider + cove anchor; visual sculpted inside oo_island_main.glb)
	_build_island_stone_pier(islands_root)
	# Kuzey Kayalık white limestone coastal arch rock (already sculpted inside oo_island_north.glb)
	if not bool(_loaded_blender_assets.get("island_north", false)):
		_build_north_island_arch(islands_root)


func _build_single_island(parent: Node3D, idef: Dictionary) -> void:
	var c: Vector2 = idef["center"] as Vector2
	var rad: float = float(idef["radius"])
	var is_stack: bool = bool(idef.get("is_stack", false))
	var s_seed: int = int(idef.get("seed", 101))

	var root := StaticBody3D.new()
	root.name = "Island_%s" % str(idef["id"])
	root.position = Vector3(c.x, 0.0, c.y)
	root.collision_layer = 1
	root.collision_mask = 1
	parent.add_child(root)

	var ring_steps: int = 16 if is_stack else 22
	var ang_steps: int = 20 if is_stack else 36
	var max_r: float = rad * 1.44

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Build vertex grid (ring_steps + 1) x ang_steps
	var pts: Array[Array] = []
	var nrms: Array[Array] = []
	var cols: Array[Array] = []
	var eps: float = 0.85

	for ir in range(ring_steps + 1):
		var rt: float = float(ir) / float(ring_steps)
		var rr: float = rt * max_r
		var ring_p: Array[Vector3] = []
		var ring_n: Array[Vector3] = []
		var ring_c: Array[Color] = []
		for ia in range(ang_steps):
			var ang: float = float(ia) * TAU / float(ang_steps)
			var lx: float = cos(ang) * rr
			var lz: float = sin(ang) * rr
			var gx: float = c.x + lx
			var gz: float = c.y + lz
			var hy: float = _eval_single_island_height(gx, gz, idef)
			ring_p.append(Vector3(lx, hy, lz))

			var hl: float = _eval_single_island_height(gx - eps, gz, idef)
			var hr: float = _eval_single_island_height(gx + eps, gz, idef)
			var hd: float = _eval_single_island_height(gx, gz - eps, idef)
			var hu: float = _eval_single_island_height(gx, gz + eps, idef)
			var nrm := Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()
			ring_n.append(nrm)
			ring_c.append(_island_vertex_color(hy, nrm.y, is_stack, s_seed, lx, lz))
		pts.append(ring_p)
		nrms.append(ring_n)
		cols.append(ring_c)

	for ir in range(ring_steps):
		var p0: Array = pts[ir]
		var p1: Array = pts[ir + 1]
		var n0: Array = nrms[ir]
		var n1: Array = nrms[ir + 1]
		var c0: Array = cols[ir]
		var c1: Array = cols[ir + 1]
		for ia in range(ang_steps):
			var ian: int = (ia + 1) % ang_steps
			if ir == 0:
				# Fan triangles at exact center peak
				st.set_color(c0[ia] as Color); st.set_normal(n0[ia] as Vector3); st.add_vertex(p0[ia] as Vector3)
				st.set_color(c1[ia] as Color); st.set_normal(n1[ia] as Vector3); st.add_vertex(p1[ia] as Vector3)
				st.set_color(c1[ian] as Color); st.set_normal(n1[ian] as Vector3); st.add_vertex(p1[ian] as Vector3)
			else:
				st.set_color(c0[ia] as Color); st.set_normal(n0[ia] as Vector3); st.add_vertex(p0[ia] as Vector3)
				st.set_color(c1[ia] as Color); st.set_normal(n1[ia] as Vector3); st.add_vertex(p1[ia] as Vector3)
				st.set_color(c1[ian] as Color); st.set_normal(n1[ian] as Vector3); st.add_vertex(p1[ian] as Vector3)

				st.set_color(c0[ia] as Color); st.set_normal(n0[ia] as Vector3); st.add_vertex(p0[ia] as Vector3)
				st.set_color(c1[ian] as Color); st.set_normal(n1[ian] as Vector3); st.add_vertex(p1[ian] as Vector3)
				st.set_color(c0[ian] as Color); st.set_normal(n0[ian] as Vector3); st.add_vertex(p0[ian] as Vector3)

	var mesh: ArrayMesh = st.commit()
	var cs := CollisionShape3D.new()
	var tri := mesh.create_trimesh_shape()
	if tri is ConcavePolygonShape3D:
		(tri as ConcavePolygonShape3D).backface_collision = true
	cs.shape = tri
	root.add_child(cs)

	# Organic contour-hugging shoreline surf / foam collar right at y = 0.04
	var surf_mi: MeshInstance3D = _build_island_shore_foam_collar(idef)
	if surf_mi != null:
		root.add_child(surf_mi)
		_shore_foam_nodes.append(surf_mi)

	var isl_id: String = str(idef["id"])
	var isl_glb: Node3D = OOAssets.instantiate_glb(isl_id)
	if isl_glb != null:
		_loaded_blender_assets[isl_id] = true
		isl_glb.name = "BlenderIsland_%s" % isl_id
		root.add_child(isl_glb)
		return

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _stack_mat if is_stack else _island_mat
	root.add_child(mi)

	var rng := RandomNumberGenerator.new()
	rng.seed = s_seed * 31 + _world_seed

	# Varied Coastal Tree Canopies: Umbrella Stone Pines + Columnar Mediterranean Cypresses
	var pine_count: int = int(idef.get("pines", 0))
	if pine_count > 0:
		var pine_xforms: Array[Transform3D] = []
		var cypress_xforms: Array[Transform3D] = []
		var attempts: int = 0
		var is_main_isl: bool = (str(idef["id"]) == "island_main")
		while (pine_xforms.size() + cypress_xforms.size()) < pine_count and attempts < pine_count * 10:
			attempts += 1
			var a: float = rng.randf_range(0.0, TAU)
			var r_min: float = 11.5 if is_main_isl else 3.5
			var rr: float = rng.randf_range(r_min, rad * 0.78)
			var lx: float = cos(a) * rr
			var lz: float = sin(a) * rr
			var hy: float = _eval_single_island_height(c.x + lx, c.y + lz, idef)
			if hy < 3.4:
				continue
			# Keep SE landing pier approach clear on Fener Adası
			if is_main_isl and lx > 20.0 and lz > 15.0:
				continue
			var sc: float = rng.randf_range(0.82, 1.50)
			var tilt_x: float = rng.randf_range(-0.05, 0.05)
			var tilt_z: float = rng.randf_range(-0.05, 0.05)
			var tree_basis: Basis = Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_euler(Vector3(tilt_x, 0.0, tilt_z)) * Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.90, 1.24), sc))
			var xf := Transform3D(tree_basis, Vector3(lx, hy - 0.35, lz))
			if rng.randf() < 0.36:
				cypress_xforms.append(xf)
			else:
				pine_xforms.append(xf)

		if not pine_xforms.is_empty():
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "CoastalPines"
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = _pine_mesh
			mm.instance_count = pine_xforms.size()
			for pi in range(pine_xforms.size()):
				mm.set_instance_transform(pi, pine_xforms[pi])
			mmi.multimesh = mm
			mmi.material_override = _pine_mat
			root.add_child(mmi)

		if not cypress_xforms.is_empty():
			var cmmi := MultiMeshInstance3D.new()
			cmmi.name = "CoastalCypresses"
			var cmm := MultiMesh.new()
			cmm.transform_format = MultiMesh.TRANSFORM_3D
			cmm.mesh = _cypress_mesh
			cmm.instance_count = cypress_xforms.size()
			for ci in range(cypress_xforms.size()):
				cmm.set_instance_transform(ci, cypress_xforms[ci])
			cmmi.multimesh = cmm
			cmmi.material_override = _pine_mat
			root.add_child(cmmi)

		# Low Mediterranean maquis / coastal scrub cushions on rocky ledges
		var scrub_xforms: Array[Transform3D] = []
		var scrub_target: int = maxi(8, pine_count / 2)
		var s_att: int = 0
		while scrub_xforms.size() < scrub_target and s_att < scrub_target * 8:
			s_att += 1
			var sa: float = rng.randf_range(0.0, TAU)
			var sr: float = rng.randf_range(rad * 0.45, rad * 0.88)
			var slx: float = cos(sa) * sr
			var slz: float = sin(sa) * sr
			var shy: float = _eval_single_island_height(c.x + slx, c.y + slz, idef)
			if shy < 1.8 or shy > 12.0:
				continue
			if is_main_isl and slx > 20.0 and slz > 15.0:
				continue
			var ssc: float = rng.randf_range(0.85, 1.85)
			scrub_xforms.append(Transform3D(
				Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(ssc, ssc * rng.randf_range(0.55, 0.85), ssc)),
				Vector3(slx, shy - 0.15, slz)
			))
		if not scrub_xforms.is_empty():
			var smmi := MultiMeshInstance3D.new()
			smmi.name = "CoastalScrub"
			var smm := MultiMesh.new()
			smm.transform_format = MultiMesh.TRANSFORM_3D
			smm.mesh = _scrub_mesh
			smm.instance_count = scrub_xforms.size()
			for si in range(scrub_xforms.size()):
				smm.set_instance_transform(si, scrub_xforms[si])
			smmi.multimesh = smm
			smmi.material_override = _scrub_mat
			root.add_child(smmi)

	# Shoreline boulders MultiMesh
	var b_count: int = int(idef.get("boulders", 0))
	if b_count > 0:
		var b_xforms: Array[Transform3D] = []
		for _bi in range(b_count):
			var a: float = rng.randf_range(0.0, TAU)
			var rr: float = rad * rng.randf_range(0.86, 1.06)
			var lx: float = cos(a) * rr
			var lz: float = sin(a) * rr
			var hy: float = _eval_single_island_height(c.x + lx, c.y + lz, idef)
			var br: float = rng.randf_range(1.6, 4.2)
			var b_xf := Transform3D(
				Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(br, br * rng.randf_range(0.65, 1.05), br)),
				Vector3(lx, hy - 0.25, lz)
			)
			b_xforms.append(b_xf)
		var b_mmi := MultiMeshInstance3D.new()
		b_mmi.name = "ShoreBoulders"
		var b_mm := MultiMesh.new()
		b_mm.transform_format = MultiMesh.TRANSFORM_3D
		b_mm.mesh = ProcMesh.build_organic_boulder(1.0, 41 + (s_seed % 17), 0.72)
		b_mm.instance_count = b_xforms.size()
		for bi in range(b_xforms.size()):
			b_mm.set_instance_transform(bi, b_xforms[bi])
		b_mmi.multimesh = b_mm
		b_mmi.material_override = PBRMat.get_rock_material(Color(0.56, 0.54, 0.50), 0.35)
		root.add_child(b_mmi)


func _build_island_shore_foam_collar(idef: Dictionary) -> MeshInstance3D:
	## Traces the exact organic h=0 shoreline contour via binary search and builds a soft
	## frothy white surf collar ribbon at y=0.04 so islands & sea-stacks blend seamlessly into the sea.
	var c: Vector2 = idef["center"] as Vector2
	var rad: float = float(idef["radius"])
	var is_stack: bool = bool(idef.get("is_stack", false))
	var segs: int = 32 if is_stack else 48
	var inner_pad: float = 0.65 if is_stack else 1.05
	var outer_pad: float = 2.8 if is_stack else 4.6

	var shore_radii: PackedFloat32Array = PackedFloat32Array()
	shore_radii.resize(segs)
	for ia in range(segs):
		var ang: float = float(ia) * TAU / float(segs)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var r_lo: float = rad * 0.25
		var r_hi: float = rad * 1.38
		for _it in range(7):
			var r_mid: float = 0.5 * (r_lo + r_hi)
			var hm: float = _eval_single_island_height(c.x + ca * r_mid, c.y + sa * r_mid, idef)
			if hm > 0.0:
				r_lo = r_mid
			else:
				r_hi = r_mid
		shore_radii[ia] = 0.5 * (r_lo + r_hi)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_in := Color(1.0, 1.0, 1.0, 0.0)
	var col_crest := Color(0.96, 0.99, 1.0, 0.85)
	var col_out := Color(0.84, 0.95, 1.0, 0.0)
	var up := Vector3.UP

	for ia in range(segs):
		var ian: int = (ia + 1) % segs
		var a0: float = float(ia) * TAU / float(segs)
		var a1: float = float(ian) * TAU / float(segs)
		var r0: float = shore_radii[ia]
		var r1: float = shore_radii[ian]
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))

		var p0_in := Vector3(d0.x * maxf(1.0, r0 - inner_pad), 0.0, d0.y * maxf(1.0, r0 - inner_pad))
		var p1_in := Vector3(d1.x * maxf(1.0, r1 - inner_pad), 0.0, d1.y * maxf(1.0, r1 - inner_pad))
		var p0_mid := Vector3(d0.x * (r0 + 0.55), 0.015, d0.y * (r0 + 0.55))
		var p1_mid := Vector3(d1.x * (r1 + 0.55), 0.015, d1.y * (r1 + 0.55))
		var p0_out := Vector3(d0.x * (r0 + outer_pad), -0.01, d0.y * (r0 + outer_pad))
		var p1_out := Vector3(d1.x * (r1 + outer_pad), -0.01, d1.y * (r1 + outer_pad))

		# Inner shore blend strip (in -> crest)
		st.set_normal(up); st.set_color(col_in); st.add_vertex(p0_in)
		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p0_mid)
		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p1_mid)

		st.set_normal(up); st.set_color(col_in); st.add_vertex(p0_in)
		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p1_mid)
		st.set_normal(up); st.set_color(col_in); st.add_vertex(p1_in)

		# Outer surf dissipation strip (crest -> out)
		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p0_mid)
		st.set_normal(up); st.set_color(col_out); st.add_vertex(p0_out)
		st.set_normal(up); st.set_color(col_out); st.add_vertex(p1_out)

		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p0_mid)
		st.set_normal(up); st.set_color(col_out); st.add_vertex(p1_out)
		st.set_normal(up); st.set_color(col_crest); st.add_vertex(p1_mid)

	var mi := MeshInstance3D.new()
	mi.name = "ShoreSurfCollar"
	mi.mesh = st.commit()
	mi.position = Vector3(0.0, 0.04, 0.0)
	mi.material_override = _shore_foam_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _island_vertex_color(hy: float, ny: float, is_stack: bool, s_seed: int, lx: float, lz: float) -> Color:
	var n: float = sin(lx * 0.14 + float(s_seed)) * cos(lz * 0.16) * 0.06
	var strata: float = sin(hy * 1.15 + lx * 0.06 - lz * 0.05) * 0.055
	var wet_sand := Color(0.42, 0.37, 0.27)
	var beach_sand := Color(0.85, 0.76, 0.56)
	var limestone := Color(0.66, 0.62, 0.54)
	var rock_cliff := Color(0.48, 0.45, 0.41)
	var rock_dark := Color(0.30, 0.29, 0.28)
	var grass_coastal := Color(0.24, 0.43, 0.19)
	var grass_high := Color(0.28, 0.49, 0.22)

	if is_stack:
		var t_s: float = clampf((hy + 2.0) / 18.0, 0.0, 1.0)
		var sc: Color = rock_dark.lerp(limestone, t_s * 0.78)
		if hy < 1.4:
			sc = sc.darkened(0.22) # Dark wet wave-splash tidal band
		elif hy > 11.0 and ny > 0.70:
			sc = sc.lerp(Color(0.28, 0.40, 0.22), 0.48)
		return sc.lightened(n + strata)

	if hy < -1.8:
		return wet_sand.darkened(clampf((-hy - 1.8) * 0.025, 0.0, 0.42))
	elif hy < 2.2:
		var tidal_col: Color = wet_sand.lerp(beach_sand, smoothstep(-1.4, 1.1, hy))
		if ny < 0.72:
			tidal_col = tidal_col.lerp(rock_dark, (0.72 - ny) * 1.4)
		return tidal_col.lightened(n)
	else:
		var grass_t: float = smoothstep(2.4, 6.2, hy)
		var slope_rock: float = 1.0 - smoothstep(0.58, 0.80, ny)
		var veg: Color = grass_coastal.lerp(grass_high, smoothstep(6.0, 22.0, hy))
		var cliff_col: Color = rock_cliff.lerp(limestone, clampf(0.35 + strata * 4.5, 0.0, 0.85))
		var col: Color = beach_sand.lerp(cliff_col, smoothstep(1.8, 3.6, hy))
		col = col.lerp(veg, grass_t * (1.0 - slope_rock * 0.82))
		col = col.lerp(rock_dark, slope_rock * 0.42)
		return col.lightened(n + strata * 0.5)


func _build_island_stone_pier(parent: Node3D) -> void:
	# Place calm cove mission target right beside the pier end underwater
	var cove_x: float = -90.0
	var cove_z: float = -104.0
	var cove_y: float = _eval_single_island_height(cove_x, cove_z, ISLAND_DEFS[0])
	if cove_y < -15.0 or cove_y > -3.5:
		cove_y = OceanStreamer.sample_seabed_height(cove_x, cove_z, _world_seed)
	_island_cove_global = Vector3(cove_x, maxf(-16.5, cove_y), cove_z)

	# Protrudes SE from Fener Adası shoreline (-101, -117) toward (-90, -108)
	var pier := Node3D.new()
	pier.name = "FenerStonePier"
	pier.position = Vector3(-96.0, 0.0, -112.0)
	var dir := Vector2(45.0, 37.0).normalized()
	pier.rotation.y = atan2(dir.x, dir.y)
	parent.add_child(pier)

	if bool(_loaded_blender_assets.get("island_main", false)):
		# Visual stone jetty is sculpted inside oo_island_main.glb (FenerStoneJetty); keep invisible collider & night tip light
		_add_collider_box(pier, "StoneDeckCol", Vector3(0.0, -3.4, 0.0), Vector3(4.2, 9.6, 17.5))
		var ol_b := OmniLight3D.new()
		ol_b.position = Vector3(1.4, 4.6, 7.6)
		ol_b.light_color = Color(1.0, 0.84, 0.52)
		ol_b.light_energy = 0.2
		ol_b.omni_range = 16.0
		ol_b.shadow_enabled = false
		pier.add_child(ol_b)
		_harbor_lamp_lights.append(ol_b)
		return

	var stone_mat := PBRMat.get_concrete(Color(0.56, 0.54, 0.48), 0.35)
	var wood_mat := PBRMat.get_rock_material(Color(0.42, 0.28, 0.16), 0.55)

	_add_solid_box(pier, "StoneDeck", Vector3(0.0, -3.4, 0.0), Vector3(4.2, 9.6, 17.5), stone_mat)
	# Timber end bumper & mooring cleats
	_add_visual_box(pier, "WoodTrimL", Vector3(-1.95, 1.52, 0.0), Vector3(0.32, 0.24, 17.5), wood_mat)
	_add_visual_box(pier, "WoodTrimR", Vector3(1.95, 1.52, 0.0), Vector3(0.32, 0.24, 17.5), wood_mat)

	# Pier lantern post
	var steel_mat := PBRMat.get_brushed_metal(Color(0.24, 0.28, 0.30), 0.8, 0.35)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.10
	pole.height = 3.8
	_add_mesh_inst(pier, pole, Vector3(1.4, 3.3, 7.6), steel_mat)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(1.0, 0.88, 0.58)
	lmat.emission_enabled = true
	lmat.emission = Color(1.0, 0.82, 0.48)
	lmat.emission_energy_multiplier = 0.5
	var lsph := SphereMesh.new()
	lsph.radius = 0.20
	lsph.height = 0.40
	_add_mesh_inst(pier, lsph, Vector3(1.4, 5.25, 7.6), lmat)
	var ol := OmniLight3D.new()
	ol.position = Vector3(1.4, 5.15, 7.6)
	ol.light_color = Color(1.0, 0.84, 0.52)
	ol.light_energy = 0.2
	ol.omni_range = 14.0
	ol.shadow_enabled = false
	pier.add_child(ol)
	_harbor_lamp_mats.append(lmat)
	_harbor_lamp_lights.append(ol)


func _build_north_island_arch(parent: Node3D) -> void:
	# Dramatic white limestone coastal sea-stack arch off Kuzey Kayalık south cliff
	var arch := Node3D.new()
	arch.name = "KuzeyWhiteArch"
	arch.position = Vector3(156.0, 0.0, -206.0)
	arch.rotation.y = 0.48
	parent.add_child(arch)
	var lime_mat := PBRMat.get_rock_material(Color(0.84, 0.82, 0.76), 0.35)
	var pillar := ProcMesh.build_organic_boulder(2.8, 83, 1.85)
	_add_mesh_inst(arch, pillar, Vector3(-4.2, 2.2, 0.0), lime_mat)
	_add_mesh_inst(arch, pillar, Vector3(4.2, 2.4, 0.0), lime_mat)
	var top := _add_mesh_inst(arch, ProcMesh.build_organic_boulder(2.6, 97, 0.55), Vector3(0.0, 6.2, 0.0), lime_mat)
	top.scale = Vector3(2.4, 0.9, 1.0)


func _build_lighthouse() -> void:
	var lh := Node3D.new()
	lh.name = "FenerAdasiLighthouse"
	_world_root.add_child(lh)

	var lh_glb: Node3D = OOAssets.instantiate_glb("lighthouse")
	if lh_glb != null:
		_loaded_blender_assets["lighthouse"] = true
		# Exact flat summit pad height y_summit = 20.20 m on oo_island_main.glb (plinth extends down -2.20 m)
		lh.position = Vector3(-135.0, 20.20, -145.0)
		lh_glb.name = "LighthouseBlender"
		lh.add_child(lh_glb)

		# Solid cylinder collision for tower shaft + cottage collider
		var t_sb_b := StaticBody3D.new()
		t_sb_b.collision_layer = 1
		t_sb_b.collision_mask = 1
		var t_cs_b := CollisionShape3D.new()
		var t_sh_b := CylinderShape3D.new()
		t_sh_b.radius = 2.85
		t_sh_b.height = 20.5
		t_cs_b.shape = t_sh_b
		t_cs_b.position = Vector3(0.0, 9.5, 0.0)
		t_sb_b.add_child(t_cs_b)
		lh.add_child(t_sb_b)

		for wm in OOAssets.bind_emissive_mats_by_prefixes(lh_glb, PackedStringArray(["LighthouseWin_"]), Color(1.0, 0.86, 0.52), 0.18):
			_window_mats.append(wm)

		_lighthouse_pivot = OOAssets.find_exact(lh_glb, "LighthousePivot")
		if _lighthouse_pivot == null:
			_lighthouse_pivot = Node3D.new()
			_lighthouse_pivot.name = "RotatingBeacon"
			_lighthouse_pivot.position = Vector3(0.0, 18.80, 0.0)
			lh.add_child(_lighthouse_pivot)

		var lens_nd: Node3D = OOAssets.find_exact(lh_glb, "LighthouseLens")
		if lens_nd != null:
			_lighthouse_lens_mat = OOAssets.make_emissive_override_for_node(lens_nd, Color(1.0, 0.94, 0.72), Color(1.0, 0.88, 0.48), 3.2, true)
		else:
			_lighthouse_lens_mat = StandardMaterial3D.new()
			_lighthouse_lens_mat.albedo_color = Color(1.0, 0.94, 0.72)
			_lighthouse_lens_mat.emission_enabled = true
			_lighthouse_lens_mat.emission = Color(1.0, 0.88, 0.48)
			_lighthouse_lens_mat.emission_energy_multiplier = 3.2

		var cone_mesh_b: ArrayMesh = ProcMesh.build_volumetric_cone(0.55, 18.5, 145.0, 20)
		for yaw_bb in [0.0, PI]:
			var bm_b: ShaderMaterial = PBRMat.get_volumetric_beam_mat(Color(1.0, 0.90, 0.56, 1.0), 0.12, 0.35)
			var cmi_b := MeshInstance3D.new()
			cmi_b.mesh = cone_mesh_b
			cmi_b.rotation = Vector3(deg_to_rad(-8.5), yaw_bb, 0.0)
			cmi_b.material_override = bm_b
			cmi_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_lighthouse_pivot.add_child(cmi_b)
			_lighthouse_beam_mats.append(bm_b)

		_lighthouse_spot = SpotLight3D.new()
		_lighthouse_spot.position = Vector3(0.0, 0.0, -0.8)
		_lighthouse_spot.rotation = Vector3(deg_to_rad(-8.5), 0.0, 0.0)
		_lighthouse_spot.light_color = Color(1.0, 0.92, 0.64)
		_lighthouse_spot.light_energy = 1.2
		_lighthouse_spot.spot_range = 175.0
		_lighthouse_spot.spot_angle = 20.0
		_lighthouse_spot.spot_attenuation = 0.75
		_lighthouse_spot.shadow_enabled = false
		_lighthouse_pivot.add_child(_lighthouse_spot)
		return

	lh.position = Vector3(-135.0, 22.0, -145.0)
	var stone_mat := PBRMat.get_concrete(Color(0.58, 0.56, 0.52), 0.35)
	var white_mat := PBRMat.get_syntactic_foam(Color(0.95, 0.95, 0.93), 1.8)
	var red_mat := PBRMat.get_syntactic_foam(Color(0.86, 0.16, 0.14), 1.8)
	var iron_mat := PBRMat.get_brushed_metal(Color(0.16, 0.18, 0.20), 0.82, 0.32)

	# Heavy octagonal stone foundation sunk -3.5 m into hilltop so zero gap
	var plinth := CylinderMesh.new()
	plinth.top_radius = 3.25
	plinth.bottom_radius = 3.85
	plinth.height = 5.0
	plinth.radial_segments = 8
	_add_mesh_inst(lh, plinth, Vector3(0.0, -1.0, 0.0), stone_mat)

	# Keeper cottage beside tower base
	_add_solid_box(lh, "KeeperHouse", Vector3(5.2, 1.2, 2.6), Vector3(5.8, 3.6, 4.4), white_mat)
	_add_visual_box(lh, "KeeperRoof", Vector3(5.2, 3.25, 2.6), Vector3(6.4, 0.55, 5.0), red_mat)
	var kwin := _make_window_mat(Color(1.0, 0.86, 0.52))
	_add_visual_box(lh, "KeeperWin", Vector3(5.2, 1.6, 4.86), Vector3(1.8, 0.95, 0.12), kwin)

	# Solid cylinder collision for tower shaft
	var t_sb := StaticBody3D.new()
	t_sb.collision_layer = 1
	t_sb.collision_mask = 1
	var t_cs := CollisionShape3D.new()
	var t_sh := CylinderShape3D.new()
	t_sh.radius = 2.6
	t_sh.height = 17.5
	t_cs.shape = t_sh
	t_cs.position = Vector3(0.0, 8.2, 0.0)
	t_sb.add_child(t_cs)
	lh.add_child(t_sb)

	# 5 Alternating Red & White Tapered Bands (+23 m -> +35.8 m world = local +1.0..+13.8 m)
	var bands: int = 5
	var b_h: float = 2.56
	for bi in range(bands):
		var t0: float = float(bi) / float(bands)
		var t1: float = float(bi + 1) / float(bands)
		var r_bot: float = lerpf(2.88, 1.88, t0)
		var r_top: float = lerpf(2.88, 1.88, t1)
		var cyl := CylinderMesh.new()
		cyl.bottom_radius = r_bot
		cyl.top_radius = r_top
		cyl.height = b_h + 0.04
		cyl.radial_segments = 18
		var mat_b: Material = red_mat if (bi % 2 == 0) else white_mat
		_add_mesh_inst(lh, cyl, Vector3(0.0, 1.0 + (float(bi) + 0.5) * b_h, 0.0), mat_b)

	# Gallery deck & iron railing ring at local y = 13.8 (+35.8 m world)
	var deck := CylinderMesh.new()
	deck.top_radius = 2.45
	deck.bottom_radius = 2.15
	deck.height = 0.48
	deck.radial_segments = 18
	_add_mesh_inst(lh, deck, Vector3(0.0, 13.85, 0.0), iron_mat)

	var rail := TorusMesh.new()
	rail.inner_radius = 2.26
	rail.outer_radius = 2.38
	rail.rings = 20
	_add_mesh_inst(lh, rail, Vector3(0.0, 14.85, 0.0), iron_mat)

	# Lantern room glass housing (+36.0 -> +38.8 m world)
	var glass_mat := PBRMat.get_acrylic_glass()
	var lantern := CylinderMesh.new()
	lantern.top_radius = 1.62
	lantern.bottom_radius = 1.62
	lantern.height = 2.85
	lantern.radial_segments = 16
	_add_mesh_inst(lh, lantern, Vector3(0.0, 15.45, 0.0), glass_mat)

	# Red cupola dome roof + spire
	var dome := SphereMesh.new()
	dome.radius = 1.72
	dome.height = 2.4
	dome.radial_segments = 16
	_add_mesh_inst(lh, dome, Vector3(0.0, 16.75, 0.0), red_mat)

	var spire := CylinderMesh.new()
	spire.top_radius = 0.03
	spire.bottom_radius = 0.14
	spire.height = 2.2
	_add_mesh_inst(lh, spire, Vector3(0.0, 18.6, 0.0), iron_mat)

	# Rotating Golden Fresnel Lens + Dual Volumetric Beam Cones + SpotLight3D
	_lighthouse_pivot = Node3D.new()
	_lighthouse_pivot.name = "RotatingBeacon"
	_lighthouse_pivot.position = Vector3(0.0, 15.5, 0.0)
	lh.add_child(_lighthouse_pivot)

	_lighthouse_lens_mat = StandardMaterial3D.new()
	_lighthouse_lens_mat.albedo_color = Color(1.0, 0.94, 0.72)
	_lighthouse_lens_mat.emission_enabled = true
	_lighthouse_lens_mat.emission = Color(1.0, 0.88, 0.48)
	_lighthouse_lens_mat.emission_energy_multiplier = 3.2
	var core := SphereMesh.new()
	core.radius = 0.78
	core.height = 1.56
	_add_mesh_inst(_lighthouse_pivot, core, Vector3.ZERO, _lighthouse_lens_mat)

	var cone_mesh: ArrayMesh = ProcMesh.build_volumetric_cone(0.55, 18.5, 145.0, 20)
	for yaw_b in [0.0, PI]:
		var bm: ShaderMaterial = PBRMat.get_volumetric_beam_mat(Color(1.0, 0.90, 0.56, 1.0), 0.12, 0.35)
		var cmi := MeshInstance3D.new()
		cmi.mesh = cone_mesh
		cmi.rotation = Vector3(deg_to_rad(-8.5), yaw_b, 0.0)
		cmi.material_override = bm
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lighthouse_pivot.add_child(cmi)
		_lighthouse_beam_mats.append(bm)

	_lighthouse_spot = SpotLight3D.new()
	_lighthouse_spot.position = Vector3(0.0, 0.0, -0.8)
	_lighthouse_spot.rotation = Vector3(deg_to_rad(-8.5), 0.0, 0.0)
	_lighthouse_spot.light_color = Color(1.0, 0.92, 0.64)
	_lighthouse_spot.light_energy = 1.2
	_lighthouse_spot.spot_range = 175.0
	_lighthouse_spot.spot_angle = 20.0
	_lighthouse_spot.spot_attenuation = 0.75
	_lighthouse_spot.shadow_enabled = false
	_lighthouse_pivot.add_child(_lighthouse_spot)


# --- 3) Living Ships: MV Anatolia Freighter & Coastal Patrol Boat ---

func _build_mv_anatolia_freighter() -> void:
	var ship := Node3D.new()
	ship.name = "MV_Anatolia"
	ship.position = Vector3(FREIGHTER_POS_XZ.x, 0.0, FREIGHTER_POS_XZ.y)
	ship.rotation.y = deg_to_rad(FREIGHTER_YAW_DEG)
	_world_root.add_child(ship)
	_freighter_node = ship

	var black_mat := PBRMat.get_carbon_fiber(Color(0.08, 0.09, 0.10), 2.0)
	var ship_glb: Node3D = OOAssets.instantiate_glb("mv_anatolia")
	if ship_glb != null:
		_loaded_blender_assets["mv_anatolia"] = true
		ship_glb.name = "MVAnatoliaBlender"
		ship.add_child(ship_glb)

		for wm in OOAssets.bind_emissive_mats_by_prefixes(ship_glb, PackedStringArray(["ShipWin_"]), Color(1.0, 0.85, 0.52), 0.18):
			_window_mats.append(wm)

		_freighter_radar_bar = OOAssets.find_exact(ship_glb, "RadarBar")

		# Warm night cabin glow + wing/masthead navigation OmniLight3Ds
		var bridge_glow_b := OmniLight3D.new()
		bridge_glow_b.name = "BridgeWarmCabinLight"
		bridge_glow_b.position = Vector3(0.0, 10.1, 6.8)
		bridge_glow_b.light_color = Color(1.0, 0.84, 0.52)
		bridge_glow_b.light_energy = 0.25
		bridge_glow_b.omni_range = 18.0
		bridge_glow_b.shadow_enabled = false
		ship.add_child(bridge_glow_b)
		_ship_cabin_lights.append(bridge_glow_b)

		for nl_spec_b in [
			[Vector3(-3.96, 10.2, 8.2), Color(1.0, 0.22, 0.16)],
			[Vector3(3.96, 10.2, 8.2), Color(0.20, 1.0, 0.44)],
			[Vector3(0.0, 15.8, 9.4), Color(1.0, 0.96, 0.86)],
		]:
			var nl_b := OmniLight3D.new()
			nl_b.position = nl_spec_b[0] as Vector3
			nl_b.light_color = nl_spec_b[1] as Color
			nl_b.light_energy = 0.35
			nl_b.omni_range = 14.0
			nl_b.shadow_enabled = false
			ship.add_child(nl_b)
			_ship_cabin_lights.append(nl_b)

		# Heavy Anchor Chain descending from starboard bow hawsepipe straight to seabed
		var seabed_y_b: float = OceanStreamer.sample_seabed_height(FREIGHTER_POS_XZ.x, FREIGHTER_POS_XZ.y, _world_seed)
		var chain_top_y: float = -0.35
		var chain_len_b: float = maxf(8.0, chain_top_y - seabed_y_b)
		var chain_cyl_b := CylinderMesh.new()
		chain_cyl_b.top_radius = 0.13
		chain_cyl_b.bottom_radius = 0.13
		chain_cyl_b.height = chain_len_b
		_add_mesh_inst(ship, chain_cyl_b, Vector3(2.45, chain_top_y - chain_len_b * 0.5, -14.3), black_mat)
		_add_visual_box(ship, "AnchorShank", Vector3(2.45, seabed_y_b + 0.5, -14.3), Vector3(0.55, 1.6, 0.55), black_mat)
		_add_visual_box(ship, "AnchorFlukes", Vector3(2.45, seabed_y_b + 0.35, -14.3), Vector3(2.2, 0.48, 0.85), black_mat)

		# COLLIDERS STRICTLY ABOVE WATERLINE (-0.2 m .. +11.2 m) so ROV swims freely beneath -3.8 m keel!
		var sb_b := StaticBody3D.new()
		sb_b.name = "FreighterUpperCollider"
		sb_b.collision_layer = 1
		sb_b.collision_mask = 1
		var c_hull_b := CollisionShape3D.new()
		var b_hull_b := BoxShape3D.new()
		b_hull_b.size = Vector3(7.6, 4.6, 32.0)
		c_hull_b.shape = b_hull_b
		c_hull_b.position = Vector3(0.0, 2.1, 0.0) # bottom at y = -0.2 m!
		sb_b.add_child(c_hull_b)
		var c_sup_b := CollisionShape3D.new()
		var b_sup_b := BoxShape3D.new()
		b_sup_b.size = Vector3(6.6, 7.2, 7.2)
		c_sup_b.shape = b_sup_b
		c_sup_b.position = Vector3(0.0, 7.8, 9.8)
		sb_b.add_child(c_sup_b)
		ship.add_child(sb_b)
		return

	var antifoul_red := PBRMat.get_rusted_marine_steel(Color(0.68, 0.18, 0.14), 0.45)
	var hull_navy := PBRMat.get_rusted_marine_steel(Color(0.14, 0.22, 0.34), 0.42)
	var white_super := PBRMat.get_syntactic_foam(Color(0.92, 0.93, 0.91), 1.5)
	var orange_fun := PBRMat.get_syntactic_foam(Color(0.94, 0.42, 0.08), 1.8)
	var deck_mat := PBRMat.get_concrete(Color(0.28, 0.32, 0.34), 0.42)
	var steel_mat := PBRMat.get_brushed_metal(Color(0.24, 0.28, 0.32), 0.80, 0.34)

	# 1) Red anti-fouling LOWER hull extending down to -3.8 m underwater (VISUAL ONLY — open clearance for ROV!)
	var lower_mesh := ProcMesh.build_shipwreck_hull(34.0, 7.6, 3.95)
	var lower_mi := MeshInstance3D.new()
	lower_mi.name = "LowerAntifoulingHull"
	lower_mi.mesh = lower_mesh
	lower_mi.position = Vector3(0.0, -1.825, 0.0) # bottom keel at ~ -3.80 m
	lower_mi.material_override = antifoul_red
	ship.add_child(lower_mi)

	# 2) Dark navy freeboard hull ABOVE waterline (y = +0.15 .. +3.55 m)
	var upper_mesh := ProcMesh.build_shipwreck_hull(34.0, 7.8, 3.40)
	var upper_mi := MeshInstance3D.new()
	upper_mi.name = "UpperNavyHull"
	upper_mi.mesh = upper_mesh
	upper_mi.position = Vector3(0.0, 1.85, 0.0)
	upper_mi.material_override = hull_navy
	ship.add_child(upper_mi)

	# Realistic waterline rust / antifouling boot-top transition band + crisp Plimsoll stripe
	var boot_rust := PBRMat.get_rusted_marine_steel(Color(0.38, 0.24, 0.16), 0.82)
	var bio_slime := PBRMat.get_rusted_marine_steel(Color(0.24, 0.28, 0.18), 0.90)
	_add_visual_box(ship, "WaterlineBioBand", Vector3(0.0, -0.04, 0.2), Vector3(7.90, 0.34, 26.8), bio_slime)
	_add_visual_box(ship, "WaterlineRustBand", Vector3(0.0, 0.18, 0.2), Vector3(7.92, 0.22, 27.4), boot_rust)
	_add_visual_box(ship, "WaterlineStripe", Vector3(0.0, 0.34, 0.2), Vector3(7.94, 0.18, 27.6), white_super)
	# Cargo deck plate & raised bulwark coamings
	_add_visual_box(ship, "MainDeck", Vector3(0.0, 3.55, 1.2), Vector3(7.2, 0.28, 26.8), deck_mat)
	# Raised forecastle bow deck & hawsepipe anchor bolster plates
	_add_visual_box(ship, "Forecastle", Vector3(0.0, 4.15, -13.2), Vector3(6.2, 1.1, 6.2), hull_navy)
	for side_h in [-1.0, 1.0]:
		_add_visual_box(ship, "HawseRustPatch", Vector3(side_h * 2.55, 2.35, -13.4), Vector3(0.18, 1.65, 1.15), boot_rust)

	# Crisp Deck Safety Railings along port/starboard main deck, forecastle & bridge wings
	var rail_mat := white_super
	for side_r in [-1.0, 1.0]:
		var rx: float = side_r * 3.52
		# Main cargo deck top & mid horizontal rails (z = -10.2..+6.2)
		_add_visual_box(ship, "DeckRailTop", Vector3(rx, 4.46, -2.0), Vector3(0.06, 0.06, 16.4), rail_mat)
		_add_visual_box(ship, "DeckRailMid", Vector3(rx, 4.06, -2.0), Vector3(0.05, 0.05, 16.4), rail_mat)
		for sz_r in [-10.0, -7.2, -4.4, -1.6, 1.2, 4.0, 6.2]:
			_add_visual_box(ship, "RailPost", Vector3(rx, 4.08, sz_r), Vector3(0.06, 0.82, 0.06), rail_mat)
		# Forecastle perimeter railings
		_add_visual_box(ship, "FcsRailTop", Vector3(side_r * 2.95, 5.42, -13.2), Vector3(0.06, 0.06, 5.8), rail_mat)
		_add_visual_box(ship, "FcsRailMid", Vector3(side_r * 2.95, 5.04, -13.2), Vector3(0.05, 0.05, 5.8), rail_mat)
		for fz_r in [-15.8, -13.2, -10.6]:
			_add_visual_box(ship, "FcsPost", Vector3(side_r * 2.95, 5.08, fz_r), Vector3(0.06, 0.74, 0.06), rail_mat)
		# Bridge wing safety guardrails
		_add_visual_box(ship, "WingRailF", Vector3(side_r * 3.20, 11.12, 7.86), Vector3(1.1, 0.06, 0.06), rail_mat)
		_add_visual_box(ship, "WingRailS", Vector3(side_r * 3.68, 11.12, 9.6), Vector3(0.06, 0.06, 3.5), rail_mat)
		_add_visual_box(ship, "WingPost", Vector3(side_r * 3.68, 10.88, 7.9), Vector3(0.06, 0.54, 0.06), rail_mat)
		_add_visual_box(ship, "WingPostAft", Vector3(side_r * 3.68, 10.88, 11.3), Vector3(0.06, 0.54, 0.06), rail_mat)
	# Bow front railing bar
	_add_visual_box(ship, "FcsBowRail", Vector3(0.0, 5.42, -16.0), Vector3(5.9, 0.06, 0.06), rail_mat)

	# Stacked Shipping Containers forward of bridge
	var c_colors: Array[Color] = [
		Color(0.88, 0.36, 0.12),
		Color(0.12, 0.44, 0.68),
		Color(0.14, 0.56, 0.50),
		Color(0.76, 0.20, 0.18),
	]
	for row_z in [-7.6, -1.2]:
		for side_x in [-1.55, 1.55]:
			var ci: int = int(absf(row_z + side_x * 2.0)) % c_colors.size()
			var cmat := PBRMat.get_rusted_marine_steel(c_colors[ci], 0.7)
			_add_visual_box(ship, "DeckCont", Vector3(side_x, 4.9, row_z), Vector3(2.44, 2.45, 5.8), cmat)
			if row_z < -4.0:
				var cmat2 := PBRMat.get_rusted_marine_steel(c_colors[(ci + 1) % c_colors.size()], 0.7)
				_add_visual_box(ship, "DeckCont2", Vector3(side_x, 7.38, row_z), Vector3(2.44, 2.45, 5.8), cmat2)

	# White Aft Bridge Superstructure (y = 3.6 .. 11.2 m)
	_add_visual_box(ship, "SuperTier1", Vector3(0.0, 5.1, 9.8), Vector3(6.4, 2.8, 7.2), white_super)
	_add_visual_box(ship, "SuperTier2", Vector3(0.0, 7.6, 10.1), Vector3(5.6, 2.2, 5.4), white_super)
	_add_visual_box(ship, "Wheelhouse", Vector3(0.0, 9.7, 9.6), Vector3(7.4, 1.9, 3.6), white_super) # Wide bridge wings!

	# Lit cabin & panoramic bridge windows with warm night cabin glow
	var win_mat := _make_window_mat(Color(1.0, 0.85, 0.52))
	_add_visual_box(ship, "BridgeWinF", Vector3(0.0, 9.95, 7.75), Vector3(6.6, 0.72, 0.12), win_mat)
	_add_visual_box(ship, "BridgeWinL", Vector3(-3.74, 9.95, 9.55), Vector3(0.10, 0.68, 2.9), win_mat)
	_add_visual_box(ship, "BridgeWinR", Vector3(3.74, 9.95, 9.55), Vector3(0.10, 0.68, 2.9), win_mat)
	_add_visual_box(ship, "BridgeWinAft", Vector3(0.0, 9.95, 11.44), Vector3(4.6, 0.62, 0.10), win_mat)
	_add_visual_box(ship, "CabinWinL", Vector3(-3.24, 5.5, 9.8), Vector3(0.10, 0.65, 5.0), win_mat)
	_add_visual_box(ship, "CabinWinR", Vector3(3.24, 5.5, 9.8), Vector3(0.10, 0.65, 5.0), win_mat)
	_add_visual_box(ship, "Tier2WinF", Vector3(0.0, 7.8, 7.36), Vector3(4.2, 0.68, 0.12), win_mat)
	_add_visual_box(ship, "Tier2WinL", Vector3(-2.84, 7.8, 10.1), Vector3(0.10, 0.58, 3.6), win_mat)
	_add_visual_box(ship, "Tier2WinR", Vector3(2.84, 7.8, 10.1), Vector3(0.10, 0.58, 3.6), win_mat)

	var bridge_glow := OmniLight3D.new()
	bridge_glow.name = "BridgeWarmCabinLight"
	bridge_glow.position = Vector3(0.0, 10.1, 6.8)
	bridge_glow.light_color = Color(1.0, 0.84, 0.52)
	bridge_glow.light_energy = 0.25
	bridge_glow.omni_range = 18.0
	bridge_glow.shadow_enabled = false
	ship.add_child(bridge_glow)
	_ship_cabin_lights.append(bridge_glow)

	# Orange Funnel w/ black top cap
	var funnel := CylinderMesh.new()
	funnel.top_radius = 0.88
	funnel.bottom_radius = 1.15
	funnel.height = 3.2
	_add_mesh_inst(ship, funnel, Vector3(0.0, 10.6, 12.2), orange_fun)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.90
	cap.bottom_radius = 0.90
	cap.height = 0.55
	_add_mesh_inst(ship, cap, Vector3(0.0, 12.25, 12.2), black_mat)

	# Main Navigation & Radar Mast + Cross Yardarm + Rotating Radar Scanner Bar + Forward Jackstaff
	var mast := CylinderMesh.new()
	mast.top_radius = 0.10
	mast.bottom_radius = 0.22
	mast.height = 4.9
	_add_mesh_inst(ship, mast, Vector3(0.0, 13.05, 9.4), steel_mat)
	_add_visual_box(ship, "MastYardarm", Vector3(0.0, 13.65, 9.4), Vector3(3.6, 0.10, 0.10), steel_mat)
	_freighter_radar_bar = _add_visual_box(ship, "RadarBar", Vector3(0.0, 14.35, 9.4), Vector3(2.8, 0.18, 0.24), white_super)
	# Forward bow navigation foremast
	var f_mast := CylinderMesh.new()
	f_mast.top_radius = 0.055
	f_mast.bottom_radius = 0.10
	f_mast.height = 3.6
	_add_mesh_inst(ship, f_mast, Vector3(0.0, 6.45, -15.3), white_super)

	# Port Red / Starboard Green / White Masthead & Bow Anchor Navigation Lights
	var p_red := PBRMat.get_emissive_led(Color(1.0, 0.18, 0.14), 4.2)
	var s_grn := PBRMat.get_emissive_led(Color(0.18, 1.0, 0.42), 4.2)
	var m_wht := PBRMat.get_emissive_led(Color(1.0, 0.98, 0.90), 4.2)
	var nav_s := SphereMesh.new()
	nav_s.radius = 0.22
	nav_s.height = 0.44
	_add_mesh_inst(ship, nav_s, Vector3(-3.75, 10.4, 8.6), p_red)
	_add_mesh_inst(ship, nav_s, Vector3(3.75, 10.4, 8.6), s_grn)
	_add_mesh_inst(ship, nav_s, Vector3(0.0, 15.55, 9.4), m_wht)
	_add_mesh_inst(ship, nav_s, Vector3(0.0, 8.35, -15.3), m_wht)
	# Yardarm port/starboard signal lamps
	var nav_sm := SphereMesh.new()
	nav_sm.radius = 0.14
	nav_sm.height = 0.28
	_add_mesh_inst(ship, nav_sm, Vector3(-1.75, 13.78, 9.4), p_red)
	_add_mesh_inst(ship, nav_sm, Vector3(1.75, 13.78, 9.4), s_grn)
	# Subtle night-visible navigation OmniLights on wings & masthead
	for nl_spec in [
		[Vector3(-3.95, 10.5, 8.5), Color(1.0, 0.22, 0.16)],
		[Vector3(3.95, 10.5, 8.5), Color(0.20, 1.0, 0.44)],
		[Vector3(0.0, 15.7, 9.4), Color(1.0, 0.96, 0.86)],
	]:
		var nl := OmniLight3D.new()
		nl.position = nl_spec[0] as Vector3
		nl.light_color = nl_spec[1] as Color
		nl.light_energy = 0.35
		nl.omni_range = 14.0
		nl.shadow_enabled = false
		ship.add_child(nl)
		_ship_cabin_lights.append(nl)

	# Heavy Anchor Chain descending straight to seabed (starboard bow)
	var seabed_y: float = OceanStreamer.sample_seabed_height(FREIGHTER_POS_XZ.x, FREIGHTER_POS_XZ.y, _world_seed)
	var chain_len: float = maxf(10.0, 2.5 - seabed_y)
	var chain_cyl := CylinderMesh.new()
	chain_cyl.top_radius = 0.14
	chain_cyl.bottom_radius = 0.14
	chain_cyl.height = chain_len
	_add_mesh_inst(ship, chain_cyl, Vector3(2.4, 2.5 - chain_len * 0.5, -14.2), black_mat)
	# Heavy anchor crown resting on seabed
	_add_visual_box(ship, "AnchorShank", Vector3(2.4, seabed_y + 0.5, -14.2), Vector3(0.55, 1.6, 0.55), black_mat)
	_add_visual_box(ship, "AnchorFlukes", Vector3(2.4, seabed_y + 0.35, -14.2), Vector3(2.2, 0.48, 0.85), black_mat)

	# COLLIDERS STRICTLY ABOVE WATERLINE (-0.2 m .. +11.2 m) so ROV swims freely beneath hull bottom (-3.8 m)!
	var sb := StaticBody3D.new()
	sb.name = "FreighterUpperCollider"
	sb.collision_layer = 1
	sb.collision_mask = 1
	var c_hull := CollisionShape3D.new()
	var b_hull := BoxShape3D.new()
	b_hull.size = Vector3(7.6, 4.6, 32.0)
	c_hull.shape = b_hull
	c_hull.position = Vector3(0.0, 2.1, 0.0) # bottom at y = -0.2 m!
	sb.add_child(c_hull)
	var c_sup := CollisionShape3D.new()
	var b_sup := BoxShape3D.new()
	b_sup.size = Vector3(6.6, 7.2, 7.2)
	c_sup.shape = b_sup
	c_sup.position = Vector3(0.0, 7.8, 9.8)
	sb.add_child(c_sup)
	ship.add_child(sb)


func _build_patrol_lane_samples() -> void:
	_patrol_samples.clear()
	var n: int = PATROL_WAYPOINTS.size()
	var subdiv: int = 24
	for i in range(n):
		var p0: Vector2 = PATROL_WAYPOINTS[(i - 1 + n) % n]
		var p1: Vector2 = PATROL_WAYPOINTS[i]
		var p2: Vector2 = PATROL_WAYPOINTS[(i + 1) % n]
		var p3: Vector2 = PATROL_WAYPOINTS[(i + 2) % n]
		for s in range(subdiv):
			var t: float = float(s) / float(subdiv)
			_patrol_samples.append(_catmull_rom_v2(p0, p1, p2, p3, t))


func _catmull_rom_v2(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2: float = t * t
	var t3: float = t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _sample_patrol_pos(u_norm: float) -> Vector2:
	var sz: int = _patrol_samples.size()
	if sz == 0:
		return Vector2(-25.0, -75.0)
	var fu: float = fposmod(u_norm, 1.0) * float(sz)
	var i0: int = int(floor(fu)) % sz
	var i1: int = (i0 + 1) % sz
	return _patrol_samples[i0].lerp(_patrol_samples[i1], fu - floor(fu))


func _build_patrol_boat() -> void:
	var pb := Node3D.new()
	pb.name = "SahilDevriyePatrolBoat"
	_world_root.add_child(pb)
	_patrol_node = pb

	var pb_glb: Node3D = OOAssets.instantiate_glb("patrol_boat")
	var using_glb: bool = (pb_glb != null)
	if using_glb:
		_loaded_blender_assets["patrol_boat"] = true
		pb_glb.name = "PatrolBoatBlender"
		pb.add_child(pb_glb)
		for wm in OOAssets.bind_emissive_mats_by_prefixes(pb_glb, PackedStringArray(["ShipWin_"]), Color(0.92, 0.95, 1.0), 0.18):
			_window_mats.append(wm)
		_patrol_beacon_pivot = OOAssets.find_exact(pb_glb, "PatrolBeaconPivot")
	else:
		var white_mat := PBRMat.get_syntactic_foam(Color(0.95, 0.96, 0.97), 2.0)
		var orange_mat := PBRMat.get_syntactic_foam(Color(0.96, 0.34, 0.08), 2.0)
		var navy_mat := PBRMat.get_syntactic_foam(Color(0.10, 0.24, 0.44), 2.0)
		var steel_mat := PBRMat.get_brushed_metal(Color(0.32, 0.36, 0.40), 0.78, 0.30)

		# Sleek 9.2 m Coast Guard cutter hull
		var hull_mi := MeshInstance3D.new()
		hull_mi.mesh = ProcMesh.build_shipwreck_hull(9.2, 2.95, 1.85)
		hull_mi.position = Vector3(0.0, 0.45, 0.0)
		hull_mi.material_override = white_mat
		pb.add_child(hull_mi)

		# Vivid orange diagonal SAR identification stripe & blue deck
		_add_visual_box(pb, "SarStripe", Vector3(0.0, 0.72, -1.2), Vector3(3.02, 0.52, 2.4), orange_mat)
		_add_visual_box(pb, "Deck", Vector3(0.0, 1.38, 0.0), Vector3(2.45, 0.16, 7.2), navy_mat)

		# Swept pilot cabin & tinted/lit windows
		_add_visual_box(pb, "Cabin", Vector3(0.0, 2.15, 0.45), Vector3(2.05, 1.45, 3.6), white_super_fallback(white_mat))
		var win_mat := _make_window_mat(Color(0.92, 0.95, 1.0))
		_add_visual_box(pb, "WinF", Vector3(0.0, 2.38, -1.36), Vector3(1.75, 0.58, 0.10), win_mat)

		# Radar arch & rotating amber/blue patrol strobe bar
		_patrol_beacon_pivot = Node3D.new()
		_patrol_beacon_pivot.position = Vector3(0.0, 3.15, 0.85)
		pb.add_child(_patrol_beacon_pivot)
		_add_visual_box(_patrol_beacon_pivot, "Mast", Vector3(0.0, 0.25, 0.0), Vector3(0.24, 0.55, 0.24), steel_mat)
		var strobe_a := PBRMat.get_emissive_led(Color(1.0, 0.58, 0.12), 4.0)
		var strobe_b := PBRMat.get_emissive_led(Color(0.18, 0.58, 1.0), 4.0)
		var sm := SphereMesh.new()
		sm.radius = 0.18
		sm.height = 0.36
		_add_mesh_inst(_patrol_beacon_pivot, sm, Vector3(-0.34, 0.52, 0.0), strobe_a)
		_add_mesh_inst(_patrol_beacon_pivot, sm, Vector3(0.34, 0.52, 0.0), strobe_b)

		# Port/Starboard nav lights
		var p_red := PBRMat.get_emissive_led(Color(1.0, 0.18, 0.14), 3.6)
		var s_grn := PBRMat.get_emissive_led(Color(0.16, 1.0, 0.42), 3.6)
		var ns := SphereMesh.new()
		ns.radius = 0.13
		ns.height = 0.26
		_add_mesh_inst(pb, ns, Vector3(-1.38, 1.58, -0.5), p_red)
		_add_mesh_inst(pb, ns, Vector3(1.38, 1.58, -0.5), s_grn)

	# Translucent white foaming stern wake V-streak trailing behind boat (+Z)
	_patrol_wake_mat = StandardMaterial3D.new()
	_patrol_wake_mat.albedo_color = Color(0.92, 0.97, 1.0, 0.42)
	_patrol_wake_mat.emission_enabled = true
	_patrol_wake_mat.emission = Color(0.85, 0.95, 1.0)
	_patrol_wake_mat.emission_energy_multiplier = 0.32
	_patrol_wake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_patrol_wake_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_patrol_wake_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var wake_z: float = 13.6 if using_glb else 12.2
	for side in [-1.0, 1.0]:
		var wake_m := PlaneMesh.new()
		wake_m.size = Vector2(0.95, 16.0)
		var wm := MeshInstance3D.new()
		wm.mesh = wake_m
		wm.position = Vector3(side * 1.45, -0.02, wake_z)
		wm.rotation.y = side * 0.14
		wm.material_override = _patrol_wake_mat
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pb.add_child(wm)

	# Soft hull collider above waterline
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(3.2, 2.1, 11.4) if using_glb else Vector3(2.8, 1.9, 8.6)
	cs.shape = bx
	cs.position = Vector3(0.0, 0.85, 0.0)
	sb.add_child(cs)
	pb.add_child(sb)

	_step_patrol_boat(0.0, 0.0, 0.25, 0.0, 0.0)


func white_super_fallback(m: Material) -> Material:
	return m


func _step_patrol_boat(dt: float, sim_time: float, wave_amp: float, ox: float, oz: float) -> void:
	if _patrol_node == null or not is_instance_valid(_patrol_node) or _patrol_samples.is_empty():
		return
	# ~14 kt cruising loop (~105 s per grand circuit)
	_patrol_u = fposmod(_patrol_u + dt * 0.0095, 1.0)
	var p_now: Vector2 = _sample_patrol_pos(_patrol_u)
	var p_next: Vector2 = _sample_patrol_pos(_patrol_u + 0.004)
	var fwd := (p_next - p_now).normalized()
	var yaw: float = atan2(-fwd.x, -fwd.y) # Local -Z is bow!
	var wy: float = _wave_h(p_now.x - ox, p_now.y - oz, sim_time, wave_amp)

	_patrol_pos_global = Vector3(p_now.x, wy, p_now.y)
	_patrol_yaw_rad = yaw
	_patrol_node.position = _patrol_pos_global
	_patrol_node.rotation = Vector3(
		sin(sim_time * 1.6) * 0.035 - 0.03,
		yaw,
		cos(sim_time * 1.3) * 0.055
	)
	if _patrol_beacon_pivot != null and is_instance_valid(_patrol_beacon_pivot):
		_patrol_beacon_pivot.rotation.y = sim_time * 5.2
	if _patrol_wake_mat != null:
		_patrol_wake_mat.albedo_color.a = 0.34 + 0.12 * sin(sim_time * 3.1)


# --- 4) SS Marmara Sunken Wreck w/ TRUE Open Drivable Interior ---

func _build_ss_marmara_wreck() -> void:
	var seabed_y: float = OceanStreamer.sample_seabed_height(WRECK_POS_XZ.x, WRECK_POS_XZ.y, _world_seed)
	var wreck := Node3D.new()
	wreck.name = "SS_Marmara_Wreck"
	wreck.position = Vector3(WRECK_POS_XZ.x, seabed_y - 0.08, WRECK_POS_XZ.y)
	wreck.rotation = Vector3(0.0, deg_to_rad(WRECK_YAW_DEG), deg_to_rad(WRECK_ROLL_DEG))
	_world_root.add_child(wreck)
	_wreck_node = wreck

	var wreck_glb: Node3D = OOAssets.instantiate_glb("ss_marmara_wreck")
	if wreck_glb != null:
		_loaded_blender_assets["ss_marmara_wreck"] = true
		wreck_glb.name = "SSMarmaraBlender"
		wreck.add_child(wreck_glb)

		# Exact 6 hollow-corridor invisible colliders preserving 5.0 m wide x 3.6 m tall x 22 m open drivable interior!
		_add_collider_box(wreck, "HoldFloor", Vector3(0.0, 0.30, 0.0), Vector3(6.8, 0.60, 22.0))
		_add_collider_box(wreck, "PortWall", Vector3(-2.95, 2.40, 0.0), Vector3(0.90, 3.60, 22.0))
		_add_collider_box(wreck, "StarboardWall", Vector3(2.95, 2.40, 0.0), Vector3(0.90, 3.60, 22.0))
		_add_collider_box(wreck, "FwdRoof", Vector3(0.0, 4.475, -7.2), Vector3(6.8, 0.55, 7.6))
		_add_collider_box(wreck, "AftRoof", Vector3(0.0, 4.475, 7.2), Vector3(6.8, 0.55, 7.6))
		_add_collider_box(wreck, "WreckBridge", Vector3(0.0, 6.25, 7.4), Vector3(4.8, 3.0, 4.4))
	else:
		var rust_hull := PBRMat.get_rusted_marine_steel(Color(0.38, 0.29, 0.24), 0.48).duplicate() as StandardMaterial3D
		rust_hull.roughness = 0.88
		rust_hull.metallic = 0.22
		var rust_dark := PBRMat.get_rusted_marine_steel(Color(0.22, 0.20, 0.19), 0.58).duplicate() as StandardMaterial3D
		rust_dark.roughness = 0.92
		rust_dark.metallic = 0.18
		var rib_mat := PBRMat.get_rusted_marine_steel(Color(0.32, 0.26, 0.22), 0.65).duplicate() as StandardMaterial3D
		rib_mat.roughness = 0.86
		rib_mat.metallic = 0.24

		_add_solid_box(wreck, "HoldFloor", Vector3(0.0, 0.30, 0.0), Vector3(6.8, 0.60, 22.0), rust_dark)
		_add_solid_box(wreck, "PortWall", Vector3(-2.95, 2.40, 0.0), Vector3(0.90, 3.60, 22.0), rust_hull)
		_add_solid_box(wreck, "StarboardWall", Vector3(2.95, 2.40, 0.0), Vector3(0.90, 3.60, 22.0), rust_hull)
		_add_solid_box(wreck, "FwdRoof", Vector3(0.0, 4.475, -7.2), Vector3(6.8, 0.55, 7.6), rust_hull)
		_add_solid_box(wreck, "AftRoof", Vector3(0.0, 4.475, 7.2), Vector3(6.8, 0.55, 7.6), rust_hull)

		for side in [-1.0, 1.0]:
			var cheek := _add_visual_box(wreck, "BowCheek", Vector3(side * 2.95, 2.4, -12.6), Vector3(0.65, 3.8, 3.8), rust_hull)
			cheek.rotation.y = side * -0.26

		for rz in [-9.0, -5.5, -2.0, 2.0, 5.5, 9.0]:
			_add_visual_box(wreck, "RibL", Vector3(-2.36, 2.40, rz), Vector3(0.24, 3.5, 0.28), rib_mat)
			_add_visual_box(wreck, "RibR", Vector3(2.36, 2.40, rz), Vector3(0.24, 3.5, 0.28), rib_mat)
			if absf(rz) > 3.5:
				_add_visual_box(wreck, "RibTop", Vector3(0.0, 4.06, rz), Vector3(4.9, 0.24, 0.28), rib_mat)

		_add_visual_box(wreck, "HatchCoamL", Vector3(-2.65, 4.95, 0.0), Vector3(0.35, 0.65, 7.2), rust_dark)
		_add_visual_box(wreck, "HatchCoamR", Vector3(2.65, 4.95, 0.0), Vector3(0.35, 0.65, 7.2), rust_dark)

		_add_solid_box(wreck, "WreckBridge", Vector3(0.0, 6.25, 7.4), Vector3(4.8, 3.0, 4.4), rust_hull)
		var fun := CylinderMesh.new()
		fun.top_radius = 0.68
		fun.bottom_radius = 0.85
		fun.height = 3.2
		var fmi := _add_mesh_inst(wreck, fun, Vector3(0.0, 8.6, 8.4), rust_dark)
		fmi.rotation.z = deg_to_rad(14.0)

	# Volumetric sunlit breach light shafts streaming through open cargo hatch & breached bow arch!
	var hatch_shaft_mesh: ArrayMesh = ProcMesh.build_volumetric_cone(0.55, 2.45, 7.4, 20)
	var hatch_shafts: Array[Array] = [
		[Vector3(-0.35, 6.9, -2.1), Vector3(deg_to_rad(-79.0), deg_to_rad(14.0), 0.0), Color(0.46, 0.90, 0.96, 1.0), 0.24],
		[Vector3(0.20, 7.1, 0.35), Vector3(deg_to_rad(-82.0), deg_to_rad(-10.0), 0.0), Color(0.52, 0.94, 0.98, 1.0), 0.26],
		[Vector3(-0.15, 6.8, 2.35), Vector3(deg_to_rad(-78.0), deg_to_rad(12.0), 0.0), Color(0.42, 0.86, 0.95, 1.0), 0.22],
	]
	for hs in hatch_shafts:
		var sm_w: ShaderMaterial = PBRMat.get_volumetric_beam_mat(hs[2] as Color, float(hs[3]), 0.30)
		var sh_mi := MeshInstance3D.new()
		sh_mi.name = "WreckSunShaft"
		sh_mi.mesh = hatch_shaft_mesh
		sh_mi.position = hs[0] as Vector3
		sh_mi.rotation = hs[1] as Vector3
		sh_mi.material_override = sm_w
		sh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wreck.add_child(sh_mi)
		_wreck_shaft_mats.append(sm_w)

	# Angled volumetric breach shaft entering the open bow arch toward the forward treasure bay
	var bow_shaft_mesh: ArrayMesh = ProcMesh.build_volumetric_cone(0.65, 2.65, 8.2, 20)
	var bow_sm: ShaderMaterial = PBRMat.get_volumetric_beam_mat(Color(0.42, 0.88, 0.94, 1.0), 0.20, 0.28)
	var bow_mi := MeshInstance3D.new()
	bow_mi.name = "WreckBowBreachShaft"
	bow_mi.mesh = bow_shaft_mesh
	bow_mi.position = Vector3(-0.3, 4.9, -12.2)
	bow_mi.rotation = Vector3(deg_to_rad(-34.0), PI, 0.0) # Slants downward (+Z into hold, -Y toward floor)
	bow_mi.material_override = bow_sm
	bow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wreck.add_child(bow_mi)
	_wreck_shaft_mats.append(bow_sm)

	# Sunken reflective escape / bioluminescent guide strips along lower inner bulkheads for crystal-clear depth perception!
	var guide_teal := StandardMaterial3D.new()
	guide_teal.albedo_color = Color(0.24, 0.92, 0.88)
	guide_teal.emission_enabled = true
	guide_teal.emission = Color(0.18, 0.88, 0.86)
	guide_teal.emission_energy_multiplier = 2.0
	guide_teal.roughness = 0.25
	_wreck_guide_mats.append(guide_teal)

	var guide_amber := StandardMaterial3D.new()
	guide_amber.albedo_color = Color(1.0, 0.72, 0.22)
	guide_amber.emission_enabled = true
	guide_amber.emission = Color(1.0, 0.66, 0.16)
	guide_amber.emission_energy_multiplier = 2.0
	guide_amber.roughness = 0.25
	_wreck_guide_mats.append(guide_amber)

	for gz in [-9.6, -7.2, -4.0, -0.5, 3.2, 6.8, 9.6]:
		var strip_m: StandardMaterial3D = guide_amber if absf(gz) > 8.5 else guide_teal
		for side_g in [-1.0, 1.0]:
			var st_mi := _add_visual_box(wreck, "HoldGuideStrip", Vector3(side_g * 2.47, 0.96, gz), Vector3(0.05, 0.09, 1.65), strip_m)
			st_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Subtle deck edge chevron reflector markers along hold floor
			var fl_mi := _add_visual_box(wreck, "FloorGuideMark", Vector3(side_g * 1.92, 0.615, gz), Vector3(0.18, 0.03, 0.45), strip_m)
			fl_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Sunken caged emergency bulkhead lanterns framing Bow Arch, Stern Arch & Upper Hatch entrances
	var em_sph := SphereMesh.new()
	em_sph.radius = 0.11
	em_sph.height = 0.22
	for l_pos in [
		Vector3(-2.32, 3.72, -10.6),
		Vector3(2.32, 3.72, -10.6),
		Vector3(-2.32, 3.72, 10.6),
		Vector3(2.32, 3.72, 10.6),
		Vector3(-2.45, 4.65, -3.2),
		Vector3(2.45, 4.65, 3.2),
	]:
		var gmi := _add_mesh_inst(wreck, em_sph, l_pos, guide_amber if absf(l_pos.z) > 9.0 else guide_teal)
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Soft 3-zone cyan-teal & sunlit ambient bounce lights inside cargo hold (readable, atmospheric, zero glare!)
	var hold_lights: Array[Array] = [
		[Vector3(0.0, 2.9, 0.0), Color(0.36, 0.88, 0.90), 2.5, 14.5],
		[Vector3(-0.2, 2.3, -6.2), Color(0.42, 0.82, 0.78), 1.9, 12.0],
		[Vector3(0.2, 2.4, 6.2), Color(0.26, 0.78, 0.86), 1.8, 12.0],
	]
	for hl in hold_lights:
		var ol_w := OmniLight3D.new()
		ol_w.position = hl[0] as Vector3
		ol_w.light_color = hl[1] as Color
		ol_w.light_energy = float(hl[2])
		ol_w.omni_range = float(hl[3])
		ol_w.shadow_enabled = false
		wreck.add_child(ol_w)

	# Exterior strobe near stern bridge
	var st_mat := PBRMat.get_emissive_led(Color(1.0, 0.26, 0.14), 3.4)
	var st_s := SphereMesh.new()
	st_s.radius = 0.22
	st_s.height = 0.44
	_add_mesh_inst(wreck, st_s, Vector3(0.0, 7.95, 5.2), st_mat)

	# Compute exact interior center in permanent global coordinates
	_wreck_interior_global = wreck.transform * Vector3(0.0, 2.2, 0.0)

	# Overhead Surface Salvage Marker Buoy
	_wreck_buoy = Node3D.new()
	_wreck_buoy.name = "SSMarmaraSurfaceBuoy"
	_wreck_buoy.position = Vector3(WRECK_POS_XZ.x, 0.0, WRECK_POS_XZ.y)
	_world_root.add_child(_wreck_buoy)
	var wb_glb: Node3D = OOAssets.instantiate_glb("wreck_buoy")
	if wb_glb != null:
		_loaded_blender_assets["wreck_buoy"] = true
		wb_glb.name = "WreckBuoyBlender"
		_wreck_buoy.add_child(wb_glb)
		var wb_dome: Node3D = OOAssets.find_exact(wb_glb, "WreckBuoy_BeaconDome")
		if wb_dome != null:
			OOAssets.make_emissive_override_for_node(wb_dome, Color(1.0, 0.72, 0.18), Color(1.0, 0.72, 0.18), 3.6, true)
	else:
		var b_orange := PBRMat.get_syntactic_foam(Color(0.98, 0.56, 0.08), 2.5)
		var b_white := PBRMat.get_syntactic_foam(Color(0.94, 0.96, 0.98), 2.5)
		var cyl_f := CylinderMesh.new()
		cyl_f.top_radius = 0.72
		cyl_f.bottom_radius = 0.88
		cyl_f.height = 0.85
		_add_mesh_inst(_wreck_buoy, cyl_f, Vector3(0.0, 0.05, 0.0), b_orange)
		var cyl_m := CylinderMesh.new()
		cyl_m.top_radius = 0.08
		cyl_m.bottom_radius = 0.15
		cyl_m.height = 2.8
		_add_mesh_inst(_wreck_buoy, cyl_m, Vector3(0.0, 1.65, 0.0), b_white)
		var b_lamp := PBRMat.get_emissive_led(Color(1.0, 0.72, 0.18), 3.6)
		var bl := SphereMesh.new()
		bl.radius = 0.22
		bl.height = 0.44
		_add_mesh_inst(_wreck_buoy, bl, Vector3(0.0, 3.12, 0.0), b_lamp)


# --- 5) Dubalı Yarış & Slalom Pisti (8 Gates, ~409 m Loop, Competition Splits & Buoy Graze) ---

func _build_slalom_track() -> void:
	var track := Node3D.new()
	track.name = "SlalomCourse"
	_world_root.add_child(track)

	var red_mat := PBRMat.get_syntactic_foam(Color(0.88, 0.15, 0.13), 2.5)
	var grn_mat := PBRMat.get_syntactic_foam(Color(0.11, 0.68, 0.32), 2.5)
	var wht_mat := PBRMat.get_syntactic_foam(Color(0.95, 0.96, 0.98), 2.5)
	var collar_mat := PBRMat.get_syntactic_foam(Color(0.92, 0.94, 0.96), 3.0)
	var steel_mat := PBRMat.get_brushed_metal(Color(0.76, 0.80, 0.84), 0.88, 0.24, 2.0)
	var dark_rubber := PBRMat.get_carbon_fiber(Color(0.09, 0.10, 0.11), 2.4)

	var n: int = SLALOM_CENTERS.size()
	for i in range(n):
		var c: Vector2 = SLALOM_CENTERS[i]
		var prev_c: Vector2 = SLALOM_CENTERS[(i - 1 + n) % n]
		var next_c: Vector2 = SLALOM_CENTERS[(i + 1) % n]
		var fwd: Vector2 = (next_c - prev_c).normalized()
		var right: Vector2 = Vector2(-fwd.y, fwd.x) # Screen XZ: forward rotated +90 deg = right!
		var half_w: float = SLALOM_GATE_WIDTH_M * 0.5
		var port_xz: Vector2 = c - right * half_w
		var stbd_xz: Vector2 = c + right * half_w

		var p_built: Dictionary = _build_race_buoy(track, "SlalomPort_%d" % i, port_xz, red_mat, wht_mat, collar_mat, steel_mat, dark_rubber, true, i + 1)
		var s_built: Dictionary = _build_race_buoy(track, "SlalomStbd_%d" % i, stbd_xz, grn_mat, wht_mat, collar_mat, steel_mat, dark_rubber, false, i + 1)

		_slalom_gates.append({
			"idx": i,
			"center": c,
			"fwd": fwd,
			"right": right,
			"yaw": atan2(-fwd.x, -fwd.y),
			"port_xz": port_xz,
			"stbd_xz": stbd_xz,
			"port_node": p_built["node"],
			"stbd_node": s_built["node"],
			"port_led_mat": p_built["led_mat"],
			"stbd_led_mat": s_built["led_mat"],
			"port_graze_cd": 0.0,
			"stbd_graze_cd": 0.0,
			"port_rock_ang": 0.0,
			"stbd_rock_ang": 0.0,
			"port_rock_vel": 0.0,
			"stbd_rock_vel": 0.0,
			"port_rock_dir": Vector2(1.0, 0.0),
			"stbd_rock_dir": Vector2(1.0, 0.0),
			"phase": float(i) * 0.85,
		})

	# Active NEXT Gate Indicator:
	#   1) Two slim tapered 2.4 m inflatable race pylons / chevron flag masts flanking the active buoys
	#   2) Subtle translucent floating directional chevron arrow (~1.12 m wide, alpha 0.38) hovering ~1.6 m above center
	#   3) Subtle waterline gate rings & synced active strobe OmniLights
	_slalom_active_ring = Node3D.new()
	_slalom_active_ring.name = "ActiveSlalomGateBeacon"
	track.add_child(_slalom_active_ring)

	_slalom_chevron_mat = StandardMaterial3D.new()
	_slalom_chevron_mat.albedo_color = Color(0.20, 0.96, 0.88, 0.38)
	_slalom_chevron_mat.emission_enabled = true
	_slalom_chevron_mat.emission = Color(0.24, 0.98, 0.88)
	_slalom_chevron_mat.emission_energy_multiplier = 2.4
	_slalom_chevron_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slalom_chevron_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_slalom_chevron_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_slalom_chevron_node = Node3D.new()
	_slalom_chevron_node.name = "ActiveGateChevron"
	_slalom_chevron_node.position = Vector3(0.0, 1.60, 0.0)
	_slalom_active_ring.add_child(_slalom_chevron_node)

	var chev_mi := MeshInstance3D.new()
	chev_mi.name = "DirectionalChevronMesh"
	chev_mi.mesh = _slalom_chevron_mesh
	chev_mi.material_override = _slalom_chevron_mat
	chev_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_slalom_chevron_node.add_child(chev_mi)

	# Slim tapered 2.4 m race pylons w/ high-contrast racing chevron pennants flanking the active gate
	var pylon_stripe_mat := PBRMat.get_hazard_stripe(Color(1.0, 0.78, 0.14), Color(0.09, 0.12, 0.16), 2.4)
	var flag_mat := StandardMaterial3D.new()
	flag_mat.albedo_color = Color(1.0, 0.76, 0.14)
	flag_mat.emission_enabled = true
	flag_mat.emission = Color(1.0, 0.68, 0.12)
	flag_mat.emission_energy_multiplier = 1.15
	flag_mat.roughness = 0.42
	flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_slalom_active_halo_mat = StandardMaterial3D.new()
	_slalom_active_halo_mat.albedo_color = Color(1.0, 0.80, 0.22, 0.30)
	_slalom_active_halo_mat.emission_enabled = true
	_slalom_active_halo_mat.emission = Color(1.0, 0.76, 0.18)
	_slalom_active_halo_mat.emission_energy_multiplier = 1.9
	_slalom_active_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slalom_active_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var pylon_cyl := CylinderMesh.new()
	pylon_cyl.bottom_radius = 0.095
	pylon_cyl.top_radius = 0.028
	pylon_cyl.height = 2.40
	pylon_cyl.radial_segments = 12

	var halo_tor := TorusMesh.new()
	halo_tor.inner_radius = 0.50
	halo_tor.outer_radius = 0.62
	halo_tor.rings = 24

	# Tapered triangular racing pennant mesh
	var pen_st := SurfaceTool.new()
	pen_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	pen_st.add_vertex(Vector3(0.0, 0.18, 0.0))
	pen_st.add_vertex(Vector3(0.0, -0.18, 0.0))
	pen_st.add_vertex(Vector3(0.0, 0.02, 0.68))
	pen_st.generate_normals()
	var pennant_mesh: ArrayMesh = pen_st.commit()

	for side in [-1.0, 1.0]:
		var buoy_x: float = side * SLALOM_GATE_WIDTH_M * 0.5
		# Subtle waterline halo around active buoy
		var h_mi := _add_mesh_inst(_slalom_active_ring, halo_tor, Vector3(buoy_x, 0.06, 0.0), _slalom_active_halo_mat)
		h_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 2.5 m checkered inflatable race pylon / flag mast tucked just outside each active buoy
		var pylon_x: float = buoy_x + side * 0.58
		var py_glb: Node3D = OOAssets.instantiate_glb("slalom_pylon")
		if py_glb != null:
			_loaded_blender_assets["slalom_pylon"] = true
			py_glb.name = "SlalomPylonBlender_%s" % ("P" if side < 0.0 else "S")
			py_glb.position = Vector3(pylon_x, 0.0, 0.0)
			_slalom_active_ring.add_child(py_glb)
			var pen_nd: Node3D = OOAssets.find_exact(py_glb, "SlalomPylon_RacingPennant")
			if pen_nd != null:
				_slalom_pylon_flags.append(pen_nd)
		else:
			var p_mi := _add_mesh_inst(_slalom_active_ring, pylon_cyl, Vector3(pylon_x, 1.18, 0.0), pylon_stripe_mat)
			p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

			var flag_pivot := Node3D.new()
			flag_pivot.name = "RacePennantPivot"
			flag_pivot.position = Vector3(pylon_x, 2.20, 0.0)
			_slalom_active_ring.add_child(flag_pivot)
			var f_mi := _add_mesh_inst(flag_pivot, pennant_mesh, Vector3.ZERO, flag_mat)
			f_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_slalom_pylon_flags.append(flag_pivot)

		# Synced active strobe light right at the active gate's buoy beacons
		var sl := OmniLight3D.new()
		sl.position = Vector3(buoy_x, 2.22 if bool(_loaded_blender_assets.get("race_buoy_port", false)) else 1.50, 0.0)
		sl.light_color = Color(1.0, 0.80, 0.24)
		sl.light_energy = 2.4
		sl.omni_range = 10.0
		sl.shadow_enabled = false
		_slalom_active_ring.add_child(sl)
		_slalom_active_strobe_lights.append(sl)


func _build_race_buoy(
	parent: Node3D,
	bname: String,
	gxz: Vector2,
	body_mat: Material,
	white_mat: Material,
	collar_mat: Material,
	steel_mat: Material,
	rubber_mat: Material,
	is_port: bool,
	gate_num: int
) -> Dictionary:
	var b := Node3D.new()
	b.name = bname
	b.position = Vector3(gxz.x, 0.0, gxz.y)
	parent.add_child(b)

	var base_col: Color = Color(1.0, 0.24, 0.16) if is_port else Color(0.18, 0.96, 0.46)
	var rb_key: String = "race_buoy_port" if is_port else "race_buoy_stbd"
	var rb_glb: Node3D = OOAssets.instantiate_glb(rb_key)
	var led_mat: StandardMaterial3D = null
	var lbl_y: float = 1.72
	if rb_glb != null:
		_loaded_blender_assets[rb_key] = true
		rb_glb.name = "RaceBuoyBlender"
		b.add_child(rb_glb)
		var dome_nd: Node3D = OOAssets.find_exact(rb_glb, "BuoyStrobeDome")
		led_mat = OOAssets.make_emissive_override_for_node(dome_nd, base_col, base_col, 1.2, true)
		lbl_y = 2.42
	else:
		# Submerged ballast skirt so buoy never looks detached on wave troughs
		var skirt := CylinderMesh.new()
		skirt.top_radius = 0.26
		skirt.bottom_radius = 0.14
		skirt.height = 0.42
		skirt.radial_segments = 12
		_add_mesh_inst(b, skirt, Vector3(0.0, -0.22, 0.0), rubber_mat)

		var collar := TorusMesh.new()
		collar.inner_radius = 0.24
		collar.outer_radius = 0.38
		collar.rings = 16
		_add_mesh_inst(b, collar, Vector3(0.0, 0.05, 0.0), collar_mat)

		var base := CylinderMesh.new()
		base.top_radius = 0.24
		base.bottom_radius = 0.30
		base.height = 0.34
		base.radial_segments = 14
		_add_mesh_inst(b, base, Vector3(0.0, 0.17, 0.0), body_mat)

		var stripe1 := CylinderMesh.new()
		stripe1.top_radius = 0.20
		stripe1.bottom_radius = 0.24
		stripe1.height = 0.20
		stripe1.radial_segments = 14
		_add_mesh_inst(b, stripe1, Vector3(0.0, 0.44, 0.0), white_mat)

		var upper := CylinderMesh.new()
		upper.top_radius = 0.12
		upper.bottom_radius = 0.20
		upper.height = 0.42
		upper.radial_segments = 14
		_add_mesh_inst(b, upper, Vector3(0.0, 0.75, 0.0), body_mat)

		var lift_ring := TorusMesh.new()
		lift_ring.inner_radius = 0.055
		lift_ring.outer_radius = 0.075
		var lr_mi := _add_mesh_inst(b, lift_ring, Vector3(0.25, 0.28, 0.0), steel_mat)
		lr_mi.rotation_degrees = Vector3(0.0, 90.0, 0.0)

		var mast_stem := CylinderMesh.new()
		mast_stem.top_radius = 0.028
		mast_stem.bottom_radius = 0.045
		mast_stem.height = 0.38
		mast_stem.radial_segments = 10
		_add_mesh_inst(b, mast_stem, Vector3(0.0, 1.13, 0.0), steel_mat)

		var ref_a := _add_visual_box(b, "RadarRefA", Vector3(0.0, 1.14, 0.0), Vector3(0.22, 0.22, 0.016), steel_mat)
		ref_a.rotation.z = PI * 0.25
		var ref_b := _add_visual_box(b, "RadarRefB", Vector3(0.0, 1.14, 0.0), Vector3(0.016, 0.22, 0.22), steel_mat)
		ref_b.rotation.x = PI * 0.25

		led_mat = StandardMaterial3D.new()
		led_mat.albedo_color = base_col
		led_mat.emission_enabled = true
		led_mat.emission = base_col
		led_mat.emission_energy_multiplier = 1.2
		led_mat.roughness = 0.12

		var lamp_base := CylinderMesh.new()
		lamp_base.top_radius = 0.068
		lamp_base.bottom_radius = 0.075
		lamp_base.height = 0.06
		_add_mesh_inst(b, lamp_base, Vector3(0.0, 1.33, 0.0), rubber_mat)

		var lamp := SphereMesh.new()
		lamp.radius = 0.078
		lamp.height = 0.156
		var lmi := _add_mesh_inst(b, lamp, Vector3(0.0, 1.40, 0.0), led_mat)
		lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Crisp compact gate number label above buoy
	var lbl := Label3D.new()
	lbl.text = str(gate_num)
	lbl.font_size = 56
	lbl.pixel_size = 0.0075
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = Color(0.98, 0.99, 1.0)
	lbl.outline_modulate = Color(0.05, 0.08, 0.12)
	lbl.outline_size = 9
	lbl.position = Vector3(0.0, lbl_y, 0.0)
	b.add_child(lbl)

	return {
		"node": b,
		"led_mat": led_mat,
	}


func _step_slalom_track(dt: float, sim_time: float, wave_amp: float, vessel_pos: Vector3, ox: float, oz: float) -> void:
	var n: int = _slalom_gates.size()
	if n == 0:
		return

	if _gate_cooldown_s > 0.0:
		_gate_cooldown_s = maxf(0.0, _gate_cooldown_s - dt)
	if _lap_complete_flash_s > 0.0:
		_lap_complete_flash_s = maxf(0.0, _lap_complete_flash_s - dt)
	if _lap_running:
		_lap_raw_time_s += dt
		lap_time_s = _lap_raw_time_s + _slalom_penalty_s
	elif _slalom_penalty_s > 0.0:
		_pre_start_graze_age_s += dt
		if _pre_start_graze_age_s > 4.0:
			_slalom_penalty_s = 0.0
			_slalom_buoy_grazes = 0
			lap_time_s = 0.0

	var v_global := Vector3(vessel_pos.x + ox, vessel_pos.y, vessel_pos.z + oz)
	var v_xz := Vector2(v_global.x, v_global.z)
	var cur_idx: int = clampi(gate_idx, 0, n - 1)
	var cur_g: Dictionary = _slalom_gates[cur_idx]
	var gc: Vector2 = cur_g["center"] as Vector2

	# Active & immediately adjacent gates for buoy-graze checks
	var approaching_or_active: bool = _lap_running or (v_xz.distance_to(gc) < 28.0)
	var prev_idx: int = (cur_idx - 1 + n) % n
	var next_idx: int = (cur_idx + 1) % n

	# Crisp double-flash strobe pattern for active next gate LEDs
	var strobe_cycle: float = fmod(sim_time, 1.15)
	var strobe_on: bool = (strobe_cycle < 0.14) or (strobe_cycle >= 0.24 and strobe_cycle < 0.38)
	var active_amber := Color(1.0, 0.78, 0.18)
	var active_cyan := Color(0.24, 0.98, 0.94)
	var active_strobe_col: Color = active_cyan if (strobe_cycle >= 0.24 and strobe_cycle < 0.38) else active_amber
	var passed_green := Color(0.16, 0.96, 0.52)
	var dim_red := Color(0.94, 0.22, 0.16)
	var dim_grn := Color(0.16, 0.86, 0.42)

	# 1) Animate all 16 slalom race buoys, update strobe LED states & evaluate buoy-graze detection
	for gi in range(n):
		var gd: Dictionary = _slalom_gates[gi]
		var phase: float = float(gd["phase"])
		var pxz: Vector2 = gd["port_xz"] as Vector2
		var sxz: Vector2 = gd["stbd_xz"] as Vector2
		var p_node: Node3D = gd["port_node"] as Node3D
		var s_node: Node3D = gd["stbd_node"] as Node3D

		var p_cd: float = maxf(0.0, float(gd["port_graze_cd"]) - dt)
		var s_cd: float = maxf(0.0, float(gd["stbd_graze_cd"]) - dt)
		var p_ang: float = float(gd["port_rock_ang"])
		var p_vel: float = float(gd["port_rock_vel"])
		var p_dir: Vector2 = gd["port_rock_dir"] as Vector2
		var s_ang: float = float(gd["stbd_rock_ang"])
		var s_vel: float = float(gd["stbd_rock_vel"])
		var s_dir: Vector2 = gd["stbd_rock_dir"] as Vector2

		# Buoy-graze check on active & immediately adjacent gates when racing or approaching gate
		if approaching_or_active and absf(v_global.y) < 4.5 and (gi == cur_idx or gi == prev_idx or gi == next_idx):
			if p_cd <= 0.0 and v_xz.distance_to(pxz) < SLALOM_BUOY_GRAZE_RADIUS_M:
				p_cd = SLALOM_BUOY_GRAZE_COOLDOWN_S
				p_dir = (pxz - v_xz).normalized() if pxz.distance_squared_to(v_xz) > 1e-4 else Vector2(1.0, 0.0)
				p_vel += 5.4
				_record_slalom_buoy_graze(gi)
			if s_cd <= 0.0 and v_xz.distance_to(sxz) < SLALOM_BUOY_GRAZE_RADIUS_M:
				s_cd = SLALOM_BUOY_GRAZE_COOLDOWN_S
				s_dir = (sxz - v_xz).normalized() if sxz.distance_squared_to(v_xz) > 1e-4 else Vector2(-1.0, 0.0)
				s_vel += 5.4
				_record_slalom_buoy_graze(gi)

		# Spring-damper rocking recovery for grazed buoys
		if dt > 0.0:
			var sub_dt: float = minf(dt, 0.05)
			p_vel += (-22.0 * p_ang - 3.6 * p_vel) * sub_dt
			p_ang = clampf(p_ang + p_vel * sub_dt, -0.58, 0.58)
			s_vel += (-22.0 * s_ang - 3.6 * s_vel) * sub_dt
			s_ang = clampf(s_ang + s_vel * sub_dt, -0.58, 0.58)

		gd["port_graze_cd"] = p_cd
		gd["stbd_graze_cd"] = s_cd
		gd["port_rock_ang"] = p_ang
		gd["port_rock_vel"] = p_vel
		gd["port_rock_dir"] = p_dir
		gd["stbd_rock_ang"] = s_ang
		gd["stbd_rock_vel"] = s_vel
		gd["stbd_rock_dir"] = s_dir

		if p_node != null and is_instance_valid(p_node):
			p_node.position = Vector3(pxz.x, _wave_h(pxz.x - ox, pxz.y - oz, sim_time, wave_amp), pxz.y)
			p_node.rotation = Vector3(
				sin(sim_time * 1.4 + phase) * 0.08 + p_dir.y * p_ang,
				0.0,
				cos(sim_time * 1.1 + phase) * 0.08 - p_dir.x * p_ang
			)
		if s_node != null and is_instance_valid(s_node):
			s_node.position = Vector3(sxz.x, _wave_h(sxz.x - ox, sxz.y - oz, sim_time, wave_amp), sxz.y)
			s_node.rotation = Vector3(
				sin(sim_time * 1.3 + phase + 0.7) * 0.08 + s_dir.y * s_ang,
				0.0,
				cos(sim_time * 1.2 + phase + 0.7) * 0.08 - s_dir.x * s_ang
			)

		# Update per-buoy strobe LED visual state: Active (amber/cyan strobe) / Passed (steady green) / Upcoming (subtle red/green)
		var p_led: StandardMaterial3D = gd.get("port_led_mat") as StandardMaterial3D
		var s_led: StandardMaterial3D = gd.get("stbd_led_mat") as StandardMaterial3D
		var is_passed_gate: bool = (_lap_running and gi < cur_idx) or (_lap_complete_flash_s > 0.0)
		var is_active_gate: bool = (gi == cur_idx) and (_lap_complete_flash_s <= 0.0)
		if is_active_gate:
			var a_e: float = 5.4 if strobe_on else 1.25
			if p_led != null:
				p_led.albedo_color = active_strobe_col
				p_led.emission = active_strobe_col
				p_led.emission_energy_multiplier = a_e
			if s_led != null:
				s_led.albedo_color = active_strobe_col
				s_led.emission = active_strobe_col
				s_led.emission_energy_multiplier = a_e
		elif is_passed_gate:
			if p_led != null:
				p_led.albedo_color = passed_green
				p_led.emission = passed_green
				p_led.emission_energy_multiplier = 2.0
			if s_led != null:
				s_led.albedo_color = passed_green
				s_led.emission = passed_green
				s_led.emission_energy_multiplier = 2.0
		else:
			var up_pulse: float = 0.85 + 0.25 * sin(sim_time * 1.8 + phase)
			if p_led != null:
				p_led.albedo_color = dim_red
				p_led.emission = dim_red
				p_led.emission_energy_multiplier = 1.05 * up_pulse
			if s_led != null:
				s_led.albedo_color = dim_grn
				s_led.emission = dim_grn
				s_led.emission_energy_multiplier = 1.05 * up_pulse

	# 2) Position sleek race pylons & translucent floating directional chevron at NEXT gate
	if _slalom_active_ring != null and is_instance_valid(_slalom_active_ring):
		var wy_c: float = _wave_h(gc.x - ox, gc.y - oz, sim_time, wave_amp)
		_slalom_active_ring.position = Vector3(gc.x, wy_c, gc.y)
		_slalom_active_ring.rotation.y = float(cur_g["yaw"])
		if _slalom_chevron_node != null and is_instance_valid(_slalom_chevron_node):
			_slalom_chevron_node.position = Vector3(0.0, 1.60 + sin(sim_time * 2.6) * 0.12, sin(sim_time * 2.6) * -0.10)
		if _slalom_chevron_mat != null:
			var c_pulse: float = 0.82 + 0.18 * sin(sim_time * 3.8)
			_slalom_chevron_mat.albedo_color.a = 0.34 + 0.08 * c_pulse
			_slalom_chevron_mat.emission_energy_multiplier = 2.4 * c_pulse
		if _slalom_active_halo_mat != null:
			_slalom_active_halo_mat.emission_energy_multiplier = 2.6 if strobe_on else 1.15
		for fi in range(_slalom_pylon_flags.size()):
			var fp: Node3D = _slalom_pylon_flags[fi]
			if is_instance_valid(fp):
				fp.rotation.y = sin(sim_time * 5.2 + float(fi) * 1.1) * 0.22
		for sl in _slalom_active_strobe_lights:
			if is_instance_valid(sl):
				sl.light_color = active_strobe_col
				sl.light_energy = (3.4 if strobe_on else 0.45) * lerpf(0.6, 1.35, maxf(_night_01, _fog_01))

	# 3) Check gate crossing in permanent global coordinates
	var cur_fwd_dir: Vector2 = cur_g["fwd"] as Vector2
	var cur_right_dir: Vector2 = cur_g["right"] as Vector2
	var rel_cur := Vector2(v_global.x - gc.x, v_global.z - gc.y)
	var lat_cur: float = absf(rel_cur.dot(cur_right_dir))
	var fwd_cur: float = rel_cur.dot(cur_fwd_dir)
	var half_gate_tol: float = SLALOM_GATE_WIDTH_M * 0.5 + 1.5

	var passed: bool = false
	if _gate_cooldown_s <= 0.0 and lat_cur <= half_gate_tol and absf(v_global.y) < 6.0:
		if absf(fwd_cur) <= 3.5:
			passed = true
		elif _has_prev_vessel_pos:
			var rel_prev := Vector2(_prev_vessel_global.x - gc.x, _prev_vessel_global.z - gc.y)
			var fwd_prev: float = rel_prev.dot(cur_fwd_dir)
			var step_d: float = rel_cur.distance_to(rel_prev)
			if step_d <= 28.0 and ((fwd_prev < 0.0 and fwd_cur >= 0.0) or (fwd_prev > 0.0 and fwd_cur <= 0.0)):
				passed = true

	if passed:
		var passed_idx: int = gate_idx
		var lap_completed: bool = false
		if passed_idx == 0 and not _lap_running:
			_lap_running = true
			_lap_raw_time_s = 0.0
			_current_lap_splits.clear()
			_last_split_delta_s = 0.0
			_has_split_delta = false
			lap_time_s = _slalom_penalty_s

		var split_time_s: float = _lap_raw_time_s + _slalom_penalty_s
		while _current_lap_splits.size() <= passed_idx:
			_current_lap_splits.append(split_time_s)
		_current_lap_splits[passed_idx] = split_time_s

		var prev_vessel_best: float = get_vessel_best_lap(_active_vessel_id)
		var best_splits_arr: Array = _vessel_best_splits.get(_active_vessel_id, []) as Array
		var delta_s: float = 0.0
		var has_delta: bool = false
		if passed_idx < best_splits_arr.size() and prev_vessel_best > 0.0:
			delta_s = split_time_s - float(best_splits_arr[passed_idx])
			has_delta = true
		elif passed_idx == n - 1 and prev_vessel_best > 0.0:
			delta_s = maxf(split_time_s, 0.01) - prev_vessel_best
			has_delta = true
		_last_split_delta_s = delta_s
		_has_split_delta = has_delta

		if passed_idx == n - 1:
			lap_completed = true
			laps_completed += 1
			var final_lap_s: float = maxf(split_time_s, 0.01)
			last_lap_s = final_lap_s
			if prev_vessel_best <= 0.0 or final_lap_s < prev_vessel_best:
				_vessel_best_laps[_active_vessel_id] = final_lap_s
				_vessel_best_splits[_active_vessel_id] = _current_lap_splits.duplicate()
			best_lap_s = get_vessel_best_lap(_active_vessel_id)
			_lap_raw_time_s = 0.0
			lap_time_s = 0.0
			_slalom_penalty_s = 0.0
			_slalom_buoy_grazes = 0
			_pre_start_graze_age_s = 0.0
			_lap_running = false
			_lap_complete_flash_s = 3.0
			gate_idx = 0
			_gate_cooldown_s = 0.15
			slalom_split_recorded.emit(passed_idx, n, final_lap_s, delta_s, _active_vessel_id, best_lap_s)
			slalom_gate_passed.emit(passed_idx, n, final_lap_s, true, best_lap_s)
		else:
			gate_idx = passed_idx + 1
			_gate_cooldown_s = 0.15
			if _slalom_active_ring != null and is_instance_valid(_slalom_active_ring):
				var nxt_g: Dictionary = _slalom_gates[clampi(gate_idx, 0, n - 1)]
				var ngc: Vector2 = nxt_g["center"] as Vector2
				_slalom_active_ring.position = Vector3(ngc.x, _wave_h(ngc.x - ox, ngc.y - oz, sim_time, wave_amp), ngc.y)
				_slalom_active_ring.rotation.y = float(nxt_g["yaw"])
			slalom_split_recorded.emit(passed_idx, n, split_time_s, delta_s, _active_vessel_id, prev_vessel_best)
			slalom_gate_passed.emit(passed_idx, n, split_time_s, false, best_lap_s)

	_prev_vessel_global = v_global
	_has_prev_vessel_pos = true


func _record_slalom_buoy_graze(grazed_gate_idx: int) -> void:
	_slalom_penalty_s += SLALOM_BUOY_GRAZE_PENALTY_S
	_slalom_buoy_grazes += 1
	if _lap_running:
		lap_time_s = _lap_raw_time_s + _slalom_penalty_s
	else:
		_pre_start_graze_age_s = 0.0
		lap_time_s = _slalom_penalty_s
	slalom_buoy_grazed.emit(grazed_gate_idx, SLALOM_BUOY_GRAZE_PENALTY_S)


# --- Tiny Geometry Helpers ---

func _make_window_mat(col: Color) -> StandardMaterial3D:
	var wm := StandardMaterial3D.new()
	wm.albedo_color = col.darkened(0.35)
	wm.emission_enabled = true
	wm.emission = col
	wm.emission_energy_multiplier = 0.18
	wm.roughness = 0.10
	wm.metallic = 0.35
	_window_mats.append(wm)
	return wm


func _add_visual_box(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_collider_box(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = sz
	cs.shape = bx
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


func _add_solid_box(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 1
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = sz
	cs.shape = bx
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


func _add_mesh_inst(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot_vec: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot_vec
	mi.material_override = mat
	parent.add_child(mi)
	return mi
