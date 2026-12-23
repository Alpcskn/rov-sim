class_name UnderwaterWorld
extends Node3D

## High-detail PBR 5-zone abyssal underwater ROV arena & physics environment:
##   - Sculpted 96x96 seabed with Voronoi caustics + sand-ripple normal shader
##   - Multi-directional Gerstner water surface with underwater Snell's Window
##   - Volumetric sunlit god-rays, dark abyssal atmosphere (zero cartoon blue!)
##   - Sculpted Research Catamaran + glowing green TMS Garage
##   - Rusted biofouled Offshore Jacket Rig, Pipeline Valves, Detailed Shipwreck
##   - 35+ procedural displaced seafloor boulders, swaying kelp & sculpted vertex-animated fish schools
##   - 3 Hydrothermal Black Smoker Vents emitting live thermal plumes & upward buoyancy currents!
##   - 3D spatially-varying fluid velocity field (depth shear + wave orbitals + rig eddies + vent updrafts)

enum EnvironmentProfile {
	OPEN_SEA = 0,
	NIGHT_DIVE = 1,
	TURBID_LAKE = 2,
	COASTAL_REEF = 3,
	TEST_POOL = 4,
}

const DIVE_SITES: Array[Dictionary] = [
	{
		"id": "baslangic",
		"short_name": "Başlangıç",
		"title": "Başlangıç — Açık Deniz Arenası",
		"subtitle": "240×210 m · 42 m derinlik · 8 görev · Açık Deniz",
		"default_profile": EnvironmentProfile.OPEN_SEA,
		"water_size": Vector2(240.0, 210.0),
		"water_pos": Vector3(0.0, 0.0, -60.0),
		"water_subdiv": Vector2i(72, 64),
		"max_tether_m": 185.0,
	},
	{
		"id": "havuz",
		"short_name": "Havuz",
		"title": "Havuz — Test & Eğitim",
		"subtitle": "34×22 m · Kademeli -3.8 / -6.5 m · 6 numune · Tatlı su",
		"default_profile": EnvironmentProfile.TEST_POOL,
		"water_size": Vector2(33.92, 21.92),
		"water_pos": Vector3(0.0, 0.0, 0.0),
		"water_subdiv": Vector2i(32, 24),
		"max_tether_m": 45.0,
	},
	{
		"id": "baraj_dalisi",
		"short_name": "Baraj Dalışı",
		"title": "Baraj Dalışı — Dallanan Penstock & Batık Orman",
		"subtitle": "170×150 m · Ø 3.2 m dallanan boru · 11 inceleme hedefi",
		"default_profile": EnvironmentProfile.TURBID_LAKE,
		"water_size": Vector2(170.0, 166.0),
		"water_pos": Vector3(0.0, 0.0, -35.0),
		"water_subdiv": Vector2i(64, 56),
		"max_tether_m": 160.0,
	},
	{
		"id": "abisal_cukur",
		"short_name": "Abisal Çukur",
		"title": "Abisal Çukur — 350 m Mariana Basınç Testi",
		"subtitle": "140×140 m · -18 / -105 / -215 / -345 m kademeler · 1028 kg/m³",
		"default_profile": EnvironmentProfile.NIGHT_DIVE,
		"water_size": Vector2(140.0, 140.0),
		"water_pos": Vector3(0.0, 0.0, 0.0),
		"water_subdiv": Vector2i(48, 48),
		"max_tether_m": 390.0,
	},
]

static var active_dive_site_id: String = "baslangic"

var dive_site_id: String = "baslangic"
var is_using_glb: bool = false
var has_blackbox: bool = true
var spawn_pos_world: Vector3 = Vector3(0.0, -2.2, 1.2)
var spawn_yaw_deg: float = 0.0
var maintenance_pos_world: Vector3 = Vector3(0.0, -2.05, 2.4)
var drop_zone_positions: Array[Vector3] = []
var site_inspection_targets: Array[Dictionary] = []
var line_waypoints: Array[Vector3] = []
var pipe_waypoints: Array[Vector3] = []

var env_profile: int = EnvironmentProfile.OPEN_SEA
var current_field: OceanCurrentField = OceanCurrentField.new()
var env_node: WorldEnvironment
var sun_light: DirectionalLight3D
var bounce_light: DirectionalLight3D
var water_surface_mesh: MeshInstance3D
var _water_plane_mesh: PlaneMesh = null
var _sky_mat: ShaderMaterial = null
var _water_mat: ShaderMaterial
var _seabed_mat: ShaderMaterial
var _god_ray_mat: ShaderMaterial
var _last_turbidity: float = 0.16
var marine_snow: GPUParticles3D
var _god_rays_root: Node3D
var _site_root: Node3D = null
var _site_glb_root: Node3D = null

var ring_nodes: Array[Node3D] = []
var ring_positions: Array[Vector3] = []
var leak_nodes: Array[Node3D] = []
var leak_positions: Array[Vector3] = []
var vent_positions: Array[Vector3] = []
var deep_station_pos: Vector3 = Vector3(4.0, -25.0, -48.0)
var deep_station_marker: MeshInstance3D
var tms_dock_pos: Vector3 = Vector3(0.0, -2.05, 2.4)
var dock_zone_pos: Vector3 = Vector3(0.0, -2.05, 2.4)
var dock_zone_radius: float = 3.6
var world_border_bounds: AABB = AABB(Vector3(-65.0, -34.0, -82.0), Vector3(130.0, 37.0, 108.0))
var world_markers_enabled: bool = true
var _border_root: Node3D = null
var _border_mat: ShaderMaterial = null
var _dock_ring_mesh: MeshInstance3D = null

var interactables: Array[Node3D] = []
var recovery_basket_pos: Vector3 = Vector3(2.6, -7.42, -3.2)
var recovered_items: Array[String] = []
var blackbox_pos: Vector3 = Vector3(2.4, -29.8, -45.5)
var sealed_valves_count: int = 0
var wave_amplitude_m: float = 0.14

var tether_anchor_world: Vector3 = Vector3(0.0, -1.66, 1.82)
var catamaran_service_pos: Vector3 = Vector3(0.0, -0.85, 3.0)
var hazards: HazardsManager = null
var launch_rig_rids: Array[RID] = []

var _kelp_material: ShaderMaterial = null
var _fish_schools: Array[Dictionary] = []
var _sim_time: float = 0.0


static func get_dive_site_meta(site_id: String) -> Dictionary:
	for entry in DIVE_SITES:
		if str(entry["id"]) == site_id:
			return entry
	return DIVE_SITES[0]


func get_spawn_pos() -> Vector3:
	return spawn_pos_world


func get_spawn_yaw_deg() -> float:
	return spawn_yaw_deg


func _add_site_child(n: Node) -> void:
	if _site_root != null and is_instance_valid(_site_root):
		_site_root.add_child(n)
	else:
		add_child(n)


func _ready() -> void:
	_setup_environment()
	_setup_water_surface()
	_setup_sun_god_rays()
	_setup_marine_snow()
	hazards = HazardsManager.new()
	hazards.name = "HazardsManager"
	add_child(hazards)
	load_dive_site("baslangic")


func load_dive_site(site_id: String) -> bool:
	var found_meta: Dictionary = {}
	for entry in DIVE_SITES:
		if str(entry["id"]) == site_id:
			found_meta = entry
			break
	if found_meta.is_empty():
		return false

	# Ensure previously picked-up / dropped interactables are freed cleanly even if reparented to ROV or self
	for it in interactables:
		if is_instance_valid(it):
			var p: Node = it.get_parent()
			if p != null:
				p.remove_child(it)
			it.queue_free()

	if _site_root != null and is_instance_valid(_site_root):
		remove_child(_site_root)
		_site_root.queue_free()
	_site_root = null
	_site_glb_root = null

	ring_nodes.clear()
	ring_positions.clear()
	leak_nodes.clear()
	leak_positions.clear()
	vent_positions.clear()
	interactables.clear()
	_fish_schools.clear()
	launch_rig_rids.clear()
	recovered_items.clear()
	site_inspection_targets.clear()
	drop_zone_positions.clear()
	line_waypoints.clear()
	pipe_waypoints.clear()
	_seabed_mat = null
	_kelp_material = null
	deep_station_marker = null
	sealed_valves_count = 0
	is_using_glb = false

	_site_root = Node3D.new()
	_site_root.name = "SiteRoot_%s" % site_id
	add_child(_site_root)

	dive_site_id = site_id
	active_dive_site_id = site_id

	var mf: Dictionary = EnvironmentAssetLoader.get_site_manifest(site_id)

	if _water_plane_mesh != null and water_surface_mesh != null:
		var wsize: Vector2 = found_meta["water_size"] as Vector2
		var wpos: Vector3 = found_meta["water_pos"] as Vector3
		var wsub: Vector2i = found_meta["water_subdiv"] as Vector2i
		if mf.has("bounds_m") and mf["bounds_m"] is Dictionary:
			var bm := mf["bounds_m"] as Dictionary
			if bm.has("x") and bm.has("z") and (bm["x"] as Array).size() >= 2 and (bm["z"] as Array).size() >= 2:
				var bx0: float = float(bm["x"][0]); var bx1: float = float(bm["x"][1])
				var bz0: float = float(bm["z"][0]); var bz1: float = float(bm["z"][1])
				var inset: float = 0.08 if site_id == "havuz" else 0.0
				wsize = Vector2(maxf(4.0, (bx1 - bx0) - inset), maxf(4.0, (bz1 - bz0) - inset))
				wpos = Vector3((bx0 + bx1) * 0.5, float(mf.get("water_surface_y", 0.0)), (bz0 + bz1) * 0.5)
		_water_plane_mesh.size = wsize
		_water_plane_mesh.subdivide_width = wsub.x
		_water_plane_mesh.subdivide_depth = wsub.y
		water_surface_mesh.position = wpos

	if marine_snow != null:
		marine_snow.visible = (site_id != "havuz")

	var glb_res: Dictionary = EnvironmentAssetLoader.load_site_glb(site_id)
	if bool(glb_res.get("ok", false)) and glb_res.get("node") is Node3D:
		_site_glb_root = glb_res["node"] as Node3D
		_site_root.add_child(_site_glb_root)
		var rids_v: Variant = glb_res.get("launch_rig_rids", [])
		if rids_v is Array:
			for r in rids_v:
				if r is RID:
					launch_rig_rids.append(r as RID)
		is_using_glb = true

	if site_id == "baslangic":
		_build_site_baslangic(mf)
	elif site_id == "havuz":
		_build_site_havuz(mf)
	elif site_id == "baraj_dalisi":
		_build_site_baraj_dalisi(mf)
	elif site_id == "abisal_cukur":
		_build_site_abisal_cukur(mf)

	# Configure Dock Zone (fallback to tms_dock / spawn_rov) & 4x 4m Border Walls + Safety Floor
	_setup_dock_zone(mf)
	_build_world_border_walls(mf)
	set_world_markers_enabled(world_markers_enabled)

	return true


func _setup_dock_zone(mf: Dictionary) -> void:
	dock_zone_pos = tms_dock_pos if tms_dock_pos.length_squared() > 0.01 else spawn_pos_world
	dock_zone_radius = 3.6
	var dz_v: Variant = mf.get("dock_zone", null)
	if dz_v is Dictionary:
		var dz := dz_v as Dictionary
		var p_arr: Variant = dz.get("pos", dz.get("center", []))
		if p_arr is Array and (p_arr as Array).size() >= 3:
			dock_zone_pos = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		dock_zone_radius = maxf(1.8, float(dz.get("radius_m", 3.6)))
	elif mf.has("tms_dock"):
		var t_arr: Array = mf.get("tms_dock", []) as Array
		if t_arr.size() >= 3:
			dock_zone_pos = Vector3(float(t_arr[0]), float(t_arr[1]), float(t_arr[2]))

	# Subtle 3D dock helper ring (toggled by world_markers_enabled!)
	_dock_ring_mesh = MeshInstance3D.new()
	_dock_ring_mesh.name = "DockZoneHelperRing"
	var tor := TorusMesh.new()
	tor.inner_radius = maxf(0.8, dock_zone_radius - 0.14)
	tor.outer_radius = dock_zone_radius
	tor.rings = 32
	_dock_ring_mesh.mesh = tor
	_dock_ring_mesh.position = dock_zone_pos
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.18, 0.92, 0.56, 0.34)
	dmat.emission_enabled = true
	dmat.emission = Color(0.16, 0.86, 0.48)
	dmat.emission_energy_multiplier = 0.85
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_dock_ring_mesh.material_override = dmat
	_dock_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_site_child(_dock_ring_mesh)


func _build_world_border_walls(mf: Dictionary) -> void:
	_border_root = Node3D.new()
	_border_root.name = "WorldBorderWalls"
	_add_site_child(_border_root)

	var raw_b: Variant = mf.get("world_border_bounds", mf.get("bounds_m", null))
	var x_min: float = -65.0; var x_max: float = 65.0
	var y_min: float = -34.0; var y_max: float = 6.0
	var z_min: float = -82.0; var z_max: float = 26.0
	if raw_b is Dictionary:
		var bd := raw_b as Dictionary
		if bd.has("x") and bd["x"] is Array and (bd["x"] as Array).size() >= 2:
			x_min = float(bd["x"][0]); x_max = float(bd["x"][1])
		if bd.has("y") and bd["y"] is Array and (bd["y"] as Array).size() >= 2:
			y_min = float(bd["y"][0]); y_max = maxf(3.0, float(bd["y"][1]))
		if bd.has("z") and bd["z"] is Array and (bd["z"] as Array).size() >= 2:
			z_min = float(bd["z"][0]); z_max = float(bd["z"][1])

	var sx: float = maxf(4.0, x_max - x_min)
	var sy: float = maxf(4.0, y_max - y_min + 4.0)
	var sz: float = maxf(4.0, z_max - z_min)
	var cx: float = (x_min + x_max) * 0.5
	var cy: float = (y_min + y_max + 2.0) * 0.5
	var cz: float = (z_min + z_max) * 0.5
	world_border_bounds = AABB(Vector3(x_min, y_min, z_min), Vector3(x_max - x_min, y_max - y_min, z_max - z_min))

	var body := StaticBody3D.new()
	body.name = "BorderCollisionBody"
	body.collision_layer = 1
	_border_root.add_child(body)

	var thick: float = 4.0
	var wall_defs := [
		["Wall_West", Vector3(thick, sy, sz + thick * 2.0), Vector3(x_min - thick * 0.5, cy, cz)],
		["Wall_East", Vector3(thick, sy, sz + thick * 2.0), Vector3(x_max + thick * 0.5, cy, cz)],
		["Wall_North", Vector3(sx + thick * 2.0, sy, thick), Vector3(cx, cy, z_min - thick * 0.5)],
		["Wall_South", Vector3(sx + thick * 2.0, sy, thick), Vector3(cx, cy, z_max + thick * 0.5)],
		["SafetyFloor", Vector3(sx + thick * 2.0, 2.0, sz + thick * 2.0), Vector3(cx, y_min - 1.5, cz)],
	]
	for wd in wall_defs:
		var cs := CollisionShape3D.new()
		cs.name = str(wd[0])
		var bs := BoxShape3D.new()
		bs.size = wd[1] as Vector3
		cs.shape = bs
		cs.position = wd[2] as Vector3
		body.add_child(cs)

	# 4 Minecraft-style proximity-fade barrier visual planes inside wall faces
	_border_mat = ShaderMaterial.new()
	_border_mat.shader = load("res://shaders/world_border.gdshader") as Shader
	var plane_defs := [
		[Vector2(sz, sy), Vector3(x_min + 0.05, cy, cz), Vector3(0.0, 90.0, 0.0)],
		[Vector2(sz, sy), Vector3(x_max - 0.05, cy, cz), Vector3(0.0, -90.0, 0.0)],
		[Vector2(sx, sy), Vector3(cx, cy, z_min + 0.05), Vector3(0.0, 0.0, 0.0)],
		[Vector2(sx, sy), Vector3(cx, cy, z_max - 0.05), Vector3(0.0, 180.0, 0.0)],
	]
	for pi in range(plane_defs.size()):
		var pd: Array = plane_defs[pi]
		var mi := MeshInstance3D.new()
		mi.name = "BorderVisual_%d" % pi
		var qm := QuadMesh.new()
		qm.size = pd[0] as Vector2
		mi.mesh = qm
		mi.position = pd[1] as Vector3
		mi.rotation_degrees = pd[2] as Vector3
		mi.material_override = _border_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 16.0
		_border_root.add_child(mi)


func is_in_dock_zone(world_pos: Vector3) -> bool:
	return world_pos.distance_to(dock_zone_pos) <= dock_zone_radius or world_pos.distance_to(spawn_pos_world) <= 2.6 or is_in_maintenance_zone(world_pos)


