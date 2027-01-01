class_name ThreeMFImporter
extends RefCounted

## Zero-dependency pure-GDScript 3MF (.3mf) importer using Godot 4.3 ZIPReader + XMLParser.
## Supports 3MF Core Spec (units, basematerials, meshes, components, 12-float affine transforms,
## build items), 3MF Materials & Properties Extension (m:colorgroup, m:multiproperties), and
## 3MF Production Extension (external .model parts via p:path with per-package parse caching).

const MAX_TRAVERSAL_DEPTH: int = 24

const UNIT_SCALES_M: Dictionary = {
	"micron": 0.000001,
	"millimeter": 0.001,
	"centimeter": 0.01,
	"inch": 0.0254,
	"foot": 0.3048,
	"meter": 1.0,
}

const UNSPECIFIED_COLOR := Color(-1.0, -1.0, -1.0, 1.0)


static func load_triangles(path: String) -> Dictionary:
	var zip := ZIPReader.new()
	var open_err: Error = zip.open(path)
	if open_err != OK:
		var global_path: String = ProjectSettings.globalize_path(path)
		if global_path != path:
			open_err = zip.open(global_path)
	if open_err != OK:
		return {"ok": false, "error": "3MF arşivi açılamadı: %s (Hata kodu: %d)" % [path, open_err]}

	var zip_files: PackedStringArray = zip.get_files()
	if zip_files.is_empty():
		zip.close()
		return {"ok": false, "error": "3MF arşivi boş: %s" % path}

	# Index archive entries for fast normalized & case-insensitive resolution
	var exact_map: Dictionary = {}
	var lower_map: Dictionary = {}
	for entry in zip_files:
		var norm: String = _normalize_pkg_path(entry)
		if norm.is_empty():
			continue
		exact_map[norm] = entry
		var low: String = norm.to_lower()
		if not lower_map.has(low):
			lower_map[low] = entry

	# 1) Find primary 3D model path via _rels/.rels (fallback: 3D/3dmodel.model, then any .model)
	var root_entry: String = _find_primary_model_entry(zip, zip_files, exact_map, lower_map)
	if root_entry.is_empty():
		zip.close()
		return {"ok": false, "error": "3MF paketinde geçerli bir 3D .model dosyası bulunamadı."}

	# 2) Parse root .model and lazily cache any referenced external .model files
	var model_cache: Dictionary = {} # normalized zip path (lower) -> parsed model Dictionary
	var root_model: Dictionary = _load_or_get_model(zip, root_entry, exact_map, lower_map, model_cache)
	if not bool(root_model.get("ok", false)):
		var err_msg: String = str(root_model.get("error", "3MF ana model dosyası ayrıştırılamadı."))
		zip.close()
		return {"ok": false, "error": err_msg}

	var unit_name: String = str(root_model.get("unit_name", "millimeter"))
	var unit_scale_m: float = float(root_model.get("unit_scale_m", 0.001))

	# 3) Traverse <build><item .../> recursively, composing transforms and hierarchical part names
	var surfaces: Array[Dictionary] = []
	var stats: Dictionary = {
		"triangle_count": 0,
		"part_count": 0,
	}
	var root_dir: String = _pkg_dir(str(root_model["norm_path"]))
	var build_items: Array = root_model.get("build_items", []) as Array

	if not build_items.is_empty():
		for item_v in build_items:
			if not (item_v is Dictionary):
				continue
			var item: Dictionary = item_v
			var obj_id: String = str(item.get("objectid", ""))
			if obj_id.is_empty():
				continue
			var item_xform: Transform3D = item.get("transform", Transform3D.IDENTITY) as Transform3D
			var item_partnumber: String = str(item.get("partnumber", "")).strip_edges()
			var item_p_path: String = str(item.get("p_path", "")).strip_edges()

			var target_model: Dictionary = root_model
			if not item_p_path.is_empty():
				var resolved_item_entry: String = _resolve_zip_entry(item_p_path, root_dir, exact_map, lower_map)
				if resolved_item_entry.is_empty():
					continue
				target_model = _load_or_get_model(zip, resolved_item_entry, exact_map, lower_map, model_cache)
				if not bool(target_model.get("ok", false)):
					continue

			var active_stack: Dictionary = {}
			_traverse_object(
				zip,
				target_model,
				root_model,
				obj_id,
				item_xform,
				"",
				item_partnumber,
				0,
				exact_map,
				lower_map,
				model_cache,
				active_stack,
				surfaces,
				stats
			)
	else:
		# Fallback if <build> is omitted: emit top-level unreferenced objects from root model
		var objects: Dictionary = root_model.get("objects", {}) as Dictionary
		var referenced_ids: Dictionary = {}
		for oid in objects.keys():
			var obj: Dictionary = objects[oid] as Dictionary
			var comps: Array = obj.get("components", []) as Array
			for c_v in comps:
				if c_v is Dictionary:
					var c_path: String = str((c_v as Dictionary).get("p_path", ""))
					if c_path.is_empty():
						referenced_ids[str((c_v as Dictionary).get("objectid", ""))] = true

		var object_order: Array = root_model.get("object_order", []) as Array
		for oid_v in object_order:
			var oid: String = str(oid_v)
			if referenced_ids.has(oid):
				continue
			var active_stack: Dictionary = {}
			_traverse_object(
				zip,
				root_model,
				root_model,
				oid,
				Transform3D.IDENTITY,
				"",
				"",
				0,
				exact_map,
				lower_map,
				model_cache,
				active_stack,
				surfaces,
				stats
			)

	zip.close()

	if surfaces.is_empty():
		return {"ok": false, "error": "3MF dosyasında geçerli 3D üçgen yüzeyi bulunamadı."}

	return {
		"ok": true,
		"surfaces": surfaces,
		"unit_scale_m": unit_scale_m,
		"unit_name": unit_name,
		"triangle_count": int(stats["triangle_count"]),
		"part_count": int(stats["part_count"]),
	}


