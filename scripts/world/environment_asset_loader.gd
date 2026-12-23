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
					if mname.contains("ConcreteCrack") or nm.contains("Decal"):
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
				(shape as ConcavePolygonShape3D).backface_collision = true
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