func set_world_markers_enabled(enabled: bool) -> void:
	world_markers_enabled = enabled
	if _dock_ring_mesh != null and is_instance_valid(_dock_ring_mesh):
		_dock_ring_mesh.visible = enabled
	if deep_station_marker != null and is_instance_valid(deep_station_marker):
		deep_station_marker.visible = enabled


func _vec3_from_arr(v: Variant, fallback: Vector3) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		var a := v as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


func _load_manifest_inspection_targets(mf: Dictionary, label_map: Dictionary = {}) -> void:
	site_inspection_targets.clear()
	var targets_dict: Dictionary = mf.get("inspection_targets", {}) if mf.get("inspection_targets") is Dictionary else {}
	var tkeys: Array = targets_dict.keys()
	tkeys.sort()
	for k in tkeys:
		var ks: String = str(k)
		var td: Dictionary = targets_dict[k] as Dictionary
		var pos_v: Vector3 = _vec3_from_arr(td.get("pos", []), Vector3.ZERO)
		var nrm_v: Vector3 = _vec3_from_arr(td.get("normal", [0.0, 0.0, 1.0]), Vector3.BACK).normalized()
		site_inspection_targets.append({
			"id": ks,
			"type": str(td.get("type", "crack")),
			"label": str(label_map.get(ks, ks.replace("InspectTarget_", "").replace("_", " "))),
			"pos": pos_v,
			"normal": nrm_v,
			"cleaned": true,
			"photographed": false,
		})


func _spawn_manifest_lamps(mf: Dictionary, col: Color, energy: float, rng_m: float) -> void:
	var lamps_v: Variant = mf.get("lamp_positions", [])
	if not (lamps_v is Array):
		return
	for lv in (lamps_v as Array):
		if lv is Array and (lv as Array).size() >= 3:
			var l := OmniLight3D.new()
			l.position = _vec3_from_arr(lv, Vector3.ZERO)
			l.light_color = col
			l.light_energy = energy
			l.omni_range = rng_m
			l.shadow_enabled = false
			_add_site_child(l)


func _build_site_baslangic(mf: Dictionary = {}) -> void:
	spawn_pos_world = _vec3_from_arr(mf.get("spawn_rov", []), Vector3(0.0, -2.2, 0.0))
	spawn_yaw_deg = float(mf.get("spawn_yaw_deg", 0.0))
	tms_dock_pos = _vec3_from_arr(mf.get("tms_dock", []), Vector3(0.0, -2.05, 2.4))
	tether_anchor_world = _vec3_from_arr(mf.get("tether_anchor", []), Vector3(0.0, -1.66, 1.82))
	catamaran_service_pos = Vector3(0.0, -0.85, 3.0)
	maintenance_pos_world = tms_dock_pos
	recovery_basket_pos = Vector3(2.6, -7.42, -3.2)
	drop_zone_positions = [recovery_basket_pos]
	deep_station_pos = Vector3(4.0, -25.0, -48.0)
	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	blackbox_pos = _vec3_from_arr(sp_d.get("blackbox", []), Vector3(2.4, get_baslangic_seabed_height(2.4, -45.5) + 0.14, -45.5))
	has_blackbox = true

	if not is_using_glb:
		_setup_sculpted_seabed()
		_setup_calibration_deck()
		_setup_catamaran_and_tms()
		_setup_slalom_rings()
		_setup_pipeline_zone()
		_setup_offshore_jacket_rig()
		_setup_deep_wreck_zone()
		_setup_hydrothermal_vents()
		_setup_boulders_kelp_and_fish()
		_setup_interactive_props()
	else:
		_setup_baslangic_glb_dynamics(mf)

	_load_manifest_inspection_targets(mf, {
		"InspectTarget_Wellhead": "Batı Kuyubaşı Manifoldu (-58, -110)",
		"InspectTarget_ReefArchWreck": "Doğu Resif Kemeri Batığı (64, -96)",
		"InspectTarget_AbyssalLander": "Kuzey Abisal Lander (0, -150)",
	})

	var dark_arr: Array = mf.get("dark_interiors", []) if mf.get("dark_interiors") is Array else []
	if hazards != null:
		hazards.build_for_site("baslangic", is_using_glb, dark_arr)
		var disk_pos: Vector3 = _vec3_from_arr(sp_d.get("wreck_data_disk", []), hazards.wreck_data_disk_pos)
		_spawn_grabbable_prop("Batık İçi Veri Diski (Şifreli)", disk_pos, 0.72, Color(0.98, 0.62, 0.14), true)

	if current_field != null:
		current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		current_field.wave_height_m = 0.14
		current_field.turbidity = 0.16
		current_field.salinity_kg_m3 = float(mf.get("water_density_kg_m3", 1025.0))
	wave_amplitude_m = 0.14
	set_environment_profile(EnvironmentProfile.OPEN_SEA)


func _setup_baslangic_glb_dynamics(mf: Dictionary = {}) -> void:
	# 1) Slalom Rings references (GLB provides meshes + trimesh colliders; keep positions & hoop refs)
	ring_positions = [
		Vector3(6.0, -3.5, -8.0),
		Vector3(11.0, -5.5, -13.0),
		Vector3(16.0, -8.0, -17.0),
		Vector3(21.0, -6.5, -22.0),
		Vector3(24.0, -10.0, -27.0),
		Vector3(19.0, -13.0, -32.0),
		Vector3(13.0, -11.0, -36.0),
		Vector3(8.0, -9.0, -40.0),
	]
	ring_nodes.clear()
	for i in range(ring_positions.size()):
		var hoop: Node3D = EnvironmentAssetLoader.find_exact(_site_glb_root, "SlalomRing_%d_Hoop" % i)
		ring_nodes.append(hoop)

	# 2) Interactive pipeline valves + leak bubble emitters from Manifest v2
	_spawn_baslangic_pipeline_valves(mf)

	# 3) Deep station marker ring near wreck + vents
	deep_station_marker = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.1
	cyl.bottom_radius = 2.1
	cyl.height = 2.6
	deep_station_marker.mesh = cyl
	deep_station_marker.position = deep_station_pos
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.12, 0.96, 0.44, 0.16)
	smat.emission_enabled = true
	smat.emission = Color(0.08, 0.72, 0.28)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	deep_station_marker.material_override = smat
	_add_site_child(deep_station_marker)

	# 4) Hydrothermal vent plumes + glow lights (GLB provides rock chimneys)
	_spawn_baslangic_vent_plumes()

	# 5) Swaying kelp & sculpted fish schools (boulders are in GLB)
	_setup_kelp_and_fish_only()

	# 6) Invisible solid walls/floor for RecoveryBasket so dropped samples stay put & wall raycasts hit reliably
	var basket_col_body := StaticBody3D.new()
	basket_col_body.name = "RecoveryBasket_Walls"
	basket_col_body.position = recovery_basket_pos
	for bspec in [
		[Vector3(1.5, 0.08, 1.5), Vector3(0.0, -0.24, 0.0)],
		[Vector3(1.5, 0.36, 0.08), Vector3(0.0, -0.06, -0.72)],
		[Vector3(1.5, 0.36, 0.08), Vector3(0.0, -0.06, 0.72)],
		[Vector3(0.08, 0.36, 1.4), Vector3(-0.72, -0.06, 0.0)],
		[Vector3(0.08, 0.36, 1.4), Vector3(0.72, -0.06, 0.0)],
	]:
		var bcol := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = bspec[0] as Vector3
		bcol.shape = bsh
		bcol.position = bspec[1] as Vector3
		basket_col_body.add_child(bcol)
	_add_site_child(basket_col_body)

	# 7) Interactive grabbable props dynamically positioned from Manifest v2!
	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	var s_tr: Vector3 = _vec3_from_arr(sp_d.get("sample_training", []), Vector3(-1.8, -7.52, -3.6))
	var s_rf: Vector3 = _vec3_from_arr(sp_d.get("sample_reef", []), Vector3(9.0, get_baslangic_seabed_height(9.0, -11.0) + 0.18, -11.0))
	_spawn_grabbable_prop("Eğitim Numunesi", s_tr, 0.48, Color(0.12, 0.96, 0.46), false)
	_spawn_grabbable_prop("Resif Çekirdek Numunesi", s_rf, 0.65, Color(0.18, 0.92, 0.38), false)
	_spawn_grabbable_prop("Uçuş Kara Kutusu (Blackbox)", blackbox_pos, 1.25, Color(0.98, 0.18, 0.14), true)

	# 8) Manifest beacon lights + key accents (rig summit, shipwreck bridge)
	_spawn_manifest_lamps(mf, Color(0.92, 0.96, 0.98), 1.8, 12.0)

	var rig_y: float = get_baslangic_seabed_height(-7.5, -32.0)
	var rig_light := OmniLight3D.new()
	rig_light.position = Vector3(-7.5, rig_y + 14.45, -32.0)
	rig_light.light_color = Color(1.0, 0.22, 0.18)
	rig_light.light_energy = 2.4
	rig_light.omni_range = 10.0
	_add_site_child(rig_light)

	var wreck_light := OmniLight3D.new()
	wreck_light.position = Vector3(4.0, -27.2, -47.8)
	wreck_light.light_color = Color(1.0, 0.22, 0.16)
	wreck_light.light_energy = 2.6
	wreck_light.omni_range = 12.0
	_add_site_child(wreck_light)


func _build_site_havuz(mf: Dictionary) -> void:
	spawn_pos_world = _vec3_from_arr(mf.get("spawn_rov", []), Vector3(-13.8, -1.8, -5.5))
	spawn_yaw_deg = float(mf.get("spawn_yaw_deg", -90.0))
	tether_anchor_world = _vec3_from_arr(mf.get("tether_anchor", []), Vector3(-16.0, 0.35, -5.5))
	tms_dock_pos = spawn_pos_world
	catamaran_service_pos = spawn_pos_world + Vector3(0.0, 0.9, 0.0)
	maintenance_pos_world = tms_dock_pos
	has_blackbox = false

	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	var bins_d: Dictionary = sp_d.get("bins", {}) if sp_d.get("bins") is Dictionary else {}
	var bin_keys: Array = bins_d.keys()
	bin_keys.sort()
	drop_zone_positions.clear()
	for bk in bin_keys:
		drop_zone_positions.append(_vec3_from_arr(bins_d[bk], Vector3(-3.0, -3.62, 7.6)))
	if drop_zone_positions.is_empty():
		drop_zone_positions = [Vector3(-4.8, -3.62, 7.6), Vector3(-3.0, -3.62, 7.6), Vector3(-1.2, -3.62, 7.6)]
	recovery_basket_pos = drop_zone_positions[1] if drop_zone_positions.size() >= 2 else drop_zone_positions[0]

	var lw_arr: Array = mf.get("line_following_waypoints", mf.get("waypoints", []))
	for wp in lw_arr:
		if wp is Array and (wp as Array).size() >= 3:
			line_waypoints.append(_vec3_from_arr(wp, Vector3.ZERO))

	# 6 real grabbable pool sample props read directly from Manifest v2
	var samples_d: Dictionary = sp_d.get("samples", {}) if sp_d.get("samples") is Dictionary else {}
	var s_colors: Array[Color] = [
		Color(0.86, 0.16, 0.16), Color(0.16, 0.78, 0.28), Color(0.95, 0.80, 0.12),
		Color(0.86, 0.16, 0.16), Color(0.16, 0.78, 0.28), Color(0.95, 0.80, 0.12),
	]
	var s_labels: Array[String] = [
		"Kırmızı Numune #1", "Yeşil Numune #1", "Sarı Numune #1",
		"Kırmızı Numune #2", "Yeşil Numune #2", "Sarı Numune #2",
	]
	for si in range(6):
		var skey: String = "Pool_Sample_%d" % si
		var def_p := Vector3(-7.84 + float(si % 3) * 0.44, -3.62, 7.38 + float(si / 3) * 0.44)
		var spos: Vector3 = _vec3_from_arr(samples_d.get(skey, []), def_p)
		_spawn_pool_sample_prop(s_labels[si], spos, s_colors[si], si >= 3)

	_load_manifest_inspection_targets(mf, {
		"InspectTarget_TaskStand": "Derin Bölge Vana İstasyonu (-6.5 m)",
		"InspectTarget_MiniPipeValve": "Mini Boru Vanası",
		"InspectTarget_CalibBoard": "Sualtı Kalibrasyon Panosu",
	})

	_spawn_manifest_lamps(mf, Color(0.78, 0.94, 0.98), 0.52, 9.5)

	if hazards != null:
		hazards.build_for_site("havuz", true, [])

	if current_field != null:
		current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		current_field.wave_height_m = 0.0
		current_field.turbidity = 0.03
		current_field.salinity_kg_m3 = 1000.0
	wave_amplitude_m = 0.0
	set_environment_profile(EnvironmentProfile.TEST_POOL)


func _spawn_pool_sample_prop(label_txt: String, pos: Vector3, col: Color, is_box: bool) -> void:
	var item := StaticBody3D.new()
	item.name = label_txt.replace(" ", "_").replace("#", "")
	item.position = pos

	var col_shape := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.16, 0.22, 0.16)
	col_shape.shape = bshape
	item.add_child(col_shape)

	var mat := PBRMaterials.get_syntactic_foam(col, 4.0)
	var mesh := MeshInstance3D.new()
	if is_box:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.11, 0.11, 0.11)
		mesh.mesh = bm
	else:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.055
		cm.bottom_radius = 0.055
		cm.height = 0.14
		mesh.mesh = cm
	mesh.material_override = mat
	item.add_child(mesh)

	var stem := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.012
	sm.bottom_radius = 0.012
	sm.height = 0.07
	stem.mesh = sm
	stem.position = Vector3(0.0, 0.09, 0.0)
	stem.material_override = PBRMaterials.get_brushed_metal(Color(0.86, 0.88, 0.90), 0.3, 0.1)
	item.add_child(stem)

	var tbar := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.012
	tm.bottom_radius = 0.012
	tm.height = 0.09
	tbar.mesh = tm
	tbar.position = Vector3(0.0, 0.125, 0.0)
	tbar.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	tbar.material_override = stem.material_override
	item.add_child(tbar)

	item.set_meta("kind", "grabbable")
	item.set_meta("label", label_txt)
	item.set_meta("submerged_mass_kg", 0.90)
	item.set_meta("spawn_pos", pos)
	item.set_meta("done", false)
	item.set_meta("col_shape", col_shape)
	_add_site_child(item)
	interactables.append(item)