static func _find_primary_model_entry(
	zip: ZIPReader,
	zip_files: PackedStringArray,
	exact_map: Dictionary,
	lower_map: Dictionary
) -> String:
	var rels_entry: String = _resolve_zip_entry("_rels/.rels", "", exact_map, lower_map)
	if not rels_entry.is_empty():
		var rels_buf: PackedByteArray = _strip_utf8_bom(zip.read_file(rels_entry))
		var parser := XMLParser.new()
		if parser.open_buffer(rels_buf) == OK:
			while parser.read() == OK:
				if parser.get_node_type() != XMLParser.NODE_ELEMENT:
					continue
				if _local_name(parser.get_node_name()) != "relationship":
					continue
				var attrs: Dictionary = _get_attrs(parser)
				var rel_type: String = str(attrs.get("type", "")).strip_edges().to_lower()
				var rel_target: String = str(attrs.get("target", "")).strip_edges()
				if rel_target.is_empty():
					continue
				if rel_type == "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel" or rel_type.ends_with("/3dmodel"):
					var resolved: String = _resolve_zip_entry(rel_target, "", exact_map, lower_map)
					if not resolved.is_empty():
						return resolved

	# Standard 3MF Core Spec default path
	var default_entry: String = _resolve_zip_entry("3D/3dmodel.model", "", exact_map, lower_map)
	if not default_entry.is_empty():
		return default_entry

	# Last-resort fallback: pick shortest .model entry (prefers top-level 3D/*.model over nested objects)
	var best_entry: String = ""
	for entry in zip_files:
		if entry.to_lower().ends_with(".model"):
			if best_entry.is_empty() or entry.length() < best_entry.length():
				best_entry = entry
	return best_entry


static func _load_or_get_model(
	zip: ZIPReader,
	zip_entry: String,
	_exact_map: Dictionary,
	_lower_map: Dictionary,
	model_cache: Dictionary
) -> Dictionary:
	var norm_path: String = _normalize_pkg_path(zip_entry)
	var cache_key: String = norm_path.to_lower()
	if model_cache.has(cache_key):
		return model_cache[cache_key] as Dictionary

	var buf: PackedByteArray = zip.read_file(zip_entry)
	if buf.is_empty():
		var err_res: Dictionary = {"ok": false, "error": "3MF model girdisi okunamadı: %s" % zip_entry}
		model_cache[cache_key] = err_res
		return err_res

	var parsed: Dictionary = _parse_model_xml(buf, norm_path)
	model_cache[cache_key] = parsed
	return parsed


