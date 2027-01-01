class_name EnvironmentAssetLoader
extends RefCounted

## Native Godot 4.3 PackedScene loader for the 3 Blender-authored dive environments
## (Başlangıç, Havuz, Baraj Dalışı) + data/environments_manifest.json.
##
## Features:
##   - Selectively generates StaticBody3D + trimesh CollisionShape3D on solid geometry only
##     (skips decals, stripes, glass panes, LEDs, beacons, lenses, and hidden reference props).
##   - Hides duplicate GLB reference meshes that are spawned dynamically in GDScript
##     (interactable samples, blackbox, data disk, weld crusts, valve wheels, heavy salvage).
##   - Enforces matte, double-sided, non-shadow-casting PBR parameters on Env_ConcreteCrack
##     and curved decal strips so penstock cracks read naturally under ROV headlights.
##   - Records launch-structure collider RIDs (ResearchCatamaran, SubseaTMSCage, Pool Crane,
##     Dam Pontoon) into launch_rig_rids so TetherSim never false-snags at deployment.

const MANIFEST_PATH: String = "res://data/environments_manifest.json"
const ENV_DIR: String = "res://assets/models/environments/"

const NON_SOLID_HINTS: PackedStringArray = [
	"Decal", "LineChev", "CenterStripe", "Stripe", "WinGlass", "WaterlineBand",
	"CalibEasel_Face", "CalibSlab_TopGrid", "LED", "Beacon", "Lens", "VentGlow", "Strobe",
	"NavPort", "NavStbd", "Windshield", "SideWin", "CabWin", "RoomStrip",
	"Screen", "Hold_Marker",
]

const NO_SHADOW_HINTS: PackedStringArray = [
	"Decal", "LineChev", "CenterStripe", "Stripe", "WinGlass", "WaterlineBand",
	"CalibEasel_Face", "CalibSlab_TopGrid", "LED", "Beacon", "Lens", "VentGlow", "Strobe",
	"RoomStrip", "Screen", "Hold_Marker",
]

const BASLANGIC_HIDDEN_PREFIXES: PackedStringArray = [
	"Sample_Training_Ref", "Sample_Reef_Ref", "Blackbox_", "DataDisk_Ref",
	"WeldPlate_", "WeldCrust_", "Engine_", "Anchor_",
	"ValveWheel_", "ValveBeacon_",
]

const HAVUZ_HIDDEN_PREFIXES: PackedStringArray = [
	"SampleBody_", "SampleStem_", "SampleTBar_",
]

const BARAJ_HIDDEN_PREFIXES: PackedStringArray = [
	"ValveWheel_", "ValveBeacon_",
]

const ABISAL_HIDDEN_PREFIXES: PackedStringArray = [
	"Blackbox_Ref", "CoreSample_Ref",
	# The new paired beacons replace the earlier nominal (100, 200, 340) shelf labels.
	"DepthPylon_100m_", "DepthPylon_200m_", "DepthPylon_340m_",
]

const OPEN_TERRAIN_MESHES: PackedStringArray = [
	"SeabedTerrain", "Pool_Floor_34x22", "ReservoirTerrain", "TrenchTerrain",
]

static var _manifest_cache: Dictionary = {}


static func reload_manifest() -> Dictionary:
	_manifest_cache.clear()
	return load_manifest()


static func load_manifest() -> Dictionary:
	if not _manifest_cache.is_empty():
		return _manifest_cache
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("EnvironmentAssetLoader: Manifest not found at %s" % MANIFEST_PATH)
		return {}
	var txt: String = FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		_manifest_cache = parsed as Dictionary
		var extra: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/kesif_sites.json"))
		if extra is Dictionary:
			_manifest_cache.merge(extra)
		else:
			push_error("Keşif saha verileri okunamadı.")
		return _manifest_cache
	push_warning("EnvironmentAssetLoader: Invalid JSON in %s" % MANIFEST_PATH)
	return {}


static func get_site_manifest(site_id: String) -> Dictionary:
	var mf: Dictionary = load_manifest()
	var entry: Variant = mf.get(site_id, {})
	return entry as Dictionary if entry is Dictionary else {}


static func find_exact(root: Node, target_name: String) -> Node3D:
	if root == null:
		return null
	if root.name == target_name and root is Node3D:
		return root as Node3D
	for ch in root.get_children():
		var hit := find_exact(ch, target_name)
		if hit != null:
			return hit
	return null


static func find_prefix(root: Node, prefix: String) -> Node3D:
	if root == null:
		return null
	if String(root.name).begins_with(prefix) and root is Node3D:
		return root as Node3D
	for ch in root.get_children():
		var hit := find_prefix(ch, prefix)
		if hit != null:
			return hit
	return null


static func find_contains(root: Node, needle: String) -> Node3D:
	if root == null or needle.is_empty():
		return null
	if String(root.name).contains(needle) and root is Node3D:
		return root as Node3D
	for ch in root.get_children():
		var hit := find_contains(ch, needle)
		if hit != null:
			return hit
	return null