func _build_site_baraj_dalisi(mf: Dictionary) -> void:
	spawn_pos_world = _vec3_from_arr(mf.get("spawn_rov", []), Vector3(0.0, -2.5, -12.4))
	spawn_yaw_deg = float(mf.get("spawn_yaw_deg", 0.0))
	tether_anchor_world = _vec3_from_arr(mf.get("tether_anchor", []), Vector3(0.0, -0.3, -11.1))
	tms_dock_pos = Vector3(0.0, -1.2, -10.5)
	catamaran_service_pos = Vector3(0.0, -0.8, -10.5)
	maintenance_pos_world = tms_dock_pos
	has_blackbox = false
	drop_zone_positions = []

	var pw_arr: Array = mf.get("pipe_waypoints", mf.get("waypoints", []))
	for wp in pw_arr:
		if wp is Array and (wp as Array).size() >= 3:
			pipe_waypoints.append(_vec3_from_arr(wp, Vector3.ZERO))

	_load_manifest_inspection_targets(mf, {
		"InspectTarget_Crack_01": "Penstock A Beton Çatlağı #1",
		"InspectTarget_Blockage_01": "Penstock A Kütük/Kaya Tıkanıklığı",
		"InspectTarget_Crack_02": "Denge Odası Duvar Çatlağı #2",
		"InspectTarget_Crack_North1": "Kuzey Kol Çatlağı #1",
		"InspectTarget_Valve_North": "Kuzey Kol Tahliye Vanası",
		"InspectTarget_Collapse_DeadEnd": "Kuzey Kol Göçük / Tıkalı Uç (z=-97)",
		"InspectTarget_Valve_East": "Doğu Vana Odası Kontrol Vanası",
		"InspectTarget_Crack_East1": "Doğu Dönüş Borusu Çatlağı",
		"InspectTarget_MaintValve_West": "Batı Bakım Odası Vanası",
		"InspectTarget_TrashRack_Left": "Sol Giriş Izgarası Tıkanıklığı",
		"InspectTarget_ExtPipe_01": "Dış Boru Hattı Vanası",
	})

	# Interactive valves from Manifest v2
	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	var v_idx: int = 0
	for vk in ["valve_north", "valve_east", "valve_west", "valve_ext_pipe"]:
		if sp_d.has(vk):
			var vp: Vector3 = _vec3_from_arr(sp_d[vk], Vector3.ZERO)
			var vb := StaticBody3D.new()
			vb.name = "BarajValve_%d" % v_idx
			vb.position = vp
			var vcs := CollisionShape3D.new()
			var vbs := BoxShape3D.new()
			vbs.size = Vector3(0.45, 0.45, 0.45)
			vcs.shape = vbs
			vb.add_child(vcs)
			var vmi := MeshInstance3D.new()
			var vtor := TorusMesh.new()
			vtor.inner_radius = 0.14; vtor.outer_radius = 0.22
			vmi.mesh = vtor
			vmi.material_override = PBRMaterials.get_emissive_led(Color(0.96, 0.24, 0.16), 0.7)
			vb.add_child(vmi)
			vb.set_meta("kind", "valve")
			vb.set_meta("leak_idx", v_idx)
			vb.set_meta("label", vk.replace("valve_", "Baraj Vanası ").to_upper())
			vb.set_meta("done", false)
			_add_site_child(vb)
			interactables.append(vb)
			v_idx += 1

	_spawn_manifest_lamps(mf, Color(1.0, 0.80, 0.52), 0.90, 8.5)

	# Surge Chamber skylight shaft downward spotlight
	var sky_spot := SpotLight3D.new()
	sky_spot.position = Vector3(0.0, -2.5, -57.0)
	sky_spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	sky_spot.light_color = Color(0.72, 0.90, 0.86)
	sky_spot.light_energy = 3.2
	sky_spot.spot_range = 20.0
	sky_spot.spot_angle = 26.0
	sky_spot.shadow_enabled = false
	_add_site_child(sky_spot)

	for bpos in [Vector3(0.0, -14.5, -24.8), Vector3(18.0, -14.5, -24.8)]:
		var gl := OmniLight3D.new()
		gl.position = bpos
		gl.light_color = Color(0.25, 0.95, 0.65)
		gl.light_energy = 1.4
		gl.omni_range = 8.0
		_add_site_child(gl)

	var clogged_gl := OmniLight3D.new()
	clogged_gl.position = Vector3(-12.0, -14.5, -24.2)
	clogged_gl.light_color = Color(0.95, 0.22, 0.18)
	clogged_gl.light_energy = 1.2
	clogged_gl.omni_range = 6.5
	_add_site_child(clogged_gl)

	var dark_arr: Array = mf.get("dark_interiors", []) if mf.get("dark_interiors") is Array else []
	if hazards != null:
		hazards.build_for_site("baraj_dalisi", true, dark_arr)

	if current_field != null:
		current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		current_field.base_speed_mps = 0.0
		current_field.wave_height_m = 0.04
		current_field.turbidity = 0.28
		current_field.salinity_kg_m3 = 1000.0
	wave_amplitude_m = 0.04
	set_environment_profile(EnvironmentProfile.TURBID_LAKE)


func _build_site_abisal_cukur(mf: Dictionary) -> void:
	spawn_pos_world = _vec3_from_arr(mf.get("spawn_rov", []), Vector3(0.0, -15.5, 38.0))
	spawn_yaw_deg = float(mf.get("spawn_yaw_deg", 0.0))
	tether_anchor_world = _vec3_from_arr(mf.get("tether_anchor", []), Vector3(0.0, -13.0, 42.0))
	tms_dock_pos = _vec3_from_arr((mf.get("dock_zone", {}) as Dictionary).get("pos", []), Vector3(0.0, -17.42, 38.0))
	catamaran_service_pos = spawn_pos_world
	maintenance_pos_world = tms_dock_pos
	has_blackbox = true
	drop_zone_positions = [tms_dock_pos]
	recovery_basket_pos = tms_dock_pos
	deep_station_pos = Vector3(0.0, -338.0, -55.0)

	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	blackbox_pos = _vec3_from_arr(sp_d.get("blackbox_340m", []), Vector3(-2.2, -344.55, -54.5))
	_spawn_grabbable_prop("Abisal Kara Kutu (344 m)", blackbox_pos, 1.45, Color(0.98, 0.22, 0.14), true)
	if sp_d.has("core_sample_340m"):
		_spawn_grabbable_prop("Mariana Çekirdek Numunesi (344 m)", _vec3_from_arr(sp_d["core_sample_340m"], Vector3(3.2, -344.2, -54.2)), 0.95, Color(0.18, 0.92, 0.56), false)
	if sp_d.has("sensor_cage_105m"):
		_spawn_grabbable_prop("Derin Sensör Kafesi (103 m)", _vec3_from_arr(sp_d["sensor_cage_105m"], Vector3(-5.5, -103.5, 1.5)), 1.15, Color(0.95, 0.72, 0.18), true)

	_load_manifest_inspection_targets(mf, {
		"InspectTarget_Vent_105m": "105 m Hidrotermal Baca",
		"InspectTarget_CapsuleWreck": "215 m Basınç Kapsülü Batığı",
		"InspectTarget_Blackbox_340m": "344 m Kara Kutu Hedefi",
		"InspectTarget_CoreSample_338m": "344 m Sediment Numune Hedefi",
	})

	# Register deep trench black smokers & 105m vent for Thermal Probe & upward plumes
	vent_positions = [
		Vector3(0.5, -99.4, 0.5),
		Vector3(-8.5, get_abisal_cukur_height(-8.5, -53.0), -53.0),
		Vector3(4.8, get_abisal_cukur_height(4.8, -58.0), -58.0),
		Vector3(-11.2, get_abisal_cukur_height(-11.2, -59.5), -59.5),
		Vector3(10.5, get_abisal_cukur_height(10.5, -58.8), -58.8),
		Vector3(-2.2, get_abisal_cukur_height(-2.2, -60.5), -60.5),
		Vector3(2.4, get_abisal_cukur_height(2.4, -50.8), -50.8),
	]
	_spawn_manifest_lamps(mf, Color(0.96, 0.62, 0.28), 2.1, 16.0)

	var dark_arr: Array = mf.get("dark_interiors", []) if mf.get("dark_interiors") is Array else []
	if hazards != null:
		hazards.build_for_site("abisal_cukur", true, dark_arr)

	if current_field != null:
		current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
		current_field.base_speed_mps = 0.08
		current_field.wave_height_m = 0.08
		current_field.turbidity = 0.22
		current_field.salinity_kg_m3 = float(mf.get("water_density_kg_m3", 1028.0))
	wave_amplitude_m = 0.08
	set_environment_profile(EnvironmentProfile.NIGHT_DIVE)
	if current_field != null:
		current_field.salinity_kg_m3 = float(mf.get("water_density_kg_m3", 1028.0))


func is_in_maintenance_zone(world_pos: Vector3) -> bool:
	return world_pos.distance_to(tms_dock_pos) < 2.05 or world_pos.distance_to(catamaran_service_pos) < 2.85 or world_pos.distance_to(maintenance_pos_world) < 2.20


func get_launch_rig_rids() -> Array[RID]:
	return launch_rig_rids


func _process(delta: float) -> void:
	_sim_time += delta
	_animate_fish_schools()


static func get_environment_water_density(profile_id: int) -> float:
	if profile_id == EnvironmentProfile.TURBID_LAKE or profile_id == EnvironmentProfile.TEST_POOL:
		return 1000.0 # Freshwater murky lake or indoor test tank
	return 1025.0 # Seawater


func get_water_density_kg_m3() -> float:
	if current_field != null:
		return current_field.salinity_kg_m3
	return get_environment_water_density(env_profile)


func get_current_at(world_pos: Vector3, time_s: float = -1.0) -> Vector3:
	var t_use: float = _sim_time if time_s < 0.0 else time_s
	var base_v: Vector3 = current_field.get_instantaneous_base_current(t_use) if current_field != null else Vector3.ZERO
	return sample_fluid_velocity(world_pos, base_v)


func get_effective_turbidity() -> float:
	if env_profile == EnvironmentProfile.TURBID_LAKE:
		return maxf(_last_turbidity, 0.78)
	if env_profile == EnvironmentProfile.TEST_POOL:
		return minf(_last_turbidity, 0.06)
	return _last_turbidity


static func get_wave_height(x: float, z: float, t_sec: float, amp: float = 0.14) -> float:
	## Exact match with water_surface.gdshader so ROV surface bobbing aligns visually!
	var t: float = t_sec * 1.05
	var w1: float = sin(x * 0.32 + z * 0.14 + t * 1.15) * 0.55
	var w2: float = cos(z * 0.27 - x * 0.18 + t * 0.92) * 0.35
	var w3: float = sin((x - z) * 0.62 + t * 1.65) * 0.16
	return (w1 + w2 + w3) * amp


func sample_fluid_velocity(world_pos: Vector3, base_current: Vector3) -> Vector3:
	## Full 3D spatially-varying ocean flow field:
	##   1) 3-layer depth-sheared ocean current + seabed boundary-layer slowdown (OceanCurrentField)
	##   2) Surface wave orbital surge/heave velocity (decays as exp(-k * depth))
	##   3) Local Karman vortex eddies & wake shelter behind Offshore Jacket Rig & Deep Shipwreck
	##   4) Upward thermal updraft plumes above Hydrothermal Black Smoker Vents
	var depth_m: float = maxf(0.0, -world_pos.y)
	var vel: Vector3 = Vector3.ZERO
	if current_field != null:
		var floor_y: float = get_seabed_height(world_pos.x, world_pos.z)
		vel = current_field.sample_depth_layer_current(world_pos, _sim_time, base_current, floor_y)
	else:
		var shear: float = lerpf(1.12, 0.72, clampf(depth_m / 30.0, 0.0, 1.0))
		vel = base_current * shear

	# Surface wave orbital velocities (only meaningful in upper 5m)
	if wave_amplitude_m > 0.01 and depth_m < 6.0:
		var decay: float = exp(-depth_m * 0.65)
		var ph: float = world_pos.x * 0.32 + world_pos.z * 0.14 + _sim_time * 1.21
		var orb_amp: float = wave_amplitude_m * 1.15 * decay
		vel.x += cos(ph) * orb_amp
		vel.y += sin(ph) * orb_amp * 0.85

	# Subtle cross-flow turbulence eddies when current is active
	var spd_cur: float = base_current.length()
	if spd_cur > 0.14:
		var gust: float = sin(_sim_time * 0.75 + world_pos.x * 0.18 + world_pos.z * 0.15) * 0.14
		vel.x += gust * spd_cur
		vel.z += cos(_sim_time * 0.62 - world_pos.x * 0.14) * 0.12 * spd_cur

		# Structure Wake Shelter + Karman Vortex Shedding leeward of Offshore Jacket Rig & Deep Shipwreck
		if dive_site_id == "baslangic":
			var flow_dir: Vector3 = base_current / spd_cur
			var perp_dir := Vector3(-flow_dir.z, 0.0, flow_dir.x).normalized()
			var obstacles := [
				[Vector3(-18.0, -14.0, -22.0), 5.5], # Offshore Jacket Rig
				[Vector3(4.0, -29.0, -49.0), 7.5],   # Deep Shipwreck
			]
			for obs in obstacles:
				var obs_pos: Vector3 = obs[0] as Vector3
				var obs_r: float = float(obs[1])
				var rel_o: Vector3 = world_pos - obs_pos
				var down_d: float = rel_o.dot(flow_dir)
				if down_d > 0.0 and down_d < obs_r * 3.8 and absf(rel_o.y) < obs_r * 1.25:
					var cross_d: float = Vector3(rel_o.x - flow_dir.x * down_d, 0.0, rel_o.z - flow_dir.z * down_d).length()
					if cross_d < obs_r * 1.45:
						var w_mask: float = exp(-(cross_d * cross_d) / (0.65 * obs_r * obs_r)) * clampf(1.0 - down_d / (obs_r * 3.8), 0.0, 1.0)
						# Leeward wake velocity deficit (real shelter behind structure!)
						vel -= base_current * (0.52 * w_mask)
						# Oscillating Karman vortex street (Strouhal ~0.20)
						var f_st: float = 0.20 * spd_cur / maxf(2.0, obs_r * 0.5)
						var phase: float = TAU * f_st * _sim_time - down_d * 0.55
						vel += perp_dir * (sin(phase) * 0.28 * spd_cur * w_mask)

	# Hydrothermal vent upward thermal plume jets (strong 1.85 m/s vertical updraft!)
	for vp in vent_positions:
		var dxz: float = Vector2(world_pos.x - vp.x, world_pos.z - vp.z).length()
		var dy: float = world_pos.y - vp.y
		if dxz < 3.4 and dy > -0.2 and dy < 12.0:
			var rad_f: float = exp(-(dxz * dxz) / 2.8)
			var h_f: float = clampf(1.0 - dy / 12.0, 0.12, 1.0)
			vel.y += 1.85 * rad_f * h_f
			# Turbulent radial entrainment swirl
			vel.x += sin(_sim_time * 2.8 + dy) * 0.28 * rad_f
			vel.z += cos(_sim_time * 2.5 + dy) * 0.28 * rad_f

	return vel


func sample_water_temp_c(world_pos: Vector3) -> float:
	var depth_m: float = maxf(0.0, -world_pos.y)
	var max_ref_d: float = 345.0 if dive_site_id == "abisal_cukur" else 34.0
	var base_t: float = lerpf(18.5, 2.2 if dive_site_id == "abisal_cukur" else 7.8, clampf(depth_m / max_ref_d, 0.0, 1.0))
	for vp in vent_positions:
		var d: float = world_pos.distance_to(vp + Vector3(0.0, 2.5, 0.0))
		if d < 5.5:
			base_t += (1.0 - d / 5.5) * 38.0 # Superheated vent plume!
	return base_t


static func get_baslangic_seabed_height(x: float, z: float) -> float:
	## Exact match with tools/blender/build_env_baslangic.py (240x210 m).
	var shelf_t: float = clampf((-z - 6.0) / 48.0, 0.0, 1.0)
	var base_y: float = lerpf(-10.8, -31.8, shelf_t * shelf_t * (3.0 - 2.0 * shelf_t))

	var d_calib: float = Vector2(x, z + 2.0).length()
	var calib_blend: float = exp(-(d_calib * d_calib) / 110.0)
	base_y = lerpf(base_y, -10.6, calib_blend)

	var d_pipe: float = Vector2(x + 18.0, z + 22.0).length()
	var pipe_blend: float = exp(-(d_pipe * d_pipe) / 145.0)
	base_y = lerpf(base_y, -17.35, pipe_blend)

	var d_wreck: float = Vector2(x - 4.0, z + 50.0).length()
	var wreck_blend: float = exp(-(d_wreck * d_wreck) / 120.0)
	base_y = lerpf(base_y, -31.8, wreck_blend)

	var outer_t: float = smoothstep(42.0, 74.0, maxf(absf(x), -z - 22.0))
	base_y = lerpf(base_y, -33.2, outer_t * clampf((-z - 54.0) / 36.0, 0.0, 1.0))

	var d_well: float = Vector2(x + 58.0, z + 110.0).length()
	var well_blend: float = exp(-(d_well * d_well) / 190.0)
	base_y = lerpf(base_y, -39.0, well_blend)

	var d_arch: float = Vector2(x - 64.0, z + 95.0).length()
	var arch_blend: float = exp(-(d_arch * d_arch) / 260.0)
	base_y = lerpf(base_y, -26.0, arch_blend)

	var d_pit: float = Vector2(x * 0.42, z + 150.0).length()
	var pit_blend: float = exp(-(d_pit * d_pit) / 165.0)
	base_y = lerpf(base_y, -42.0, pit_blend)

	var max_b: float = maxf(maxf(calib_blend, pipe_blend), maxf(wreck_blend, maxf(well_blend, maxf(arch_blend, pit_blend))))
	var flat_mask: float = clampf(1.0 - max_b, 0.15, 1.0)
	var ridge: float = (sin(x * 0.11 + z * 0.08) * 1.45 + cos(x * 0.23 - z * 0.19) * 0.72) * flat_mask

	var inner_keep: float = (1.0 - smoothstep(40.0, 66.0, absf(x))) * (1.0 - smoothstep(64.0, 86.0, -z))
	var wall_boost: float = clampf((absf(x) - 34.0) * 0.18, 0.0, 7.5) * inner_keep

	var wob_x: float = sin(z * 0.065) * 4.5 + cos(z * 0.14) * 2.1
	var canyon_x: float = smoothstep(93.0, 120.0, absf(x) + wob_x) * 28.5
	var canyon_s: float = smoothstep(28.0, 45.0, z + sin(x * 0.07) * 3.0) * 9.5
	var canyon_n: float = smoothstep(158.0, 166.0, -z + cos(x * 0.08) * 2.5) * 14.0
	return base_y + ridge + wall_boost + canyon_x + canyon_s + canyon_n