static func _parse_model_xml(raw_buf: PackedByteArray, norm_path: String) -> Dictionary:
	var buf: PackedByteArray = _strip_utf8_bom(raw_buf)
	var parser := XMLParser.new()
	var open_err: Error = parser.open_buffer(buf)
	if open_err != OK:
		return {"ok": false, "error": "3MF XML ayrıştırma hatası (%s, kod: %d)" % [norm_path, open_err]}

	var unit_name: String = "millimeter"
	var unit_scale_m: float = 0.001
	var has_explicit_unit: bool = false

	# Materials keyed by resource id (String):
	#   {"type": "basematerials" | "colorgroup", "entries": Array[Dictionary{"name": String, "color": Color}]}
	#   or {"type": "multiproperties", "pids": PackedStringArray, "entries": Array[PackedInt32Array]}
	var materials: Dictionary = {}
	var objects: Dictionary = {}
	var object_order: Array[String] = []
	var build_items: Array[Dictionary] = []

	var tag_stack: Array[String] = []
	var in_resources: bool = false
	var in_build: bool = false
	var in_basematerials: bool = false
	var in_colorgroup: bool = false
	var in_multiproperties: bool = false
	var in_object: bool = false
	var in_mesh: bool = false
	var in_vertices: bool = false
	var in_triangles: bool = false
	var in_components: bool = false

	var cur_mat_id: String = ""
	var cur_mat_entries: Array[Dictionary] = []
	var cur_multi_id: String = ""
	var cur_multi_pids := PackedStringArray()
	var cur_multi_entries: Array[PackedInt32Array] = []

	var cur_obj: Dictionary = {}
	var cur_verts := PackedVector3Array()
	var cur_tri_v := PackedInt32Array()
	var cur_tri_pids := PackedStringArray()
	var cur_tri_p1s := PackedInt32Array()
	var cur_has_tri_props: bool = false
	var cur_components: Array[Dictionary] = []

	while parser.read() == OK:
		var ntype: int = parser.get_node_type()

		if ntype == XMLParser.NODE_ELEMENT:
			var raw_name: String = parser.get_node_name()
			var is_empty_elem: bool = parser.is_empty()

			# Hot path 1: <vertex x="..." y="..." z="..."/>
			if in_vertices and (raw_name == "vertex" or _local_name(raw_name) == "vertex"):
				var vx: float = 0.0
				var vy: float = 0.0
				var vz: float = 0.0
				var ac_v: int = parser.get_attribute_count()
				for ai in range(ac_v):
					var an: String = parser.get_attribute_name(ai)
					if an == "x":
						vx = float(parser.get_attribute_value(ai))
					elif an == "y":
						vy = float(parser.get_attribute_value(ai))
					elif an == "z":
						vz = float(parser.get_attribute_value(ai))
					else:
						var al: String = an.to_lower()
						if al == "x":
							vx = float(parser.get_attribute_value(ai))
						elif al == "y":
							vy = float(parser.get_attribute_value(ai))
						elif al == "z":
							vz = float(parser.get_attribute_value(ai))
				cur_verts.append(Vector3(vx, vy, vz))
				if not is_empty_elem:
					tag_stack.append("vertex")
				continue

			# Hot path 2: <triangle v1="..." v2="..." v3="..." [pid="..."] [p1="..."]/>
			if in_triangles and (raw_name == "triangle" or _local_name(raw_name) == "triangle"):
				var tv1: int = -1
				var tv2: int = -1
				var tv3: int = -1
				var t_pid: String = ""
				var t_p1: int = -1
				var ac_t: int = parser.get_attribute_count()
				for ai in range(ac_t):
					var an: String = parser.get_attribute_name(ai)
					if an == "v1":
						tv1 = int(parser.get_attribute_value(ai))
					elif an == "v2":
						tv2 = int(parser.get_attribute_value(ai))
					elif an == "v3":
						tv3 = int(parser.get_attribute_value(ai))
					elif an == "pid":
						t_pid = parser.get_attribute_value(ai).strip_edges()
					elif an == "p1":
						t_p1 = int(parser.get_attribute_value(ai))
					else:
						var al: String = _local_name(an)
						if al == "v1":
							tv1 = int(parser.get_attribute_value(ai))
						elif al == "v2":
							tv2 = int(parser.get_attribute_value(ai))
						elif al == "v3":
							tv3 = int(parser.get_attribute_value(ai))
						elif al == "pid":
							t_pid = parser.get_attribute_value(ai).strip_edges()
						elif al == "p1":
							t_p1 = int(parser.get_attribute_value(ai))
				if tv1 >= 0 and tv2 >= 0 and tv3 >= 0:
					var tri_idx: int = cur_tri_v.size() / 3
					cur_tri_v.append(tv1)
					cur_tri_v.append(tv2)
					cur_tri_v.append(tv3)
					if not cur_has_tri_props and (not t_pid.is_empty() or t_p1 >= 0):
						cur_has_tri_props = true
						cur_tri_pids.resize(tri_idx)
						cur_tri_p1s.resize(tri_idx)
						for fill_i in range(tri_idx):
							cur_tri_p1s[fill_i] = -1
					if cur_has_tri_props:
						cur_tri_pids.append(t_pid)
						cur_tri_p1s.append(t_p1)
				if not is_empty_elem:
					tag_stack.append("triangle")
				continue

			var local_tag: String = _local_name(raw_name)
			var parent_tag: String = tag_stack[tag_stack.size() - 1] if not tag_stack.is_empty() else ""

			if local_tag == "model" and tag_stack.is_empty():
				var m_attrs: Dictionary = _get_attrs(parser)
				if m_attrs.has("unit"):
					var raw_u: String = str(m_attrs["unit"]).strip_edges().to_lower()
					if UNIT_SCALES_M.has(raw_u):
						unit_name = raw_u
						unit_scale_m = float(UNIT_SCALES_M[raw_u])
						has_explicit_unit = true
				if not is_empty_elem:
					tag_stack.append("model")

			elif local_tag == "resources" and parent_tag == "model":
				if not is_empty_elem:
					in_resources = true
					tag_stack.append("resources")

			elif local_tag == "build" and parent_tag == "model":
				if not is_empty_elem:
					in_build = true
					tag_stack.append("build")

			elif in_resources and parent_tag == "resources" and local_tag == "basematerials":
				var bm_attrs: Dictionary = _get_attrs(parser)
				cur_mat_id = str(bm_attrs.get("id", "")).strip_edges()
				cur_mat_entries = []
				if is_empty_elem:
					if not cur_mat_id.is_empty():
						materials[cur_mat_id] = {"type": "basematerials", "entries": cur_mat_entries}
					cur_mat_id = ""
				else:
					in_basematerials = true
					tag_stack.append("basematerials")

			elif in_basematerials and parent_tag == "basematerials" and local_tag == "base":
				var b_attrs: Dictionary = _get_attrs(parser)
				var b_idx: int = cur_mat_entries.size()
				var b_name: String = str(b_attrs.get("name", "")).strip_edges()
				if b_name.is_empty():
					b_name = "basemat_%s_%d" % [cur_mat_id, b_idx]
				var b_col: Color = _parse_3mf_color(str(b_attrs.get("displaycolor", "")))
				cur_mat_entries.append({"name": b_name, "color": b_col})
				if not is_empty_elem:
					tag_stack.append("base")

			elif in_resources and parent_tag == "resources" and local_tag == "colorgroup":
				var cg_attrs: Dictionary = _get_attrs(parser)
				cur_mat_id = str(cg_attrs.get("id", "")).strip_edges()
				cur_mat_entries = []
				if is_empty_elem:
					if not cur_mat_id.is_empty():
						materials[cur_mat_id] = {"type": "colorgroup", "entries": cur_mat_entries}
					cur_mat_id = ""
				else:
					in_colorgroup = true
					tag_stack.append("colorgroup")

			elif in_colorgroup and parent_tag == "colorgroup" and local_tag == "color":
				var c_attrs: Dictionary = _get_attrs(parser)
				var c_idx: int = cur_mat_entries.size()
				var c_name: String = str(c_attrs.get("name", "")).strip_edges()
				if c_name.is_empty():
					c_name = "color_%s_%d" % [cur_mat_id, c_idx]
				var c_col: Color = _parse_3mf_color(str(c_attrs.get("color", "")))
				cur_mat_entries.append({"name": c_name, "color": c_col})
				if not is_empty_elem:
					tag_stack.append("color")

			elif in_resources and parent_tag == "resources" and local_tag == "multiproperties":
				var mp_attrs: Dictionary = _get_attrs(parser)
				cur_multi_id = str(mp_attrs.get("id", "")).strip_edges()
				cur_multi_pids = _tokenize_ws(str(mp_attrs.get("pids", "")))
				cur_multi_entries = []
				if is_empty_elem:
					if not cur_multi_id.is_empty():
						materials[cur_multi_id] = {
							"type": "multiproperties",
							"pids": cur_multi_pids,
							"entries": cur_multi_entries,
						}
					cur_multi_id = ""
				else:
					in_multiproperties = true
					tag_stack.append("multiproperties")

			elif in_multiproperties and parent_tag == "multiproperties" and local_tag == "multi":
				var m_attrs2: Dictionary = _get_attrs(parser)
				var pind_toks: PackedStringArray = _tokenize_ws(str(m_attrs2.get("pindices", "")))
				var pinds := PackedInt32Array()
				pinds.resize(pind_toks.size())
				for pi in range(pind_toks.size()):
					pinds[pi] = int(pind_toks[pi])
				cur_multi_entries.append(pinds)
				if not is_empty_elem:
					tag_stack.append("multi")

			elif in_resources and parent_tag == "resources" and local_tag == "object":
				var o_attrs: Dictionary = _get_attrs(parser)
				var obj_id: String = str(o_attrs.get("id", "")).strip_edges()
				var obj_pid: String = str(o_attrs.get("pid", "")).strip_edges()
				var obj_pindex: int = int(str(o_attrs.get("pindex", "-1"))) if o_attrs.has("pindex") else -1
				cur_obj = {
					"id": obj_id,
					"name": str(o_attrs.get("name", "")).strip_edges(),
					"partnumber": str(o_attrs.get("partnumber", "")).strip_edges(),
					"type": str(o_attrs.get("type", "model")).strip_edges().to_lower(),
					"pid": obj_pid,
					"pindex": obj_pindex,
					"vertices": PackedVector3Array(),
					"tri_v": PackedInt32Array(),
					"tri_pids": PackedStringArray(),
					"tri_p1s": PackedInt32Array(),
					"has_tri_props": false,
					"components": [],
				}
				cur_verts = PackedVector3Array()
				cur_tri_v = PackedInt32Array()
				cur_tri_pids = PackedStringArray()
				cur_tri_p1s = PackedInt32Array()
				cur_has_tri_props = false
				cur_components = []
				if not obj_id.is_empty():
					if not objects.has(obj_id):
						object_order.append(obj_id)
					objects[obj_id] = cur_obj
				if not is_empty_elem:
					in_object = true
					tag_stack.append("object")

			elif in_object and parent_tag == "object" and local_tag == "mesh":
				if not is_empty_elem:
					in_mesh = true
					tag_stack.append("mesh")

			elif in_mesh and parent_tag == "mesh" and local_tag == "vertices":
				if not is_empty_elem:
					in_vertices = true
					tag_stack.append("vertices")

			elif in_mesh and parent_tag == "mesh" and local_tag == "triangles":
				if not is_empty_elem:
					in_triangles = true
					tag_stack.append("triangles")

			elif in_object and parent_tag == "object" and local_tag == "components":
				if not is_empty_elem:
					in_components = true
					tag_stack.append("components")

			elif in_components and parent_tag == "components" and local_tag == "component":
				var comp_attrs: Dictionary = _get_attrs(parser)
				var comp_oid: String = str(comp_attrs.get("objectid", "")).strip_edges()
				if not comp_oid.is_empty():
					var comp_xform: Transform3D = _parse_3mf_transform(str(comp_attrs.get("transform", "")))
					var comp_path: String = str(comp_attrs.get("p:path", comp_attrs.get("path", ""))).strip_edges()
					cur_components.append({
						"objectid": comp_oid,
						"transform": comp_xform,
						"p_path": comp_path,
					})
				if not is_empty_elem:
					tag_stack.append("component")

			elif in_build and parent_tag == "build" and local_tag == "item":
				var it_attrs: Dictionary = _get_attrs(parser)
				var it_oid: String = str(it_attrs.get("objectid", "")).strip_edges()
				if not it_oid.is_empty():
					build_items.append({
						"objectid": it_oid,
						"transform": _parse_3mf_transform(str(it_attrs.get("transform", ""))),
						"partnumber": str(it_attrs.get("partnumber", "")).strip_edges(),
						"p_path": str(it_attrs.get("p:path", it_attrs.get("path", ""))).strip_edges(),
					})
				if not is_empty_elem:
					tag_stack.append("item")

			else:
				if not is_empty_elem:
					tag_stack.append(local_tag)

		elif ntype == XMLParser.NODE_ELEMENT_END:
			var end_local: String = _local_name(parser.get_node_name())
			if not tag_stack.is_empty():
				var popped: String = tag_stack.pop_back()
				# Handle graceful recovery if XML had mismatched inner tag
				if popped != end_local and tag_stack.has(end_local):
					while not tag_stack.is_empty() and popped != end_local:
						_on_close_container(
							popped,
							materials,
							cur_mat_id,
							cur_mat_entries,
							cur_multi_id,
							cur_multi_pids,
							cur_multi_entries,
							cur_obj,
							cur_verts,
							cur_tri_v,
							cur_tri_pids,
							cur_tri_p1s,
							cur_has_tri_props,
							cur_components
						)
						popped = tag_stack.pop_back()
				_on_close_container(
					popped,
					materials,
					cur_mat_id,
					cur_mat_entries,
					cur_multi_id,
					cur_multi_pids,
					cur_multi_entries,
					cur_obj,
					cur_verts,
					cur_tri_v,
					cur_tri_pids,
					cur_tri_p1s,
					cur_has_tri_props,
					cur_components
				)
				match popped:
					"vertices":
						in_vertices = false
					"triangles":
						in_triangles = false
					"mesh":
						in_mesh = false
					"components":
						in_components = false
					"object":
						in_object = false
						in_mesh = false
						in_vertices = false
						in_triangles = false
						in_components = false
						cur_obj = {}
					"basematerials":
						in_basematerials = false
						cur_mat_id = ""
					"colorgroup":
						in_colorgroup = false
						cur_mat_id = ""
					"multiproperties":
						in_multiproperties = false
						cur_multi_id = ""
					"resources":
						in_resources = false
					"build":
						in_build = false

	return {
		"ok": true,
		"norm_path": norm_path,
		"unit_name": unit_name,
		"unit_scale_m": unit_scale_m,
		"has_explicit_unit": has_explicit_unit,
		"materials": materials,
		"objects": objects,
		"object_order": object_order,
		"build_items": build_items,
	}


