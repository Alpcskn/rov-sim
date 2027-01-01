class_name OBJImporter
extends RefCounted

## Runtime Wavefront OBJ + sibling MTL loader.


static func _strip_inline_comment(line: String) -> String:
	var hash_idx: int = line.find("#")
	if hash_idx >= 0:
		return line.substr(0, hash_idx).strip_edges()
	return line.strip_edges()


static func _tokenize_ws(line: String) -> PackedStringArray:
	return line.replace("\t", " ").replace("\r", " ").split(" ", false)


static func _parse_mtl(mtl_path: String) -> Dictionary:
	var mats: Dictionary = {}
	if not FileAccess.file_exists(mtl_path):
		return mats
	var f := FileAccess.open(mtl_path, FileAccess.READ)
	if f == null:
		return mats
	var text: String = f.get_as_text()
	f.close()
	var current_mat: String = ""
	for raw_line in text.split("\n", false):
		var line: String = _strip_inline_comment(raw_line)
		if line.is_empty():
			continue
		var parts: PackedStringArray = _tokenize_ws(line)
		if parts.is_empty():
			continue
		var tag: String = parts[0].to_lower()
		if tag == "newmtl" and parts.size() >= 2:
			current_mat = parts[1]
			mats[current_mat] = Color(0.7, 0.75, 0.8, 1.0)
		elif tag == "kd" and parts.size() >= 4 and not current_mat.is_empty():
			mats[current_mat] = Color(float(parts[1]), float(parts[2]), float(parts[3]), 1.0)
	return mats


static func load_triangles(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "OBJ dosyası açılamadı: %s" % path}
	var text: String = f.get_as_text()
	f.close()

	var positions: Array[Vector3] = []
	var obj_normals: Array[Vector3] = []
	var mtl_colors: Dictionary = {}
	var active_mat: String = "obj_default"
	var active_group: String = ""

	# Per-(group, material) buckets so o / g / usemtl changes export distinct parts
	var buckets: Dictionary = {}

	var base_dir: String = path.get_base_dir()

	for raw_line in text.split("\n", false):
		var line: String = _strip_inline_comment(raw_line)
		if line.is_empty():
			continue
		var parts: PackedStringArray = _tokenize_ws(line)
		if parts.is_empty():
			continue
		var tag: String = parts[0]
		if tag == "mtllib" and parts.size() >= 2:
			var mtl_file: String = line.substr(6).strip_edges()
			var full_mtl: String = base_dir.path_join(mtl_file)
			mtl_colors.merge(_parse_mtl(full_mtl), true)
		elif (tag == "o" or tag == "g") and parts.size() >= 2:
			active_group = line.substr(1).strip_edges().replace("\t", " ")
		elif tag == "usemtl" and parts.size() >= 2:
			active_mat = parts[1]
		elif tag == "v" and parts.size() >= 4:
			positions.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
		elif tag == "vn" and parts.size() >= 4:
			obj_normals.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])).normalized())
		elif tag == "f" and parts.size() >= 4:
			var b_key: String = active_mat if active_group.is_empty() else (active_group if active_mat == "obj_default" else "%s/%s" % [active_group, active_mat])
			if not buckets.has(b_key):
				buckets[b_key] = {
					"vertices": PackedVector3Array(),
					"normals": PackedVector3Array(),
					"material_name": active_mat,
					"part_name": b_key,
				}
			var b: Dictionary = buckets[b_key]
			var b_verts: PackedVector3Array = b["vertices"]
			var b_norms: PackedVector3Array = b["normals"]

			var face_v: Array[int] = []
			var face_n: Array[int] = []
			for idx_i in range(1, parts.size()):
				var tok: String = parts[idx_i]
				var sub: PackedStringArray = tok.split("/", true)
				var vi_raw: int = int(sub[0])
				if vi_raw == 0:
					continue
				var vi: int = vi_raw - 1 if vi_raw > 0 else positions.size() + vi_raw
				var ni: int = -1
				if sub.size() >= 3 and not sub[2].is_empty():
					var ni_raw: int = int(sub[2])
					if ni_raw != 0:
						ni = ni_raw - 1 if ni_raw > 0 else obj_normals.size() + ni_raw
				face_v.append(vi)
				face_n.append(ni)

			for fan_i in range(1, face_v.size() - 1):
				var i0: int = face_v[0]
				var i1: int = face_v[fan_i]
				var i2: int = face_v[fan_i + 1]
				if i0 < 0 or i0 >= positions.size() or i1 < 0 or i1 >= positions.size() or i2 < 0 or i2 >= positions.size():
					continue
				var v0: Vector3 = positions[i0]
				var v1: Vector3 = positions[i1]
				var v2: Vector3 = positions[i2]
				var fn: Vector3 = (v1 - v0).cross(v2 - v0)
				if fn.length_squared() > 1e-12:
					fn = fn.normalized()
				else:
					fn = Vector3.UP

				var n0: Vector3 = obj_normals[face_n[0]] if (face_n[0] >= 0 and face_n[0] < obj_normals.size()) else fn
				var n1: Vector3 = obj_normals[face_n[fan_i]] if (face_n[fan_i] >= 0 and face_n[fan_i] < obj_normals.size()) else fn
				var n2: Vector3 = obj_normals[face_n[fan_i + 1]] if (face_n[fan_i + 1] >= 0 and face_n[fan_i + 1] < obj_normals.size()) else fn

				b_verts.append(v0)
				b_verts.append(v1)
				b_verts.append(v2)
				b_norms.append(n0)
				b_norms.append(n1)
				b_norms.append(n2)

			b["vertices"] = b_verts
			b["normals"] = b_norms

	var surfaces: Array[Dictionary] = []
	for b_key in buckets.keys():
		var bucket: Dictionary = buckets[b_key]
		var mat_name: String = str(bucket["material_name"])
		var part_name: String = str(bucket["part_name"])
		var verts: PackedVector3Array = bucket["vertices"]
		if verts.is_empty():
			continue
		var col: Color = Color(-1.0, -1.0, -1.0, 1.0)
		if mtl_colors.has(mat_name):
			col = mtl_colors[mat_name]
		surfaces.append({
			"vertices": verts,
			"normals": bucket["normals"],
			"color": col,
			"material_name": mat_name,
			"part_name": part_name,
		})

	if surfaces.is_empty():
		return {"ok": false, "error": "OBJ dosyasında geçerli yüzey bulunamadı."}

	return {"ok": true, "surfaces": surfaces}