static func get_havuz_floor_height(x: float) -> float:
	## Exact match with tools/blender/build_env_havuz.py (2-tier -3.8 / -6.5 m, ramp x in [2.0, 6.0]).
	if x <= 2.0:
		return -3.8
	if x >= 6.0:
		return -6.5
	var t: float = (x - 2.0) / 4.0
	return lerpf(-3.8, -6.5, t)


static func get_dam_reservoir_height(x: float, z: float) -> float:
	## Exact match with tools/blender/build_env_baraj_dalisi.py (170x150 m).
	if z < -28.0:
		var t_side: float = smoothstep(50.0, 84.0, absf(x))
		var t_back_b: float = smoothstep(106.0, 118.0, -z)
		return -22.2 + maxf(t_side, t_back_b) * 20.0 + sin(x * 0.14 + z * 0.11) * 0.22

	var t_back: float = smoothstep(-24.0, 40.0, z)
	var valley_y: float = -20.6 + t_back * 14.0

	var wobble: float = sin(z * 0.09) * 3.8 + cos(z * 0.21) * 1.6
	var t_canyon_x: float = smoothstep(46.0, 84.0, absf(x) + wobble)
	var t_canyon_z: float = smoothstep(32.0, 48.0, z + sin(x * 0.11) * 2.5)
	var canyon_rise: float = t_canyon_x * 30.0 + t_canyon_z * 16.0

	var t_apron: float = smoothstep(-25.0, -9.0, z) * (1.0 - exp(-(x * x + (z + 14.5) * (z + 14.5)) / 150.0))
	var undul: float = (sin(x * 0.14 + z * 0.12) * 1.15 + cos(x * 0.26 - z * 0.18) * 0.55) * t_apron

	var y_open: float = valley_y + canyon_rise + undul
	var apron_x: float = 1.0 - smoothstep(10.5, 16.5, absf(x))
	var apron_z: float = (1.0 - smoothstep(-10.5, -5.0, z)) * smoothstep(-26.5, -24.5, z)
	var apron_mask: float = apron_x * apron_z
	y_open = lerpf(y_open, -20.85, apron_mask)
	if z < -25.0:
		var blend: float = smoothstep(-28.0, -25.0, z)
		var y_behind: float = -22.2 + smoothstep(50.0, 84.0, absf(x)) * 20.0
		return lerpf(y_behind, y_open, blend)
	return y_open


static func get_abisal_cukur_height(x: float, z: float) -> float:
	## Exact match with tools/blender/build_env_abisal_cukur.py (stepped Mariana trench: -18/-105/-215/-345 m).
	var y_spine: float = -18.0
	y_spine += (-105.0 - (-18.0)) * smoothstep(26.0, 12.0, z)
	y_spine += (-215.0 - (-105.0)) * smoothstep(-8.0, -20.0, z)
	y_spine += (-345.0 - (-215.0)) * smoothstep(-38.0, -48.0, z)

	var half_w: float = 24.0 - 3.0 * smoothstep(10.0, -50.0, z)
	var wob_x: float = sin(z * 0.075) * 2.8 + cos(z * 0.16) * 1.2
	var wall_t: float = smoothstep(half_w, 62.0, absf(x) + wob_x)
	var rim_y: float = -18.0 + sin(z * 0.06 + x * 0.04) * 3.0
	var y_val: float = lerpf(y_spine, rim_y, wall_t)

	var north_t: float = smoothstep(-62.0, -70.0, z + cos(x * 0.08) * 1.8)
	y_val = lerpf(y_val, -24.0, north_t)

	var on_slope: float = wall_t * (1.0 - wall_t) * 4.0
	var strata: float = sin(y_val * 0.14) * 1.6 + sin(x * 0.15 + z * 0.11) * 1.8
	return y_val + strata * on_slope


static func get_seabed_height(x: float, z: float) -> float:
	if active_dive_site_id == "havuz":
		return get_havuz_floor_height(x)
	if active_dive_site_id == "baraj_dalisi":
		return get_dam_reservoir_height(x, z)
	if active_dive_site_id == "abisal_cukur":
		return get_abisal_cukur_height(x, z)
	return get_baslangic_seabed_height(x, z)


func _setup_environment() -> void:
	env_node = WorldEnvironment.new()
	var env := Environment.new()
	# Procedural vertical underwater sky (Snell's Window zenith -> ocean horizon -> dark abyssal nadir)
	var sky := Sky.new()
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = load("res://shaders/underwater_sky.gdshader") as Shader
	sky.sky_material = _sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	# Mirror horizon color in background_color for telemetry & test inspection
	env.background_color = Color(0.058, 0.265, 0.435)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.22, 0.48, 0.66)
	env.ambient_light_energy = 0.44

	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.94
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.90
	env.adjustment_contrast = 1.05
	env.adjustment_brightness = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.15
	env.ssao_intensity = 1.15
	env.ssil_enabled = true
	env.ssil_intensity = 0.42

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.048, 0.25, 0.41)
	env.fog_density = 0.015

	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0075
	env.volumetric_fog_albedo = Color(0.22, 0.46, 0.64)
	env.volumetric_fog_anisotropy = 0.58

	env.glow_enabled = true
	env.glow_intensity = 0.24
	env.glow_bloom = 0.07
	env.glow_hdr_threshold = 1.15
	env_node.environment = env
	add_child(env_node)

	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-62.0, 28.0, 0.0)
	sun_light.light_color = Color(0.78, 0.92, 1.0)
	sun_light.light_energy = 1.56
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 75.0
	add_child(sun_light)

	# Subtle upward oceanic caustic bounce light (attenuates with depth to preserve crisp subsea shadows)
	bounce_light = DirectionalLight3D.new()
	bounce_light.rotation_degrees = Vector3(58.0, -145.0, 0.0)
	bounce_light.light_color = Color(0.24, 0.48, 0.64)
	bounce_light.light_energy = 0.14
	bounce_light.shadow_enabled = false
	add_child(bounce_light)


func _setup_water_surface() -> void:
	water_surface_mesh = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(220.0, 220.0)
	plane.subdivide_width = 64
	plane.subdivide_depth = 64
	_water_plane_mesh = plane
	water_surface_mesh.mesh = plane
	water_surface_mesh.position = Vector3(0.0, 0.0, -25.0)
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/water_surface.gdshader") as Shader
	_water_mat.render_priority = -2
	_water_mat.set_shader_parameter("wave_amp", wave_amplitude_m)
	water_surface_mesh.material_override = _water_mat
	water_surface_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_surface_mesh)


func _setup_sun_god_rays() -> void:
	_god_rays_root = Node3D.new()
	_god_rays_root.name = "VolumetricSunGodRays"
	var shaft_mesh: ArrayMesh = ProceduralMeshes.build_volumetric_cone(2.2, 5.8, 24.0, 18)
	_god_ray_mat = PBRMaterials.get_volumetric_beam_mat(Color(0.56, 0.84, 0.96, 1.0), 0.036, 0.24)
	var ray_mat: ShaderMaterial = _god_ray_mat

	var spots: Array[Vector2] = [
		Vector2(-3.5, -2.0), Vector2(4.2, -5.5), Vector2(10.0, -12.0), Vector2(-10.0, -10.5),
		Vector2(16.5, -18.0), Vector2(-16.0, -21.0), Vector2(-6.5, -28.0), Vector2(6.5, -22.0),
		Vector2(20.0, -28.0), Vector2(-1.5, -16.0),
	]
	for sp in spots:
		var mi := MeshInstance3D.new()
		mi.mesh = shaft_mesh
		mi.material_override = ray_mat
		mi.position = Vector3(sp.x, 1.8, sp.y)
		mi.rotation_degrees = Vector3(-74.0, 24.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_god_rays_root.add_child(mi)
	add_child(_god_rays_root)


func _setup_sculpted_seabed() -> void:
	var nx: int = 92
	var nz: int = 92
	var x_min: float = -65.0
	var x_max: float = 65.0
	var z_min: float = -82.0
	var z_max: float = 26.0

	var pts: Array[Vector3] = []
	var nrms: Array[Vector3] = []
	pts.resize((nx + 1) * (nz + 1))
	nrms.resize((nx + 1) * (nz + 1))

	for iz in range(nz + 1):
		var wz: float = lerpf(z_min, z_max, float(iz) / float(nz))
		for ix in range(nx + 1):
			var wx: float = lerpf(x_min, x_max, float(ix) / float(nx))
			pts[iz * (nx + 1) + ix] = Vector3(wx, get_seabed_height(wx, wz), wz)

	for iz in range(nz + 1):
		for ix in range(nx + 1):
			var p: Vector3 = pts[iz * (nx + 1) + ix]
			var hl: float = get_seabed_height(p.x - 0.65, p.z)
			var hr: float = get_seabed_height(p.x + 0.65, p.z)
			var hd: float = get_seabed_height(p.x, p.z - 0.65)
			var hu: float = get_seabed_height(p.x, p.z + 0.65)
			nrms[iz * (nx + 1) + ix] = Vector3(hl - hr, 1.3, hd - hu).normalized()

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(nx * nz * 6)
	norms.resize(nx * nz * 6)
	var k: int = 0
	for iz in range(nz):
		for ix in range(nx):
			var i00: int = iz * (nx + 1) + ix
			var i10: int = i00 + 1
			var i01: int = i00 + (nx + 1)
			var i11: int = i01 + 1
			verts[k] = pts[i00]; norms[k] = nrms[i00]
			verts[k + 1] = pts[i10]; norms[k + 1] = nrms[i10]
			verts[k + 2] = pts[i11]; norms[k + 2] = nrms[i11]
			verts[k + 3] = pts[i00]; norms[k + 3] = nrms[i00]
			verts[k + 4] = pts[i11]; norms[k + 4] = nrms[i11]
			verts[k + 5] = pts[i01]; norms[k + 5] = nrms[i01]
			k += 6

	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	_seabed_mat = ShaderMaterial.new()
	_seabed_mat.shader = load("res://shaders/seabed_caustics.gdshader") as Shader

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "SculptedSeabed"
	var t_mesh := MeshInstance3D.new()
	t_mesh.mesh = mesh
	t_mesh.material_override = _seabed_mat
	terrain_body.add_child(t_mesh)

	var t_col := CollisionShape3D.new()
	t_col.shape = mesh.create_trimesh_shape()
	terrain_body.add_child(t_col)
	_add_site_child(terrain_body)


func _setup_calibration_deck() -> void:
	# Zone 1: Tactical Concrete Engineering Calibration Pad (-7.7m top, phosphor-green grid + crimson axis!)
	var deck := StaticBody3D.new()
	deck.position = Vector3(0.0, -8.0, -2.0)
	var dcol := CollisionShape3D.new()
	var dbox := BoxShape3D.new()
	dbox.size = Vector3(16.0, 0.6, 16.0)
	dcol.shape = dbox
	deck.add_child(dcol)

	var dmesh := MeshInstance3D.new()
	var dbm := BoxMesh.new()
	dbm.size = Vector3(16.0, 0.6, 16.0)
	dmesh.mesh = dbm
	dmesh.material_override = PBRMaterials.get_concrete(Color(0.38, 0.43, 0.45), 0.35)
	deck.add_child(dmesh)

	# Perimeter clean light-slate & crimson architectural curb
	var haz_mat := PBRMaterials.get_hazard_stripe(Color(0.78, 0.16, 0.20), Color(0.24, 0.27, 0.29), 1.5)
	for edge in [
		[Vector3(16.2, 0.14, 0.24), Vector3(0.0, 0.31, -8.0)],
		[Vector3(16.2, 0.14, 0.24), Vector3(0.0, 0.31, 8.0)],
		[Vector3(0.24, 0.14, 16.2), Vector3(-8.0, 0.31, 0.0)],
		[Vector3(0.24, 0.14, 16.2), Vector3(8.0, 0.31, 0.0)],
	]:
		var em := MeshInstance3D.new()
		var eb := BoxMesh.new()
		eb.size = edge[0]
		em.mesh = eb
		em.position = edge[1]
		em.material_override = haz_mat
		deck.add_child(em)
	_add_site_child(deck)

	# Crisp matte dark-slate metric grid + refined crimson center axis (zero neon glow!)
	var grid_slate := StandardMaterial3D.new()
	grid_slate.albedo_color = Color(0.32, 0.35, 0.37)
	grid_slate.roughness = 0.65
	var grid_red := StandardMaterial3D.new()
	grid_red.albedo_color = Color(0.78, 0.16, 0.20)
	grid_red.roughness = 0.45

	for i in range(-7, 8):
		var line_x := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(15.0, 0.014, 0.035 if i != 0 else 0.080)
		line_x.mesh = bx
		line_x.material_override = grid_red if i == 0 else grid_slate
		line_x.position = Vector3(0.0, -7.69, -2.0 + float(i))
		_add_site_child(line_x)

		var line_z := MeshInstance3D.new()
		var bz := BoxMesh.new()
		bz.size = Vector3(0.035 if i != 0 else 0.080, 0.014, 15.0)
		line_z.mesh = bz
		line_z.material_override = grid_red if i == 0 else grid_slate
		line_z.position = Vector3(float(i), -7.69, -2.0)
		_add_site_child(line_z)

	# Vertical Depth Ruler Pole (0m -> 7.5m, solid collider)
	var pole_body := StaticBody3D.new()
	pole_body.name = "CalibrationDepthPole"
	pole_body.position = Vector3(4.5, -4.0, -4.5)
	var pole_col := CollisionShape3D.new()
	var pole_cs := CylinderShape3D.new()
	pole_cs.radius = 0.11
	pole_cs.height = 8.0
	pole_col.shape = pole_cs
	pole_body.add_child(pole_col)

	var pole := MeshInstance3D.new()
	var pcyl := CylinderMesh.new()
	pcyl.top_radius = 0.065
	pcyl.bottom_radius = 0.065
	pcyl.height = 8.0
	pole.mesh = pcyl
	pole.material_override = PBRMaterials.get_brushed_metal(Color(0.68, 0.72, 0.68), 0.78, 0.32)
	pole_body.add_child(pole)

	var band_red := PBRMaterials.get_emissive_led(Color(0.98, 0.18, 0.22), 1.4)
	var band_grn := PBRMaterials.get_emissive_led(Color(0.12, 0.96, 0.45), 1.4)
	for m in range(1, 8):
		var band := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = 0.115
		bc.bottom_radius = 0.115
		bc.height = 0.08
		band.mesh = bc
		band.position = Vector3(0.0, 4.0 - float(m), 0.0)
		band.material_override = band_red if (m % 2 == 0) else band_grn
		pole_body.add_child(band)
	_add_site_child(pole_body)


func _setup_catamaran_and_tms() -> void:
	# Tactical Black/Red Research Catamaran + Sculpted Pontoons + Subsea TMS Garage
	var boat := StaticBody3D.new()
	boat.name = "ResearchCatamaran"
	boat.position = Vector3(0.0, 0.12, 3.3)

	var mat_hull := PBRMaterials.get_syntactic_foam(Color(0.68, 0.72, 0.74), 1.2)
	var mat_crimson := PBRMaterials.get_syntactic_foam(Color(0.76, 0.16, 0.20), 1.5)
	var mat_steel := PBRMaterials.get_brushed_metal(Color(0.62, 0.65, 0.67), 0.70, 0.32, 1.5)
	var mat_glass := PBRMaterials.get_acrylic_glass()
	var mat_haz := PBRMaterials.get_hazard_stripe(Color(0.80, 0.18, 0.22), Color(0.24, 0.27, 0.29), 1.8)
	var mat_tms_grn := PBRMaterials.get_emissive_led(Color(0.14, 0.68, 0.42), 1.1)

	var pontoon_mesh: ArrayMesh = ProceduralMeshes.build_tapered_pontoon(4.8, 0.64, 0.48)
	for sx in [-1.15, 1.15]:
		var pontoon := MeshInstance3D.new()
		pontoon.mesh = pontoon_mesh
		pontoon.position = Vector3(sx, -0.05, 0.0)
		pontoon.material_override = mat_hull
		boat.add_child(pontoon)

		var pcol := CollisionShape3D.new()
		var pbox := BoxShape3D.new()
		pbox.size = Vector3(0.62, 0.45, 4.6)
		pcol.shape = pbox
		pcol.position = Vector3(sx, -0.05, 0.0)
		boat.add_child(pcol)

	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(2.9, 0.18, 3.8)
	deck.mesh = dm
	deck.position = Vector3(0.0, 0.24, 0.0)
	deck.material_override = mat_crimson
	boat.add_child(deck)
	var d_col := CollisionShape3D.new()
	var d_box := BoxShape3D.new()
	d_box.size = Vector3(2.9, 0.18, 3.8)
	d_col.shape = d_box
	d_col.position = Vector3(0.0, 0.24, 0.0)
	boat.add_child(d_col)

	var cabin := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.85, 0.92, 1.65)
	cabin.mesh = cm
	cabin.position = Vector3(0.0, 0.80, 0.85)
	cabin.material_override = mat_hull
	boat.add_child(cabin)
	var c_col := CollisionShape3D.new()
	var c_box := BoxShape3D.new()
	c_box.size = Vector3(1.85, 0.92, 1.65)
	c_col.shape = c_box
	c_col.position = Vector3(0.0, 0.80, 0.85)
	boat.add_child(c_col)

	# Bridge windshield glass + radar mast
	var wind := MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(1.65, 0.42, 0.08)
	wind.mesh = wm
	wind.position = Vector3(0.0, 0.92, 0.01)
	wind.material_override = mat_glass
	boat.add_child(wind)

	# Rear A-Frame launch gantry + winch drum
	for sx in [-0.74, 0.74]:
		var strut := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.045
		sm.bottom_radius = 0.055
		sm.height = 1.72
		strut.mesh = sm
		strut.position = Vector3(sx, 0.95, -0.88)
		strut.rotation_degrees = Vector3(18.0, 0.0, 0.0)
		strut.material_override = mat_steel
		boat.add_child(strut)
	var crossbar := MeshInstance3D.new()
	var cbm := CylinderMesh.new()
	cbm.top_radius = 0.05
	cbm.bottom_radius = 0.05
	cbm.height = 1.56
	crossbar.mesh = cbm
	crossbar.position = Vector3(0.0, 1.72, -1.16)
	crossbar.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	crossbar.material_override = mat_haz
	boat.add_child(crossbar)
	_add_site_child(boat)

	# Subsea Tactical TMS Docking Cage (enterable, solid roof/base/posts, green docking strobes)
	var tms := StaticBody3D.new()
	tms.name = "SubseaTMSCage"
	tms.position = tms_dock_pos

	var cable := MeshInstance3D.new()
	var cc := CylinderMesh.new()
	cc.top_radius = 0.018
	cc.bottom_radius = 0.018
	cc.height = 2.4
	cable.mesh = cc
	cable.position = Vector3(0.0, 1.65, 0.0)
	cable.material_override = mat_steel
	tms.add_child(cable)

	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(1.22, 0.14, 1.22)
	roof.mesh = rm
	roof.position = Vector3(0.0, 0.52, 0.0)
	roof.material_override = mat_haz
	tms.add_child(roof)
	var roof_col := CollisionShape3D.new()
	var roof_box := BoxShape3D.new()
	roof_box.size = Vector3(1.22, 0.14, 1.22)
	roof_col.shape = roof_box
	roof_col.position = Vector3(0.0, 0.52, 0.0)
	tms.add_child(roof_col)

	var base_plate := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.22, 0.08, 1.22)
	base_plate.mesh = bm
	base_plate.position = Vector3(0.0, -0.52, 0.0)
	base_plate.material_override = mat_steel
	tms.add_child(base_plate)
	var base_col := CollisionShape3D.new()
	var base_box := BoxShape3D.new()
	base_box.size = Vector3(1.22, 0.08, 1.22)
	base_col.shape = base_box
	base_col.position = Vector3(0.0, -0.52, 0.0)
	tms.add_child(base_col)

	for cx in [-0.54, 0.54]:
		for cz in [-0.54, 0.54]:
			var post := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.028
			pm.bottom_radius = 0.028
			pm.height = 1.04
			post.mesh = pm
			post.position = Vector3(cx, 0.0, cz)
			post.material_override = mat_steel
			tms.add_child(post)

			var p_col := CollisionShape3D.new()
			var p_cs := CylinderShape3D.new()
			p_cs.radius = 0.036
			p_cs.height = 1.04
			p_col.shape = p_cs
			p_col.position = Vector3(cx, 0.0, cz)
			tms.add_child(p_col)

			var guide := MeshInstance3D.new()
			var gm := SphereMesh.new()
			gm.radius = 0.04
			gm.height = 0.08
			guide.mesh = gm
			guide.position = Vector3(cx, 0.44, cz)
			guide.material_override = mat_tms_grn
			tms.add_child(guide)

	var tms_light := OmniLight3D.new()
	tms_light.position = Vector3(0.0, 0.34, 0.0)
	tms_light.light_color = Color(0.94, 0.97, 0.96)
	tms_light.light_energy = 1.3
	tms_light.omni_range = 7.5
	tms.add_child(tms_light)

	_add_site_child(tms)
	launch_rig_rids = [boat.get_rid(), tms.get_rid()]
	# Clean front-mouth fairlead eyelet 6 cm below the TMS roof & clear of side posts
	tether_anchor_world = Vector3(0.0, -1.66, 1.82)


