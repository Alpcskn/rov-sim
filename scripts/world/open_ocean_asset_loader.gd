class_name OpenOceanAssetLoader
extends RefCounted

## Native Godot 4.3 PackedScene loader for all 20 Blender 5.3 PBR Open-Ocean assets
## under res://assets/models/open_ocean/oo_<key>.glb.
##
## Architecture:
##   - Uses Godot's native ResourceLoader.load() cache directly (zero GDScript static caches,
##     preventing any Windows RenderingServer teardown crash on exit).
##   - All 20 GLBs pack 100% glTF-2.0-native PNG albedo/normal/roughness PBR textures directly
##     inside the GLB via env_common.py, so materials render accurately in Forward+ out of the box.
##   - Provides safe helpers to locate named animated pivots (RadarBar, PatrolBeaconPivot,
##     LighthousePivot) and clone per-instance emissive materials for live night/strobe modulation.

const ASSET_DIR: String = "res://assets/models/open_ocean/"

const ALL_ASSET_KEYS: PackedStringArray = [
	"ana_liman",
	"mv_anatolia",
	"patrol_boat",
	"moored_fishing",
	"moored_sar_rib",
	"moored_tug",
	"ss_marmara_wreck",
	"wreck_buoy",
	"race_buoy_port",
	"race_buoy_stbd",
	"slalom_pylon",
	"service_buoy",
	"salvage_chest",
	"salvage_vault",
	"lighthouse",
	"island_main",
	"island_north",
	"island_west",
	"stack_east",
	"stack_north",
]


static func get_glb_path(asset_key: String) -> String:
	return "%soo_%s.glb" % [ASSET_DIR, asset_key]


static func has_glb(asset_key: String) -> bool:
	var path: String = get_glb_path(asset_key)
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)


static func instantiate_glb(asset_key: String) -> Node3D:
	var path: String = get_glb_path(asset_key)
	if ResourceLoader.exists(path):
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is PackedScene:
			var inst: Node = (loaded as PackedScene).instantiate()
			if inst is Node3D:
				inst.set_meta("oo_blender_asset", asset_key)
				return inst as Node3D

	# Runtime GLTFDocument fallback if .import hasn't been scanned yet
	if FileAccess.file_exists(path):
		var abs_path: String = ProjectSettings.globalize_path(path)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(abs_path, state) == OK:
			var gen: Node = doc.generate_scene(state)
			if gen is Node3D:
				gen.set_meta("oo_blender_asset", asset_key)
				return gen as Node3D
	return null


static func find_exact(root: Node, target_name: String) -> Node3D:
	if root == null or target_name.is_empty():
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name) == target_name and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func find_prefix(root: Node, prefix: String) -> Node3D:
	if root == null or prefix.is_empty():
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		if (nm == prefix or nm.begins_with(prefix + "_") or nm.begins_with(prefix + ".")) and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func find_all_prefixes(root: Node, prefixes: PackedStringArray) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if root == null or prefixes.is_empty():
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		var matched: bool = false
		for p in prefixes:
			if nm == p or nm.begins_with(p + "_") or nm.begins_with(p + ".") or nm.begins_with(p):
				matched = true
				break
		if matched and n is Node3D:
			out.append(n as Node3D)
		for c in n.get_children():
			stack.append(c)
	return out


static func make_emissive_override_for_node(node: Node, base_color: Color, emission_color: Color, energy: float = 1.0, disable_shadow: bool = true) -> StandardMaterial3D:
	## Assigns a single shared dynamic StandardMaterial3D override across all MeshInstance3Ds
	## under `node` (inclusive) so night/strobe/beacon emission animates cleanly.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = base_color
	mat.emission_enabled = true
	mat.emission = emission_color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.16
	if node == null:
		return mat
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			mi.material_override = mat
			if disable_shadow:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for c in cur.get_children():
			stack.append(c)
	return mat


static func bind_emissive_mats_by_prefixes(root: Node, prefixes: PackedStringArray, emission_color: Color, initial_energy: float = 0.12) -> Array[StandardMaterial3D]:
	## Finds matching window/lamp MeshInstance3D nodes and replaces surface materials with unique
	## emissive-ready StandardMaterial3Ds so night illumination ramps smoothly without mutating shared GLB materials.
	var out: Array[StandardMaterial3D] = []
	var nodes: Array[Node3D] = find_all_prefixes(root, prefixes)
	for nd in nodes:
		var stack: Array[Node] = [nd]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				var mi := cur as MeshInstance3D
				var mesh: Mesh = mi.mesh
				if mesh != null:
					var dup_mat: StandardMaterial3D = null
					var src_m: Material = mi.get_active_material(0)
					if src_m is StandardMaterial3D:
						dup_mat = (src_m as StandardMaterial3D).duplicate() as StandardMaterial3D
					else:
						dup_mat = StandardMaterial3D.new()
						dup_mat.albedo_color = Color(0.18, 0.24, 0.30)
						dup_mat.roughness = 0.14
						dup_mat.metallic = 0.22
					dup_mat.emission_enabled = true
					dup_mat.emission = emission_color
					dup_mat.emission_energy_multiplier = initial_energy
					mi.material_override = dup_mat
					out.append(dup_mat)
			for c in cur.get_children():
				stack.append(c)
	return out