static func _on_close_container(
	tag: String,
	materials: Dictionary,
	cur_mat_id: String,
	cur_mat_entries: Array[Dictionary],
	cur_multi_id: String,
	cur_multi_pids: PackedStringArray,
	cur_multi_entries: Array[PackedInt32Array],
	cur_obj: Dictionary,
	cur_verts: PackedVector3Array,
	cur_tri_v: PackedInt32Array,
	cur_tri_pids: PackedStringArray,
	cur_tri_p1s: PackedInt32Array,
	cur_has_tri_props: bool,
	cur_components: Array[Dictionary]
) -> void:
	match tag:
		"basematerials":
			if not cur_mat_id.is_empty():
				materials[cur_mat_id] = {"type": "basematerials", "entries": cur_mat_entries.duplicate()}
		"colorgroup":
			if not cur_mat_id.is_empty():
				materials[cur_mat_id] = {"type": "colorgroup", "entries": cur_mat_entries.duplicate()}
		"multiproperties":
			if not cur_multi_id.is_empty():
				materials[cur_multi_id] = {
					"type": "multiproperties",
					"pids": cur_multi_pids,
					"entries": cur_multi_entries.duplicate(),
				}
		"vertices":
			if not cur_obj.is_empty():
				cur_obj["vertices"] = cur_verts
		"triangles":
			if not cur_obj.is_empty():
				cur_obj["tri_v"] = cur_tri_v
				cur_obj["tri_pids"] = cur_tri_pids
				cur_obj["tri_p1s"] = cur_tri_p1s
				cur_obj["has_tri_props"] = cur_has_tri_props
		"components":
			if not cur_obj.is_empty():
				cur_obj["components"] = cur_components.duplicate()
		"object":
			if not cur_obj.is_empty():
				cur_obj["vertices"] = cur_verts
				cur_obj["tri_v"] = cur_tri_v
				cur_obj["tri_pids"] = cur_tri_pids
				cur_obj["tri_p1s"] = cur_tri_p1s
				cur_obj["has_tri_props"] = cur_has_tri_props
				cur_obj["components"] = cur_components.duplicate()