func _setup_slalom_rings() -> void:
	ring_nodes.clear()
	ring_positions = [
		Vector3(6.0, -3.5, -8.0),
		Vector3(11.0, -5.5, -13.0),
		Vector3(16.0, -8.0, -17.0),
		Vector3(21.0, -6.5, -22.0),
		Vector3(24.0, -10.0, -27.0),
		Vector3(19.0, -13.0, -32.0),
		Vector3(13.0, -11.0, -36.0),
		Vector3(8.0, -9.0, -40.0),
	]
	var yaw_angles: Array[float] = [-20.0, -35.0, -25.0, 10.0, 35.0, 40.0, 20.0, 0.0]
	var mat_anchor := PBRMaterials.get_brushed_metal(Color(0.20, 0.22, 0.21), 0.78, 0.42)

	for i in range(ring_positions.size()):
		var r_root := StaticBody3D.new()
		r_root.name = "SlalomRing_%d" % i
		r_root.position = ring_positions[i]
		r_root.rotation_degrees = Vector3(0.0, yaw_angles[i], 0.0)

		var torus_mi := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.15
		torus.outer_radius = 1.42
		torus_mi.mesh = torus
		torus_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		torus_mi.material_override = PBRMaterials.get_syntactic_foam(Color(0.80, 0.18, 0.22), 2.0)
		r_root.add_child(torus_mi)

		# 12 solid perimeter collider blocks (hollow 2.2m fly-through center!)
		for seg_i in range(12):
			var ang: float = float(seg_i) * TAU / 12.0
			var seg_col := CollisionShape3D.new()
			var seg_box := BoxShape3D.new()
			seg_box.size = Vector3(0.28, 0.70, 0.28)
			seg_col.shape = seg_box
			seg_col.position = Vector3(cos(ang) * 1.285, sin(ang) * 1.285, 0.0)
			seg_col.rotation = Vector3(0.0, 0.0, ang)
			r_root.add_child(seg_col)

		var floor_y: float = get_seabed_height(ring_positions[i].x, ring_positions[i].z)
		var rope := MeshInstance3D.new()
		var rc := CylinderMesh.new()
		rc.top_radius = 0.024
		rc.bottom_radius = 0.024
		var rope_h: float = max(1.0, ring_positions[i].y - 1.35 - floor_y)
		rc.height = rope_h
		rope.mesh = rc
		rope.position = Vector3(0.0, -1.35 - rope_h * 0.5, 0.0)
		rope.material_override = mat_anchor
		r_root.add_child(rope)

		var rope_col := CollisionShape3D.new()
		var rope_cs := CylinderShape3D.new()
		rope_cs.radius = 0.04
		rope_cs.height = rope_h
		rope_col.shape = rope_cs
		rope_col.position = Vector3(0.0, -1.35 - rope_h * 0.5, 0.0)
		r_root.add_child(rope_col)

		_add_site_child(r_root)
		ring_nodes.append(r_root)


func _setup_pipeline_zone() -> void:
	var pipe_mat := PBRMaterials.get_rusted_marine_steel(Color(0.82, 0.62, 0.16), 0.75)
	var conc_mat := PBRMaterials.get_concrete(Color(0.28, 0.30, 0.29), 0.55)
	var flange_mat := PBRMaterials.get_brushed_metal(Color(0.24, 0.26, 0.25), 0.80, 0.42)

	var pipe_body := StaticBody3D.new()
	pipe_body.position = Vector3(-18.0, -16.0, -22.0)
	pipe_body.rotation_degrees = Vector3(0.0, -35.0, 0.0)

	var pcol := CollisionShape3D.new()
	var pcyl_s := CylinderShape3D.new()
	pcyl_s.radius = 0.45
	pcyl_s.height = 28.0
	pcol.shape = pcyl_s
	pcol.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pipe_body.add_child(pcol)

	var pmesh := MeshInstance3D.new()
	var pcyl := CylinderMesh.new()
	pcyl.top_radius = 0.45
	pcyl.bottom_radius = 0.45
	pcyl.height = 28.0
	pcyl.radial_segments = 24
	pmesh.mesh = pcyl
	pmesh.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	pmesh.material_override = pipe_mat
	pipe_body.add_child(pmesh)

	# Bolted pipe joint flanges + concrete sleeper saddles
	for s_i in range(-12, 13, 6):
		var fl := MeshInstance3D.new()
		var fc := CylinderMesh.new()
		fc.top_radius = 0.54
		fc.bottom_radius = 0.54
		fc.height = 0.14
		fl.mesh = fc
		fl.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		fl.position = Vector3(0.0, 0.0, float(s_i) + 2.8)
		fl.material_override = flange_mat
		pipe_body.add_child(fl)

		var saddle := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(1.65, 1.25, 0.92)
		saddle.mesh = sbox
		saddle.position = Vector3(0.0, -0.82, float(s_i))
		saddle.material_override = conc_mat
		pipe_body.add_child(saddle)

		var scol := CollisionShape3D.new()
		var s_cs := BoxShape3D.new()
		s_cs.size = Vector3(1.65, 1.25, 0.92)
		scol.shape = s_cs
		scol.position = Vector3(0.0, -0.82, float(s_i))
		pipe_body.add_child(scol)

	_add_site_child(pipe_body)
	_spawn_baslangic_pipeline_valves()


func _spawn_baslangic_pipeline_valves(mf: Dictionary = {}) -> void:
	leak_nodes.clear()
	leak_positions.clear()
	var sp_d: Dictionary = mf.get("interactable_spawns", {}) if mf.get("interactable_spawns") is Dictionary else {}
	var lv_arr: Array = sp_d.get("leak_valves", []) if sp_d.get("leak_valves") is Array else []
	var valve_pts: Array[Vector3] = []
	for item in lv_arr:
		if item is Array and (item as Array).size() >= 3:
			valve_pts.append(_vec3_from_arr(item, Vector3.ZERO))
	if valve_pts.is_empty():
		var pipe_xform := Transform3D(Basis(Vector3.UP, deg_to_rad(-35.0)), Vector3(-18.0, -16.0, -22.0))
		for z_off in [-9.5, -3.5, 3.5, 9.5]:
			valve_pts.append(pipe_xform * Vector3(0.0, 0.52, float(z_off)))
	var leak_idx_counter: int = 0
	for world_p in valve_pts:
		leak_positions.append(world_p)

		var marker := Node3D.new()
		marker.position = world_p

		var beacon := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.22
		sph.height = 0.44
		beacon.mesh = sph
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.98, 0.16, 0.18, 0.80)
		bmat.emission_enabled = true
		bmat.emission = Color(0.98, 0.14, 0.12)
		bmat.emission_energy_multiplier = 2.0
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beacon.material_override = bmat
		marker.add_child(beacon)

		var valve := StaticBody3D.new()
		valve.name = "PipelineValve_%d" % leak_idx_counter
		valve.position = world_p + Vector3(0.0, 0.28, 0.0)
		var vcol := CollisionShape3D.new()
		var vcs := CylinderShape3D.new()
		vcs.radius = 0.19
		vcs.height = 0.08
		vcol.shape = vcs
		valve.add_child(vcol)
		var vmat := PBRMaterials.get_brushed_metal(Color(0.94, 0.16, 0.18), 0.55, 0.32)
		var v_ring := MeshInstance3D.new()
		var v_tor := TorusMesh.new()
		v_tor.inner_radius = 0.13
		v_tor.outer_radius = 0.19
		v_ring.mesh = v_tor
		v_ring.material_override = vmat
		valve.add_child(v_ring)
		var v_bar := MeshInstance3D.new()
		var v_box := BoxMesh.new()
		v_box.size = Vector3(0.32, 0.03, 0.03)
		v_bar.mesh = v_box
		v_bar.material_override = vmat
		valve.add_child(v_bar)
		valve.set_meta("kind", "valve")
		valve.set_meta("leak_idx", leak_idx_counter)
		valve.set_meta("done", false)
		valve.set_meta("label", "Boru Vanası #%d" % (leak_idx_counter + 1))
		_add_site_child(valve)
		interactables.append(valve)

		var bubbles := GPUParticles3D.new()
		bubbles.name = "LeakBubbles"
		bubbles.amount = 34
		bubbles.lifetime = 3.6
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 14.0
		pmat.initial_velocity_min = 0.9
		pmat.initial_velocity_max = 1.8
		pmat.gravity = Vector3(0.0, 0.40, 0.0)
		bubbles.process_material = pmat
		var b_draw := SphereMesh.new()
		b_draw.radius = 0.042
		b_draw.height = 0.084
		var b_dmat := StandardMaterial3D.new()
		b_dmat.albedo_color = Color(0.84, 0.94, 0.88, 0.72)
		b_dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		b_draw.material = b_dmat
		bubbles.draw_pass_1 = b_draw
		marker.add_child(bubbles)

		_add_site_child(marker)
		leak_nodes.append(marker)
		leak_idx_counter += 1


func _setup_offshore_jacket_rig() -> void:
	var rig := StaticBody3D.new()
	rig.name = "OffshoreJacketRig"
	var rx: float = -7.5
	var rz: float = -32.0
	var ry: float = get_seabed_height(rx, rz)
	rig.position = Vector3(rx, ry, rz)

	var mat_steel := PBRMaterials.get_rusted_marine_steel(Color(0.46, 0.44, 0.40), 0.55)
	var mat_anode := PBRMaterials.get_brushed_metal(Color(0.74, 0.78, 0.72), 0.85, 0.35)

	var h_tower: float = 14.0
	for sx in [-1.8, 1.8]:
		for sz in [-1.8, 1.8]:
			var leg_m := MeshInstance3D.new()
			var lc := CylinderMesh.new()
			lc.top_radius = 0.19
			lc.bottom_radius = 0.25
			lc.height = h_tower
			leg_m.mesh = lc
			leg_m.position = Vector3(sx, h_tower * 0.5, sz)
			leg_m.material_override = mat_steel
			rig.add_child(leg_m)

			var col := CollisionShape3D.new()
			var cs := CylinderShape3D.new()
			cs.radius = 0.23
			cs.height = h_tower
			col.shape = cs
			col.position = Vector3(sx, h_tower * 0.5, sz)
			rig.add_child(col)

	for lvl in [3.5, 7.5, 11.5]:
		for sz in [-1.8, 1.8]:
			var bx := MeshInstance3D.new()
			var bxm := BoxMesh.new()
			bxm.size = Vector3(3.6, 0.18, 0.18)
			bx.mesh = bxm
			bx.position = Vector3(0.0, lvl, sz)
			bx.material_override = mat_steel
			rig.add_child(bx)
			var bx_col := CollisionShape3D.new()
			var bx_cs := BoxShape3D.new()
			bx_cs.size = Vector3(3.6, 0.18, 0.18)
			bx_col.shape = bx_cs
			bx_col.position = Vector3(0.0, lvl, sz)
			rig.add_child(bx_col)
		for sx in [-1.8, 1.8]:
			var bz := MeshInstance3D.new()
			var bzm := BoxMesh.new()
			bzm.size = Vector3(0.18, 0.18, 3.6)
			bz.mesh = bzm
			bz.position = Vector3(sx, lvl, 0.0)
			bz.material_override = mat_steel
			rig.add_child(bz)
			var bz_col := CollisionShape3D.new()
			var bz_cs := BoxShape3D.new()
			bz_cs.size = Vector3(0.18, 0.18, 3.6)
			bz_col.shape = bz_cs
			bz_col.position = Vector3(sx, lvl, 0.0)
			rig.add_child(bz_col)

		# Diagonal X-brace steel pipes for realistic offshore jacket silhouette
		var diag := MeshInstance3D.new()
		var dc := CylinderMesh.new()
		dc.top_radius = 0.065
		dc.bottom_radius = 0.065
		dc.height = 5.1
		diag.mesh = dc
		diag.position = Vector3(0.0, lvl - 1.8, 1.8)
		diag.rotation_degrees = Vector3(0.0, 0.0, 45.0)
		diag.material_override = mat_steel
		rig.add_child(diag)

		var anode := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(0.55, 0.16, 0.24)
		anode.mesh = am
		anode.position = Vector3(1.1, lvl + 0.12, 1.8)
		anode.material_override = mat_anode
		rig.add_child(anode)

	# Crimson obstruction warning beacon at rig summit
	var beacon := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.20
	bm.height = 0.40
	beacon.mesh = bm
	beacon.position = Vector3(0.0, h_tower + 0.25, 0.0)
	beacon.material_override = PBRMaterials.get_emissive_led(Color(0.98, 0.18, 0.16), 2.8)
	rig.add_child(beacon)

	var rig_light := OmniLight3D.new()
	rig_light.position = Vector3(0.0, h_tower + 0.45, 0.0)
	rig_light.light_color = Color(1.0, 0.22, 0.18)
	rig_light.light_energy = 2.4
	rig_light.omni_range = 10.0
	rig.add_child(rig_light)
	_add_site_child(rig)