static func _name_has_any(nm: String, hints: PackedStringArray) -> bool:
	for h in hints:
		if nm.contains(h):
			return true
	return false


static func _name_starts_with_any(nm: String, prefixes: PackedStringArray) -> bool:
	for p in prefixes:
		if nm.begins_with(p):
			return true
	return false


static func _is_launch_rig_mesh(site_id: String, nm: String) -> bool:
	if site_id == "baslangic":
		return nm.begins_with("Cat_") or nm.begins_with("TMS_")
	if site_id == "havuz":
		return nm.begins_with("Crane_") or nm.begins_with("TetherReel_")
	if site_id == "baraj_dalisi":
		return nm.begins_with("Pontoon_") or nm.begins_with("DockZone_Baraj")
	if site_id == "abisal_cukur":
		return nm.begins_with("Platform_") or nm.begins_with("DockZone_Abisal")
	if site_id == "atolye":
		return nm.begins_with("Bench_") or nm.begins_with("Gantry_")
	return false


static func _is_open_terrain_mesh(nm: String) -> bool:
	return nm in OPEN_TERRAIN_MESHES or nm.contains("Terrain") or nm.begins_with("Pool_Floor")


static func _is_hoop_ring_mesh(nm: String) -> bool:
	return (nm.begins_with("Pool_Hoop_") and nm.contains("_Ring")) or (nm.begins_with("SlalomRing_") and nm.contains("_Hoop"))


static func _build_hoop_capsule_body(nm: String, mesh: Mesh) -> StaticBody3D:
	var aabb: AABB = mesh.get_aabb()
	var sz: Vector3 = aabb.size
	var center: Vector3 = aabb.get_center()
	var normal_axis := Vector3.UP
	var u_axis := Vector3.RIGHT
	var v_axis := Vector3.BACK
	var sz_thin: float = sz.y
	var sz_u: float = sz.x
	var sz_v: float = sz.z
	if sz.x <= sz.y and sz.x <= sz.z:
		normal_axis = Vector3.RIGHT
		u_axis = Vector3.UP
		v_axis = Vector3.BACK
		sz_thin = sz.x
		sz_u = sz.y
		sz_v = sz.z
	elif sz.z <= sz.x and sz.z <= sz.y:
		normal_axis = Vector3.BACK
		u_axis = Vector3.RIGHT
		v_axis = Vector3.UP
		sz_thin = sz.z
		sz_u = sz.x
		sz_v = sz.y
	var r_tube: float = maxf(0.085, sz_thin * 0.5)
	var r_maj: float = maxf(0.25, 0.25 * (sz_u + sz_v) - 0.5 * sz_thin)
	var sb := StaticBody3D.new()
	sb.name = "%s_Col" % nm
	sb.collision_layer = 1
	sb.collision_mask = 1
	const SEG_COUNT: int = 12
	for si in range(SEG_COUNT):
		var a0: float = float(si) * TAU / float(SEG_COUNT)
		var a1: float = float(si + 1) * TAU / float(SEG_COUNT)
		var p0: Vector3 = center + (u_axis * cos(a0) + v_axis * sin(a0)) * r_maj
		var p1: Vector3 = center + (u_axis * cos(a1) + v_axis * sin(a1)) * r_maj
		var seg_vec: Vector3 = p1 - p0
		var chord: float = seg_vec.length()
		var tangent: Vector3 = seg_vec / maxf(1e-5, chord)
		var cap := CapsuleShape3D.new()
		cap.radius = r_tube
		cap.height = maxf(2.0 * r_tube + 0.01, chord + 2.0 * r_tube)
		var cs := CollisionShape3D.new()
		cs.name = "Seg_%d" % si
		cs.shape = cap
		var b_x: Vector3 = normal_axis
		var b_y: Vector3 = tangent
		var b_z: Vector3 = b_x.cross(b_y).normalized()
		cs.transform = Transform3D(Basis(b_x, b_y, b_z), (p0 + p1) * 0.5)
		sb.add_child(cs)
	return sb


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for ch in node.get_children():
		_collect_meshes(ch, out)