static func _traverse_object(
	zip: ZIPReader,
	model_doc: Dictionary,
	root_model: Dictionary,
	obj_id: String,
	parent_xform: Transform3D,
	parent_name: String,
	item_partnumber: String,
	depth: int,
	exact_map: Dictionary,
	lower_map: Dictionary,
	model_cache: Dictionary,
	active_stack: Dictionary,
	out_surfaces: Array[Dictionary],
	stats: Dictionary
) -> void:
	if depth > MAX_TRAVERSAL_DEPTH:
		return

	var objects: Dictionary = model_doc.get("objects", {}) as Dictionary
	if not objects.has(obj_id):
		return

	var model_norm: String = str(model_doc.get("norm_path", ""))
	var stack_key: String = "%s#%s" % [model_norm.to_lower(), obj_id]
	if active_stack.has(stack_key):
		return # Break cyclic component reference without blocking valid DAG instancing
	active_stack[stack_key] = true

	var obj: Dictionary = objects[obj_id] as Dictionary
	var obj_name: String = str(obj.get("name", "")).strip_edges()
	var obj_partnum: String = str(obj.get("partnumber", "")).strip_edges()
	var obj_label: String = obj_name if not obj_name.is_empty() else obj_partnum
	if obj_label.is_empty():
		obj_label = item_partnumber if not item_partnumber.is_empty() else ("Object_%s" % obj_id)

	var hier_name: String = parent_name
	if not item_partnumber.is_empty() and item_partnumber != obj_label:
		hier_name = _join_part_name(hier_name, item_partnumber)
	hier_name = _join_part_name(hier_name, obj_label)

	# Emit mesh geometry if present on this object
	var raw_verts: PackedVector3Array = obj.get("vertices", PackedVector3Array()) as PackedVector3Array
	var tri_v: PackedInt32Array = obj.get("tri_v", PackedInt32Array()) as PackedInt32Array
	if raw_verts.size() >= 3 and tri_v.size() >= 3:
		var mesh_xform: Transform3D = parent_xform
		# If an external .model explicitly declared a different unit than the root model, normalize into root units
		if not is_same(model_doc, root_model) and bool(model_doc.get("has_explicit_unit", false)):
			var root_scale: float = float(root_model.get("unit_scale_m", 0.001))
			var ext_scale: float = float(model_doc.get("unit_scale_m", root_scale))
			if root_scale > 0.0 and not is_equal_approx(ext_scale, root_scale):
				var ratio: float = ext_scale / root_scale
				mesh_xform = mesh_xform * Transform3D(Basis.from_scale(Vector3(ratio, ratio, ratio)), Vector3.ZERO)

		var emitted_tris: int = _emit_object_mesh(
			obj,
			model_doc,
			root_model,
			mesh_xform,
			hier_name,
			out_surfaces
		)
		if emitted_tris > 0:
			stats["triangle_count"] = int(stats["triangle_count"]) + emitted_tris
			stats["part_count"] = int(stats["part_count"]) + 1

	# Recurse into child <components>
	var comps: Array = obj.get("components", []) as Array
	if not comps.is_empty() and depth < MAX_TRAVERSAL_DEPTH:
		var cur_dir: String = _pkg_dir(model_norm)
		for comp_v in comps:
			if not (comp_v is Dictionary):
				continue
			var comp: Dictionary = comp_v
			var comp_oid: String = str(comp.get("objectid", ""))
			if comp_oid.is_empty():
				continue
			var comp_xform: Transform3D = comp.get("transform", Transform3D.IDENTITY) as Transform3D
			var combined_xform: Transform3D = parent_xform * comp_xform
			var comp_path: String = str(comp.get("p_path", "")).strip_edges()

			var child_model: Dictionary = model_doc
			if not comp_path.is_empty():
				var resolved_entry: String = _resolve_zip_entry(comp_path, cur_dir, exact_map, lower_map)
				if resolved_entry.is_empty():
					continue
				child_model = _load_or_get_model(zip, resolved_entry, exact_map, lower_map, model_cache)
				if not bool(child_model.get("ok", false)):
					continue

			_traverse_object(
				zip,
				child_model,
				root_model,
				comp_oid,
				combined_xform,
				hier_name,
				"",
				depth + 1,
				exact_map,
				lower_map,
				model_cache,
				active_stack,
				out_surfaces,
				stats
			)

	active_stack.erase(stack_key)