func _setup_deep_wreck_zone() -> void:
	var wreck := StaticBody3D.new()
	wreck.name = "DeepShipwreck"
	wreck.position = Vector3(4.0, -30.5, -50.0)
	wreck.rotation_degrees = Vector3(4.0, 22.0, -8.0)

	var wmat := PBRMaterials.get_rusted_marine_steel(Color(0.54, 0.42, 0.34), 0.45)
	var mat_dark := PBRMaterials.get_rusted_marine_steel(Color(0.28, 0.24, 0.22), 0.70)

	var hull_col := CollisionShape3D.new()
	var hbox := BoxShape3D.new()
	hbox.size = Vector3(4.2, 2.4, 11.0)
	hull_col.shape = hbox
	wreck.add_child(hull_col)

	# Sculpted Ship Hull with pointed prow & flared gunwales!
	var hull_m := MeshInstance3D.new()
	hull_m.mesh = ProceduralMeshes.build_shipwreck_hull(12.4, 4.4, 2.5)
	hull_m.material_override = wmat
	wreck.add_child(hull_m)

	# Superstructure Bridge + Funnel + Radar Mast + Portholes
	var bridge := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.2, 2.0, 3.0)
	bridge.mesh = bm
	bridge.position = Vector3(0.0, 2.1, 2.8)
	bridge.material_override = wmat
	wreck.add_child(bridge)
	var br_col := CollisionShape3D.new()
	var br_box := BoxShape3D.new()
	br_box.size = Vector3(3.2, 2.0, 3.0)
	br_col.shape = br_box
	br_col.position = Vector3(0.0, 2.1, 2.8)
	wreck.add_child(br_col)

	var funnel := MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 0.55
	fc.bottom_radius = 0.68
	fc.height = 2.4
	funnel.mesh = fc
	funnel.position = Vector3(0.0, 3.4, 3.6)
	funnel.rotation_degrees = Vector3(12.0, 0.0, 0.0)
	funnel.material_override = mat_dark
	wreck.add_child(funnel)

	var mast := MeshInstance3D.new()
	var mc := CylinderMesh.new()
	mc.top_radius = 0.06
	mc.bottom_radius = 0.14
	mc.height = 5.4
	mast.mesh = mc
	mast.position = Vector3(0.0, 3.6, -1.8)
	mast.rotation_degrees = Vector3(-14.0, 0.0, 12.0)
	mast.material_override = mat_dark
	wreck.add_child(mast)

	# Distress crimson strobe on bridge top
	var w_light := OmniLight3D.new()
	w_light.position = Vector3(0.0, 3.3, 2.2)
	w_light.light_color = Color(1.0, 0.22, 0.16)
	w_light.light_energy = 2.6
	w_light.omni_range = 12.0
	wreck.add_child(w_light)
	_add_site_child(wreck)

	deep_station_marker = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.1
	cyl.bottom_radius = 2.1
	cyl.height = 2.6
	deep_station_marker.mesh = cyl
	deep_station_marker.position = deep_station_pos
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.12, 0.96, 0.44, 0.16)
	smat.emission_enabled = true
	smat.emission = Color(0.08, 0.72, 0.28)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	deep_station_marker.material_override = smat
	_add_site_child(deep_station_marker)


func _setup_hydrothermal_vents() -> void:
	vent_positions.clear()
	var vent_coords: Array[Vector2] = [
		Vector2(10.5, -42.5),
		Vector2(-3.5, -45.5),
		Vector2(4.0, -47.2),
	]
	var vent_rock := PBRMaterials.get_rock_material(Color(0.12, 0.11, 0.10), 0.75)
	var magma_mat := PBRMaterials.get_emissive_led(Color(1.0, 0.24, 0.08), 3.0)

	for vi in range(vent_coords.size()):
		var vc: Vector2 = vent_coords[vi]
		var wy: float = get_seabed_height(vc.x, vc.y)
		var h: float = 2.8 + float(vi % 2) * 1.1
		var top_world := Vector3(vc.x, wy + h, vc.y)
		vent_positions.append(top_world)

		var vb := StaticBody3D.new()
		vb.name = "HydrothermalVent_%d" % vi
		vb.position = Vector3(vc.x, wy - 0.15, vc.y)

		var chim := MeshInstance3D.new()
		chim.mesh = ProceduralMeshes.build_hydrothermal_chimney(h, 1.15, 0.34, 70 + vi * 19)
		chim.material_override = vent_rock
		vb.add_child(chim)

		var ccol := CollisionShape3D.new()
		var ccs := CylinderShape3D.new()
		ccs.radius = 0.65
		ccs.height = h
		ccol.shape = ccs
		ccol.position = Vector3(0.0, h * 0.5, 0.0)
		vb.add_child(ccol)

		# Glowing superheated mineral throat + warm orange-crimson abyssal glow
		var glow_m := MeshInstance3D.new()
		var gs := SphereMesh.new()
		gs.radius = 0.24
		gs.height = 0.20
		glow_m.mesh = gs
		glow_m.position = Vector3(0.0, h - 0.12, 0.0)
		glow_m.material_override = magma_mat
		vb.add_child(glow_m)

		var vlight := OmniLight3D.new()
		vlight.position = Vector3(0.0, h + 0.45, 0.0)
		vlight.light_color = Color(1.0, 0.30, 0.12)
		vlight.light_energy = 2.8
		vlight.omni_range = 9.0
		vb.add_child(vlight)

		# Black Smoker Thermal Plume Particles
		var smoke := GPUParticles3D.new()
		smoke.position = Vector3(0.0, h + 0.05, 0.0)
		smoke.amount = 42
		smoke.lifetime = 4.2
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 18.0
		pmat.initial_velocity_min = 1.1
		pmat.initial_velocity_max = 2.1
		pmat.gravity = Vector3(0.0, 0.35, 0.0)
		pmat.scale_min = 0.6
		pmat.scale_max = 2.4
		smoke.process_material = pmat
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.32
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.08, 0.07, 0.06, 0.52)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.material = smat
		smoke.draw_pass_1 = sm
		vb.add_child(smoke)

		_add_site_child(vb)


func _spawn_baslangic_vent_plumes() -> void:
	vent_positions.clear()
	var vent_coords: Array[Vector2] = [
		Vector2(10.5, -42.5),
		Vector2(-3.5, -45.5),
		Vector2(4.0, -47.2),
	]
	for vi in range(vent_coords.size()):
		var vc: Vector2 = vent_coords[vi]
		var wy: float = get_baslangic_seabed_height(vc.x, vc.y)
		var h: float = 2.8 + float(vi % 2) * 1.1
		var top_world := Vector3(vc.x, wy + h, vc.y)
		vent_positions.append(top_world)

		var anchor := Node3D.new()
		anchor.name = "VentPlume_%d" % vi
		anchor.position = Vector3(vc.x, wy - 0.15, vc.y)

		var vlight := OmniLight3D.new()
		vlight.position = Vector3(0.0, h + 0.45, 0.0)
		vlight.light_color = Color(1.0, 0.30, 0.12)
		vlight.light_energy = 2.8
		vlight.omni_range = 9.0
		anchor.add_child(vlight)

		var smoke := GPUParticles3D.new()
		smoke.position = Vector3(0.0, h + 0.05, 0.0)
		smoke.amount = 42
		smoke.lifetime = 4.2
		var pmat := ParticleProcessMaterial.new()
		pmat.direction = Vector3(0.0, 1.0, 0.0)
		pmat.spread = 18.0
		pmat.initial_velocity_min = 1.1
		pmat.initial_velocity_max = 2.1
		pmat.gravity = Vector3(0.0, 0.35, 0.0)
		pmat.scale_min = 0.6
		pmat.scale_max = 2.4
		smoke.process_material = pmat
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.32
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.08, 0.07, 0.06, 0.52)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.material = smat
		smoke.draw_pass_1 = sm
		anchor.add_child(smoke)

		_add_site_child(anchor)


func _setup_boulders_kelp_and_fish() -> void:
	# 1) 32 Procedural Displaced Seafloor Boulders (clean bright coastal limestone gray!)
	var rock_mat := PBRMaterials.get_rock_material(Color(0.56, 0.59, 0.59), 0.55)
	var rock_spots: Array = [
		[-11.0, -5.5, 1.8], [10.5, -4.5, 1.6], [-8.5, -13.0, 2.2], [7.5, -14.5, 1.9],
		[15.0, -9.5, 2.5], [22.0, -15.0, 2.8], [26.5, -24.0, 2.4], [-14.0, -9.0, 2.1],
		[-23.0, -16.0, 2.9], [-12.5, -26.0, 2.3], [1.5, -18.5, 1.7], [8.5, -24.0, 2.4],
		[16.5, -29.0, 2.6], [-2.5, -35.0, 2.2], [11.5, -36.5, 2.7], [-11.0, -40.0, 3.1],
		[16.0, -45.0, 3.0], [-4.5, -52.0, 2.6], [12.5, -54.0, 2.8], [2.0, -39.0, 1.8],
		[-16.5, -32.0, 2.4], [20.5, -37.0, 2.5], [-6.5, 2.5, 1.9], [7.5, 2.0, 1.7],
	]
	for ri in range(rock_spots.size()):
		var rs: Array = rock_spots[ri]
		var rx: float = float(rs[0])
		var rz: float = float(rs[1])
		var rad: float = float(rs[2])
		var wy: float = get_seabed_height(rx, rz)

		var rb := StaticBody3D.new()
		rb.position = Vector3(rx, wy + rad * 0.25, rz)
		rb.rotation_degrees = Vector3(0.0, float(ri * 47 % 360), 0.0)
		var rmi := MeshInstance3D.new()
		rmi.mesh = ProceduralMeshes.build_organic_boulder(rad, 11 + ri * 7, 0.66)
		rmi.material_override = rock_mat
		rb.add_child(rmi)

		var rcol := CollisionShape3D.new()
		var rsh := SphereShape3D.new()
		rsh.radius = rad * 0.78
		rcol.shape = rsh
		rb.add_child(rcol)
		_add_site_child(rb)

	_setup_kelp_and_fish_only()


func _setup_kelp_and_fish_only() -> void:
	# 2) Swaying Organic Kelp Forests
	_kelp_material = ShaderMaterial.new()
	_kelp_material.shader = load("res://shaders/kelp_sway.gdshader") as Shader

	var blade_mesh := PlaneMesh.new()
	blade_mesh.size = Vector2(0.32, 3.5)
	blade_mesh.subdivide_depth = 10
	blade_mesh.orientation = PlaneMesh.FACE_Z

	var kelp_spots: Array[Vector2] = [
		Vector2(-5.5, -5.0), Vector2(5.2, -5.8), Vector2(8.4, -10.5), Vector2(13.5, -14.5),
		Vector2(18.5, -18.5), Vector2(22.0, -24.5), Vector2(-10.5, -12.0), Vector2(-14.0, -18.0),
		Vector2(-8.0, -24.0), Vector2(4.0, -16.0), Vector2(10.5, -26.0), Vector2(15.5, -34.0),
		Vector2(-4.5, -14.5), Vector2(6.5, -2.5), Vector2(-9.5, -3.5), Vector2(12.0, -8.0),
		Vector2(2.0, -22.0), Vector2(-13.0, -28.0), Vector2(14.0, -20.5), Vector2(-16.0, -14.0),
	]
	for spot in kelp_spots:
		var wy: float = get_baslangic_seabed_height(spot.x, spot.y)
		for b_i in range(4):
			var kelp := MeshInstance3D.new()
			kelp.mesh = blade_mesh
			kelp.material_override = _kelp_material
			kelp.position = Vector3(spot.x + (float(b_i) - 1.5) * 0.22, wy + 1.65, spot.y + float(b_i % 2) * 0.22)
			kelp.rotation_degrees = Vector3(0.0, float(b_i) * 46.0, 0.0)
			kelp.scale = Vector3(1.0, 0.78 + float(b_i) * 0.20, 1.0)
			_add_site_child(kelp)

	# 3) 3 Sculpted Vertex-Animated Fish Schools
	var fish_mesh: ArrayMesh = ProceduralMeshes.build_sculpted_fish(0.30)
	var fish_mat := ShaderMaterial.new()
	fish_mat.shader = load("res://shaders/fish_swim.gdshader") as Shader

	for school_center in [Vector3(9.5, -5.8, -14.5), Vector3(-7.0, -11.5, -30.0), Vector3(-3.5, -4.5, -7.0)]:
		var count: int = 34
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = count
		mm.mesh = fish_mesh
		mmi.multimesh = mm
		mmi.material_override = fish_mat
		_add_site_child(mmi)

		var offsets: Array[Vector3] = []
		var phases: Array[float] = []
		for fi in range(count):
			var ang: float = (float(fi) / float(count)) * TAU
			offsets.append(Vector3(cos(ang) * (1.8 + float(fi % 4) * 0.45), float((fi % 5) - 2) * 0.35, sin(ang) * (1.6 + float(fi % 3) * 0.5)))
			phases.append(float(fi) * 0.41)

		_fish_schools.append({
			"mmi": mmi,
			"center": school_center,
			"offsets": offsets,
			"phases": phases,
		})


func _animate_fish_schools() -> void:
	for s in _fish_schools:
		var mmi: MultiMeshInstance3D = s["mmi"] as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var mm: MultiMesh = mmi.multimesh
		var center: Vector3 = s["center"] as Vector3
		var offsets: Array = s["offsets"]
		var phases: Array = s["phases"]
		for i in range(mm.instance_count):
			var ph: float = float(phases[i])
			var off: Vector3 = offsets[i] as Vector3
			var t: float = _sim_time * 0.58 + ph
			var pos := center + Vector3(
				off.x * cos(t) - off.z * sin(t) * 0.35,
				off.y + sin(t * 2.1) * 0.25,
				off.z * sin(t) + off.x * cos(t) * 0.35
			)
			var next_t: float = t + 0.05
			var next_pos := center + Vector3(
				off.x * cos(next_t) - off.z * sin(next_t) * 0.35,
				off.y + sin(next_t * 2.1) * 0.25,
				off.z * sin(next_t) + off.x * cos(next_t) * 0.35
			)
			var delta_p: Vector3 = next_pos - pos
			var dir: Vector3 = delta_p.normalized() if delta_p.length_squared() > 1e-6 else Vector3.FORWARD
			if absf(dir.dot(Vector3.UP)) > 0.98:
				dir = Vector3.FORWARD
			mm.set_instance_transform(i, Transform3D(Basis.looking_at(dir, Vector3.UP), pos))