static func load_site_glb(site_id: String) -> Dictionary:
	var mf: Dictionary = get_site_manifest(site_id)
	var glb_file: String = str(mf.get("glb", "env_%s.glb" % site_id))
	var path: String = ENV_DIR + glb_file
	if not ResourceLoader.exists(path):
		return {
			"ok": false,
			"node": null,
			"launch_rig_rids": [] as Array[RID],
			"mesh_count": 0,
			"collider_count": 0,
		}

	var packed := load(path) as PackedScene
	if packed == null:
		push_warning("EnvironmentAssetLoader: Failed to load PackedScene %s" % path)
		return {
			"ok": false,
			"node": null,
			"launch_rig_rids": [] as Array[RID],
			"mesh_count": 0,
			"collider_count": 0,
		}

	var root_raw := packed.instantiate()
	var root := root_raw as Node3D
	if root == null:
		root = Node3D.new()
		if root_raw != null:
			root.add_child(root_raw)
	root.name = "GLB_%s" % site_id

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	if site_id in ["baslangic","havuz","baraj_dalisi","abisal_cukur"]:
		var details := load("res://assets/models/refit/%s.glb" % site_id) as PackedScene
		if details != null:
			var layer := details.instantiate() as Node3D
			layer.name = "ServiceLayer"
			root.add_child(layer)
			# Physical sign boards and pillars get colliders. Paint, tape and serials do not.
			var added: Array[MeshInstance3D] = []
			_collect_meshes(layer,added)
			for part in added:
				if part.name.begins_with("SolidBase") or part.name.begins_with("SolidStem") or part.name.begins_with("SolidBoard0") or part.name.begins_with("GatePlate0"):
					meshes.append(part)
				else:
					part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var launch_rig_rids: Array[RID] = []
	var mat_fix_cache: Dictionary = {}
	var mesh_count: int = meshes.size()
	var collider_count: int = 0

	for mi in meshes:
		var nm: String = String(mi.name)
		var hidden_ref: bool = false
		if site_id == "baslangic" and _name_starts_with_any(nm, BASLANGIC_HIDDEN_PREFIXES):
			hidden_ref = true
		elif site_id == "havuz" and _name_starts_with_any(nm, HAVUZ_HIDDEN_PREFIXES):
			hidden_ref = true
		elif site_id == "baraj_dalisi" and _name_starts_with_any(nm, BARAJ_HIDDEN_PREFIXES):
			hidden_ref = true
		elif site_id == "abisal_cukur" and _name_starts_with_any(nm, ABISAL_HIDDEN_PREFIXES):
			hidden_ref = true

		if hidden_ref:
			mi.visible = false
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue

		if _name_has_any(nm, NO_SHADOW_HINTS):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# Enforce matte, double-sided alpha settings on concrete crack decals
		if mi.mesh != null:
			var scount: int = mi.mesh.get_surface_count()
			for si in range(scount):
				var mat: Material = mi.get_active_material(si)
				if mat is BaseMaterial3D:
					var bm := mat as BaseMaterial3D
					var mname: String = String(bm.resource_name)
					if nm.begins_with("Instrument_") and mname.begins_with("Ksf_"):
						# Avoid a specular hotspot over the inspection number at 1–2 metres.
						var plate := bm.duplicate() as BaseMaterial3D
						plate.roughness = 0.94
						plate.metallic_specular = 0.0
						mi.set_surface_override_material(si, plate)
					elif mname.contains("ConcreteCrack") or nm.contains("Decal"):
						var cache_key: int = bm.get_instance_id()
						var fixed_mat: BaseMaterial3D
						if mat_fix_cache.has(cache_key):
							fixed_mat = mat_fix_cache[cache_key] as BaseMaterial3D
						else:
							fixed_mat = bm.duplicate() as BaseMaterial3D
							fixed_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
							fixed_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							fixed_mat.roughness = 0.94
							fixed_mat.metallic_specular = 0.04
							mat_fix_cache[cache_key] = fixed_mat
						mi.set_surface_override_material(si, fixed_mat)
						mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		if _name_has_any(nm, NON_SOLID_HINTS) or mi.mesh == null:
			continue

		if _is_hoop_ring_mesh(nm):
			var hoop_sb := _build_hoop_capsule_body(nm, mi.mesh)
			mi.add_child(hoop_sb)
			collider_count += 1
			if _is_launch_rig_mesh(site_id, nm):
				launch_rig_rids.append(hoop_sb.get_rid())
			continue

		var shape: Shape3D = null
		var col_offset := Vector3.ZERO
		if site_id == "baslangic" and nm == "CalibSlab_Base":
			var bsh := BoxShape3D.new()
			bsh.size = Vector3(16.0, 0.60, 16.0)
			shape = bsh
			col_offset = Vector3(0.0, 0.02, 0.0) # CalibSlab_Base local y=-0.02 under Zone1_CalibrationDeck y=-8.0 -> world y=-8.0 [-8.30, -7.70]
		else:
			shape = mi.mesh.create_trimesh_shape()
			if shape is ConcavePolygonShape3D:
				(shape as ConcavePolygonShape3D).backface_collision = _is_open_terrain_mesh(nm)
		if shape == null:
			continue

		var sb := StaticBody3D.new()
		sb.name = "%s_Col" % nm
		sb.collision_layer = 1
		sb.collision_mask = 1
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = col_offset
		sb.add_child(cs)
		mi.add_child(sb)
		collider_count += 1

		if _is_launch_rig_mesh(site_id, nm):
			launch_rig_rids.append(sb.get_rid())

	return {
		"ok": true,
		"node": root,
		"launch_rig_rids": launch_rig_rids,
		"mesh_count": mesh_count,
		"collider_count": collider_count,
	}