static func _emit_object_mesh(
	obj: Dictionary,
	model_doc: Dictionary,
	root_model: Dictionary,
	xform: Transform3D,
	hier_name: String,
	out_surfaces: Array[Dictionary]
) -> int:
	var raw_verts: PackedVector3Array = obj["vertices"]
	var tri_v: PackedInt32Array = obj["tri_v"]
	var vert_count: int = raw_verts.size()
	var tri_count: int = tri_v.size() / 3
	if vert_count < 3 or tri_count <= 0:
		return 0

	# Transform unique vertices once before triangle assembly
	var x_verts := PackedVector3Array()
	x_verts.resize(vert_count)
	for vi in range(vert_count):
		x_verts[vi] = xform * raw_verts[vi]

	# Mirror transforms (det < 0) invert winding; swap v1/v2 to restore outward CCW winding
	var flip_winding: bool = xform.basis.determinant() < 0.0

	var obj_pid: String = str(obj.get("pid", ""))
	var obj_pindex: int = int(obj.get("pindex", -1))
	var has_tri_props: bool = bool(obj.get("has_tri_props", false))

	# Fast path: entire mesh shares a single resolved material/color
	if not has_tri_props:
		var mat_info: Dictionary = _resolve_material(obj_pid, obj_pindex if obj_pindex >= 0 else 0, model_doc, root_model)
		var out_v := PackedVector3Array()
		var out_n := PackedVector3Array()
		out_v.resize(tri_count * 3)
		out_n.resize(tri_count * 3)
		var write_idx: int = 0
		for ti in range(tri_count):
			var base: int = ti * 3
			var i0: int = tri_v[base]
			var i1: int = tri_v[base + 1]
			var i2: int = tri_v[base + 2]
			if i0 < 0 or i0 >= vert_count or i1 < 0 or i1 >= vert_count or i2 < 0 or i2 >= vert_count:
				continue
			if flip_winding:
				var tmp: int = i1
				i1 = i2
				i2 = tmp
			var p0: Vector3 = x_verts[i0]
			var p1: Vector3 = x_verts[i1]
			var p2: Vector3 = x_verts[i2]
			var fn: Vector3 = (p1 - p0).cross(p2 - p0)
			if fn.length_squared() > 1e-12:
				fn = fn.normalized()
			else:
				fn = Vector3.UP
			out_v[write_idx] = p0
			out_v[write_idx + 1] = p1
			out_v[write_idx + 2] = p2
			out_n[write_idx] = fn
			out_n[write_idx + 1] = fn
			out_n[write_idx + 2] = fn
			write_idx += 3
		if write_idx == 0:
			return 0
		if write_idx < out_v.size():
			out_v.resize(write_idx)
			out_n.resize(write_idx)
		out_surfaces.append({
			"vertices": out_v,
			"normals": out_n,
			"color": mat_info["color"],
			"part_name": hier_name,
			"material_name": str(mat_info["material_name"]),
		})
		return write_idx / 3

	# Multi-material path: group triangle indices by resolved (pid, pindex) in O(N) without CoW copies
	var tri_pids: PackedStringArray = obj["tri_pids"]
	var tri_p1s: PackedInt32Array = obj["tri_p1s"]
	var buckets: Dictionary = {} # bkey -> {"tris": Array[int], "color": Color, "material_name": String}
	var bucket_keys: Array[String] = []
	var total_emitted_tris: int = 0

	for ti in range(tri_count):
		var base: int = ti * 3
		var i0: int = tri_v[base]
		var i1: int = tri_v[base + 1]
		var i2: int = tri_v[base + 2]
		if i0 < 0 or i0 >= vert_count or i1 < 0 or i1 >= vert_count or i2 < 0 or i2 >= vert_count:
			continue

		var t_pid: String = tri_pids[ti] if ti < tri_pids.size() else ""
		var t_p1: int = tri_p1s[ti] if ti < tri_p1s.size() else -1
		var eff_pid: String = t_pid if not t_pid.is_empty() else obj_pid
		var eff_pindex: int = 0
		if t_p1 >= 0:
			eff_pindex = t_p1
		elif not t_pid.is_empty() and t_pid != obj_pid:
			eff_pindex = 0
		elif obj_pindex >= 0:
			eff_pindex = obj_pindex

		var bkey: String = "__default__" if eff_pid.is_empty() else ("%s#%d" % [eff_pid, eff_pindex])
		if not buckets.has(bkey):
			var m_info: Dictionary = _resolve_material(eff_pid, eff_pindex, model_doc, root_model)
			bucket_keys.append(bkey)
			buckets[bkey] = {
				"tris": [] as Array[int],
				"color": m_info["color"],
				"material_name": str(m_info["material_name"]),
			}

		var b_tris: Array[int] = buckets[bkey]["tris"]
		b_tris.append(ti)

	var multi_bucket: bool = bucket_keys.size() > 1
	for bk_i in range(bucket_keys.size()):
		var bkey: String = bucket_keys[bk_i]
		var b: Dictionary = buckets[bkey]
		var b_tris: Array[int] = b["tris"]
		var n_tris: int = b_tris.size()
		if n_tris == 0:
			continue
		var bv := PackedVector3Array()
		var bn := PackedVector3Array()
		bv.resize(n_tris * 3)
		bn.resize(n_tris * 3)
		for k in range(n_tris):
			var base: int = b_tris[k] * 3
			var i0: int = tri_v[base]
			var i1: int = tri_v[base + 1]
			var i2: int = tri_v[base + 2]
			if flip_winding:
				var tmp: int = i1
				i1 = i2
				i2 = tmp
			var p0: Vector3 = x_verts[i0]
			var p1: Vector3 = x_verts[i1]
			var p2: Vector3 = x_verts[i2]
			var fn: Vector3 = (p1 - p0).cross(p2 - p0)
			if fn.length_squared() > 1e-12:
				fn = fn.normalized()
			else:
				fn = Vector3.UP
			var w: int = k * 3
			bv[w] = p0
			bv[w + 1] = p1
			bv[w + 2] = p2
			bn[w] = fn
			bn[w + 1] = fn
			bn[w + 2] = fn

		var mat_name: String = str(b["material_name"])
		var surf_part_name: String = hier_name
		if multi_bucket:
			if not mat_name.is_empty() and mat_name != "3mf_default":
				surf_part_name = _join_part_name(hier_name, mat_name)
			else:
				surf_part_name = "%s_%d" % [hier_name, bk_i + 1]
		out_surfaces.append({
			"vertices": bv,
			"normals": bn,
			"color": b["color"],
			"part_name": surf_part_name,
			"material_name": mat_name,
		})
		total_emitted_tris += n_tris

	return total_emitted_tris