func _setup_interactive_props() -> void:
	var basket := StaticBody3D.new()
	basket.name = "RecoveryBasket"
	basket.position = recovery_basket_pos
	var bmat := PBRMaterials.get_hazard_stripe(Color(0.80, 0.18, 0.22), Color(0.26, 0.29, 0.31), 2.0)
	var base_steel := PBRMaterials.get_brushed_metal(Color(0.64, 0.67, 0.69), 0.68, 0.36)
	var gmat := PBRMaterials.get_emissive_led(Color(0.14, 0.66, 0.42), 1.1)

	var base_m := MeshInstance3D.new()
	var base_b := BoxMesh.new()
	base_b.size = Vector3(1.5, 0.08, 1.5)
	base_m.mesh = base_b
	base_m.position = Vector3(0.0, -0.24, 0.0)
	base_m.material_override = base_steel
	basket.add_child(base_m)

	var base_col := CollisionShape3D.new()
	var base_cs := BoxShape3D.new()
	base_cs.size = Vector3(1.5, 0.08, 1.5)
	base_col.shape = base_cs
	base_col.position = Vector3(0.0, -0.24, 0.0)
	basket.add_child(base_col)

	for wall_spec in [
		[Vector3(1.5, 0.36, 0.08), Vector3(0.0, -0.06, -0.72)],
		[Vector3(1.5, 0.36, 0.08), Vector3(0.0, -0.06, 0.72)],
		[Vector3(0.08, 0.36, 1.4), Vector3(-0.72, -0.06, 0.0)],
		[Vector3(0.08, 0.36, 1.4), Vector3(0.72, -0.06, 0.0)],
	]:
		var wm := MeshInstance3D.new()
		var wb := BoxMesh.new()
		wb.size = wall_spec[0]
		wm.mesh = wb
		wm.position = wall_spec[1]
		wm.material_override = bmat
		basket.add_child(wm)

		var w_col := CollisionShape3D.new()
		var w_cs := BoxShape3D.new()
		w_cs.size = wall_spec[0]
		w_col.shape = w_cs
		w_col.position = wall_spec[1]
		basket.add_child(w_col)

	for cx in [-0.70, 0.70]:
		for cz in [-0.70, 0.70]:
			var post := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radius = 0.06
			pm.height = 0.12
			post.mesh = pm
			post.position = Vector3(cx, 0.16, cz)
			post.material_override = gmat
			basket.add_child(post)
	_add_site_child(basket)

	_spawn_grabbable_prop("Eğitim Numunesi", Vector3(-1.8, -7.52, -3.6), 0.48, Color(0.12, 0.96, 0.46), false)
	_spawn_grabbable_prop("Resif Çekirdek Numunesi", Vector3(9.0, get_baslangic_seabed_height(9.0, -11.0) + 0.18, -11.0), 0.65, Color(0.18, 0.92, 0.38), false)
	_spawn_grabbable_prop("Uçuş Kara Kutusu (Blackbox)", blackbox_pos, 1.25, Color(0.98, 0.18, 0.14), true)


func _spawn_grabbable_prop(label_txt: String, pos: Vector3, submerged_kg: float, col: Color, is_blackbox: bool) -> void:
	var item := StaticBody3D.new()
	item.name = label_txt.replace(" ", "_")
	item.position = pos

	var col_shape := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(0.24, 0.16, 0.28) if is_blackbox else Vector3(0.14, 0.28, 0.14)
	col_shape.shape = bshape
	item.add_child(col_shape)

	var mat := PBRMaterials.get_syntactic_foam(col, 5.0).duplicate() as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = col * 0.45

	var mesh := MeshInstance3D.new()
	if is_blackbox:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.24, 0.16, 0.28)
		mesh.mesh = bm
		var ping := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.05
		sp.height = 0.10
		ping.mesh = sp
		ping.position = Vector3(0.0, 0.12, 0.0)
		ping.material_override = PBRMaterials.get_emissive_led(Color(1.0, 0.24, 0.14), 2.8)
		item.add_child(ping)
	else:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 0.26
		mesh.mesh = cm
	mesh.material_override = mat
	item.add_child(mesh)

	item.set_meta("kind", "grabbable")
	item.set_meta("label", label_txt)
	item.set_meta("submerged_mass_kg", submerged_kg)
	item.set_meta("spawn_pos", pos)
	item.set_meta("done", false)
	item.set_meta("col_shape", col_shape)
	_add_site_child(item)
	interactables.append(item)


func reset_interactive_props() -> void:
	recovered_items.clear()
	sealed_valves_count = 0
	for st in site_inspection_targets:
		st["photographed"] = false
	if hazards != null:
		hazards.reset_all()
	var target_parent: Node = _site_root if (_site_root != null and is_instance_valid(_site_root)) else self
	for node in interactables:
		if not is_instance_valid(node):
			continue
		node.set_meta("done", false)
		var kind: String = str(node.get_meta("kind", "grabbable"))
		if kind == "grabbable":
			if node.get_parent() != target_parent:
				if node.get_parent() != null:
					node.get_parent().remove_child(node)
				target_parent.add_child(node)
			node.global_position = node.get_meta("spawn_pos") as Vector3
			node.global_rotation = Vector3.ZERO
			if node.has_meta("col_shape"):
				var cs: CollisionShape3D = node.get_meta("col_shape") as CollisionShape3D
				if cs != null:
					cs.disabled = false


func _get_effective_drop_zones() -> Array[Vector3]:
	if not drop_zone_positions.is_empty():
		return drop_zone_positions
	if dive_site_id == "baslangic":
		return [recovery_basket_pos]
	return []


func try_register_basket_drop(item: Node3D) -> bool:
	var zones: Array[Vector3] = _get_effective_drop_zones()
	if zones.is_empty():
		return false
	var max_r: float = 1.65 if dive_site_id == "baslangic" else 1.15
	var best_dz := Vector3.ZERO
	var best_d: float = max_r
	var hit: bool = false
	for dz in zones:
		var d: float = item.global_position.distance_to(dz)
		if d < best_d:
			best_d = d
			best_dz = dz
			hit = true
	if not hit:
		return false
	item.set_meta("done", true)
	var slot: int = recovered_items.size()
	if dive_site_id == "havuz":
		item.global_position = best_dz + Vector3(-0.14 + float(slot % 2) * 0.28, 0.04, -0.10 + float((slot / 2) % 2) * 0.20)
	else:
		item.global_position = best_dz + Vector3(-0.35 + float(slot % 3) * 0.35, -0.05, -0.25 + float(slot / 3) * 0.35)
	var lbl: String = str(item.get_meta("label", "Numune"))
	if not recovered_items.has(lbl):
		recovered_items.append(lbl)
	return true


func get_primary_waypoint(mission_id: int, rov: ROVVehicle, mission_mgr: MissionManager) -> Dictionary:
	if rov != null and rov.grabbed_item != null:
		var zones: Array[Vector3] = _get_effective_drop_zones()
		if not zones.is_empty():
			var best_dz: Vector3 = zones[0]
			var best_d: float = rov.global_position.distance_to(best_dz)
			for dz in zones:
				var d: float = rov.global_position.distance_to(dz)
				if d < best_d:
					best_d = d
					best_dz = dz
			return {"has_target": true, "pos": best_dz, "label": "Kurtarma Sepeti"}

	if dive_site_id == "baraj_dalisi" or dive_site_id == "abisal_cukur":
		if rov != null and not site_inspection_targets.is_empty():
			var best_st: Dictionary = {}
			var best_d: float = 9999.0
			for st in site_inspection_targets:
				if bool(st.get("photographed", false)):
					continue
				var sp: Vector3 = st["pos"] as Vector3
				var d: float = rov.global_position.distance_to(sp)
				if d < best_d:
					best_d = d
					best_st = st
			if not best_st.is_empty():
				return {"has_target": true, "pos": best_st["pos"] as Vector3, "label": str(best_st["label"])}
		return {"has_target": false, "pos": Vector3.ZERO, "label": ""}

	if mission_id == MissionManager.MissionType.SLALOM_RINGS and mission_mgr != null:
		for i in range(ring_positions.size()):
			if i < mission_mgr._rings_done.size() and not mission_mgr._rings_done[i]:
				return {"has_target": true, "pos": ring_positions[i], "label": "Kapı #%d" % (i + 1)}

	elif mission_id == MissionManager.MissionType.PIPELINE_INSPECT and mission_mgr != null:
		for i in range(leak_positions.size()):
			if i < mission_mgr._leaks_done.size() and not mission_mgr._leaks_done[i]:
				return {"has_target": true, "pos": leak_positions[i], "label": "Kaçak Vana #%d" % (i + 1)}

	elif mission_id == MissionManager.MissionType.BLACKBOX_RECOVERY:
		if not recovered_items.has("Uçuş Kara Kutusu (Blackbox)"):
			return {"has_target": true, "pos": blackbox_pos, "label": "Kara Kutu (2.2 kg)"}

	elif mission_id == MissionManager.MissionType.DEEP_STATION_KEEP:
		return {"has_target": true, "pos": deep_station_pos, "label": "Termal İstasyon"}

	elif mission_id == MissionManager.MissionType.EMERGENCY_TMS_RETURN:
		return {"has_target": true, "pos": tms_dock_pos, "label": "TMS Acil Garaj"}

	elif mission_id == MissionManager.MissionType.COMMERCIAL_INSPECTION and hazards != null:
		for bp in hazards.biofouled_patches:
			if not bool(bp["photographed"]):
				return {"has_target": true, "pos": bp["world_pos"] as Vector3, "label": str(bp["label"])}

	elif mission_id == MissionManager.MissionType.HEAVY_SALVAGE_OPS and hazards != null:
		for hs in hazards.heavy_salvage:
			if not bool(hs["recovered"]):
				var bn: Node3D = hs["node"] as Node3D
				if is_instance_valid(bn):
					return {"has_target": true, "pos": bn.global_position, "label": str(hs["label"])}

	if rov != null:
		var best_d: float = 9999.0
		var best_node: Node3D = null
		for n in interactables:
			if is_instance_valid(n) and not bool(n.get_meta("done", false)):
				var d: float = rov.global_position.distance_to(n.global_position)
				if d < best_d:
					best_d = d
					best_node = n
		if best_node != null:
			return {"has_target": true, "pos": best_node.global_position, "label": str(best_node.get_meta("label", "Hedef"))}

	return {"has_target": false, "pos": Vector3.ZERO, "label": ""}


func get_nearest_interactable_prompt(rov: ROVVehicle) -> String:
	if rov == null:
		return ""
	if rov.grabbed_item != null:
		var zones: Array[Vector3] = _get_effective_drop_zones()
		for dz in zones:
			if rov.global_position.distance_to(dz) < 1.85:
				return "[F] SEPETE TESLİM ET (%s)" % str(rov.grabbed_item.get_meta("label", "Yük"))
		return ""

	var best_d: float = 1.45
	var best_node: Node3D = null
	for n in interactables:
		if not is_instance_valid(n) or bool(n.get_meta("done", false)):
			continue
		var d: float = rov.global_position.distance_to(n.global_position)
		if d < best_d:
			best_d = d
			best_node = n
	if best_node == null:
		return ""
	var lbl: String = str(best_node.get_meta("label", "Nesne"))
	if str(best_node.get_meta("kind", "")) == "valve":
		return "[F] VANAYI KAPAT: %s" % lbl
	return "[F] KISKAÇLA YAKALA: %s" % lbl


func _setup_marine_snow() -> void:
	marine_snow = GPUParticles3D.new()
	marine_snow.amount = 360
	marine_snow.lifetime = 5.5
	marine_snow.visibility_aabb = AABB(Vector3(-25, -25, -25), Vector3(50, 50, 50))
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(14.0, 10.0, 14.0)
	pmat.gravity = Vector3(0.0, -0.035, 0.0)
	pmat.initial_velocity_min = 0.04
	pmat.initial_velocity_max = 0.16
	marine_snow.process_material = pmat

	var pt_mesh := SphereMesh.new()
	pt_mesh.radius = 0.013
	pt_mesh.height = 0.026
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.74, 0.84, 0.76, 0.52)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pt_mesh.material = dmat
	marine_snow.draw_pass_1 = pt_mesh
	add_child(marine_snow)


func set_ring_completed(idx: int, completed: bool) -> void:
	if idx < 0 or idx >= ring_nodes.size():
		return
	var r: Node3D = ring_nodes[idx]
	if r == null or not is_instance_valid(r):
		return
	var mi: MeshInstance3D = r as MeshInstance3D
	if mi == null and r.get_child_count() > 0 and r.get_child(0) is MeshInstance3D:
		mi = r.get_child(0) as MeshInstance3D
	if mi != null:
		if completed:
			mi.material_override = PBRMaterials.get_emissive_led(Color(0.14, 0.68, 0.42), 0.8)
		elif is_using_glb and r is MeshInstance3D:
			mi.material_override = null
		else:
			mi.material_override = PBRMaterials.get_syntactic_foam(Color(0.80, 0.18, 0.22), 2.0)


func set_leak_inspected(idx: int, inspected: bool) -> void:
	if idx < 0 or idx >= leak_nodes.size():
		return
	var l: Node3D = leak_nodes[idx]
	if l.get_child_count() > 0 and l.get_child(0) is MeshInstance3D:
		var mi: MeshInstance3D = l.get_child(0) as MeshInstance3D
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission_enabled = true
		if inspected:
			mat.albedo_color = Color(0.12, 0.98, 0.44, 0.85)
			mat.emission = Color(0.10, 0.88, 0.36)
		else:
			mat.albedo_color = Color(0.98, 0.16, 0.16, 0.85)
			mat.emission = Color(0.98, 0.14, 0.12)
		mat.emission_energy_multiplier = 2.0
		mi.material_override = mat
	var bubbles := l.get_node_or_null("LeakBubbles") as GPUParticles3D
	if bubbles != null:
		bubbles.emitting = not inspected
	var s_cnt: int = 0
	for n in interactables:
		if is_instance_valid(n) and str(n.get_meta("kind", "")) == "valve" and bool(n.get_meta("done", false)):
			s_cnt += 1
	sealed_valves_count = s_cnt


func set_environment_profile(profile: int) -> void:
	env_profile = clampi(profile, EnvironmentProfile.OPEN_SEA, EnvironmentProfile.TEST_POOL)
	if current_field != null:
		if dive_site_id == "abisal_cukur" and env_profile == EnvironmentProfile.NIGHT_DIVE:
			current_field.salinity_kg_m3 = 1028.0
		else:
			current_field.salinity_kg_m3 = get_environment_water_density(env_profile)
	if _god_rays_root != null:
		_god_rays_root.visible = (env_profile == EnvironmentProfile.OPEN_SEA or env_profile == EnvironmentProfile.COASTAL_REEF) and dive_site_id != "havuz"
	if _god_ray_mat != null:
		if env_profile == EnvironmentProfile.COASTAL_REEF:
			_god_ray_mat.set_shader_parameter("beam_color", Color(0.46, 0.78, 0.72, 1.0))
		else:
			_god_ray_mat.set_shader_parameter("beam_color", Color(0.56, 0.84, 0.96, 1.0))
	if _seabed_mat != null:
		match env_profile:
			EnvironmentProfile.OPEN_SEA:
				_seabed_mat.set_shader_parameter("caustic_intensity", 0.68)
				_seabed_mat.set_shader_parameter("caustic_color", Color(0.54, 0.84, 0.96, 1.0))
			EnvironmentProfile.NIGHT_DIVE:
				_seabed_mat.set_shader_parameter("caustic_intensity", 0.0)
			EnvironmentProfile.TURBID_LAKE:
				_seabed_mat.set_shader_parameter("caustic_intensity", 0.04)
				_seabed_mat.set_shader_parameter("caustic_color", Color(0.52, 0.48, 0.28, 1.0))
			EnvironmentProfile.COASTAL_REEF:
				_seabed_mat.set_shader_parameter("caustic_intensity", 0.58)
				_seabed_mat.set_shader_parameter("caustic_color", Color(0.52, 0.84, 0.78, 1.0))
			EnvironmentProfile.TEST_POOL:
				_seabed_mat.set_shader_parameter("caustic_intensity", 0.78)
				_seabed_mat.set_shader_parameter("caustic_color", Color(0.68, 0.92, 1.0, 1.0))
	if _water_mat != null:
		match env_profile:
			EnvironmentProfile.OPEN_SEA:
				_water_mat.set_shader_parameter("shallow_color", Color(0.12, 0.46, 0.66, 0.50))
				_water_mat.set_shader_parameter("deep_color", Color(0.03, 0.16, 0.32, 0.68))
				_water_mat.set_shader_parameter("snell_sky_color", Color(0.54, 0.78, 0.92, 1.0))
				_water_mat.set_shader_parameter("snell_edge_color", Color(0.04, 0.18, 0.32, 1.0))
				_water_mat.set_shader_parameter("snell_emission", 0.24)
			EnvironmentProfile.NIGHT_DIVE:
				_water_mat.set_shader_parameter("shallow_color", Color(0.02, 0.06, 0.12, 0.72))
				_water_mat.set_shader_parameter("deep_color", Color(0.01, 0.03, 0.06, 0.84))
				_water_mat.set_shader_parameter("snell_sky_color", Color(0.08, 0.15, 0.24, 1.0))
				_water_mat.set_shader_parameter("snell_edge_color", Color(0.01, 0.02, 0.05, 1.0))
				_water_mat.set_shader_parameter("snell_emission", 0.05)
			EnvironmentProfile.TURBID_LAKE:
				_water_mat.set_shader_parameter("shallow_color", Color(0.28, 0.29, 0.15, 0.68))
				_water_mat.set_shader_parameter("deep_color", Color(0.14, 0.15, 0.07, 0.80))
				_water_mat.set_shader_parameter("snell_sky_color", Color(0.52, 0.52, 0.34, 1.0))
				_water_mat.set_shader_parameter("snell_edge_color", Color(0.19, 0.20, 0.09, 1.0))
				_water_mat.set_shader_parameter("snell_emission", 0.14)
			EnvironmentProfile.COASTAL_REEF:
				_water_mat.set_shader_parameter("shallow_color", Color(0.11, 0.44, 0.46, 0.54))
				_water_mat.set_shader_parameter("deep_color", Color(0.03, 0.16, 0.19, 0.72))
				_water_mat.set_shader_parameter("snell_sky_color", Color(0.50, 0.78, 0.76, 1.0))
				_water_mat.set_shader_parameter("snell_edge_color", Color(0.04, 0.19, 0.21, 1.0))
				_water_mat.set_shader_parameter("snell_emission", 0.22)
			EnvironmentProfile.TEST_POOL:
				_water_mat.set_shader_parameter("shallow_color", Color(0.18, 0.56, 0.74, 0.38))
				_water_mat.set_shader_parameter("deep_color", Color(0.08, 0.30, 0.46, 0.56))
				_water_mat.set_shader_parameter("snell_sky_color", Color(0.74, 0.90, 0.96, 1.0))
				_water_mat.set_shader_parameter("snell_edge_color", Color(0.09, 0.28, 0.42, 1.0))
				_water_mat.set_shader_parameter("snell_emission", 0.30)
	if marine_snow != null and marine_snow.draw_pass_1 is SphereMesh:
		var sm: SphereMesh = marine_snow.draw_pass_1 as SphereMesh
		if sm.material is StandardMaterial3D:
			var dmat: StandardMaterial3D = sm.material as StandardMaterial3D
			match env_profile:
				EnvironmentProfile.TURBID_LAKE:
					dmat.albedo_color = Color(0.64, 0.60, 0.40, 0.82)
				EnvironmentProfile.NIGHT_DIVE:
					dmat.albedo_color = Color(0.46, 0.62, 0.74, 0.42)
				EnvironmentProfile.COASTAL_REEF:
					dmat.albedo_color = Color(0.66, 0.84, 0.78, 0.58)
				EnvironmentProfile.TEST_POOL:
					dmat.albedo_color = Color(0.84, 0.94, 0.98, 0.14)
				_:
					dmat.albedo_color = Color(0.76, 0.90, 0.96, 0.52)
	update_environment(Vector3(0.0, -2.2, 0.0), Vector3.ZERO, 0.03 if env_profile == EnvironmentProfile.TEST_POOL else 0.16)


func get_environment_name(profile: int = -1) -> String:
	var p: int = env_profile if profile < 0 else profile
	match p:
		EnvironmentProfile.NIGHT_DIVE:
			return "Gece Dalışı"
		EnvironmentProfile.TURBID_LAKE:
			return "Bulanık Göl"
		EnvironmentProfile.COASTAL_REEF:
			return "Kıyı / Resif"
		EnvironmentProfile.TEST_POOL:
			return "Test Havuzu"
		_:
			return "Açık Deniz"


func update_environment(rov_pos: Vector3, current_vec: Vector3, turbidity: float, cam_pos_y: float = -999.0) -> void:
	_last_turbidity = clampf(turbidity, 0.0, 1.0)
	if _border_mat != null:
		_border_mat.set_shader_parameter("rov_world_pos", rov_pos)
	var eff_cam_y: float = rov_pos.y if cam_pos_y < -900.0 else cam_pos_y
	var surf_y: float = get_wave_height(rov_pos.x, rov_pos.z, _sim_time, wave_amplitude_m) if wave_amplitude_m > 0.005 else 0.0
	var above_water_t: float = smoothstep(surf_y - 0.02, surf_y + 0.14, eff_cam_y)
	var depth_m: float = maxf(0.0, -eff_cam_y)
	# Beer-Lambert exponential light attenuation with depth (noticeably darker as ROV descends!)
	var depth_t: float = clampf(1.0 - exp(-depth_m * 0.068), 0.0, 1.0)
	var sun_atten: float = exp(-maxf(0.0, depth_m - 1.5) * 0.105)
	var amb_atten: float = exp(-depth_m * 0.082)
	var lake_t: float = clampf(1.0 - exp(-depth_m * 0.11), 0.0, 1.0)
	var pool_t: float = clampf(1.0 - exp(-depth_m * 0.035), 0.0, 1.0)

	var sky_zenith := Color(0.14, 0.46, 0.65)
	var sky_horizon := Color(0.058, 0.265, 0.435)
	var sky_nadir := Color(0.010, 0.042, 0.095)
	var sky_sun_glow := Color(0.58, 0.86, 0.96)
	var sky_sun_str: float = 0.62
	var sky_atten: float = amb_atten

	if env_node != null and env_node.environment != null:
		var env: Environment = env_node.environment
		match env_profile:
			EnvironmentProfile.NIGHT_DIVE:
				# Deep midnight-navy abyssal darkness: spotlights & volumetric cones become vital!
				sky_horizon = Color(0.004, 0.012, 0.026)
				sky_zenith = Color(0.009, 0.024, 0.048)
				sky_nadir = Color(0.001, 0.003, 0.008)
				sky_sun_glow = Color(0.16, 0.28, 0.44)
				sky_sun_str = 0.12
				sky_atten = 0.20
				env.background_color = sky_horizon
				env.fog_light_color = Color(0.005, 0.015, 0.030)
				env.ambient_light_color = Color(0.12, 0.22, 0.34)
				env.ambient_light_energy = 0.025
				env.fog_density = 0.026 + turbidity * 0.032
				env.volumetric_fog_density = 0.024
				env.volumetric_fog_albedo = Color(0.24, 0.36, 0.48)
				env.volumetric_fog_anisotropy = 0.68
				env.tonemap_exposure = 1.02
			EnvironmentProfile.TURBID_LAKE:
				# Jerlov 3C murky green-brown muddy harbor / silty lake (desaturated natural olive-mud, darkens rapidly!)
				sky_horizon = Color(0.19, 0.20, 0.095).lerp(Color(0.042, 0.048, 0.020), lake_t)
				sky_zenith = Color(0.28, 0.29, 0.16).lerp(Color(0.075, 0.082, 0.038), lake_t)
				sky_nadir = Color(0.055, 0.058, 0.026).lerp(Color(0.012, 0.014, 0.006), lake_t)
				sky_sun_glow = Color(0.55, 0.54, 0.36)
				sky_sun_str = 0.24
				sky_atten = 1.0 - lake_t
				env.background_color = sky_horizon
				env.fog_light_color = sky_horizon
				env.ambient_light_color = Color(0.42, 0.42, 0.26).lerp(Color(0.13, 0.14, 0.07), lake_t)
				env.ambient_light_energy = lerpf(0.38, 0.06, lake_t)
				env.fog_density = 0.13 + turbidity * 0.05 + lake_t * 0.03
				env.volumetric_fog_density = 0.036
				if dive_site_id == "baraj_dalisi":
					env.fog_density = maxf(0.065, env.fog_density * 0.62)
					env.volumetric_fog_density = 0.022
				env.volumetric_fog_albedo = Color(0.42, 0.41, 0.24).lerp(Color(0.13, 0.14, 0.07), lake_t)
				env.volumetric_fog_anisotropy = 0.72
				env.tonemap_exposure = 0.92
			EnvironmentProfile.COASTAL_REEF:
				# Jerlov II Aegean/Marmara coastal petrol-teal (phytoplankton + turquoise depth gradient)
				sky_horizon = Color(0.055, 0.275, 0.305).lerp(Color(0.010, 0.056, 0.072), depth_t)
				sky_zenith = Color(0.14, 0.44, 0.46).lerp(Color(0.022, 0.095, 0.115), depth_t)
				sky_nadir = Color(0.012, 0.062, 0.076).lerp(Color(0.003, 0.014, 0.018), depth_t)
				sky_sun_glow = Color(0.56, 0.85, 0.80)
				sky_sun_str = 0.54
				sky_atten = amb_atten
				env.background_color = sky_horizon
				env.fog_light_color = Color(0.060, 0.29, 0.32).lerp(Color(0.012, 0.060, 0.078), depth_t)
				env.ambient_light_color = Color(0.22, 0.50, 0.52).lerp(Color(0.06, 0.17, 0.20), depth_t)
				env.ambient_light_energy = lerpf(0.07, 0.48, amb_atten)
				env.fog_density = 0.022 + turbidity * 0.052 + depth_t * 0.016
				env.volumetric_fog_density = 0.010 + turbidity * 0.018 + depth_t * 0.010
				env.volumetric_fog_albedo = Color(0.22, 0.48, 0.50).lerp(Color(0.09, 0.20, 0.23), depth_t)
				env.volumetric_fog_anisotropy = lerpf(0.58, 0.69, depth_t)
				env.tonemap_exposure = lerpf(0.95, 0.88, depth_t)
			EnvironmentProfile.TEST_POOL:
				# Crystal-clear indoor engineering test tank (freshwater 1000 kg/m3, balanced lighting without tile blowout)
				sky_horizon = Color(0.105, 0.34, 0.48).lerp(Color(0.038, 0.14, 0.23), pool_t)
				sky_zenith = Color(0.24, 0.56, 0.72).lerp(Color(0.08, 0.24, 0.36), pool_t * 0.55)
				sky_nadir = Color(0.042, 0.14, 0.22)
				sky_sun_glow = Color(0.76, 0.92, 0.98)
				sky_sun_str = 0.35
				sky_atten = 0.78
				env.background_color = sky_horizon
				env.fog_light_color = sky_horizon
				env.ambient_light_color = Color(0.32, 0.56, 0.70)
				env.ambient_light_energy = lerpf(0.36, 0.24, pool_t)
				env.fog_density = 0.0055 + turbidity * 0.020
				env.volumetric_fog_density = 0.0020 + turbidity * 0.008
				env.volumetric_fog_albedo = Color(0.30, 0.54, 0.68)
				env.volumetric_fog_anisotropy = 0.44
				env.tonemap_exposure = 0.80
			_:
				# OPEN_SEA (Jerlov IB): Natural cobalt-blue sunlit shallows -> deep oceanic twilight!
				sky_horizon = Color(0.058, 0.265, 0.435).lerp(Color(0.008, 0.032, 0.078), depth_t)
				sky_zenith = Color(0.14, 0.46, 0.65).lerp(Color(0.015, 0.065, 0.145), depth_t)
				sky_nadir = Color(0.010, 0.042, 0.095).lerp(Color(0.002, 0.008, 0.020), depth_t)
				sky_sun_glow = Color(0.58, 0.86, 0.96)
				sky_sun_str = 0.62
				sky_atten = amb_atten
				env.background_color = sky_horizon
				env.fog_light_color = Color(0.064, 0.285, 0.46).lerp(Color(0.010, 0.038, 0.086), depth_t)
				env.ambient_light_color = Color(0.24, 0.52, 0.70).lerp(Color(0.07, 0.16, 0.30), depth_t)
				env.ambient_light_energy = lerpf(0.08, 0.52, amb_atten)
				env.fog_density = 0.014 + turbidity * 0.048 + depth_t * 0.015
				env.volumetric_fog_density = 0.007 + turbidity * 0.016 + depth_t * 0.011
				env.volumetric_fog_albedo = Color(0.24, 0.50, 0.68).lerp(Color(0.10, 0.20, 0.34), depth_t)
				env.volumetric_fog_anisotropy = lerpf(0.56, 0.68, depth_t)
				env.tonemap_exposure = lerpf(0.95, 0.88, depth_t)

	if above_water_t > 0.005 and env_node != null and env_node.environment != null:
		var env_air: Environment = env_node.environment
		var is_night: bool = (env_profile == EnvironmentProfile.NIGHT_DIVE)
		var air_zenith: Color = Color(0.03, 0.06, 0.14) if is_night else Color(0.24, 0.52, 0.84)
		var air_horizon: Color = Color(0.06, 0.10, 0.18) if is_night else Color(0.68, 0.81, 0.92)
		sky_zenith = sky_zenith.lerp(air_zenith, above_water_t)
		sky_horizon = sky_horizon.lerp(air_horizon, above_water_t)
		env_air.background_color = env_air.background_color.lerp(air_horizon, above_water_t)
		env_air.fog_light_color = env_air.fog_light_color.lerp(air_horizon, above_water_t)
		env_air.fog_density = lerpf(env_air.fog_density, 0.0012, above_water_t)
		env_air.volumetric_fog_density = lerpf(env_air.volumetric_fog_density, 0.0, above_water_t)
		env_air.ambient_light_color = env_air.ambient_light_color.lerp(Color(0.25, 0.32, 0.45) if is_night else Color(0.84, 0.90, 0.96), above_water_t)
		env_air.ambient_light_energy = lerpf(env_air.ambient_light_energy, 0.22 if is_night else 0.78, above_water_t)
		sky_atten = lerpf(sky_atten, 1.0, above_water_t)

	if _sky_mat != null:
		_sky_mat.set_shader_parameter("zenith_color", sky_zenith)
		_sky_mat.set_shader_parameter("horizon_color", sky_horizon)
		_sky_mat.set_shader_parameter("nadir_color", sky_nadir)
		_sky_mat.set_shader_parameter("sun_glow_color", sky_sun_glow)
		_sky_mat.set_shader_parameter("sun_glow_strength", sky_sun_str)
		_sky_mat.set_shader_parameter("depth_atten", sky_atten)
		if sun_light != null:
			_sky_mat.set_shader_parameter("sun_dir", sun_light.global_transform.basis.z.normalized())

	if sun_light != null:
		match env_profile:
			EnvironmentProfile.NIGHT_DIVE:
				sun_light.light_color = Color(0.55, 0.72, 0.90)
				sun_light.light_energy = 0.02
			EnvironmentProfile.TURBID_LAKE:
				sun_light.light_color = Color(0.76, 0.72, 0.50)
				sun_light.light_energy = lerpf(0.42, 0.04, lake_t)
			EnvironmentProfile.COASTAL_REEF:
				sun_light.light_color = Color(0.78, 0.94, 0.90).lerp(Color(0.16, 0.44, 0.48), depth_t)
				sun_light.light_energy = lerpf(0.10, 1.54, sun_atten)
			EnvironmentProfile.TEST_POOL:
				sun_light.light_color = Color(0.86, 0.94, 0.98)
				sun_light.light_energy = lerpf(0.95, 0.62, pool_t)
			_:
				sun_light.light_color = Color(0.80, 0.93, 1.0).lerp(Color(0.18, 0.42, 0.68), depth_t)
				sun_light.light_energy = lerpf(0.12, 1.72, sun_atten)

	if bounce_light != null:
		match env_profile:
			EnvironmentProfile.NIGHT_DIVE:
				bounce_light.light_color = Color(0.24, 0.38, 0.52)
				bounce_light.light_energy = 0.01
			EnvironmentProfile.TURBID_LAKE:
				bounce_light.light_color = Color(0.38, 0.36, 0.22)
				bounce_light.light_energy = lerpf(0.09, 0.015, lake_t)
			EnvironmentProfile.COASTAL_REEF:
				bounce_light.light_color = Color(0.24, 0.50, 0.48).lerp(Color(0.06, 0.17, 0.19), depth_t)
				bounce_light.light_energy = lerpf(0.02, 0.14, amb_atten)
			EnvironmentProfile.TEST_POOL:
				bounce_light.light_color = Color(0.30, 0.54, 0.66)
				bounce_light.light_energy = 0.12
			_:
				bounce_light.light_color = Color(0.26, 0.52, 0.68).lerp(Color(0.07, 0.16, 0.28), depth_t)
				bounce_light.light_energy = lerpf(0.02, 0.16, amb_atten)

	if _god_ray_mat != null and (env_profile == EnvironmentProfile.OPEN_SEA or env_profile == EnvironmentProfile.COASTAL_REEF):
		var base_op: float = 0.028 if env_profile == EnvironmentProfile.COASTAL_REEF else 0.036
		var fade_d: float = 15.0 if env_profile == EnvironmentProfile.COASTAL_REEF else 18.0
		_god_ray_mat.set_shader_parameter("opacity", lerpf(base_op, 0.0, clampf(depth_m / fade_d, 0.0, 1.0)) * (1.0 - above_water_t))

	if _water_mat != null:
		_water_mat.set_shader_parameter("wave_amp", wave_amplitude_m)
	if _seabed_mat != null:
		_seabed_mat.set_shader_parameter("turbidity", get_effective_turbidity())
	if _kelp_material != null:
		_kelp_material.set_shader_parameter("current_vec", current_vec)

	if marine_snow != null:
		marine_snow.visible = (dive_site_id != "havuz") and (above_water_t < 0.75)
		marine_snow.global_position = Vector3(rov_pos.x, minf(-1.5, rov_pos.y), rov_pos.z)
		var pm: ParticleProcessMaterial = marine_snow.process_material as ParticleProcessMaterial
		if pm != null:
			pm.gravity = Vector3(current_vec.x * 0.45, -0.035, current_vec.z * 0.45)