static func _resolve_material(
	pid: String,
	pindex: int,
	model_doc: Dictionary,
	root_model: Dictionary,
	depth: int = 0
) -> Dictionary:
	if pid.is_empty() or pindex < 0 or depth > 4:
		return {"color": UNSPECIFIED_COLOR, "material_name": "3mf_default"}

	var res: Dictionary = {}
	var local_mats: Dictionary = model_doc.get("materials", {}) as Dictionary
	if local_mats.has(pid):
		res = local_mats[pid] as Dictionary
	elif not is_same(model_doc, root_model):
		var root_mats: Dictionary = root_model.get("materials", {}) as Dictionary
		if root_mats.has(pid):
			res = root_mats[pid] as Dictionary

	if res.is_empty():
		return {"color": UNSPECIFIED_COLOR, "material_name": "3mf_default"}

	var rtype: String = str(res.get("type", ""))
	if rtype == "basematerials" or rtype == "colorgroup":
		var entries: Array = res.get("entries", []) as Array
		if pindex >= 0 and pindex < entries.size():
			var entry: Dictionary = entries[pindex] as Dictionary
			return {
				"color": entry.get("color", UNSPECIFIED_COLOR),
				"material_name": str(entry.get("name", "3mf_default")),
			}
	elif rtype == "multiproperties":
		var sub_pids: PackedStringArray = res.get("pids", PackedStringArray()) as PackedStringArray
		var m_entries: Array = res.get("entries", []) as Array
		if pindex >= 0 and pindex < m_entries.size():
			var pinds: PackedInt32Array = m_entries[pindex] as PackedInt32Array
			var limit: int = mini(sub_pids.size(), pinds.size())
			for i in range(limit):
				var sub_res: Dictionary = _resolve_material(sub_pids[i], pinds[i], model_doc, root_model, depth + 1)
				var col: Color = sub_res["color"] as Color
				if col.r >= 0.0:
					return sub_res

	return {"color": UNSPECIFIED_COLOR, "material_name": "3mf_default"}


static func _parse_3mf_transform(raw: String) -> Transform3D:
	var s: String = raw.strip_edges()
	if s.is_empty():
		return Transform3D.IDENTITY
	var toks: PackedStringArray = _tokenize_ws(s)
	if toks.size() != 12:
		return Transform3D.IDENTITY
	var m: PackedFloat64Array = PackedFloat64Array()
	m.resize(12)
	for i in range(12):
		var v: float = float(toks[i])
		if is_nan(v) or is_inf(v):
			return Transform3D.IDENTITY
		m[i] = v

	# 3MF row-vector affine transform [x y z 1] * M:
	#   x' = x*m00 + y*m10 + z*m20 + m30
	#   y' = x*m01 + y*m11 + z*m21 + m31
	#   z' = x*m02 + y*m12 + z*m22 + m32
	# Godot Transform3D(Basis(col_x, col_y, col_z), origin) computes:
	#   col_x*x + col_y*y + col_z*z + origin
	var b := Basis(
		Vector3(m[0], m[1], m[2]),
		Vector3(m[3], m[4], m[5]),
		Vector3(m[6], m[7], m[8])
	)
	var o := Vector3(m[9], m[10], m[11])
	return Transform3D(b, o)


static func _parse_3mf_color(raw: String) -> Color:
	var s: String = raw.strip_edges()
	if s.is_empty():
		return UNSPECIFIED_COLOR
	var hex_part: String = s.substr(1) if s.begins_with("#") else s
	if hex_part.length() == 6 and hex_part.is_valid_hex_number(false):
		var r: int = ("0x" + hex_part.substr(0, 2)).hex_to_int()
		var g: int = ("0x" + hex_part.substr(2, 2)).hex_to_int()
		var b: int = ("0x" + hex_part.substr(4, 2)).hex_to_int()
		return Color(float(r) / 255.0, float(g) / 255.0, float(b) / 255.0, 1.0)
	if hex_part.length() == 8 and hex_part.is_valid_hex_number(false):
		var r: int = ("0x" + hex_part.substr(0, 2)).hex_to_int()
		var g: int = ("0x" + hex_part.substr(2, 2)).hex_to_int()
		var b: int = ("0x" + hex_part.substr(4, 2)).hex_to_int()
		var a: int = ("0x" + hex_part.substr(6, 2)).hex_to_int()
		return Color(float(r) / 255.0, float(g) / 255.0, float(b) / 255.0, float(a) / 255.0)
	if Color.html_is_valid(s):
		return Color.html(s)
	return UNSPECIFIED_COLOR


static func _local_name(xml_name: String) -> String:
	var colon_idx: int = xml_name.rfind(":")
	if colon_idx >= 0:
		return xml_name.substr(colon_idx + 1).to_lower()
	return xml_name.to_lower()


static func _get_attrs(parser: XMLParser) -> Dictionary:
	var attrs: Dictionary = {}
	var count: int = parser.get_attribute_count()
	for i in range(count):
		var lower_full: String = parser.get_attribute_name(i).to_lower()
		if lower_full == "xmlns" or lower_full.begins_with("xmlns:"):
			continue
		var val: String = parser.get_attribute_value(i)
		attrs[lower_full] = val
		var colon_idx: int = lower_full.rfind(":")
		if colon_idx >= 0:
			var local_k: String = lower_full.substr(colon_idx + 1)
			if not attrs.has(local_k):
				attrs[local_k] = val
	return attrs


static func _tokenize_ws(s: String) -> PackedStringArray:
	return s.replace("\t", " ").replace("\r", " ").replace("\n", " ").split(" ", false)


static func _strip_utf8_bom(buf: PackedByteArray) -> PackedByteArray:
	if buf.size() >= 3 and buf[0] == 0xEF and buf[1] == 0xBB and buf[2] == 0xBF:
		return buf.slice(3)
	return buf


static func _normalize_pkg_path(raw_path: String) -> String:
	var p: String = raw_path.strip_edges().replace("\\", "/")
	var segs: PackedStringArray = p.split("/", false)
	var stack: Array[String] = []
	for seg in segs:
		if seg == "." or seg.is_empty():
			continue
		if seg == "..":
			if not stack.is_empty():
				stack.pop_back()
		else:
			stack.append(seg)
	return "/".join(PackedStringArray(stack))


static func _pkg_dir(norm_path: String) -> String:
	var slash_idx: int = norm_path.rfind("/")
	if slash_idx < 0:
		return ""
	return norm_path.substr(0, slash_idx)


static func _resolve_zip_entry(
	raw_target: String,
	base_dir: String,
	exact_map: Dictionary,
	lower_map: Dictionary
) -> String:
	var cleaned: String = raw_target.strip_edges().replace("\\", "/")
	if cleaned.is_empty():
		return ""

	var candidates: Array[String] = []
	var is_pkg_abs: bool = cleaned.begins_with("/")
	if is_pkg_abs:
		candidates.append(_normalize_pkg_path(cleaned))
	else:
		if not base_dir.is_empty():
			candidates.append(_normalize_pkg_path(base_dir + "/" + cleaned))
		candidates.append(_normalize_pkg_path(cleaned))

	# Also try URI-decoded variants (e.g. %20 spaces in OPC targets)
	var decoded: String = cleaned.uri_decode()
	if decoded != cleaned:
		if is_pkg_abs:
			candidates.append(_normalize_pkg_path(decoded))
		else:
			if not base_dir.is_empty():
				candidates.append(_normalize_pkg_path(base_dir + "/" + decoded))
			candidates.append(_normalize_pkg_path(decoded))

	for cand in candidates:
		if exact_map.has(cand):
			return str(exact_map[cand])
	for cand in candidates:
		var low: String = cand.to_lower()
		if lower_map.has(low):
			return str(lower_map[low])
	return ""


static func _join_part_name(prefix: String, segment: String) -> String:
	var seg: String = segment.strip_edges()
	if seg.is_empty():
		return prefix
	if prefix.is_empty():
		return seg
	var last_slash: int = prefix.rfind("/")
	var last_seg: String = prefix.substr(last_slash + 1) if last_slash >= 0 else prefix
	if last_seg == seg:
		return prefix
	return "%s/%s" % [prefix, seg]
